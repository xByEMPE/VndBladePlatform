-- roles_02_role_key.sql
-- Rol FINO de la plataforma por persona (staff_members.role_key): los 13 roles del front
--   ti_lead («DEV master») · ti_dev («DEV») · planner_palas · planner_mtto · supervisor · coord_palas · comercial ·
--   gestor_doc · quality · hse · hr_admin · repairer · auxiliar
-- ADITIVO: `role` (dev/management/technician) y `sub_role` (administrative/hr/quality) NO cambian y siguen siendo lo que usan
-- las RLS y las funciones actuales. role_key siempre es coherente con ellos (CHECK) y se rellena solo (trigger).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Equivalencia (role, sub_role) -> role_key por defecto cuando no se indica otra:
--   dev -> ti_dev (ti_lead SOLO para el Master Dev) · technician -> repairer · management/hr -> hr_admin ·
--   management/quality -> quality · management/administrative -> supervisor
-- Funciones nuevas:
--   public.set_user_role_key(target, key)           cambia el rol fino de una cuenta (mismas reglas que update_user_role)
--   public.register_staff_with_key(email, name, key, password)   alta de personal con su rol fino, en una sola transacción
--   public.get_current_role_key()                   rol fino de quien llama ('client' para clientes)

BEGIN;

-- 1) Equivalencias en funciones inmutables (las usan el CHECK y las funciones) ------------------------------------------
CREATE FUNCTION private.coarse_role_of_key(p_key text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE
    WHEN p_key IN ('ti_lead', 'ti_dev') THEN 'dev'
    WHEN p_key IN ('repairer', 'auxiliar') THEN 'technician'
    WHEN p_key IN ('hr_admin', 'quality', 'supervisor', 'planner_palas', 'planner_mtto', 'coord_palas', 'comercial', 'gestor_doc', 'hse') THEN 'management'
  END
$$;
CREATE FUNCTION private.coarse_sub_role_of_key(p_key text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE
    WHEN p_key = 'hr_admin' THEN 'hr'
    WHEN p_key = 'quality' THEN 'quality'
    WHEN p_key IN ('supervisor', 'planner_palas', 'planner_mtto', 'coord_palas', 'comercial', 'gestor_doc', 'hse') THEN 'administrative'
  END
$$;
CREATE FUNCTION private.default_role_key(p_role text, p_sub_role text, p_email text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE
    WHEN p_role = 'dev' THEN CASE WHEN lower(coalesce(p_email, '')) = 'enrique.hernandez@bo.vindgroup.com.mx' THEN 'ti_lead' ELSE 'ti_dev' END
    WHEN p_role = 'technician' THEN 'repairer'
    WHEN p_role = 'management' AND p_sub_role = 'hr' THEN 'hr_admin'
    WHEN p_role = 'management' AND p_sub_role = 'quality' THEN 'quality'
    WHEN p_role = 'management' THEN 'supervisor'
  END
$$;
REVOKE ALL ON FUNCTION private.coarse_role_of_key(text), private.coarse_sub_role_of_key(text), private.default_role_key(text, text, text)
  FROM PUBLIC, anon, authenticated;

-- 2) Columna + backfill + coherencia --------------------------------------------------------------------------------------
ALTER TABLE public.staff_members ADD COLUMN role_key text;
UPDATE public.staff_members SET role_key = private.default_role_key(role::text, sub_role::text, email);
ALTER TABLE public.staff_members ALTER COLUMN role_key SET NOT NULL;
ALTER TABLE public.staff_members ADD CONSTRAINT staff_members_role_key_chk CHECK (
  private.coarse_role_of_key(role_key) IS NOT NULL
  AND private.coarse_role_of_key(role_key) = role::text
  AND private.coarse_sub_role_of_key(role_key) IS NOT DISTINCT FROM sub_role::text
);
CREATE INDEX staff_members_role_key_idx ON public.staff_members (role_key);

-- 3) Trigger: rellena/ajusta role_key cuando el rol grueso cambia por otro camino (update_user_role, handle_new_user…) ----
CREATE FUNCTION private.staff_role_key_sync() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NEW.role_key IS NULL
     OR (TG_OP = 'UPDATE' AND (NEW.role, NEW.sub_role) IS DISTINCT FROM (OLD.role, OLD.sub_role) AND NEW.role_key IS NOT DISTINCT FROM OLD.role_key) THEN
    NEW.role_key := private.default_role_key(NEW.role::text, NEW.sub_role::text, NEW.email);
  END IF;
  -- «DEV master» es solo el Master Dev (y el Master Dev siempre lo es)
  IF lower(coalesce(NEW.email, '')) = 'enrique.hernandez@bo.vindgroup.com.mx' AND NEW.role::text = 'dev' THEN
    NEW.role_key := 'ti_lead';
  ELSIF NEW.role_key = 'ti_lead' THEN
    RAISE EXCEPTION 'DEV master es solo del Master Dev' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION private.staff_role_key_sync() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER staff_members_role_key_sync BEFORE INSERT OR UPDATE ON public.staff_members
  FOR EACH ROW EXECUTE FUNCTION private.staff_role_key_sync();

-- 4) Cambiar el rol fino de una cuenta (reusa las reglas de update_user_role) -------------------------------------------
CREATE FUNCTION public.set_user_role_key(target_user_id uuid, new_role_key text) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_role text := private.coarse_role_of_key(new_role_key);
BEGIN
  IF v_role IS NULL THEN
    RAISE EXCEPTION 'Rol no valido: %', new_role_key USING ERRCODE = '22023';
  END IF;
  IF new_role_key = 'ti_lead' THEN
    RAISE EXCEPTION 'DEV master es solo del Master Dev' USING ERRCODE = '42501';
  END IF;
  -- Mismas autorizaciones que el rol grueso (solo el Master asigna dev, nadie cambia su propio rol, el Master está protegido…)
  PERFORM public.update_user_role(target_user_id, v_role, private.coarse_sub_role_of_key(new_role_key));
  UPDATE public.staff_members SET role_key = new_role_key, updated_at = pg_catalog.now() WHERE user_id = target_user_id;
  RETURN FOUND;
END $$;
REVOKE ALL ON FUNCTION public.set_user_role_key(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_user_role_key(uuid, text) TO authenticated;

-- 5) Alta de personal con rol fino (una sola transacción: o queda cuenta + ficha + rol, o nada) -------------------------
CREATE FUNCTION public.register_staff_with_key(p_email text, p_full_name text, p_role_key text, p_password text) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_id uuid;
BEGIN
  IF private.coarse_role_of_key(p_role_key) IS NULL OR p_role_key = 'ti_lead' THEN
    RAISE EXCEPTION 'Rol no valido: %', p_role_key USING ERRCODE = '22023';
  END IF;
  -- register_staff_member valida quién registra a quién (solo el Master registra dev), correo, nombre y contraseña
  v_id := public.register_staff_member(p_email, p_full_name, private.coarse_role_of_key(p_role_key), private.coarse_sub_role_of_key(p_role_key), p_password);
  UPDATE public.staff_members SET role_key = p_role_key WHERE user_id = v_id;
  RETURN v_id;
END $$;
REVOKE ALL ON FUNCTION public.register_staff_with_key(text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.register_staff_with_key(text, text, text, text) TO authenticated;

-- 6) Rol fino de quien llama (el front lo usa para menú y permisos; clientes -> 'client') -------------------------------
CREATE FUNCTION public.get_current_role_key() RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce(
    (SELECT sm.role_key FROM public.staff_members sm WHERE sm.user_id = (SELECT auth.uid())),
    (SELECT 'client' FROM public.user_profiles up WHERE up.id = (SELECT auth.uid()))
  )
$$;
REVOKE ALL ON FUNCTION public.get_current_role_key() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_current_role_key() TO authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;

-- ROLLBACK (manual): DROP FUNCTION public.get_current_role_key(); DROP FUNCTION public.register_staff_with_key(text,text,text,text);
--   DROP FUNCTION public.set_user_role_key(uuid,text); DROP TRIGGER staff_members_role_key_sync ON public.staff_members;
--   DROP FUNCTION private.staff_role_key_sync(); ALTER TABLE public.staff_members DROP COLUMN role_key;
--   DROP FUNCTION private.default_role_key(text,text,text); DROP FUNCTION private.coarse_sub_role_of_key(text); DROP FUNCTION private.coarse_role_of_key(text);
