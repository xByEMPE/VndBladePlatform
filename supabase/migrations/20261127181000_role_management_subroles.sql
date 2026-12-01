-- RBAC 2/2: rol 'management' + sub-roles + acceso por registro (aprobada tras 70/71 pruebas con RLS real).
-- Requiere 20261127180000_role_management_enum.sql (en supabase/migrations) ya aplicado y confirmado.
--
-- Reglas de negocio:
--   * 'management' sustituye a 'admin' con LOS MISMOS derechos (operaciones, crear/editar/eliminar, gestión de
--     usuarios). El sub-rol NO interviene en nada de eso.
--   * El sub-rol (administrative | hr | quality) decide SOLO qué registros del Centro Administrativo se ven y editan.
--   * Un sub-rol por usuario, y es OBLIGATORIO para 'management' y prohibido para el resto (CHECK).
--   * dev ve todos los registros. technician y client, ninguno.
--
-- Contenido:
--   0) Precondición: no debe haber usuarios 'admin' (se aborta si los hay)
--   1) Enum de sub-roles, columna user_profiles.sub_role y CHECK de coherencia
--   2) Catálogo de registros y matriz sub-rol → registros (fuente única de verdad)
--   3) Helpers: is_admin / is_staff con 'management'; can_access_registry; my_registry_access
--   4) Funciones y políticas existentes que comparaban con 'admin'
--   5) update_user_role atómica (rol + sub-rol)
--   6) handle_new_user: el rol de un usuario nuevo nunca sale de la metadata (siempre 'client')
--   7) Permisos
--   8) Plantilla de RLS para las tablas de registros (comentada) y 8b) aserción: sin referencias sueltas a 'admin'
--   9) Verificación manual (comentada)
--
-- Decisiones aprobadas: (B) solo dev asigna 'management' o cambia/quita su sub-rol; el frontend lee
-- my_registry_access() como única fuente de la matriz; handle_new_user nunca toma el rol de la metadata.
-- Ensayo local: bash docker/local-db/rbac_rehearsal.sh (pruebas en docker/local-db/tests/04_rbac_management.sql).
--
-- user_profiles_guard_update (private.guard_user_profile_update) NO necesita cambios: sub_role no está en su lista
-- blanca de columnas editables por no-dev, y tampoco se da GRANT UPDATE (sub_role) a authenticated. Solo cambia
-- vía update_user_role (SECURITY DEFINER).


-- ============================== 0) Precondición ==============================
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.user_profiles WHERE role::text = 'admin') THEN
    RAISE EXCEPTION 'Hay usuarios con rol admin en user_profiles: asígnales management + sub_role antes de aplicar'
      USING ERRCODE = '23514';
  END IF;
END
$$;

-- project_access.role copia el rol del perfil (sync_staff_project_access). Por si quedaran filas históricas:
UPDATE public.project_access SET role = 'management' WHERE role::text = 'admin';

-- ============================== 1) Sub-roles ==============================
DO $$
BEGIN
  CREATE TYPE public.management_sub_role_enum AS ENUM ('administrative', 'hr', 'quality');
EXCEPTION WHEN duplicate_object THEN NULL;
END
$$;

ALTER TABLE public.user_profiles
  ADD COLUMN IF NOT EXISTS sub_role public.management_sub_role_enum;

-- management <=> sub_role presente. Con role NULL el CHECK exige sub_role NULL.
ALTER TABLE public.user_profiles DROP CONSTRAINT IF EXISTS user_profiles_sub_role_chk;
ALTER TABLE public.user_profiles
  ADD CONSTRAINT user_profiles_sub_role_chk
  CHECK ((coalesce(role::text, '') = 'management') = (sub_role IS NOT NULL));

-- ============================== 2) Catálogo y matriz ==============================
-- Los ids son los de src/config/adminRegistries.js (+ 'componentes', nuevo).
CREATE TABLE IF NOT EXISTS private.admin_registries (
  registry_id text PRIMARY KEY
);

CREATE TABLE IF NOT EXISTS private.sub_role_registry_access (
  sub_role    public.management_sub_role_enum NOT NULL,
  registry_id text NOT NULL REFERENCES private.admin_registries (registry_id) ON UPDATE CASCADE ON DELETE CASCADE,
  PRIMARY KEY (sub_role, registry_id)
);

INSERT INTO private.admin_registries (registry_id) VALUES
  ('pe'), ('fabricantes'), ('componentes'), ('cliente'), ('materiales'), ('rh'),
  ('proyectos'), ('servicios'), ('vehiculos'), ('procedimientos'), ('indicadores')
ON CONFLICT DO NOTHING;

INSERT INTO private.sub_role_registry_access (sub_role, registry_id) VALUES
  -- administrative (7)
  ('administrative', 'procedimientos'), ('administrative', 'servicios'), ('administrative', 'proyectos'),
  ('administrative', 'pe'), ('administrative', 'fabricantes'), ('administrative', 'componentes'),
  ('administrative', 'materiales'),
  -- hr (3)
  ('hr', 'cliente'), ('hr', 'rh'), ('hr', 'vehiculos'),
  -- quality (3)
  ('quality', 'indicadores'), ('quality', 'procedimientos'), ('quality', 'materiales')
ON CONFLICT DO NOTHING;

-- Tablas internas: nadie por la API. Las funciones SECURITY DEFINER (dueño) sí las leen.
ALTER TABLE private.admin_registries ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.sub_role_registry_access ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.admin_registries, private.sub_role_registry_access FROM PUBLIC, anon, authenticated;

-- ============================== 3) Helpers ==============================
-- management ocupa el lugar de admin. 'admin' ya no concede nada (el valor queda en el enum, sin usuarios).
CREATE OR REPLACE FUNCTION private.is_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.user_profiles AS up
    WHERE up.id = (SELECT auth.uid())
      AND up.role::text IN ('management', 'dev')
      AND coalesce(up.is_active, true)
  );
$function$;

CREATE OR REPLACE FUNCTION private.is_staff()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.user_profiles AS up
    WHERE up.id = (SELECT auth.uid())
      AND up.role::text IN ('management', 'technician', 'dev')
      AND coalesce(up.is_active, true)
  );
$function$;

-- ¿El usuario actual puede ver/editar este registro? (usar en la RLS de cada tabla de registro)
CREATE OR REPLACE FUNCTION private.can_access_registry(p_registry_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.user_profiles AS up
    WHERE up.id = (SELECT auth.uid())
      AND coalesce(up.is_active, true)
      AND (
        (up.role::text = 'dev'
          AND EXISTS (SELECT 1 FROM private.admin_registries AS r WHERE r.registry_id = p_registry_id))
        OR
        (up.role::text = 'management'
          AND EXISTS (
            SELECT 1 FROM private.sub_role_registry_access AS a
            WHERE a.sub_role = up.sub_role AND a.registry_id = p_registry_id
          ))
      )
  );
$function$;

-- Para el frontend: ids de registro que el usuario actual puede ver (fuente única; el menú no duplica la matriz).
CREATE OR REPLACE FUNCTION public.my_registry_access()
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT coalesce(array_agg(r.registry_id ORDER BY r.registry_id), ARRAY[]::text[])
  FROM private.admin_registries AS r
  WHERE (SELECT private.can_access_registry(r.registry_id));
$function$;

-- ============================== 4) Referencias existentes a 'admin' ==============================
-- Mismo comportamiento que antes, con management en lugar de admin (no se amplía a dev lo que no tenía).
CREATE OR REPLACE FUNCTION public.check_project_write_permission(p_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM public.project_access
    WHERE project_id = p_id
      AND user_id = auth.uid()
      AND role::text IN ('technician', 'management', 'service_ai')
  );
END;
$function$;

-- Personal seleccionable en equipos de proyecto
CREATE OR REPLACE FUNCTION public.list_selectable_staff()
 RETURNS TABLE (id uuid, full_name text, email text, job_title text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT up.id, up.full_name, up.email, up.job_title
  FROM public.user_profiles AS up
  WHERE (SELECT private.is_staff())
    AND coalesce(up.is_active, true)
    AND up.role::text IN ('management', 'technician', 'dev')
  ORDER BY up.full_name NULLS LAST, up.email;
$function$;

-- Auditoría del cambio de correo: el actor debe ser management o dev activo
CREATE OR REPLACE FUNCTION public.admin_email_change_audit(
  p_actor      uuid,
  p_event      text,
  p_target     uuid,
  p_old_email  text,
  p_new_email  text,
  p_reason     text,
  p_request_id uuid,
  p_meta       jsonb DEFAULT '{}'::jsonb
)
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

  SELECT up.role::text, up.email INTO v_role, v_email
  FROM public.user_profiles AS up
  WHERE up.id = p_actor AND up.role::text IN ('management', 'dev') AND coalesce(up.is_active, true);
  IF NOT FOUND THEN
    RAISE EXCEPTION 'El actor no es un management o dev activo' USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.audit_logs (user_id, user_role, action, table_name, record_id, old_data, new_data, metadata)
  VALUES (
    p_actor,
    v_role,
    p_event,
    'auth.users',
    p_target::text,
    jsonb_build_object('email', p_old_email),
    jsonb_build_object('email', p_new_email),
    jsonb_strip_nulls(
      coalesce(p_meta, '{}'::jsonb)
      || jsonb_build_object(
           'actor_email', v_email,
           'target_email', p_old_email,
           'reason', left(btrim(coalesce(p_reason, '')), 300),
           'request_id', p_request_id,
           'txid', txid_current()
         )
    )
  );
END;
$function$;

-- Políticas que comparan el rol con el literal 'admin' (no pasan por is_admin()). Medido en la base de pruebas
-- (2026-11-27): solo "wtgmFile admin all" (tabla public."wtgmFile"), con ARRAY['admin','dev']; en producción, según
-- prod_baseline, es `= 'admin'`. Se reescribe sobre la definición VIVA de cada entorno (admin → management), así cada
-- uno conserva exactamente su comportamiento actual. Las políticas de storage.objects del bucket wtgmFile que traen
-- las migraciones (rol 'admin') no existen en la base de pruebas, donde manda storage_staff_all (is_staff, que ya
-- incluye management): si en algún entorno existen, también se reescriben.
DO $$
DECLARE
  pol record;
BEGIN
  FOR pol IN
    SELECT schemaname, tablename, policyname, qual, with_check
    FROM pg_policies
    WHERE ((schemaname = 'public' AND tablename = 'wtgmFile' AND policyname = 'wtgmFile admin all')
        OR (schemaname = 'storage' AND tablename = 'objects'
            AND policyname IN ('wtgmFile admin select', 'wtgmFile admin insert',
                               'wtgmFile admin update', 'wtgmFile admin delete')))
  LOOP
    EXECUTE format(
      'ALTER POLICY %I ON %I.%I %s %s',
      pol.policyname, pol.schemaname, pol.tablename,
      CASE WHEN pol.qual IS NOT NULL
           THEN 'USING (' || replace(pol.qual, '''admin''', '''management''') || ')' ELSE '' END,
      CASE WHEN pol.with_check IS NOT NULL
           THEN 'WITH CHECK (' || replace(pol.with_check, '''admin''', '''management''') || ')' ELSE '' END
    );
  END LOOP;
END
$$;

-- ============================== 5) update_user_role atómica (rol + sub-rol) ==============================
-- Una sola función: la firma de 2 parámetros se elimina para que PostgREST no vea dos sobrecargas. Las llamadas
-- con (target_user_id, new_role) siguen funcionando porque new_sub_role tiene DEFAULT NULL.
-- Reglas heredadas de 20261125220000 (management actúa como el admin de entonces):
--   * el actor es management o dev activo (o el Master Dev)
--   * solo el Master Dev asigna 'dev'; nadie toca la fila del Master; nadie cambia su propio rol
--   * un no-dev no toca cuentas dev
-- Nuevo:
--   * 'management' exige new_sub_role válido; cualquier otro rol exige new_sub_role NULL
--   * el cambio de rol y de sub-rol ocurre en el mismo UPDATE, así el CHECK nunca ve un estado intermedio
DROP FUNCTION IF EXISTS public.update_user_role(uuid, text);

CREATE OR REPLACE FUNCTION public.update_user_role(
  target_user_id uuid,
  new_role text,
  new_sub_role text DEFAULT NULL
)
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
    RAISE EXCEPTION 'Access denied: only active management or dev users can update roles'
      USING ERRCODE = '42501';
  END IF;

  IF new_role IS NULL OR new_role NOT IN ('dev', 'management', 'technician', 'client') THEN
    RAISE EXCEPTION 'Invalid role: %', new_role USING ERRCODE = '22023';
  END IF;

  IF new_role = 'management' THEN
    IF new_sub_role IS NULL OR new_sub_role NOT IN ('administrative', 'hr', 'quality') THEN
      RAISE EXCEPTION 'El rol management requiere un sub_role valido (administrative, hr o quality)'
        USING ERRCODE = '22023';
    END IF;
  ELSIF new_sub_role IS NOT NULL THEN
    RAISE EXCEPTION 'Solo el rol management lleva sub_role' USING ERRCODE = '22023';
  END IF;

  IF new_role = 'dev' AND NOT caller_is_master THEN
    RAISE EXCEPTION 'Solo % puede asignar el rol dev', master_email USING ERRCODE = '42501';
  END IF;

  -- DECISIÓN (aprobada): solo un dev decide quién es 'management' y qué sub-rol (qué registros) tiene. Evita que un
  -- sub-rol cree a otro con más registros. management sigue cambiando client <-> technician como el admin de antes.
  IF new_role = 'management' AND NOT (caller_is_master OR caller_is_dev) THEN
    RAISE EXCEPTION 'Solo un dev puede asignar management o cambiar su sub_role' USING ERRCODE = '42501';
  END IF;

  SELECT lower(email), role::text INTO target_email, target_role
  FROM public.user_profiles
  WHERE id = target_user_id;

  IF target_email = master_email AND NOT caller_is_master THEN
    RAISE EXCEPTION 'El rol de % esta protegido', master_email USING ERRCODE = '42501';
  END IF;

  IF NOT caller_is_master AND target_user_id = (SELECT auth.uid()) THEN
    RAISE EXCEPTION 'No puedes cambiar tu propio rol' USING ERRCODE = '42501';
  END IF;

  IF NOT caller_is_master AND NOT caller_is_dev AND target_role = 'dev' THEN
    RAISE EXCEPTION 'Solo un dev puede cambiar el rol de una cuenta dev' USING ERRCODE = '42501';
  END IF;

  -- Quitar o degradar a un management también cambia su sub-rol: solo dev.
  IF NOT caller_is_master AND NOT caller_is_dev AND target_role = 'management' THEN
    RAISE EXCEPTION 'Solo un dev puede cambiar el rol o sub_role de una cuenta management' USING ERRCODE = '42501';
  END IF;

  UPDATE public.user_profiles
  SET role = new_role::public.access_role_enum,
      sub_role = CASE WHEN new_role = 'management'
                      THEN new_sub_role::public.management_sub_role_enum
                      ELSE NULL END,
      updated_at = pg_catalog.now()
  WHERE id = target_user_id;

  RETURN FOUND;
END;
$function$;

-- ============================== 6) handle_new_user: nadie elige su rol al registrarse ==============================
-- HALLAZGO (medido 2026-11-27): la base de pruebas YA fuerza 'client' siempre (y prod_baseline también). Quien
-- seguía vulnerable era el repo: 20261019150000_esquema.sql define una versión que castea
-- raw_user_meta_data->>'role', es decir, un valor que el propio usuario controla al registrarse (enable_signup = true
-- en config.toml). Una base creada desde las migraciones permitiría auto-registrarse como dev/management.
-- Esta definición trae el repo de vuelta a lo que ya corre: el rol de un usuario nuevo NUNCA sale de la metadata.
-- Las invitaciones no se rompen: el usuario siempre entra como 'client' (con su full_name) y un dev le asigna
-- 'management' + sub_role (o el rol que toque) después con update_user_role. Por eso las invitaciones tampoco
-- necesitan llevar sub_role. (La nota de DOCUMENTACION_TECNICA.md sobre "rol de raw_user_meta_data" está obsoleta.)
CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  INSERT INTO public.user_profiles (id, email, full_name, role)
  VALUES (
    NEW.id,
    NEW.email,
    NEW.raw_user_meta_data->>'full_name',
    'client'::public.access_role_enum  -- OBLIGATORIO: forzado a 'client'; el rol lo asigna un dev
  );
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'Error creando user_profile para %: %', NEW.id, SQLERRM;
  RETURN NEW;
END;
$function$;

-- ============================== 7) Permisos ==============================
REVOKE ALL ON FUNCTION private.can_access_registry(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.can_access_registry(text) TO authenticated;
REVOKE ALL ON FUNCTION public.my_registry_access() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_registry_access() TO authenticated;
REVOKE ALL ON FUNCTION public.update_user_role(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_user_role(uuid, text, text) TO authenticated;
-- is_admin/is_staff/list_selectable_staff/admin_email_change_audit/check_project_write_permission conservan los
-- permisos que ya tenían (CREATE OR REPLACE no los modifica). get_current_user_role no cambia.

-- ============================== 8) Plantilla de RLS para tablas de registros (NO ejecutar) ==============================
-- Cada tabla de registro, al crearse, usa la función con su id. Lectura y escritura con la misma regla:
--   ALTER TABLE public.vehicles ENABLE ROW LEVEL SECURITY;
--   CREATE POLICY vehicles_all ON public.vehicles FOR ALL TO authenticated
--     USING ((SELECT private.can_access_registry('vehiculos')))
--     WITH CHECK ((SELECT private.can_access_registry('vehiculos')));
-- Ids: pe, fabricantes, componentes, cliente, materiales, rh, proyectos, servicios, vehiculos, procedimientos,
-- indicadores. Ojo con 'proyectos': los proyectos operativos ya existentes siguen con su RLS actual; este id es el
-- del registro administrativo.

-- ============================== 8b) Aserción: nada suelto con 'admin' ==============================
-- Si en algún entorno (p. ej. producción, que no pude inspeccionar) queda una política o función con el literal
-- 'admin', se aborta TODA la transacción antes de confirmar y se lista qué falta reescribir.
DO $$
DECLARE
  leftovers text;
BEGIN
  SELECT string_agg(x.what, E'\n')
  INTO leftovers
  FROM (
    SELECT 'politica ' || schemaname || '.' || tablename || ' :: ' || policyname AS what
    FROM pg_policies
    WHERE schemaname IN ('public', 'private', 'storage')
      AND (coalesce(qual, '') || ' ' || coalesce(with_check, '')) LIKE '%''admin''%'
    UNION ALL
    SELECT 'funcion ' || n.nspname || '.' || p.proname
    FROM pg_proc AS p JOIN pg_namespace AS n ON n.oid = p.pronamespace
    WHERE n.nspname IN ('public', 'private') AND p.prokind = 'f' AND p.prosrc LIKE '%''admin''%'
  ) AS x;

  IF leftovers IS NOT NULL THEN
    RAISE EXCEPTION E'Quedan referencias al rol admin:\n%', leftovers USING ERRCODE = '23514';
  END IF;
END
$$;

-- ============================== 9) Verificación manual (NO ejecutar) ==============================
-- SELECT sub_role, count(*) FROM private.sub_role_registry_access GROUP BY 1;  -- administrative 7, hr 3, quality 3
-- SELECT count(*) FROM private.admin_registries;                                -- 11
-- SELECT conname FROM pg_constraint WHERE conname = 'user_profiles_sub_role_chk';
-- SELECT proname, pronargs FROM pg_proc WHERE proname = 'update_user_role';     -- una sola fila, 3 args

