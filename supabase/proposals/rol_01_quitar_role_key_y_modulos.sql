-- rol_01_quitar_role_key_y_modulos.sql  (APLICADO en avances-norm-db 2026-12-16; pruebas 18 a 45 en verde)
-- Limpieza, paso 3 de 3: quitar staff_members.role_key y staff_members.allowed_modules. El rol de cada cuenta vive solo en
-- user_roles (§1.4 de docs/REGLAS_DE_NEGOCIO.md) y los módulos en user_modules. docs/MODELO_DATOS_PORTAL.md §4
-- (staff_members: − role_key, − allowed_modules) y final_spec.mjs (DROP_COLUMNS).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Regla del usuario (16-dic, RN-PER-02): por ahora UN ROL POR CUENTA. Asignar un rol reemplaza el anterior. user_roles ya
-- admite varios; abrirlos después es trabajo del portal, no de la base.
--
-- Qué hace:
--   • private.set_account_role(cuenta, rol): deja a la cuenta solo con ese rol y anota quién lo asignó. Es el único camino
--     para escribir el rol del personal (los RPC y el espejo lo usan).
--   • Las 11 funciones que leían o escribían las columnas pasan a user_roles:
--       get_current_role_key, is_master_dev, tickets (aviso al crear, aviso al comentar, solo el Master asigna),
--       set_user_role_key y register_staff_with_key (escriben con set_account_role, mismas validaciones),
--       el espejo (alta o cambio de rol grueso por el camino viejo → rol por defecto; baja → se quitan sus roles),
--       y los módulos (user_modules ya no copia del personal; los clientes siguen copiando de user_profiles).
--   • Quita private.staff_role_key_sync y su trigger, el trigger de módulos del personal y las 2 columnas (con su CHECK,
--     su índice y sus permisos de columna).
--
-- Reglas que se conservan en la base (docs/REGLAS_DE_NEGOCIO.md §2.1): el CHECK de role_key y staff_role_key_sync se van con
-- la columna, así que una guarda en user_roles las sigue exigiendo por cualquier camino:
--   • RN-CTA-04: el rol fino coincide con el rol grueso y el sub-rol del personal; un cliente solo tiene el rol client.
--   • RN-CTA-06: el Master Dev (por correo) siempre es ti_lead y nadie más lo es.
--   • RN-CTA-03 (alta solo RH y TI) y RN-CTA-05 (update_user_role) no cambian.
--
-- Lo que NO cambia: rol grueso y sub-rol (role, sub_role) siguen como hoy; los usan is_admin, is_staff,
-- can_access_registry y la RLS. Retirarlos es otro plan (paso 4 de §1.4). Tampoco cambia quién asigna roles
-- (RN-PER-04 / brecha B2 siguen pendientes).
--
-- Pruebas: docker/local-db/tests/43_rol_01_quitar_role_key_y_modulos.sql (y la 25 y la 27, que ya leen user_roles)

BEGIN;

-- 1) Seguro: user_roles ya tiene exactamente el rol de cada cuenta del personal, y nadie tiene dos ---------------------
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.staff_members s
                      WHERE NOT EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = s.user_id AND ur.role_key = s.role_key)),
         'Hay personal sin su rol en user_roles: correr private.refresh_user_roles antes de quitar la columna';
  ASSERT NOT EXISTS (SELECT 1 FROM public.user_roles GROUP BY user_id HAVING count(*) > 1),
         'Hay cuentas con más de un rol: la regla vigente es un rol por cuenta';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_depend d JOIN pg_attribute a ON a.attrelid = d.refobjid AND a.attnum = d.refobjsubid
                       JOIN pg_class c ON c.oid = d.classid
                      WHERE d.refobjid = 'public.staff_members'::regclass AND d.deptype = 'n'
                        AND a.attname IN ('role_key', 'allowed_modules')
                        AND c.relname NOT IN ('pg_constraint', 'pg_trigger', 'pg_class')),  -- CHECK, trigger e índice se rehacen aquí
         'Algo fuera de la tabla depende de role_key o allowed_modules';
END $$;

-- 2) Escribir el rol: un solo camino ---------------------------------------------------------------------------------
-- Deja a la cuenta solo con p_role_key (RN-PER-02). Sin cuenta en auth.users no hace nada (igual que el espejo de antes).
-- assigned_by solo apunta a personal (FK a staff_members): un cambio hecho por SQL o por un cliente queda sin actor.
CREATE OR REPLACE FUNCTION private.set_account_role(p_user uuid, p_role_key text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_actor uuid := (SELECT auth.uid());
BEGIN
  IF p_role_key IS NULL OR NOT EXISTS (SELECT 1 FROM auth.users a WHERE a.id = p_user) THEN
    RETURN;
  END IF;
  IF v_actor IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.staff_members s WHERE s.user_id = v_actor) THEN
    v_actor := NULL;
  END IF;
  DELETE FROM public.user_roles WHERE user_id = p_user AND role_key <> p_role_key;
  INSERT INTO public.user_roles (user_id, role_key, assigned_by) VALUES (p_user, p_role_key, v_actor)
  ON CONFLICT (user_id, role_key) DO NOTHING;
END $$;
REVOKE ALL ON FUNCTION private.set_account_role(uuid, text) FROM PUBLIC, anon, authenticated;

-- ¿Ese rol le corresponde a la cuenta? (RN-CTA-04 y RN-CTA-06; antes lo exigían el CHECK de role_key y staff_role_key_sync)
--   Personal: el rol grueso y el sub-rol del rol fino son los de la cuenta; ti_lead si y solo si es el Master Dev.
--   Cualquier otra cuenta (cliente): solo client.
CREATE OR REPLACE FUNCTION private.role_fits_account(p_user uuid, p_role_key text) RETURNS boolean
LANGUAGE sql STABLE SET search_path TO '' AS $$
  SELECT CASE
    WHEN EXISTS (SELECT 1 FROM public.staff_members s WHERE s.user_id = p_user) THEN
      EXISTS (SELECT 1 FROM public.staff_members s
               WHERE s.user_id = p_user
                 AND private.coarse_role_of_key(p_role_key) = s.role::text
                 AND private.coarse_sub_role_of_key(p_role_key) IS NOT DISTINCT FROM s.sub_role::text
                 AND (p_role_key = 'ti_lead') = (lower(coalesce(s.email, '')) = 'enrique.hernandez@bo.vindgroup.com.mx' AND s.role::text = 'dev'))
    ELSE p_role_key = 'client'
  END
$$;

CREATE OR REPLACE FUNCTION private.guard_user_role() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NEW.role_key = 'ti_lead' AND NOT EXISTS (SELECT 1 FROM public.staff_members s WHERE s.user_id = NEW.user_id
                                                 AND lower(coalesce(s.email, '')) = 'enrique.hernandez@bo.vindgroup.com.mx') THEN
    RAISE EXCEPTION 'DEV master es solo del Master Dev' USING ERRCODE = '42501';
  END IF;
  IF NOT private.role_fits_account(NEW.user_id, NEW.role_key) THEN
    RAISE EXCEPTION 'El rol % no corresponde al rol grueso y sub-rol de la cuenta', NEW.role_key USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;

DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.user_roles ur WHERE NOT private.role_fits_account(ur.user_id, ur.role_key)),
         'Hay roles en user_roles que no corresponden a su cuenta: corregirlos antes de poner la guarda';
END $$;
CREATE TRIGGER user_roles_guard BEFORE INSERT OR UPDATE ON public.user_roles
  FOR EACH ROW EXECUTE FUNCTION private.guard_user_role();

-- 3) El espejo: el personal ya no copia role_key -------------------------------------------------------------------------
-- Clientes: igual que antes (user_profiles.role = 'client' ↔ rol client).
CREATE OR REPLACE FUNCTION private.refresh_user_roles(p_user uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.user_profiles p WHERE p.id = p_user AND p.role = 'client') THEN
    PERFORM private.set_account_role(p_user, 'client');
  ELSE
    DELETE FROM public.user_roles WHERE user_id = p_user AND role_key = 'client';
  END IF;
END $$;

-- Personal: al darse de alta, o si cambia su rol grueso o sub-rol por el camino viejo (register_staff_member,
-- update_user_role), recibe su rol por defecto; set_user_role_key y register_staff_with_key lo cambian después al pedido.
-- Al darse de baja se le quitan sus roles.
CREATE OR REPLACE FUNCTION private.user_roles_mirror() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF TG_TABLE_NAME = 'staff_members' THEN
    IF TG_OP = 'DELETE' THEN
      DELETE FROM public.user_roles WHERE user_id = OLD.user_id AND role_key <> 'client';
    ELSE
      PERFORM private.set_account_role(NEW.user_id, private.default_role_key(NEW.role::text, NEW.sub_role::text, NEW.email));
    END IF;
  ELSE
    PERFORM private.refresh_user_roles(CASE WHEN TG_OP = 'DELETE' THEN OLD.id ELSE NEW.id END);
  END IF;
  RETURN NULL;
END $$;

DROP TRIGGER staff_members_role_key_sync ON public.staff_members;
DROP FUNCTION private.staff_role_key_sync();
DROP TRIGGER staff_members_mirror_user_roles_upd ON public.staff_members;
CREATE TRIGGER staff_members_mirror_user_roles_upd AFTER UPDATE OF role, sub_role ON public.staff_members
  FOR EACH ROW WHEN ((OLD.role, OLD.sub_role) IS DISTINCT FROM (NEW.role, NEW.sub_role))
  EXECUTE FUNCTION private.user_roles_mirror();

-- 4) Asignar y dar de alta con rol fino ----------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.set_user_role_key(target_user_id uuid, new_role_key text) RETURNS boolean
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
  IF NOT EXISTS (SELECT 1 FROM public.staff_members WHERE user_id = target_user_id) THEN
    RETURN false;
  END IF;
  PERFORM private.set_account_role(target_user_id, new_role_key);
  UPDATE public.staff_members SET updated_at = pg_catalog.now() WHERE user_id = target_user_id;
  RETURN true;
END $$;

CREATE OR REPLACE FUNCTION public.register_staff_with_key(p_email text, p_full_name text, p_role_key text, p_password text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_id uuid;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.staff_members sm JOIN public.user_roles ur ON ur.user_id = sm.user_id
                  WHERE sm.user_id = (SELECT auth.uid()) AND sm.is_active AND ur.role_key IN ('ti_lead', 'ti_dev', 'hr_admin')) THEN
    RAISE EXCEPTION 'Solo Recursos Humanos y TI dan de alta accesos' USING ERRCODE = '42501';
  END IF;
  IF private.coarse_role_of_key(p_role_key) IS NULL OR p_role_key = 'ti_lead' THEN
    RAISE EXCEPTION 'Rol no valido: %', p_role_key USING ERRCODE = '22023';
  END IF;
  -- register_staff_member valida quién registra a quién (solo el Master registra dev), correo, nombre y contraseña
  v_id := public.register_staff_member(p_email, p_full_name, private.coarse_role_of_key(p_role_key), private.coarse_sub_role_of_key(p_role_key), p_password);
  PERFORM private.set_account_role(v_id, p_role_key);
  RETURN v_id;
END $$;

-- 5) Leer el rol --------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_current_role_key() RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce(
    (SELECT ur.role_key FROM public.user_roles ur WHERE ur.user_id = (SELECT auth.uid()) ORDER BY ur.assigned_at DESC LIMIT 1),
    (SELECT 'client' FROM public.user_profiles up WHERE up.id = (SELECT auth.uid()))
  )
$$;

CREATE OR REPLACE FUNCTION private.is_master_dev() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.staff_members sm JOIN public.user_roles ur ON ur.user_id = sm.user_id
    WHERE sm.user_id = (SELECT auth.uid()) AND sm.is_active AND ur.role_key = 'ti_lead'
  );
$$;

-- 6) Tickets: el aviso va a quien tiene ti_lead en user_roles ----------------------------------------------------------
CREATE OR REPLACE FUNCTION private.notify_ticket_created() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE s record;
BEGIN
  FOR s IN SELECT sm.user_id FROM public.staff_members sm JOIN public.user_roles ur ON ur.user_id = sm.user_id AND ur.role_key = 'ti_lead'
            WHERE sm.is_active AND sm.user_id IS DISTINCT FROM NEW.reporter_id LOOP
    PERFORM private.notify_user(s.user_id, 'ticket', 'Nuevo ticket TCK-' || lpad(NEW.folio::text, 4, '0') || ': ' || NEW.title,
      coalesce(NEW.reporter_email, 'Alguien') || ' reportó un problema' || coalesce(' en ' || NEW.module, '') || '.', '/ti/tickets/' || NEW.id);
  END LOOP;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION private.ticket_comment_after_insert() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE t public.tickets; s record; v_folio text;
BEGIN
  SELECT * INTO t FROM public.tickets WHERE id = NEW.ticket_id;
  v_folio := 'TCK-' || lpad(t.folio::text, 4, '0');
  IF NEW.author_id IS NOT DISTINCT FROM t.reporter_id THEN
    IF t.status IN ('esperando_usuario', 'resuelto') THEN
      UPDATE public.tickets SET status = 'en_proceso' WHERE id = t.id;
    END IF;
    IF t.assigned_to IS NOT NULL THEN
      PERFORM private.notify_user(t.assigned_to, 'ticket', 'Respuesta en ' || v_folio, '«' || t.title || '»: ' || left(NEW.body, 120), '/ti/tickets/' || t.id);
    ELSE
      FOR s IN SELECT sm.user_id FROM public.staff_members sm JOIN public.user_roles ur ON ur.user_id = sm.user_id AND ur.role_key = 'ti_lead'
                WHERE sm.is_active AND sm.user_id IS DISTINCT FROM NEW.author_id LOOP
        PERFORM private.notify_user(s.user_id, 'ticket', 'Respuesta en ' || v_folio, '«' || t.title || '»: ' || left(NEW.body, 120), '/ti/tickets/' || t.id);
      END LOOP;
    END IF;
  ELSIF NOT NEW.is_internal AND t.reporter_id IS NOT NULL THEN
    PERFORM private.notify_user(t.reporter_id, 'ticket', 'Nueva respuesta en ' || v_folio, '«' || t.title || '»: ' || left(NEW.body, 120), '/soporte/' || t.id);
  END IF;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION private.tickets_assign_guard() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NEW.assigned_to IS DISTINCT FROM OLD.assigned_to
     AND (SELECT auth.uid()) IS NOT NULL  -- las tareas internas de la base (sin sesión) no pasan por aquí
     AND NOT (SELECT private.is_master_dev())
  THEN
    RAISE EXCEPTION 'Solo el Master Dev asigna tickets' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;

-- 7) Módulos: user_modules ya no copia del personal ------------------------------------------------------------------
-- Las filas del personal se quedan como están (los mismos 5 módulos de drones). Los clientes siguen copiando de
-- user_profiles.allowed_modules (el spec no la quita).
DROP TRIGGER norm_00_sync_modules ON public.staff_members;

CREATE OR REPLACE FUNCTION private.norm_refresh_user_modules(p_user uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  DELETE FROM public.user_modules WHERE user_id = p_user;
  INSERT INTO public.user_modules (user_id, module_code)
  SELECT DISTINCT up.id, m.code
  FROM public.user_profiles up
  CROSS JOIN LATERAL jsonb_array_elements_text(CASE WHEN jsonb_typeof(up.allowed_modules) = 'array' THEN up.allowed_modules ELSE '[]' END) m(code)
  WHERE up.id = p_user AND EXISTS (SELECT 1 FROM auth.users a WHERE a.id = up.id) AND NOT legacy_archive.is_nullish(m.code);
END $$;

CREATE OR REPLACE FUNCTION private.norm_sync_modules() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  -- Solo user_profiles (clientes): el personal ya no tiene allowed_modules
  IF TG_OP = 'DELETE' OR legacy_archive.changed(CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) END, to_jsonb(NEW), 'allowed_modules') THEN
    PERFORM private.norm_refresh_user_modules(coalesce((to_jsonb(NEW)->>'id'), (to_jsonb(OLD)->>'id'))::uuid);
  END IF;
  RETURN NULL;
END $$;

-- 8) Quitar las columnas (con ellas se van su CHECK, su índice y sus permisos de columna) ---------------------------------
ALTER TABLE public.staff_members DROP COLUMN role_key, DROP COLUMN allowed_modules;

COMMIT;

-- Reversa (solo Docker): volver a crear las columnas y llenarlas de user_roles / user_modules; las funciones de antes están
-- en supabase/proposals/base_01_roles_permisos_archivos.sql y en las migraciones del rol fino (role_key).
-- BEGIN;
--   ALTER TABLE public.staff_members ADD COLUMN role_key text, ADD COLUMN allowed_modules jsonb NOT NULL
--     DEFAULT '["progress", "reports-portal", "projects", "capture", "wtg-generator"]'::jsonb;
--   UPDATE public.staff_members s SET role_key = ur.role_key FROM public.user_roles ur WHERE ur.user_id = s.user_id;
--   UPDATE public.staff_members s SET allowed_modules = (SELECT jsonb_agg(um.module_code) FROM public.user_modules um WHERE um.user_id = s.user_id)
--    WHERE EXISTS (SELECT 1 FROM public.user_modules um WHERE um.user_id = s.user_id);
--   ALTER TABLE public.staff_members ALTER COLUMN role_key SET NOT NULL;
-- COMMIT;
