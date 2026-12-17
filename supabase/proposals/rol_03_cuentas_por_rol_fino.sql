-- rol_03_cuentas_por_rol_fino.sql  (APLICADO en avances-norm-db 2026-12-17; pruebas 18 a 56 en verde)
-- Paso 4 de §1.4, parte B: las cuentas se manejan solo con el rol fino (user_roles). Hoy el rol grueso (staff_members.role)
-- y el sub-rol mandan y el rol fino se copia de ellos; desde aquí es al revés: el rol fino manda y el rol grueso y el sub-rol
-- se derivan de él solo para que el front los siga leyendo hasta la parte C. En la parte D se borran.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Mismas reglas de siempre, ahora por rol fino (RN-CTA-03, RN-CTA-05, RN-CTA-06, RN-CTA-08, RN-PER-04):
--   • Asignar rol: «Usuarios · Asignar rol» (RH y TI). Los roles de TI los asigna solo el Master Dev; «Master Dev» (ti_lead)
--     es solo de su cuenta. Nadie cambia su propio rol. La cuenta del Master Dev está protegida. Una cuenta de TI solo la
--     cambian TI o el Master Dev.
--   • Dar de alta e invitar: «Usuarios · Dar de alta» (RH y TI), con el rol fino. Solo el Master Dev da de alta roles de TI.
--   • Eliminar: una cuenta de TI solo la elimina el Master Dev.
--   • Auditoría de cambio de correo: el actor debe tener «Usuarios · Cambiar el correo» (antes, cualquier gerencia o dev).
--   • «Personal» = ficha de personal activa, sin importar el rol grueso.
-- Las funciones viejas (update_user_role, register_staff_member) siguen funcionando: traducen rol grueso y sub-rol al rol
-- fino de siempre y pasan por las nuevas. Se retiran en la parte D.
--
-- Pruebas: docker/local-db/tests/56_rol_03_cuentas_por_rol_fino.sql

BEGIN;

-- 1) Una cuenta de personal lleva cualquier rol fino salvo «client»; «Master Dev» solo la del Master -----------------------
CREATE OR REPLACE FUNCTION private.role_fits_account(p_user uuid, p_role_key text)
 RETURNS boolean LANGUAGE sql STABLE SET search_path TO '' AS $$
  SELECT CASE
    WHEN EXISTS (SELECT 1 FROM public.staff_members s WHERE s.user_id = p_user) THEN
      p_role_key <> 'client'
      AND (p_role_key = 'ti_lead') = EXISTS (SELECT 1 FROM public.staff_members s WHERE s.user_id = p_user
                                              AND lower(coalesce(s.email, '')) = 'enrique.hernandez@bo.vindgroup.com.mx')
    ELSE p_role_key = 'client'
  END
$$;

CREATE OR REPLACE FUNCTION private.guard_user_role()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NEW.role_key = 'ti_lead' AND NOT EXISTS (SELECT 1 FROM public.staff_members s WHERE s.user_id = NEW.user_id
                                                 AND lower(coalesce(s.email, '')) = 'enrique.hernandez@bo.vindgroup.com.mx') THEN
    RAISE EXCEPTION 'DEV master es solo del Master Dev' USING ERRCODE = '42501';
  END IF;
  IF NOT private.role_fits_account(NEW.user_id, NEW.role_key) THEN
    RAISE EXCEPTION 'El rol % no corresponde al tipo de cuenta (personal o cliente)', NEW.role_key USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;

-- 2) Asignar rol: un solo camino, por rol fino ------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.set_user_role_key(target_user_id uuid, new_role_key text)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  master_email     constant text := 'enrique.hernandez@bo.vindgroup.com.mx';
  caller_is_master boolean := (lower(coalesce((SELECT auth.jwt() ->> 'email'), '')) = master_email);
  caller_is_ti     boolean := (SELECT private.has_role('ti_lead')) OR (SELECT private.has_role('ti_dev'));
  v_email          text;
BEGIN
  IF NOT caller_is_master AND NOT (SELECT private.has_permission('users', 'assign_role')) THEN
    RAISE EXCEPTION 'Solo Recursos Humanos y TI asignan roles' USING ERRCODE = '42501';
  END IF;
  IF new_role_key IS NULL OR new_role_key = 'client' OR NOT EXISTS (SELECT 1 FROM public.role_keys k WHERE k.key = new_role_key) THEN
    RAISE EXCEPTION 'Rol no valido: %', new_role_key USING ERRCODE = '22023';
  END IF;
  IF new_role_key = 'ti_lead' THEN
    RAISE EXCEPTION 'DEV master es solo del Master Dev' USING ERRCODE = '42501';
  END IF;
  IF new_role_key = 'ti_dev' AND NOT caller_is_master THEN
    RAISE EXCEPTION 'Solo % asigna roles de TI', master_email USING ERRCODE = '42501';
  END IF;

  SELECT lower(sm.email) INTO v_email FROM public.staff_members AS sm WHERE sm.user_id = target_user_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'El usuario no es personal interno' USING ERRCODE = 'P0002';
  END IF;
  IF v_email = master_email AND NOT caller_is_master THEN
    RAISE EXCEPTION 'El rol de % esta protegido', master_email USING ERRCODE = '42501';
  END IF;
  IF NOT caller_is_master AND target_user_id = (SELECT auth.uid()) THEN
    RAISE EXCEPTION 'No puedes cambiar tu propio rol' USING ERRCODE = '42501';
  END IF;
  IF NOT caller_is_master AND NOT caller_is_ti
     AND EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = target_user_id AND ur.role_key IN ('ti_lead', 'ti_dev')) THEN
    RAISE EXCEPTION 'Solo TI cambia el rol de una cuenta de TI' USING ERRCODE = '42501';
  END IF;

  PERFORM private.set_account_role(target_user_id, new_role_key);
  -- Compatibilidad hasta la parte D: el rol grueso y el sub-rol se derivan del rol fino (el front todavía los lee)
  UPDATE public.staff_members
     SET role = private.coarse_role_of_key(new_role_key)::public.access_role_enum,
         sub_role = private.coarse_sub_role_of_key(new_role_key)::public.management_sub_role_enum,
         updated_at = pg_catalog.now()
   WHERE user_id = target_user_id;
  RETURN true;
END $$;

-- El rol grueso ya no manda: cambiarlo no reescribe el rol fino
DROP TRIGGER staff_members_mirror_user_roles_upd ON public.staff_members;

-- API vieja: traduce rol grueso y sub-rol al rol fino de siempre (se retira en la parte D)
CREATE OR REPLACE FUNCTION public.update_user_role(target_user_id uuid, new_role text, new_sub_role text DEFAULT NULL::text)
 RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF new_role IS NULL OR new_role NOT IN ('dev', 'management', 'technician') THEN
    RAISE EXCEPTION 'Rol de personal no valido: % (los clientes se gestionan aparte)', new_role USING ERRCODE = '22023';
  END IF;
  IF new_role = 'management' AND (new_sub_role IS NULL OR new_sub_role NOT IN ('administrative', 'hr', 'quality')) THEN
    RAISE EXCEPTION 'El rol management requiere un sub_role valido (administrative, hr o quality)' USING ERRCODE = '22023';
  ELSIF new_role <> 'management' AND new_sub_role IS NOT NULL THEN
    RAISE EXCEPTION 'Solo el rol management lleva sub_role' USING ERRCODE = '22023';
  END IF;
  RETURN public.set_user_role_key(target_user_id,
    private.default_role_key(new_role, new_sub_role, (SELECT sm.email FROM public.staff_members sm WHERE sm.user_id = target_user_id)));
END $$;

-- 3) Dar de alta: por rol fino ----------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.register_staff_with_key(p_email text, p_full_name text, p_role_key text, p_password text)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  master_email     constant text := 'enrique.hernandez@bo.vindgroup.com.mx';
  caller_is_master boolean := (lower(coalesce((SELECT auth.jwt() ->> 'email'), '')) = master_email);
  v_email          text := lower(btrim(coalesce(p_email, '')));
  v_name           text := btrim(coalesce(p_full_name, ''));
  v_id             uuid := gen_random_uuid();
BEGIN
  -- RN-CTA-03: dar de alta accesos es un permiso de RH y TI
  IF NOT caller_is_master AND NOT (SELECT private.has_permission('users', 'create')) THEN
    RAISE EXCEPTION 'Solo Recursos Humanos y TI dan de alta accesos' USING ERRCODE = '42501';
  END IF;
  IF v_email = master_email THEN
    RAISE EXCEPTION 'Ese correo esta reservado para el Master Dev' USING ERRCODE = '42501';
  END IF;
  IF p_role_key IS NULL OR p_role_key IN ('client', 'ti_lead') OR NOT EXISTS (SELECT 1 FROM public.role_keys k WHERE k.key = p_role_key) THEN
    RAISE EXCEPTION 'Rol no valido: %', p_role_key USING ERRCODE = '22023';
  END IF;
  IF p_role_key = 'ti_dev' AND NOT caller_is_master THEN
    RAISE EXCEPTION 'Solo % puede registrar el rol dev', master_email USING ERRCODE = '42501';
  END IF;
  IF length(v_name) NOT BETWEEN 2 AND 120 THEN
    RAISE EXCEPTION 'Nombre no valido (2 a 120 caracteres)' USING ERRCODE = '22023';
  END IF;
  IF length(v_email) > 254 OR v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' THEN
    RAISE EXCEPTION 'Correo no valido' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM auth.users AS u WHERE lower(u.email) = v_email) THEN
    RAISE EXCEPTION 'Ese correo ya tiene cuenta' USING ERRCODE = '23505';
  END IF;
  IF p_password IS NULL OR length(p_password) < 8
     OR p_password !~ '[A-Z]' OR p_password !~ '[a-z]' OR p_password !~ '[^A-Za-z0-9]' THEN
    RAISE EXCEPTION 'La contrasena inicial debe tener 8+ caracteres, mayuscula, minuscula y un caracter especial'
      USING ERRCODE = '22023';
  END IF;

  -- Simula lo que haría GoTrue con auth.admin.createUser (cuenta confirmada, rol fino en app_metadata).
  -- handle_new_user crea la ficha de personal y le pone el rol fino.
  INSERT INTO auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
                          raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  VALUES (
    v_id, 'authenticated', 'authenticated', v_email,
    extensions.crypt(p_password, extensions.gen_salt('bf')), now(),
    jsonb_build_object('provider', 'email', 'providers', jsonb_build_array('email'), 'role_key', p_role_key),
    jsonb_build_object('full_name', v_name),
    now(), now()
  );

  -- handle_new_user atrapa sus errores para no bloquear a Auth: aquí sí exigimos que el alta haya quedado completa.
  IF NOT EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = v_id AND ur.role_key = p_role_key) THEN
    RAISE EXCEPTION 'No se pudo crear la ficha de personal con su rol' USING ERRCODE = 'P0001';
  END IF;
  UPDATE public.staff_members SET invited_by = (SELECT auth.uid()) WHERE user_id = v_id;
  RETURN v_id;
END $$;

-- API vieja: traduce rol grueso y sub-rol al rol fino de siempre (se retira en la parte D)
CREATE OR REPLACE FUNCTION public.register_staff_member(p_email text, p_full_name text, p_role text, p_sub_role text DEFAULT NULL::text,
                                                        p_password text DEFAULT NULL::text)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF p_role IS NULL OR p_role NOT IN ('dev', 'management', 'technician') THEN
    RAISE EXCEPTION 'Rol de personal no valido: %', p_role USING ERRCODE = '22023';
  END IF;
  IF p_role = 'management' AND (p_sub_role IS NULL OR p_sub_role NOT IN ('administrative', 'hr', 'quality')) THEN
    RAISE EXCEPTION 'El rol management requiere un sub_role valido (administrative, hr o quality)' USING ERRCODE = '22023';
  ELSIF p_role <> 'management' AND p_sub_role IS NOT NULL THEN
    RAISE EXCEPTION 'Solo el rol management lleva sub_role' USING ERRCODE = '22023';
  END IF;
  RETURN public.register_staff_with_key(p_email, p_full_name, private.default_role_key(p_role, p_sub_role, p_email), p_password);
END $$;

-- 4) Invitaciones con rol fino ------------------------------------------------------------------------------------------
ALTER TABLE public.staff_invitations ADD COLUMN role_key text REFERENCES public.role_keys (key) ON UPDATE CASCADE;
UPDATE public.staff_invitations SET role_key = private.default_role_key(role::text, sub_role::text, email);
ALTER TABLE public.staff_invitations ALTER COLUMN role_key SET NOT NULL;
COMMENT ON COLUMN public.staff_invitations.role_key IS 'Rol fino con el que entra la persona (rol_03); role y sub_role se derivan de él hasta la parte D';
GRANT INSERT (role_key), SELECT (role_key) ON public.staff_invitations TO authenticated;   -- los permisos de esta tabla van por columna

CREATE OR REPLACE FUNCTION private.guard_staff_invitation()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  master_email     constant text := 'enrique.hernandez@bo.vindgroup.com.mx';
  caller_is_master boolean := (lower(coalesce((SELECT auth.jwt() ->> 'email'), '')) = master_email);
BEGIN
  NEW.email      := lower(btrim(NEW.email));
  NEW.full_name  := btrim(NEW.full_name);
  NEW.invited_by := (SELECT auth.uid());           -- no se acepta un invited_by enviado por el cliente
  NEW.accepted_at := NULL;
  NEW.accepted_user_id := NULL;

  -- per_08: invitar personal es dar de alta un acceso (users:create, RH y TI; RN-CTA-03)
  IF NOT caller_is_master AND NOT (SELECT private.has_permission('users', 'create')) THEN
    RAISE EXCEPTION 'Solo Recursos Humanos y TI registran personal' USING ERRCODE = '42501';
  END IF;
  -- rol_03: manda el rol fino; con la API vieja (rol grueso + sub-rol) se traduce al de siempre
  IF NEW.role_key IS NULL THEN
    NEW.role_key := private.default_role_key(NEW.role::text, NEW.sub_role::text, NEW.email);
  END IF;
  IF NEW.role_key IS NULL OR NEW.role_key IN ('client', 'ti_lead') THEN
    RAISE EXCEPTION 'Rol no valido para una invitacion: %', NEW.role_key USING ERRCODE = '22023';
  END IF;
  IF NEW.role_key = 'ti_dev' AND NOT caller_is_master THEN
    RAISE EXCEPTION 'Solo % puede registrar el rol dev', master_email USING ERRCODE = '42501';
  END IF;
  NEW.role     := private.coarse_role_of_key(NEW.role_key)::public.access_role_enum;   -- compatibilidad hasta la parte D
  NEW.sub_role := private.coarse_sub_role_of_key(NEW.role_key)::public.management_sub_role_enum;
  IF NEW.email = master_email THEN
    RAISE EXCEPTION 'Ese correo esta reservado para el Master Dev' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM auth.users AS u WHERE lower(u.email) = NEW.email) THEN
    RAISE EXCEPTION 'Ese correo ya tiene cuenta; cambia su rol desde la lista' USING ERRCODE = '23505';
  END IF;
  RETURN NEW;
END $$;

-- 5) Alta en Auth: invitación o rol fino en app_metadata ----------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_email    text := lower(btrim(coalesce(NEW.email, '')));
  v_inv      public.staff_invitations%ROWTYPE;
  v_key      text := NEW.raw_app_meta_data ->> 'role_key';  -- app_metadata: solo service role
  v_role     text := NEW.raw_app_meta_data ->> 'role';      -- API vieja (rol grueso + sub-rol)
  v_sub_role text := NEW.raw_app_meta_data ->> 'sub_role';
BEGIN
  -- 1) Invitación de personal pendiente para este correo.
  SELECT * INTO v_inv FROM public.staff_invitations AS i
  WHERE i.email = v_email AND i.accepted_at IS NULL
  FOR UPDATE;
  IF FOUND THEN
    v_key := v_inv.role_key;
  ELSIF v_key IS NULL AND v_role IN ('dev', 'management', 'technician') THEN
    v_key := private.default_role_key(v_role, v_sub_role, v_email);
  END IF;

  -- 2) Personal: ficha (rol grueso derivado, compatibilidad hasta la parte D) y su rol fino.
  IF v_key IS NOT NULL AND v_key <> 'client' THEN
    INSERT INTO public.staff_members (user_id, email, full_name, role, sub_role, invited_by)
    VALUES (NEW.id, NEW.email, coalesce(v_inv.full_name, NEW.raw_user_meta_data ->> 'full_name'),
            private.coarse_role_of_key(v_key)::public.access_role_enum,
            private.coarse_sub_role_of_key(v_key)::public.management_sub_role_enum, v_inv.invited_by);
    PERFORM private.set_account_role(NEW.id, v_key);
    IF v_inv.id IS NOT NULL THEN
      UPDATE public.staff_invitations SET accepted_at = now(), accepted_user_id = NEW.id WHERE id = v_inv.id;
    END IF;
    RETURN NEW;
  END IF;

  -- 3) Cualquier otro caso: cliente. raw_user_meta_data solo aporta el nombre, NUNCA el rol.
  INSERT INTO public.user_profiles (id, email, full_name, role)
  VALUES (NEW.id, NEW.email, NEW.raw_user_meta_data ->> 'full_name', 'client'::public.access_role_enum);
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  -- No se bloquea la creación en Auth; la cuenta queda SIN acceso (falla cerrado).
  RAISE WARNING 'handle_new_user: sin perfil para %: %', NEW.id, SQLERRM;
  RETURN NEW;
END $$;

-- 6) Eliminar, auditar el cambio de correo y «ser personal», sin rol grueso -----------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_delete_user_precheck(p_target uuid)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  master_email     constant text := 'enrique.hernandez@bo.vindgroup.com.mx';
  v_actor          uuid := (SELECT auth.uid());
  caller_is_master boolean := (lower(coalesce((SELECT auth.jwt() ->> 'email'), '')) = master_email);
  caller_is_hr     boolean;
  v_email          text;
  v_role           text;
BEGIN
  -- RN-CTA-08 (per_05): eliminar usuarios es un permiso (RH; el Master Dev lo tiene por su rol ti_lead)
  caller_is_hr := (SELECT private.has_permission('users', 'delete'));
  IF v_actor IS NULL OR NOT (caller_is_master OR caller_is_hr) THEN
    RAISE EXCEPTION 'Solo el Master Dev o RH pueden eliminar usuarios' USING ERRCODE = '42501';
  END IF;
  IF p_target IS NULL OR p_target = v_actor THEN
    RAISE EXCEPTION 'No puedes eliminar tu propia cuenta' USING ERRCODE = '42501';
  END IF;
  SELECT lower(u.email) INTO v_email FROM auth.users AS u WHERE u.id = p_target;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Usuario no encontrado' USING ERRCODE = 'P0002';
  END IF;
  IF v_email = master_email THEN
    RAISE EXCEPTION 'La cuenta del Master Dev no se puede eliminar' USING ERRCODE = '42501';
  END IF;
  -- rol_03: el rol fino de la cuenta; las de TI solo las elimina el Master Dev
  SELECT ur.role_key INTO v_role FROM public.user_roles AS ur WHERE ur.user_id = p_target
   ORDER BY (ur.role_key IN ('ti_lead', 'ti_dev')) DESC, ur.assigned_at DESC LIMIT 1;
  IF v_role IN ('ti_lead', 'ti_dev') AND NOT caller_is_master THEN
    RAISE EXCEPTION 'Solo el Master Dev puede eliminar cuentas dev' USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object('ok', true, 'target_id', p_target, 'email', v_email, 'role', v_role);
END $$;

CREATE OR REPLACE FUNCTION public.admin_email_change_audit(p_actor uuid, p_event text, p_target uuid, p_old_email text, p_new_email text,
                                                           p_reason text, p_request_id uuid, p_meta jsonb DEFAULT '{}'::jsonb)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_role  text;
  v_email text;
BEGIN
  IF p_event NOT IN ('EMAIL_CHANGE_REQUESTED', 'EMAIL_CHANGE', 'EMAIL_CHANGE_FAILED') THEN
    RAISE EXCEPTION 'Evento de auditoria no valido: %', p_event USING ERRCODE = '22023';
  END IF;
  -- rol_03 (RN-CTA-09): el actor tiene «Usuarios · Cambiar el correo» (RH y TI); antes, cualquier gerencia o dev
  SELECT sm.email INTO v_email FROM public.staff_members AS sm
   WHERE sm.user_id = p_actor AND sm.is_active
     AND EXISTS (SELECT 1 FROM public.user_roles ur JOIN public.role_permissions rp ON rp.role_key = ur.role_key
                  WHERE ur.user_id = p_actor AND rp.module_code = 'users' AND rp.action = 'change_email');
  IF NOT FOUND THEN
    RAISE EXCEPTION 'El actor no puede cambiar correos de clientes' USING ERRCODE = '42501';
  END IF;
  v_role := (SELECT ur.role_key FROM public.user_roles ur WHERE ur.user_id = p_actor ORDER BY ur.assigned_at DESC LIMIT 1);

  INSERT INTO public.audit_logs (user_id, user_role, action, table_name, record_id, old_data, new_data, metadata)
  VALUES (
    p_actor, v_role, p_event, 'auth.users', p_target::text,
    jsonb_build_object('email', p_old_email),
    jsonb_build_object('email', p_new_email),
    jsonb_strip_nulls(coalesce(p_meta, '{}'::jsonb) || jsonb_build_object(
      'actor_email', v_email, 'target_email', p_old_email,
      'reason', left(btrim(coalesce(p_reason, '')), 300),
      'request_id', p_request_id, 'txid', txid_current()))
  );
END $$;

CREATE OR REPLACE FUNCTION private.is_staff()
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  -- rol_03: personal = ficha de personal activa (antes también exigía un rol grueso de personal)
  SELECT EXISTS (SELECT 1 FROM public.staff_members AS sm WHERE sm.user_id = (SELECT auth.uid()) AND sm.is_active);
$$;

-- 7) Seguro -----------------------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'staff_members_mirror_user_roles_upd'),
         'rol_03: el rol grueso sigue reescribiendo el rol fino';
  ASSERT NOT EXISTS (SELECT 1 FROM public.staff_members sm
                      WHERE NOT EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = sm.user_id AND ur.role_key <> 'client')),
         'rol_03: hay personal sin rol fino';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                      WHERE n.nspname IN ('public', 'private') AND p.prosrc ~ 'is_dev\('  AND p.proname <> 'is_dev'),
         'rol_03: quedó una función con is_dev';
END $$;

COMMIT;

-- Reversa (solo Docker): volver a las definiciones previas de estas 11 funciones (rol_01, per_05 y per_08), recrear el
-- disparador staff_members_mirror_user_roles_upd y ALTER TABLE public.staff_invitations DROP COLUMN role_key.
