-- per_05_usuarios_por_permiso.sql  (APLICADO en avances-norm-db 2026-12-16; pruebas 18 a 48 en verde)
-- Paso 3 de §1.4, parte D (docs/REGLAS_DE_NEGOCIO.md): la gestión de usuarios pasa a permisos. Cierra la brecha B2:
-- hoy cualquier cuenta de gerencia cambia roles (update_user_role) y cambia correos de clientes; RN-PER-04 dice que asignar
-- roles es un permiso de RH y TI.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Módulo nuevo «Usuarios» (users) con 4 acciones:
--   • create        Dar de alta accesos de personal       RH y TI (RN-CTA-03)
--   • assign_role   Asignar roles                          RH y TI (RN-PER-04)
--   • change_email  Cambiar el correo de un cliente        RH y TI (RN-CTA-09)
--   • delete        Eliminar usuarios                      RH y Master Dev (RN-CTA-08)
-- Las 5 funciones que lo decidían por rol grueso o sub-rol ahora preguntan has_permission; el resto de sus reglas no cambia
-- (solo el Master Dev asigna dev, nadie cambia su propio rol, solo un dev cambia una cuenta dev, el Master Dev está
-- protegido, contraseña, correo, motivo y límite por hora del cambio de correo).
-- Las funciones son copia de las que hay hoy en la base con solo ese cambio (marcado «per_05»).
--
-- Pruebas: docker/local-db/tests/48_per_05_usuarios_por_permiso.sql

BEGIN;

-- 1) Módulo, acciones y permisos -------------------------------------------------------------------------------------------
INSERT INTO public.app_modules (code, name, hub) VALUES ('users', 'Usuarios', 'sis');
INSERT INTO public.module_actions (module_code, action, description) VALUES
  ('users', 'create',       'Dar de alta accesos de personal'),
  ('users', 'assign_role',  'Asignar roles'),
  ('users', 'change_email', 'Cambiar el correo de un cliente'),
  ('users', 'delete',       'Eliminar usuarios');
INSERT INTO public.role_permissions (role_key, module_code, action) VALUES
  ('hr_admin', 'users', 'create'), ('hr_admin', 'users', 'assign_role'), ('hr_admin', 'users', 'change_email'), ('hr_admin', 'users', 'delete'),
  ('ti_lead',  'users', 'create'), ('ti_lead',  'users', 'assign_role'), ('ti_lead',  'users', 'change_email'), ('ti_lead',  'users', 'delete'),
  ('ti_dev',   'users', 'create'), ('ti_dev',   'users', 'assign_role'), ('ti_dev',   'users', 'change_email');

-- 2) Las funciones, con el permiso en lugar del rol grueso o el sub-rol -------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_delete_user_precheck(p_target uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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

  SELECT coalesce(
           (SELECT sm.role::text FROM public.staff_members AS sm WHERE sm.user_id = p_target),
           (SELECT up.role::text FROM public.user_profiles AS up WHERE up.id = p_target)
         ) INTO v_role;
  IF v_role = 'dev' AND NOT caller_is_master THEN
    RAISE EXCEPTION 'Solo el Master Dev puede eliminar cuentas dev' USING ERRCODE = '42501';
  END IF;

  RETURN jsonb_build_object('ok', true, 'target_id', p_target, 'email', v_email, 'role', v_role);
END;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_email_change_precheck(p_target uuid, p_new_email text, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  master_email constant text := 'enrique.hernandez@bo.vindgroup.com.mx';
  max_per_hour constant int := 10;
  v_actor    uuid := auth.uid();
  v_new      text := lower(btrim(coalesce(p_new_email, '')));
  v_old      text;
  v_recent   int;
  v_projects int;
BEGIN
  -- RN-CTA-09 (per_05): cambiar el correo de un cliente es un permiso de RH y TI
  IF v_actor IS NULL OR NOT (SELECT private.has_permission('users', 'change_email')) THEN
    RAISE EXCEPTION 'Solo Recursos Humanos y TI cambian el correo de un cliente' USING ERRCODE = '42501';
  END IF;
  IF p_target = v_actor THEN
    RAISE EXCEPTION 'Para cambiar tu propio correo usa tu perfil' USING ERRCODE = '42501';
  END IF;

  SELECT u.email INTO v_old FROM auth.users AS u WHERE u.id = p_target;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Usuario no encontrado' USING ERRCODE = 'P0002';
  END IF;
  IF lower(coalesce(v_old, '')) = master_email THEN
    RAISE EXCEPTION 'El correo del Master Dev esta protegido y no puede cambiarse' USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.user_profiles AS up WHERE up.id = p_target) THEN
    RAISE EXCEPTION 'Solo se puede cambiar el correo de cuentas client por esta via' USING ERRCODE = '42501';
  END IF;

  IF length(btrim(coalesce(p_reason, ''))) < 5 THEN
    RAISE EXCEPTION 'El motivo es obligatorio (minimo 5 caracteres)' USING ERRCODE = '22023';
  END IF;
  IF length(v_new) > 254 OR v_new !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' THEN
    RAISE EXCEPTION 'Correo nuevo invalido' USING ERRCODE = '22023';
  END IF;
  IF v_new = lower(coalesce(v_old, '')) THEN
    RAISE EXCEPTION 'El correo nuevo es igual al actual' USING ERRCODE = '22023';
  END IF;
  IF v_new = master_email THEN
    RAISE EXCEPTION 'Ese correo esta reservado para el Master Dev' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM auth.users AS u WHERE lower(u.email) = v_new) THEN
    RAISE EXCEPTION 'Ese correo ya esta en uso por otra cuenta' USING ERRCODE = '23505';
  END IF;

  SELECT count(*) INTO v_recent FROM public.audit_logs AS l
  WHERE l.user_id = v_actor AND l.action = 'EMAIL_CHANGE' AND l.created_at > now() - interval '1 hour';
  IF v_recent >= max_per_hour THEN
    RAISE EXCEPTION 'Limite de cambios de correo por hora alcanzado' USING ERRCODE = '53400';
  END IF;

  -- proyectos donde aparece el correo (miembros de staff_list y correos de rol, ya normalizados en project_members)
  SELECT count(DISTINCT pm.project_id) INTO v_projects
  FROM public.project_members AS pm
  WHERE lower(pm.email) = lower(v_old);

  RETURN jsonb_build_object('ok', true, 'target_id', p_target, 'old_email', v_old,
                            'new_email', v_new, 'projects_with_old_email', v_projects);
END;
$function$
;

CREATE OR REPLACE FUNCTION public.register_staff_member(p_email text, p_full_name text, p_role text, p_sub_role text DEFAULT NULL::text, p_password text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  master_email     constant text := 'enrique.hernandez@bo.vindgroup.com.mx';
  caller_is_master boolean := (lower(coalesce((SELECT auth.jwt() ->> 'email'), '')) = master_email);
  v_email          text := lower(btrim(coalesce(p_email, '')));
  v_name           text := btrim(coalesce(p_full_name, ''));
  v_id             uuid := gen_random_uuid();
BEGIN
  -- RN-CTA-03 (per_05): dar de alta accesos es un permiso de RH y TI
  IF NOT caller_is_master AND NOT (SELECT private.has_permission('users', 'create')) THEN
    RAISE EXCEPTION 'Solo Recursos Humanos y TI dan de alta accesos' USING ERRCODE = '42501';
  END IF;

  IF p_role IS NULL OR p_role NOT IN ('dev', 'management', 'technician') THEN
    RAISE EXCEPTION 'Rol de personal no valido: %', p_role USING ERRCODE = '22023';
  END IF;
  IF p_role = 'management' THEN
    IF p_sub_role IS NULL OR p_sub_role NOT IN ('administrative', 'hr', 'quality') THEN
      RAISE EXCEPTION 'El rol management requiere un sub_role valido (administrative, hr o quality)' USING ERRCODE = '22023';
    END IF;
  ELSIF p_sub_role IS NOT NULL THEN
    RAISE EXCEPTION 'Solo el rol management lleva sub_role' USING ERRCODE = '22023';
  END IF;
  IF p_role = 'dev' AND NOT caller_is_master THEN
    RAISE EXCEPTION 'Solo % puede registrar el rol dev', master_email USING ERRCODE = '42501';
  END IF;

  IF length(v_name) NOT BETWEEN 2 AND 120 THEN
    RAISE EXCEPTION 'Nombre no valido (2 a 120 caracteres)' USING ERRCODE = '22023';
  END IF;
  IF length(v_email) > 254 OR v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' THEN
    RAISE EXCEPTION 'Correo no valido' USING ERRCODE = '22023';
  END IF;
  IF v_email = master_email THEN
    RAISE EXCEPTION 'Ese correo esta reservado para el Master Dev' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM auth.users AS u WHERE lower(u.email) = v_email) THEN
    RAISE EXCEPTION 'Ese correo ya tiene cuenta' USING ERRCODE = '23505';
  END IF;

  IF p_password IS NULL OR length(p_password) < 8
     OR p_password !~ '[A-Z]' OR p_password !~ '[a-z]' OR p_password !~ '[^A-Za-z0-9]' THEN
    RAISE EXCEPTION 'La contrasena inicial debe tener 8+ caracteres, mayuscula, minuscula y un caracter especial'
      USING ERRCODE = '22023';
  END IF;

  -- Simula lo que haría GoTrue con auth.admin.createUser (cuenta confirmada, rol en app_metadata).
  -- handle_new_user (camino 2) crea la fila de staff_members a partir de app_metadata.
  INSERT INTO auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
                          raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  VALUES (
    v_id, 'authenticated', 'authenticated', v_email,
    extensions.crypt(p_password, extensions.gen_salt('bf')),
    now(),
    jsonb_strip_nulls(jsonb_build_object('provider', 'email', 'providers', jsonb_build_array('email'),
                                         'role', p_role, 'sub_role', p_sub_role)),
    jsonb_build_object('full_name', v_name),
    now(), now()
  );

  -- handle_new_user atrapa sus errores para no bloquear a Auth: aquí sí exigimos que el alta haya quedado completa.
  IF NOT EXISTS (SELECT 1 FROM public.staff_members AS sm WHERE sm.user_id = v_id) THEN
    RAISE EXCEPTION 'No se pudo crear la ficha de personal' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.staff_members SET invited_by = (SELECT auth.uid()) WHERE user_id = v_id;
  RETURN v_id;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.register_staff_with_key(p_email text, p_full_name text, p_role_key text, p_password text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_id uuid;
BEGIN
  -- RN-CTA-03 (per_05): dar de alta accesos es un permiso de RH y TI
  IF NOT (SELECT private.has_permission('users', 'create')) THEN
    RAISE EXCEPTION 'Solo Recursos Humanos y TI dan de alta accesos' USING ERRCODE = '42501';
  END IF;
  IF private.coarse_role_of_key(p_role_key) IS NULL OR p_role_key = 'ti_lead' THEN
    RAISE EXCEPTION 'Rol no valido: %', p_role_key USING ERRCODE = '22023';
  END IF;
  -- register_staff_member valida quién registra a quién (solo el Master registra dev), correo, nombre y contraseña
  v_id := public.register_staff_member(p_email, p_full_name, private.coarse_role_of_key(p_role_key), private.coarse_sub_role_of_key(p_role_key), p_password);
  PERFORM private.set_account_role(v_id, p_role_key);
  RETURN v_id;
END $function$
;

CREATE OR REPLACE FUNCTION public.update_user_role(target_user_id uuid, new_role text, new_sub_role text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  master_email constant text := 'enrique.hernandez@bo.vindgroup.com.mx';
  caller_is_master boolean := (lower(coalesce((SELECT auth.jwt() ->> 'email'), '')) = 'enrique.hernandez@bo.vindgroup.com.mx');
  caller_is_dev boolean := (SELECT private.is_dev());
  target_email text;
  target_role text;
BEGIN
  -- RN-PER-04 (per_05): asignar roles es un permiso de RH y TI; ya no basta con ser gerencia
  IF NOT caller_is_master AND NOT (SELECT private.has_permission('users', 'assign_role')) THEN
    RAISE EXCEPTION 'Solo Recursos Humanos y TI asignan roles' USING ERRCODE = '42501';
  END IF;

  IF new_role IS NULL OR new_role NOT IN ('dev', 'management', 'technician') THEN
    RAISE EXCEPTION 'Rol de personal no valido: % (los clientes se gestionan aparte)', new_role USING ERRCODE = '22023';
  END IF;

  IF new_role = 'management' THEN
    IF new_sub_role IS NULL OR new_sub_role NOT IN ('administrative', 'hr', 'quality') THEN
      RAISE EXCEPTION 'El rol management requiere un sub_role valido (administrative, hr o quality)' USING ERRCODE = '22023';
    END IF;
  ELSIF new_sub_role IS NOT NULL THEN
    RAISE EXCEPTION 'Solo el rol management lleva sub_role' USING ERRCODE = '22023';
  END IF;

  IF new_role = 'dev' AND NOT caller_is_master THEN
    RAISE EXCEPTION 'Solo % puede asignar el rol dev', master_email USING ERRCODE = '42501';
  END IF;

  SELECT lower(sm.email), sm.role::text INTO target_email, target_role
  FROM public.staff_members AS sm WHERE sm.user_id = target_user_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'El usuario no es personal interno' USING ERRCODE = 'P0002';
  END IF;

  IF target_email = master_email AND NOT caller_is_master THEN
    RAISE EXCEPTION 'El rol de % esta protegido', master_email USING ERRCODE = '42501';
  END IF;
  IF NOT caller_is_master AND target_user_id = (SELECT auth.uid()) THEN
    RAISE EXCEPTION 'No puedes cambiar tu propio rol' USING ERRCODE = '42501';
  END IF;
  IF NOT caller_is_master AND NOT caller_is_dev AND target_role = 'dev' THEN
    RAISE EXCEPTION 'Solo un dev puede cambiar el rol de una cuenta dev' USING ERRCODE = '42501';
  END IF;

  UPDATE public.staff_members
  SET role = new_role::public.access_role_enum,
      sub_role = CASE WHEN new_role = 'management' THEN new_sub_role::public.management_sub_role_enum END,
      updated_at = pg_catalog.now()
  WHERE user_id = target_user_id;
  RETURN FOUND;
END;
$function$
;

COMMIT;

-- Reversa (solo Docker): borrar los permisos, acciones y el módulo users, y volver a crear las 5 funciones con is_admin()
-- (update_user_role, register_staff_member, admin_email_change_precheck), el sub-rol hr (admin_delete_user_precheck) y la
-- lista de roles (register_staff_with_key, rol_01).
