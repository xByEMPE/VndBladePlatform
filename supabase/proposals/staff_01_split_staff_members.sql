-- =====================================================================================================================
-- BORRADOR (NO APLICAR SIN APROBACIÓN) · Destino: SOLO Docker local (avances-local-db). No es migración oficial.
-- Separar al personal interno (dev, management + sub_role, technician) de user_profiles (que queda SOLO para clientes).
--
-- DECISIÓN DE DISEÑO (recomendada): tabla dedicada `public.staff_members` + `public.staff_invitations`,
-- y `project_access` se queda como tabla de ASIGNACIÓN a proyectos (FK a auth.users). NO se hace project_id nullable.
--   Por qué no `project_id NULL` en project_access:
--     * Su PK es (project_id, user_id): una PK no admite NULL → habría que cambiar la PK por un id sintético y añadir
--       índices únicos parciales; cada usuario tendría una fila "sin proyecto" + N filas de proyecto, con el rol repetido
--       en cada una (¿cuál manda si difieren?).
--     * Los triggers de projects (sync_staff_project_access, sync_project_relations) insertan y BORRAN filas ahí: una
--       limpieza de proyecto podría borrar la identidad del empleado.
--     * Todas las funciones de RLS (is_admin, is_dev, is_staff) tendrían que filtrar "la fila sin proyecto": más caro y
--       más frágil que un EXISTS por PK sobre staff_members.
--   Con tabla dedicada: una fila por empleado (PK user_id), rol y estado en un solo lugar, y project_access solo dice
--   "quién ve qué proyecto".
--
-- DECISIÓN PENDIENTE D1 (tuya): hoy los CLIENTES ven proyectos porque tienen fila en project_access
--   (private.readable_project_ids). Si project_access pasa a ser SOLO de personal interno, los clientes dejan de ver
--   proyectos hasta que exista otra vía (p. ej. por empresa). Por eso el bloque §9 que lo impone va COMENTADO.
--
-- ROL AL INVITAR (punto 3): handle_new_user NO lee raw_user_meta_data (lo escribe el propio usuario en un signUp
--   → cualquiera podría registrarse como 'dev'). Lee, en este orden:
--     1) public.staff_invitations: invitación pendiente para ese correo (la crea gerencia/dev desde «Registrar Usuario»).
--     2) raw_app_meta_data->>'role' (solo lo escribe el service role, p. ej. auth.admin.createUser con app_metadata).
--     3) Si nada aplica → cliente en user_profiles (lo que hace hoy la invitación del dashboard de Authentication).
--
-- MEDIDO EN DOCKER (2026-12-02, solo lectura):
--   user_profiles: 6 filas → dev×2, management×3 (con sub_role), client×1.  project_access: 0 filas.
--   21 funciones leen user_profiles; 48 políticas usan is_admin/is_dev/is_staff/can_access_registry (no cambian:
--   cambia lo que hay dentro de esas funciones). FK única hacia user_profiles: project_access_user_id_fkey.
--
-- MOVIMIENTO DE DATOS: §4 COPIA las 5 filas de personal a staff_members y luego las BORRA de user_profiles (es la regla
--   «user_profiles solo clientes»). Antes se repunta la FK de project_access (§3) para que el borrado no arrastre accesos.
--   Reversión en Docker: docker/local-db/apply_cloud_replica.sh (recarga la réplica).
--
-- IMPACTO EN FRONTEND (se hace después, en otro paso): 9 archivos leen user_profiles/project_access directo
--   (utils/userManagement.js ×6, lib/supabase.js, AdminPage, AuditLogsPage, DataCapturePage, InvitePage ×2,
--   ProfilePage, ProjectsPage). El rol debe pasar a leerse con la RPC get_current_user_role / get_current_sub_role.
-- =====================================================================================================================

BEGIN;

-- ============================== §0) Precondición: ningún rol fuera de los 4 soportados ==============================
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.user_profiles
             WHERE coalesce(role::text, 'client') NOT IN ('client', 'dev', 'management', 'technician')) THEN
    RAISE EXCEPTION 'Hay perfiles con rol admin/service_ai: revisar a mano antes de separar';
  END IF;
END $$;

-- ============================== §1) Tabla de personal interno ==============================
CREATE TABLE public.staff_members (
  user_id         uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  email           text,
  full_name       text,
  avatar_url      text,
  role            public.access_role_enum NOT NULL,
  sub_role        public.management_sub_role_enum,
  job_title       text,
  allowed_modules jsonb NOT NULL
                  DEFAULT '["progress", "reports-portal", "projects", "capture", "wtg-generator"]'::jsonb,
  is_active       boolean NOT NULL DEFAULT true,
  invited_by      uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT staff_members_role_chk     CHECK (role::text IN ('dev', 'management', 'technician')),
  CONSTRAINT staff_members_sub_role_chk CHECK ((role::text = 'management') = (sub_role IS NOT NULL))
);
COMMENT ON TABLE public.staff_members IS 'Personal interno (dev, management+sub_role, technician). Los clientes viven en user_profiles.';

-- ============================== §2) Invitaciones de personal (lo que guarda «Registrar Usuario») ==============================
CREATE TABLE public.staff_invitations (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email            text NOT NULL,
  full_name        text NOT NULL,
  role             public.access_role_enum NOT NULL,
  sub_role         public.management_sub_role_enum,
  invited_by       uuid NOT NULL DEFAULT auth.uid() REFERENCES auth.users(id),
  created_at       timestamptz NOT NULL DEFAULT now(),
  accepted_at      timestamptz,
  accepted_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  CONSTRAINT staff_invitations_role_chk     CHECK (role::text IN ('dev', 'management', 'technician')),
  CONSTRAINT staff_invitations_sub_role_chk CHECK ((role::text = 'management') = (sub_role IS NOT NULL)),
  CONSTRAINT staff_invitations_email_chk    CHECK (email = lower(btrim(email))
                                                   AND length(email) <= 254
                                                   AND email ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'),
  CONSTRAINT staff_invitations_name_chk     CHECK (length(btrim(full_name)) BETWEEN 2 AND 120)
);
-- Una sola invitación pendiente por correo.
CREATE UNIQUE INDEX staff_invitations_pending_email_uq ON public.staff_invitations (email) WHERE accepted_at IS NULL;

-- Reglas de quién invita a quién (mismas que update_user_role).
CREATE OR REPLACE FUNCTION private.guard_staff_invitation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  master_email     constant text := 'enrique.hernandez@bo.vindgroup.com.mx';
  caller_is_master boolean := (lower(coalesce((SELECT auth.jwt() ->> 'email'), '')) = master_email);
BEGIN
  NEW.email      := lower(btrim(NEW.email));
  NEW.full_name  := btrim(NEW.full_name);
  NEW.invited_by := (SELECT auth.uid());           -- no se acepta un invited_by enviado por el cliente
  NEW.accepted_at := NULL;
  NEW.accepted_user_id := NULL;

  IF NOT caller_is_master AND NOT (SELECT private.is_admin()) THEN
    RAISE EXCEPTION 'Solo gerencia o dev activos registran personal' USING ERRCODE = '42501';
  END IF;
  IF NEW.role::text = 'dev' AND NOT caller_is_master THEN
    RAISE EXCEPTION 'Solo % puede registrar el rol dev', master_email USING ERRCODE = '42501';
  END IF;
  IF NEW.email = master_email THEN
    RAISE EXCEPTION 'Ese correo esta reservado para el Master Dev' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM auth.users AS u WHERE lower(u.email) = NEW.email) THEN
    RAISE EXCEPTION 'Ese correo ya tiene cuenta; cambia su rol desde la lista' USING ERRCODE = '23505';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER staff_invitations_guard BEFORE INSERT ON public.staff_invitations
  FOR EACH ROW EXECUTE FUNCTION private.guard_staff_invitation();

-- ============================== §3) project_access: FK a auth.users (deja de depender de user_profiles) ==============================
ALTER TABLE public.project_access DROP CONSTRAINT project_access_user_id_fkey;
ALTER TABLE public.project_access
  ADD CONSTRAINT project_access_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- ============================== §4) Mover al personal: copiar a staff_members y borrar de user_profiles ==============================
INSERT INTO public.staff_members
  (user_id, email, full_name, avatar_url, role, sub_role, job_title, allowed_modules, is_active, created_at, updated_at)
SELECT up.id, up.email, up.full_name, up.avatar_url, up.role, up.sub_role, up.job_title, up.allowed_modules,
       coalesce(up.is_active, true), coalesce(up.created_at, now()), coalesce(up.updated_at, now())
FROM public.user_profiles AS up
WHERE up.role::text IN ('dev', 'management', 'technician');

DELETE FROM public.user_profiles AS up
WHERE up.role::text IN ('dev', 'management', 'technician')
  AND EXISTS (SELECT 1 FROM public.staff_members AS sm WHERE sm.user_id = up.id);

-- user_profiles queda SOLO para clientes.
ALTER TABLE public.user_profiles
  ADD CONSTRAINT user_profiles_client_only_chk CHECK (coalesce(role::text, 'client') = 'client');

-- Nadie puede estar en las dos tablas.
-- OJO: esta versión tiene un bug (NEW.id / NEW.user_id en el mismo IF); la corrige staff_02_fix_single_identity.sql.
CREATE OR REPLACE FUNCTION private.guard_single_identity()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF TG_TABLE_NAME = 'staff_members'
     AND EXISTS (SELECT 1 FROM public.user_profiles AS up WHERE up.id = NEW.user_id) THEN
    RAISE EXCEPTION 'Ese usuario ya es cliente (user_profiles)' USING ERRCODE = '23505';
  END IF;
  IF TG_TABLE_NAME = 'user_profiles'
     AND EXISTS (SELECT 1 FROM public.staff_members AS sm WHERE sm.user_id = NEW.id) THEN
    RAISE EXCEPTION 'Ese usuario ya es personal interno (staff_members)' USING ERRCODE = '23505';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER staff_members_single_identity BEFORE INSERT ON public.staff_members
  FOR EACH ROW EXECUTE FUNCTION private.guard_single_identity();
CREATE TRIGGER user_profiles_single_identity BEFORE INSERT ON public.user_profiles
  FOR EACH ROW EXECUTE FUNCTION private.guard_single_identity();

-- ============================== §5) Helpers internos (no expuestos a la API) ==============================
-- Rol + correo + nombre de cualquier usuario, sea personal o cliente (para auditoría).
CREATE OR REPLACE FUNCTION private.actor_identity(p_user uuid)
 RETURNS TABLE(role text, email text, full_name text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT x.role, x.email, x.full_name FROM (
    SELECT sm.role::text AS role, sm.email, sm.full_name, 1 AS ord FROM public.staff_members AS sm WHERE sm.user_id = p_user
    UNION ALL
    SELECT up.role::text, up.email, up.full_name, 2 FROM public.user_profiles AS up WHERE up.id = p_user
  ) AS x ORDER BY x.ord LIMIT 1;
$function$;

-- ¿La cuenta está activa? (personal: staff_members.is_active; cliente: user_profiles.is_active)
CREATE OR REPLACE FUNCTION private.is_active_user(p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (SELECT 1 FROM public.staff_members AS sm WHERE sm.user_id = p_user AND sm.is_active)
      OR EXISTS (SELECT 1 FROM public.user_profiles AS up WHERE up.id = p_user AND coalesce(up.is_active, true));
$function$;

REVOKE ALL ON FUNCTION private.actor_identity(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION private.is_active_user(uuid) FROM PUBLIC, anon, authenticated;

-- ============================== §6) Funciones de RLS: leen al personal desde staff_members ==============================
CREATE OR REPLACE FUNCTION private.is_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.staff_members AS sm
    WHERE sm.user_id = (SELECT auth.uid()) AND sm.is_active AND sm.role::text IN ('management', 'dev')
  );
$function$;

CREATE OR REPLACE FUNCTION private.is_dev()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.staff_members AS sm
    WHERE sm.user_id = (SELECT auth.uid()) AND sm.is_active AND sm.role::text = 'dev'
  );
$function$;

CREATE OR REPLACE FUNCTION private.is_staff()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.staff_members AS sm
    WHERE sm.user_id = (SELECT auth.uid()) AND sm.is_active
      AND sm.role::text IN ('management', 'technician', 'dev')
  );
$function$;

-- Antes: solo user_profiles. Ahora: personal primero; si no, cliente; si no existe, 'client' (igual que antes).
CREATE OR REPLACE FUNCTION public.get_current_user_role()
 RETURNS access_role_enum
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_role public.access_role_enum;
BEGIN
  SELECT sm.role INTO v_role FROM public.staff_members AS sm WHERE sm.user_id = (SELECT auth.uid());
  IF v_role IS NULL THEN
    SELECT up.role INTO v_role FROM public.user_profiles AS up WHERE up.id = (SELECT auth.uid());
  END IF;
  RETURN coalesce(v_role, 'client'::public.access_role_enum);
EXCEPTION WHEN OTHERS THEN
  RETURN 'client'::public.access_role_enum;
END;
$function$;

-- NUEVA: el frontend hoy lee sub_role directo de user_profiles; para el personal deja de existir ahí.
CREATE OR REPLACE FUNCTION public.get_current_sub_role()
 RETURNS management_sub_role_enum
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT sm.sub_role FROM public.staff_members AS sm WHERE sm.user_id = (SELECT auth.uid());
$function$;
REVOKE ALL ON FUNCTION public.get_current_sub_role() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_current_sub_role() TO authenticated;

CREATE OR REPLACE FUNCTION private.can_access_registry(p_registry_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.staff_members AS sm
    WHERE sm.user_id = (SELECT auth.uid())
      AND sm.is_active
      AND (
        (sm.role::text = 'dev'
          AND EXISTS (SELECT 1 FROM private.admin_registries AS r WHERE r.registry_id = p_registry_id))
        OR
        (sm.role::text = 'management'
          AND EXISTS (
            SELECT 1 FROM private.sub_role_registry_access AS a
            WHERE a.sub_role = sm.sub_role AND a.registry_id = p_registry_id
          ))
      )
  );
$function$;

-- Lectura de proyectos: personal o cliente con fila en project_access y cuenta activa.
CREATE OR REPLACE FUNCTION private.can_read_project(p uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT private.is_admin() OR EXISTS (
    SELECT 1 FROM public.project_access AS pa
    WHERE pa.project_id = p AND pa.user_id = (SELECT auth.uid()) AND private.is_active_user(pa.user_id)
  );
$function$;

CREATE OR REPLACE FUNCTION private.readable_project_ids()
 RETURNS SETOF uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT p.id FROM public.projects AS p WHERE private.is_admin()
  UNION
  SELECT pa.project_id FROM public.project_access AS pa
  WHERE pa.user_id = (SELECT auth.uid()) AND private.is_active_user(pa.user_id);
$function$;

-- Escritura de proyectos: técnico activo asignado. ('service_ai' ya no es rol de personal: sale de la lista.)
CREATE OR REPLACE FUNCTION private.can_write_project(p uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT private.is_admin() OR EXISTS (
    SELECT 1 FROM public.project_access AS pa
    JOIN public.staff_members AS sm ON sm.user_id = pa.user_id
    WHERE pa.project_id = p AND pa.user_id = (SELECT auth.uid())
      AND sm.role::text = 'technician' AND sm.is_active
  );
$function$;

CREATE OR REPLACE FUNCTION private.writable_project_ids()
 RETURNS SETOF uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT p.id FROM public.projects AS p WHERE private.is_admin()
  UNION
  SELECT pa.project_id FROM public.project_access AS pa
  JOIN public.staff_members AS sm ON sm.user_id = pa.user_id
  WHERE pa.user_id = (SELECT auth.uid()) AND sm.role::text = 'technician' AND sm.is_active;
$function$;

-- ============================== §7) Alta de usuarios: handle_new_user ==============================
CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_email    text := lower(btrim(coalesce(NEW.email, '')));
  v_inv      public.staff_invitations%ROWTYPE;
  v_role     text := NEW.raw_app_meta_data ->> 'role';      -- app_metadata: solo service role
  v_sub_role text := NEW.raw_app_meta_data ->> 'sub_role';
BEGIN
  -- 1) Invitación de personal pendiente para este correo.
  SELECT * INTO v_inv FROM public.staff_invitations AS i
  WHERE i.email = v_email AND i.accepted_at IS NULL
  FOR UPDATE;

  IF FOUND THEN
    INSERT INTO public.staff_members (user_id, email, full_name, role, sub_role, invited_by)
    VALUES (NEW.id, NEW.email, v_inv.full_name, v_inv.role, v_inv.sub_role, v_inv.invited_by);
    UPDATE public.staff_invitations SET accepted_at = now(), accepted_user_id = NEW.id WHERE id = v_inv.id;
    RETURN NEW;
  END IF;

  -- 2) Rol de personal puesto por el service role en app_metadata.
  IF v_role IN ('dev', 'management', 'technician') THEN
    INSERT INTO public.staff_members (user_id, email, full_name, role, sub_role)
    VALUES (NEW.id, NEW.email, NEW.raw_user_meta_data ->> 'full_name',
            v_role::public.access_role_enum,
            CASE WHEN v_role = 'management' THEN v_sub_role::public.management_sub_role_enum END);
    RETURN NEW;
  END IF;

  -- 3) Cualquier otro caso: cliente. raw_user_meta_data solo aporta el nombre, NUNCA el rol.
  INSERT INTO public.user_profiles (id, email, full_name, role)
  VALUES (NEW.id, NEW.email, NEW.raw_user_meta_data ->> 'full_name', 'client'::public.access_role_enum);
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  -- Igual que hoy: no se bloquea la creación en Auth; la cuenta queda SIN acceso (falla cerrado).
  RAISE WARNING 'handle_new_user: sin perfil para %: %', NEW.id, SQLERRM;
  RETURN NEW;
END;
$function$;

-- Cambio de correo en Auth → se copia a la tabla que corresponda.
CREATE OR REPLACE FUNCTION private.sync_user_profile_email()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NEW.email IS DISTINCT FROM OLD.email THEN
    UPDATE public.user_profiles SET email = NEW.email, updated_at = pg_catalog.now()
    WHERE id = NEW.id AND email IS DISTINCT FROM NEW.email;
    UPDATE public.staff_members SET email = NEW.email, updated_at = pg_catalog.now()
    WHERE user_id = NEW.id AND email IS DISTINCT FROM NEW.email;
  END IF;
  RETURN NEW;
END;
$function$;

-- ============================== §8) Resto de funciones que leían user_profiles ==============================
-- Cambio de rol: ahora solo DENTRO del personal (dev ↔ management ↔ technician). Cliente ↔ personal no se cruza por aquí.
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
  IF NOT caller_is_master AND NOT (SELECT private.is_admin()) THEN
    RAISE EXCEPTION 'Access denied: only active management or dev users can update roles' USING ERRCODE = '42501';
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
$function$;

CREATE OR REPLACE FUNCTION public.list_selectable_staff()
 RETURNS TABLE(id uuid, full_name text, email text, job_title text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT sm.user_id, sm.full_name, sm.email, sm.job_title
  FROM public.staff_members AS sm
  WHERE (SELECT private.is_staff()) AND sm.is_active
  ORDER BY sm.full_name NULLS LAST, sm.email;
$function$;

-- staff_list de projects: solo personal interno registrado.
CREATE OR REPLACE FUNCTION private.normalize_project_staff()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uuid_re constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
  v_new jsonb;
BEGIN
  IF NEW.staff_list IS NULL OR jsonb_typeof(NEW.staff_list) <> 'array' THEN
    RETURN NEW;
  END IF;

  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(NEW.staff_list) AS t(e)
    WHERE jsonb_typeof(e) = 'object' AND e ? 'user_id' AND (e ->> 'user_id') !~* v_uuid_re
  ) THEN
    RAISE EXCEPTION 'staff_list: user_id invalido' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(NEW.staff_list) AS t(e)
    WHERE jsonb_typeof(e) = 'object' AND e ? 'user_id'
      AND NOT EXISTS (SELECT 1 FROM public.staff_members AS sm WHERE sm.user_id = (e ->> 'user_id')::uuid)
  ) THEN
    RAISE EXCEPTION 'staff_list: el usuario no es personal interno registrado' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(NEW.staff_list) AS t(e)
    WHERE jsonb_typeof(e) = 'object' AND e ? 'user_id'
    GROUP BY lower(e ->> 'user_id') HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'staff_list: usuario repetido en el mismo proyecto' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(NEW.staff_list) AS t(e)
    WHERE NOT (jsonb_typeof(e) = 'object' AND e ? 'user_id')
      AND (TG_OP = 'INSERT'
           OR OLD.staff_list IS NULL
           OR jsonb_typeof(OLD.staff_list) <> 'array'
           OR NOT (OLD.staff_list @> jsonb_build_array(e)))
  ) THEN
    RAISE EXCEPTION 'staff_list: toda persona nueva o editada debe elegirse de los usuarios registrados (user_id)'
      USING ERRCODE = '22023';
  END IF;

  SELECT coalesce(
           jsonb_agg(
             CASE
               WHEN jsonb_typeof(t.e) = 'object' AND t.e ? 'user_id' THEN
                 t.e || jsonb_build_object(
                   'email', sm.email,
                   'fullName', coalesce(nullif(btrim(sm.full_name), ''), nullif(t.e ->> 'fullName', ''), sm.email),
                   'role', coalesce(nullif(btrim(t.e ->> 'role'), ''), nullif(btrim(sm.job_title), ''), '')
                 )
               ELSE t.e
             END
             ORDER BY t.ord
           ),
           '[]'::jsonb
         )
  INTO v_new
  FROM jsonb_array_elements(NEW.staff_list) WITH ORDINALITY AS t(e, ord)
  LEFT JOIN public.staff_members AS sm
    ON jsonb_typeof(t.e) = 'object' AND t.e ? 'user_id' AND sm.user_id = (t.e ->> 'user_id')::uuid;

  NEW.staff_list := v_new;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION private.sync_staff_project_access()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_new jsonb := CASE WHEN jsonb_typeof(NEW.staff_list) = 'array' THEN NEW.staff_list ELSE '[]'::jsonb END;
  v_old jsonb := CASE WHEN TG_OP = 'UPDATE' AND jsonb_typeof(OLD.staff_list) = 'array' THEN OLD.staff_list ELSE '[]'::jsonb END;
BEGIN
  INSERT INTO public.project_access (project_id, user_id, role)
  SELECT NEW.id, sm.user_id, sm.role
  FROM jsonb_array_elements(v_new) AS t(e)
  JOIN public.staff_members AS sm ON sm.user_id = (t.e ->> 'user_id')::uuid
  WHERE jsonb_typeof(t.e) = 'object' AND t.e ? 'user_id'
  ON CONFLICT (project_id, user_id) DO NOTHING;

  DELETE FROM public.project_access AS pa
  USING public.staff_members AS sm
  WHERE pa.project_id = NEW.id
    AND sm.user_id = pa.user_id
    AND pa.user_id IN (
      SELECT (o.e ->> 'user_id')::uuid FROM jsonb_array_elements(v_old) AS o(e)
      WHERE jsonb_typeof(o.e) = 'object' AND o.e ? 'user_id'
    )
    AND pa.user_id NOT IN (
      SELECT (n.e ->> 'user_id')::uuid FROM jsonb_array_elements(v_new) AS n(e)
      WHERE jsonb_typeof(n.e) = 'object' AND n.e ? 'user_id'
    )
    AND pa.user_id IS DISTINCT FROM NEW.created_by
    AND lower(btrim(coalesce(sm.email, ''))) NOT IN (
      lower(btrim(coalesce(NEW.park_manager_email, ''))),
      lower(btrim(coalesce(NEW.technical_lead_email, ''))),
      lower(btrim(coalesce(NEW.review_personnel_email, '')))
    );
  RETURN NEW;
END;
$function$;

-- Correos asignados en el proyecto → acceso. Busca en personal y en clientes (comportamiento actual, ver D1).
CREATE OR REPLACE FUNCTION public.sync_project_relations()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  DELETE FROM public.project_farms WHERE project_id = NEW.id;

  INSERT INTO public.project_farms (project_id, farm_id)
  SELECT NEW.id, wf.id
  FROM public.companies AS c
  JOIN public.wind_farms AS wf ON wf.company_id = c.id
  WHERE lower(trim(c.name)) = lower(trim(coalesce(NEW.client, '')))
    AND lower(trim(wf.name)) = lower(trim(coalesce(NEW.wind_farm, '')))
  ON CONFLICT (project_id, farm_id) DO NOTHING;

  INSERT INTO public.project_access (project_id, user_id)
  SELECT DISTINCT NEW.id, p.id
  FROM (
    SELECT sm.user_id AS id, sm.email FROM public.staff_members AS sm
    UNION ALL
    SELECT up.id, up.email FROM public.user_profiles AS up
  ) AS p
  WHERE lower(trim(p.email)) IN (
    lower(trim(coalesce(NEW.park_manager_email, ''))),
    lower(trim(coalesce(NEW.technical_lead_email, ''))),
    lower(trim(coalesce(NEW.review_personnel_email, '')))
  )
    AND coalesce(trim(p.email), '') <> ''
  ON CONFLICT (project_id, user_id) DO NOTHING;

  RETURN NEW;
END;
$function$;

-- Nombre/correo del personal cambia → refrescar copias en projects.staff_list (antes colgaba de user_profiles).
CREATE OR REPLACE FUNCTION private.sync_staff_list_member()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NEW.email IS DISTINCT FROM OLD.email OR NEW.full_name IS DISTINCT FROM OLD.full_name THEN
    UPDATE public.projects AS p
    SET staff_list = p.staff_list
    WHERE p.staff_list @> jsonb_build_array(jsonb_build_object('user_id', NEW.user_id::text));
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER user_profiles_sync_staff_list ON public.user_profiles;   -- los clientes no están en staff_list
CREATE TRIGGER staff_members_sync_staff_list AFTER UPDATE OF email, full_name ON public.staff_members
  FOR EACH ROW EXECUTE FUNCTION private.sync_staff_list_member();

-- Auditoría: rol y correo del actor desde cualquiera de las dos tablas.
CREATE OR REPLACE FUNCTION private.audit_auth_event()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_user_id    uuid;
  v_role       text;
  v_email      text;
  v_action     text;
  v_record_id  text;
  v_old        jsonb;
  v_new        jsonb;
  v_meta       jsonb;
BEGIN
  IF TG_TABLE_NAME = 'sessions' THEN
    v_user_id   := coalesce(NEW.user_id, OLD.user_id);
    v_record_id := coalesce(NEW.id, OLD.id)::text;
    IF TG_OP = 'INSERT' THEN
      v_action := 'LOGIN';
      v_new  := jsonb_build_object('aal', NEW.aal, 'session_created_at', NEW.created_at);
      v_meta := jsonb_build_object('ip', host(NEW.ip), 'user_agent', NEW.user_agent, 'session_id', NEW.id);
    ELSE
      v_action := 'LOGOUT';
      v_old  := jsonb_build_object('aal', OLD.aal, 'session_created_at', OLD.created_at);
      v_meta := jsonb_build_object('ip', host(OLD.ip), 'user_agent', OLD.user_agent, 'session_id', OLD.id);
    END IF;
  ELSE
    IF NEW.encrypted_password IS NOT DISTINCT FROM OLD.encrypted_password THEN
      RETURN NEW;
    END IF;
    v_user_id   := NEW.id;
    v_record_id := NEW.id::text;
    v_action    := 'PASSWORD_CHANGE';
    SELECT jsonb_build_object('ip', host(s.ip), 'user_agent', s.user_agent, 'session_id', s.id)
    INTO v_meta
    FROM auth.sessions s
    WHERE s.user_id = NEW.id
    ORDER BY coalesce(s.refreshed_at, s.updated_at, s.created_at) DESC
    LIMIT 1;
  END IF;

  SELECT a.role, a.email INTO v_role, v_email FROM private.actor_identity(v_user_id) AS a;

  INSERT INTO public.audit_logs (user_id, user_role, action, table_name, record_id, old_data, new_data, metadata)
  VALUES (v_user_id, v_role, v_action, 'auth.' || TG_TABLE_NAME, v_record_id, v_old, v_new,
          jsonb_strip_nulls(coalesce(v_meta, '{}'::jsonb) || jsonb_build_object('actor_email', v_email, 'txid', txid_current())));
  RETURN coalesce(NEW, OLD);
END;
$function$;

CREATE OR REPLACE FUNCTION private.audit_row_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_old        jsonb;
  v_new        jsonb;
  v_row        jsonb;
  v_pk         jsonb;
  v_record_id  text;
  v_user_id    uuid := auth.uid();
  v_user_role  text;
  v_user_email text;
  v_headers    jsonb;
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_old := NULL; v_new := to_jsonb(NEW);
  ELSIF TG_OP = 'UPDATE' THEN
    v_old := to_jsonb(OLD); v_new := to_jsonb(NEW);
  ELSE
    v_old := to_jsonb(OLD); v_new := NULL;
  END IF;

  v_row := coalesce(v_new, v_old);

  SELECT a.role, a.email INTO v_user_role, v_user_email FROM private.actor_identity(v_user_id) AS a;

  SELECT jsonb_object_agg(a.attname, v_row -> a.attname ORDER BY k.ordinality)
  INTO v_pk
  FROM pg_catalog.pg_index AS i
  JOIN LATERAL unnest(i.indkey) WITH ORDINALITY AS k(attnum, ordinality) ON k.ordinality <= i.indnkeyatts
  JOIN pg_catalog.pg_attribute AS a ON a.attrelid = i.indrelid AND a.attnum = k.attnum AND NOT a.attisdropped
  WHERE i.indrelid = TG_RELID AND i.indisprimary;

  IF v_pk IS NOT NULL AND (SELECT count(*) FROM jsonb_object_keys(v_pk)) = 1 THEN
    SELECT e.value INTO v_record_id FROM jsonb_each_text(v_pk) AS e;
  ELSIF v_pk IS NOT NULL THEN
    v_record_id := v_pk::text;
  END IF;

  v_headers := NULLIF(current_setting('request.headers', true), '')::jsonb;

  INSERT INTO public.audit_logs (user_id, user_role, action, table_name, record_id, old_data, new_data, metadata)
  VALUES (
    v_user_id, v_user_role, TG_OP, TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME, v_record_id, v_old, v_new,
    jsonb_strip_nulls(jsonb_build_object(
      'ip',          split_part(v_headers ->> 'x-forwarded-for', ',', 1),
      'user_agent',  v_headers ->> 'user-agent',
      'session_id',  (SELECT auth.jwt() ->> 'session_id'),
      'actor_email', coalesce((SELECT auth.jwt() ->> 'email'), v_user_email),
      'txid',        txid_current(),
      'db_user',     CASE WHEN v_user_id IS NULL THEN current_user::text END
    ))
  );

  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_email_change_audit(p_actor uuid, p_event text, p_target uuid, p_old_email text, p_new_email text, p_reason text, p_request_id uuid, p_meta jsonb DEFAULT '{}'::jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_role  text;
  v_email text;
BEGIN
  IF p_event NOT IN ('EMAIL_CHANGE_REQUESTED', 'EMAIL_CHANGE', 'EMAIL_CHANGE_FAILED') THEN
    RAISE EXCEPTION 'Evento de auditoria no valido: %', p_event USING ERRCODE = '22023';
  END IF;

  SELECT sm.role::text, sm.email INTO v_role, v_email
  FROM public.staff_members AS sm
  WHERE sm.user_id = p_actor AND sm.role::text IN ('management', 'dev') AND sm.is_active;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'El actor no es un management o dev activo' USING ERRCODE = '42501';
  END IF;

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
END;
$function$;

-- Solo cambia: «target es cliente» = «target existe en user_profiles».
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
  IF v_actor IS NULL OR NOT (SELECT private.is_admin()) THEN
    RAISE EXCEPTION 'Access denied: only active admin or dev users can change emails' USING ERRCODE = '42501';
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

  SELECT count(*) INTO v_projects FROM public.projects AS p
  WHERE lower(p.park_manager_email) = lower(v_old)
     OR lower(p.technical_lead_email) = lower(v_old)
     OR lower(p.review_personnel_email) = lower(v_old)
     OR p.staff_list::text ILIKE '%' || replace(replace(replace(v_old, '\', '\\'), '%', '\%'), '_', '\_') || '%';

  RETURN jsonb_build_object('ok', true, 'target_id', p_target, 'old_email', v_old,
                            'new_email', v_new, 'projects_with_old_email', v_projects);
END;
$function$;

-- SECURITY INVOKER (como hoy): ambos JOIN pasan por el RLS de cada tabla.
CREATE OR REPLACE FUNCTION public.audit_logs_filtered(p_query text DEFAULT NULL::text, p_table text DEFAULT NULL::text, p_action text DEFAULT NULL::text, p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_to timestamp with time zone DEFAULT NULL::timestamp with time zone, p_record text DEFAULT NULL::text, p_txid text DEFAULT NULL::text, p_user uuid DEFAULT NULL::uuid)
 RETURNS SETOF audit_logs
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  WITH params AS (
    SELECT CASE WHEN coalesce(btrim(p_query), '') = '' THEN NULL
                ELSE '%' || replace(replace(replace(btrim(p_query), '\', '\\'), '%', '\%'), '_', '\_') || '%'
           END AS pat
  )
  SELECT l.*
  FROM public.audit_logs AS l
  LEFT JOIN public.user_profiles AS up ON up.id = l.user_id
  LEFT JOIN public.staff_members AS sm ON sm.user_id = l.user_id
  CROSS JOIN params
  WHERE (p_table  IS NULL OR l.table_name = p_table)
    AND (p_action IS NULL OR l.action = p_action)
    AND (p_from   IS NULL OR l.created_at >= p_from)
    AND (p_to     IS NULL OR l.created_at <= p_to)
    AND (p_record IS NULL OR l.record_id = p_record)
    AND (p_txid   IS NULL OR l.metadata ->> 'txid' = p_txid)
    AND (p_user   IS NULL OR l.user_id = p_user)
    AND (
      params.pat IS NULL
      OR l.record_id  ILIKE params.pat
      OR l.table_name ILIKE params.pat
      OR l.user_role  ILIKE params.pat
      OR coalesce(sm.email, up.email)         ILIKE params.pat
      OR coalesce(sm.full_name, up.full_name) ILIKE params.pat
      OR l.metadata::text ILIKE params.pat
      OR l.old_data::text ILIKE params.pat
      OR l.new_data::text ILIKE params.pat
    );
$function$;

-- ============================== §9) (D1, COMENTADO) project_access SOLO personal interno ==============================
-- Descomentar solo si aceptas que los clientes dejen de ver proyectos vía project_access.
-- CREATE OR REPLACE FUNCTION private.guard_project_access_staff_only()
--  RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
-- BEGIN
--   IF NOT EXISTS (SELECT 1 FROM public.staff_members AS sm WHERE sm.user_id = NEW.user_id) THEN
--     RETURN NULL;   -- se ignora en silencio (los triggers de projects no fallan por un cliente)
--   END IF;
--   RETURN NEW;
-- END; $function$;
-- CREATE TRIGGER project_access_staff_only BEFORE INSERT OR UPDATE OF user_id ON public.project_access
--   FOR EACH ROW EXECUTE FUNCTION private.guard_project_access_staff_only();

-- ============================== §10) Protección de filas de staff_members ==============================
CREATE OR REPLACE FUNCTION private.guard_staff_member_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE
  master_email     constant text := 'enrique.hernandez@bo.vindgroup.com.mx';
  v_uid            uuid := (SELECT auth.uid());
  caller_is_master boolean := (lower(coalesce((SELECT auth.jwt() ->> 'email'), '')) = master_email);
BEGIN
  IF v_uid IS NOT NULL AND lower(coalesce(OLD.email, '')) = master_email AND NOT caller_is_master THEN
    RAISE EXCEPTION 'No tienes permisos para modificar el perfil del Master Dev' USING ERRCODE = '42501';
  END IF;
  -- Igual que en user_profiles: activar/desactivar no existe para ningún rol en sesión.
  IF v_uid IS NOT NULL AND OLD.is_active IS DISTINCT FROM NEW.is_active THEN
    RAISE EXCEPTION 'Activar o desactivar cuentas no esta permitido' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER staff_members_guard_update BEFORE UPDATE ON public.staff_members
  FOR EACH ROW EXECUTE FUNCTION private.guard_staff_member_update();

-- Auditoría de las tablas nuevas (mismo trigger que el resto).
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.staff_members
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.staff_invitations
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

-- ============================== §11) RLS y permisos ==============================
ALTER TABLE public.staff_members     ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staff_invitations ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.staff_members     FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.staff_invitations FROM PUBLIC, anon, authenticated;

-- staff_members: lee uno mismo o gerencia/dev; escribe directo solo nombre y avatar (rol/estado: solo por RPC).
GRANT SELECT ON public.staff_members TO authenticated;
GRANT UPDATE (full_name, avatar_url, updated_at) ON public.staff_members TO authenticated;

CREATE POLICY staff_select ON public.staff_members FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()) OR (SELECT private.is_admin()));
CREATE POLICY staff_update ON public.staff_members FOR UPDATE TO authenticated
  USING (user_id = (SELECT auth.uid()) OR (SELECT private.is_admin()))
  WITH CHECK (user_id = (SELECT auth.uid()) OR (SELECT private.is_admin()));
-- Sin INSERT/DELETE para authenticated: el alta entra por handle_new_user; no hay eliminación (regla actual).

-- staff_invitations: gerencia/dev leen y crean; sin UPDATE/DELETE.
GRANT SELECT ON public.staff_invitations TO authenticated;
GRANT INSERT (email, full_name, role, sub_role) ON public.staff_invitations TO authenticated;

CREATE POLICY staff_inv_select ON public.staff_invitations FOR SELECT TO authenticated
  USING ((SELECT private.is_admin()));
CREATE POLICY staff_inv_insert ON public.staff_invitations FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_admin()));

-- user_profiles (solo clientes): las políticas actuales siguen valiendo; is_admin/is_dev ya leen staff_members.

NOTIFY pgrst, 'reload schema';

COMMIT;

-- =====================================================================================================================
-- PRUEBAS PREVISTAS EN DOCKER (tras aprobar; cada una en BEGIN … ROLLBACK, con RLS real, nunca como postgres):
--   SET LOCAL ROLE authenticated; SELECT set_config('request.jwt.claims', '{"sub":"<uuid>","email":"<correo>"}', true);
--   1) dev.local       → is_admin/is_dev = true; ve staff_members y staff_invitations; puede invitar 'technician'.
--   2) management (hr) → is_admin = true, is_dev = false; invitar 'dev' falla 42501; can_access_registry según sub_role.
--   3) demo (client)   → is_admin/is_staff = false; staff_members SELECT devuelve 0 filas; INSERT invitación falla.
--   4) Simular alta en auth.users con correo invitado → fila en staff_members, invitación aceptada, 0 en user_profiles.
--   5) Alta con raw_user_meta_data {"role":"dev"} y sin invitación → queda como client en user_profiles.
--   6) UPDATE is_active / role directo por API → falla; update_user_role sigue funcionando.
--   7) Proyectos: el cliente demo sigue viendo los suyos (readable_project_ids) y un técnico asignado puede escribir.
-- =====================================================================================================================
