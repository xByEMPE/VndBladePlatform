-- rol_04_contraer_rol_grueso.sql  (APLICADO en avances-norm-db 2026-12-17; pruebas 18 a 57 en verde)
-- Paso 4 de §1.4, parte D (contraer): se retira el rol grueso y el sub-rol. Desde rol_03 el rol fino (user_roles) manda y el
-- grueso solo se derivaba para el front; desde la parte C el front ya no lo lee. Aquí se borran.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué se borra:
--   • Columnas role y sub_role de staff_members, user_profiles y staff_invitations, y project_access.role (copia del rol
--     grueso que nadie lee).
--   • La matriz de sub-roles (private.sub_role_registry_access) y la rama que la usaba en can_access_registry.
--   • Funciones del rol grueso: is_admin, is_dev, default_role_key, coarse_role_of_key, coarse_sub_role_of_key,
--     get_current_user_role, get_current_sub_role, refresh_user_roles, check_project_write_permission y las API viejas
--     update_user_role y register_staff_member (el gateway local ya no las llama).
--   • Los tipos access_role_enum y management_sub_role_enum.
-- Qué cambia por dentro (sin cambio de reglas): asignar rol, dar de alta, invitar y el alta en Auth ya no escriben rol
-- grueso; el espejo de cuentas → user_roles solo pone «client» a los clientes y quita los roles al borrar una cuenta; la
-- auditoría guarda el rol fino de quien actúa; el acceso a proyectos de inspección se copia sin rol.
-- Fuera de Docker: la Edge Function de la nube admin-create-staff-user debe mandar role_key en app_metadata (el alta con
-- rol grueso + sub-rol ya no existe); notify-inspection-complete se ajusta en este mismo cambio.
--
-- Pruebas: docker/local-db/tests/57_rol_04_contraer_rol_grueso.sql

BEGIN;

-- 1) Funciones que todavía escribían o leían el rol grueso -------------------------------------------------------------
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
  UPDATE public.staff_members SET updated_at = pg_catalog.now() WHERE user_id = target_user_id;
  RETURN true;
END $$;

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
  -- RN-CTA-03: invitar personal es dar de alta un acceso (users:create, RH y TI)
  IF NOT caller_is_master AND NOT (SELECT private.has_permission('users', 'create')) THEN
    RAISE EXCEPTION 'Solo Recursos Humanos y TI registran personal' USING ERRCODE = '42501';
  END IF;
  IF NEW.role_key IS NULL OR NEW.role_key IN ('client', 'ti_lead') THEN
    RAISE EXCEPTION 'Rol no valido para una invitacion: %', NEW.role_key USING ERRCODE = '22023';
  END IF;
  IF NEW.role_key = 'ti_dev' AND NOT caller_is_master THEN
    RAISE EXCEPTION 'Solo % puede registrar el rol dev', master_email USING ERRCODE = '42501';
  END IF;
  IF NEW.email = master_email THEN
    RAISE EXCEPTION 'Ese correo esta reservado para el Master Dev' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM auth.users AS u WHERE lower(u.email) = NEW.email) THEN
    RAISE EXCEPTION 'Ese correo ya tiene cuenta; cambia su rol desde la lista' USING ERRCODE = '23505';
  END IF;
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_email text := lower(btrim(coalesce(NEW.email, '')));
  v_inv   public.staff_invitations%ROWTYPE;
  v_key   text := NEW.raw_app_meta_data ->> 'role_key';  -- app_metadata: solo service role
BEGIN
  -- 1) Invitación de personal pendiente para este correo.
  SELECT * INTO v_inv FROM public.staff_invitations AS i
  WHERE i.email = v_email AND i.accepted_at IS NULL
  FOR UPDATE;
  IF FOUND THEN
    v_key := v_inv.role_key;
  END IF;

  -- 2) Personal: ficha y su rol fino.
  IF v_key IS NOT NULL AND v_key <> 'client' THEN
    INSERT INTO public.staff_members (user_id, email, full_name, invited_by)
    VALUES (NEW.id, NEW.email, coalesce(v_inv.full_name, NEW.raw_user_meta_data ->> 'full_name'), v_inv.invited_by);
    PERFORM private.set_account_role(NEW.id, v_key);
    IF v_inv.id IS NOT NULL THEN
      UPDATE public.staff_invitations SET accepted_at = now(), accepted_user_id = NEW.id WHERE id = v_inv.id;
    END IF;
    RETURN NEW;
  END IF;

  -- 3) Cualquier otro caso: cliente. raw_user_meta_data solo aporta el nombre, NUNCA el rol.
  INSERT INTO public.user_profiles (id, email, full_name)
  VALUES (NEW.id, NEW.email, NEW.raw_user_meta_data ->> 'full_name');
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  -- No se bloquea la creación en Auth; la cuenta queda SIN acceso (falla cerrado).
  RAISE WARNING 'handle_new_user: sin perfil para %: %', NEW.id, SQLERRM;
  RETURN NEW;
END $$;

-- Cuenta → user_roles: el cliente recibe «client»; al borrar una cuenta se van sus roles. El rol del personal lo ponen
-- quien da de alta o asigna (set_account_role).
CREATE OR REPLACE FUNCTION private.user_roles_mirror()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF TG_TABLE_NAME = 'staff_members' THEN
    IF TG_OP = 'DELETE' THEN
      DELETE FROM public.user_roles WHERE user_id = OLD.user_id AND role_key <> 'client';
    END IF;
  ELSIF TG_OP = 'DELETE' THEN
    DELETE FROM public.user_roles WHERE user_id = OLD.id AND role_key = 'client';
  ELSE
    PERFORM private.set_account_role(NEW.id, 'client');
  END IF;
  RETURN NULL;
END $$;
DROP TRIGGER user_profiles_mirror_user_roles_upd ON public.user_profiles;

-- Auditoría: el rol fino de quien actúa
CREATE OR REPLACE FUNCTION private.actor_identity(p_user uuid)
 RETURNS TABLE(role text, email text, full_name text) LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT (SELECT ur.role_key FROM public.user_roles ur WHERE ur.user_id = p_user ORDER BY ur.assigned_at DESC LIMIT 1),
         x.email, x.full_name
    FROM (
      SELECT sm.email, sm.full_name, 1 AS ord FROM public.staff_members AS sm WHERE sm.user_id = p_user
      UNION ALL
      SELECT up.email, up.full_name, 2 FROM public.user_profiles AS up WHERE up.id = p_user
    ) AS x ORDER BY x.ord LIMIT 1;
$$;

-- Registros del Centro Administrativo: solo por permiso (ya no hay matriz de sub-roles)
CREATE OR REPLACE FUNCTION private.can_access_registry(p_registry_id text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM private.registry_write_permissions w
                  WHERE w.registry_id = p_registry_id AND (SELECT private.has_permission(w.module_code, w.action)))
$$;

-- Acceso a proyectos de inspección desde la lista de personal del proyecto: sin rol
CREATE OR REPLACE FUNCTION private.sync_staff_project_access()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_old jsonb := CASE WHEN TG_OP = 'UPDATE' AND jsonb_typeof(OLD.staff_list) = 'array' THEN OLD.staff_list ELSE '[]'::jsonb END;
BEGIN
  -- miembros con usuario de personal interno → acceso al proyecto (project_members lo mantiene 50 antes de este trigger)
  INSERT INTO public.project_access (project_id, user_id)
  SELECT NEW.id, sm.user_id
  FROM public.project_members AS pm
  JOIN public.staff_members AS sm ON sm.user_id = pm.user_id
  WHERE pm.project_id = NEW.id
  ON CONFLICT (project_id, user_id) DO NOTHING;

  -- quien estaba en la lista anterior y ya no es miembro pierde el acceso (salvo creador o correo de rol)
  DELETE FROM public.project_access AS pa
  USING public.staff_members AS sm
  WHERE pa.project_id = NEW.id
    AND sm.user_id = pa.user_id
    AND pa.user_id IN (
      SELECT (o.e ->> 'user_id')::uuid FROM jsonb_array_elements(v_old) AS o(e)
      WHERE jsonb_typeof(o.e) = 'object' AND o.e ? 'user_id')
    AND NOT EXISTS (SELECT 1 FROM public.project_members AS pm WHERE pm.project_id = NEW.id AND pm.user_id = pa.user_id)
    AND pa.user_id IS DISTINCT FROM NEW.created_by
    AND lower(btrim(coalesce(sm.email, ''))) NOT IN (
      SELECT lower(btrim(pm.email)) FROM public.project_members AS pm
      WHERE pm.project_id = NEW.id AND pm.role IN ('park_manager', 'technical_lead', 'review_personnel') AND pm.email IS NOT NULL);
  RETURN NEW;
END $$;

-- Generador WTG (tablas wtgm* y su bucket): decidían con «rol grueso = management»; pasan a «Inspecciones · Crear y
-- editar», el mismo permiso que pide su pantalla (parte C)
ALTER POLICY "wtgmFile admin all" ON public."wtgmFile"
  USING ((SELECT private.has_permission('inspections', 'write'))) WITH CHECK ((SELECT private.has_permission('inspections', 'write')));
ALTER POLICY "wtgm_missing_fields_admin_all" ON public.wtgm_missing_fields
  USING ((SELECT private.has_permission('inspections', 'write'))) WITH CHECK ((SELECT private.has_permission('inspections', 'write')));
ALTER POLICY "wtgm_photos_admin_all" ON public.wtgm_photos
  USING ((SELECT private.has_permission('inspections', 'write'))) WITH CHECK ((SELECT private.has_permission('inspections', 'write')));
ALTER POLICY "wtgmFile admin select" ON storage.objects
  USING (bucket_id = 'wtgmFile' AND (SELECT private.has_permission('inspections', 'write')));
ALTER POLICY "wtgmFile admin insert" ON storage.objects
  WITH CHECK (bucket_id = 'wtgmFile' AND (SELECT private.has_permission('inspections', 'write')));
ALTER POLICY "wtgmFile admin update" ON storage.objects
  USING (bucket_id = 'wtgmFile' AND (SELECT private.has_permission('inspections', 'write')))
  WITH CHECK (bucket_id = 'wtgmFile' AND (SELECT private.has_permission('inspections', 'write')));
ALTER POLICY "wtgmFile admin delete" ON storage.objects
  USING (bucket_id = 'wtgmFile' AND (SELECT private.has_permission('inspections', 'write')));

-- 2) Funciones del rol grueso y API viejas ----------------------------------------------------------------------------
DROP FUNCTION public.update_user_role(uuid, text, text);
DROP FUNCTION public.register_staff_member(text, text, text, text, text);
DROP FUNCTION public.get_current_user_role();
DROP FUNCTION public.get_current_sub_role();
DROP FUNCTION public.check_project_write_permission(uuid);
DROP FUNCTION private.refresh_user_roles(uuid);
DROP FUNCTION private.default_role_key(text, text, text);
DROP FUNCTION private.coarse_role_of_key(text);
DROP FUNCTION private.coarse_sub_role_of_key(text);
DROP FUNCTION private.is_admin();
DROP FUNCTION private.is_dev();

-- 3) Columnas, matriz y tipos ----------------------------------------------------------------------------------------
ALTER TABLE public.staff_members DROP COLUMN role, DROP COLUMN sub_role;
ALTER TABLE public.user_profiles DROP COLUMN role, DROP COLUMN sub_role;
ALTER TABLE public.staff_invitations DROP COLUMN role, DROP COLUMN sub_role;
ALTER TABLE public.project_access DROP COLUMN role;
DROP TABLE private.sub_role_registry_access;
-- Los respaldos de la normalización conservan su histórico como texto
ALTER TABLE legacy_archive.staff_members ALTER COLUMN role TYPE text, ALTER COLUMN sub_role TYPE text;
ALTER TABLE legacy_archive.user_profiles ALTER COLUMN role TYPE text, ALTER COLUMN sub_role TYPE text;
DROP TYPE public.management_sub_role_enum;
DROP TYPE public.access_role_enum;

-- 4) Seguro -----------------------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.columns
                      WHERE table_schema = 'public' AND table_name IN ('staff_members', 'user_profiles', 'staff_invitations', 'project_access')
                        AND column_name IN ('role', 'sub_role')),
         'rol_04: quedó una columna de rol grueso o sub-rol';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                      WHERE n.nspname IN ('public', 'private')
                        AND p.prosrc ~ '(default_role_key|coarse_role_of_key|coarse_sub_role_of_key|is_admin\(|is_dev\(|refresh_user_roles|get_current_user_role|get_current_sub_role|update_user_role|register_staff_member|sub_role|access_role_enum)'),
         'rol_04: una función todavía usa algo del rol grueso';
  ASSERT NOT EXISTS (SELECT 1 FROM public.staff_members sm
                      WHERE NOT EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = sm.user_id AND ur.role_key <> 'client')),
         'rol_04: hay personal sin rol fino';
  ASSERT NOT EXISTS (SELECT 1 FROM public.user_profiles up
                      WHERE NOT EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = up.id AND ur.role_key = 'client')),
         'rol_04: hay clientes sin el rol client';
END $$;

COMMIT;

-- Reversa (solo Docker): no es directa (se borran columnas y tipos). Restaurar desde el respaldo de la base de antes de
-- aplicar (docker exec avances-norm-db pg_dump …) o recrear columnas, tipos y funciones desde rol_01, rol_03 y la
-- normalización, y volver a derivar role/sub_role del rol fino.
