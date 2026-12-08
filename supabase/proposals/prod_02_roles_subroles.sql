-- prod_02 · BORRADOR (no aplicado) · nivelar PRODUCCIÓN (yhmhpxwnxcbpouyoxarr) con el modelo de roles de pruebas.
-- Requiere prod_01_role_enum.sql ya APLICADO y confirmado (ADD VALUE no se puede usar en su misma transacción).
--
-- Une, en UNA transacción y en el orden correcto para producción:
--   20261127181000_role_management_subroles.sql          (sub-roles, helpers, admin -> management, handle_new_user)
--   20261130120000_management_roles_no_deactivation.sql  (update_user_role final, guard sin is_active, REVOKE is_active)
-- Diferencias respecto a esas migraciones (solo por el estado de producción, medido 2026-12-02):
--   * La precondición «no hay admin» se sustituye por la reasignación de los 4 admin (decisión del usuario):
--       kevin.eduardo@bo.vindgroup.com.mx  -> management / administrative
--       jose.santiago@vindgroup.com.mx     -> technician
--       osmar.orozco@vindgroup.com.mx      -> technician
--       demo2@vindgroup.com                -> client   (decisión cerrada: nunca dev)
--     Se hace con el CHECK aún sin crear y desde SQL (auth.uid() nulo: el guard lo permite).
--   * update_user_role: se instala directamente la versión final; en producción no existe la intermedia.
--   * project_access.role: las 6 filas 'admin' de producción (medidas 2026-12-02) son TODAS del Master Dev
--     (enrique.hernandez@..., perfil dev); al alinearse con el perfil quedan con rol 'dev'. No cambia su acceso:
--     can_read_project/can_write_project lo dan por is_admin() (management o dev), no por project_access.role.
--     Único efecto: public.check_project_write_permission (que no usa ninguna política) ya no lo cuenta como escritor.
-- NO incluye registry_write_policies (182000): depende de tablas de Salvacon que producción aún no tiene.
--   Mientras tanto las escrituras de backoffice siguen con is_admin() (= management o dev).
-- La aserción final (8b) aborta TODA la transacción si queda algo con el literal 'admin'.

BEGIN;

-- ============================== 0) Tipo y columna de sub-rol ==============================
DO $$
BEGIN
  CREATE TYPE public.management_sub_role_enum AS ENUM ('administrative', 'hr', 'quality');
EXCEPTION WHEN duplicate_object THEN NULL;
END
$$;

ALTER TABLE public.user_profiles
  ADD COLUMN IF NOT EXISTS sub_role public.management_sub_role_enum;

-- ============================== 0b) Reasignar los 4 admin (antes del CHECK) ==============================
-- Si aparece un admin no contemplado, se aborta sin tocar nada.
DO $$
DECLARE
  extras text;
BEGIN
  SELECT string_agg(email, ', ') INTO extras
  FROM public.user_profiles
  WHERE role::text = 'admin'
    AND lower(email) NOT IN ('kevin.eduardo@bo.vindgroup.com.mx', 'jose.santiago@vindgroup.com.mx',
                             'osmar.orozco@vindgroup.com.mx', 'demo2@vindgroup.com');
  IF extras IS NOT NULL THEN
    RAISE EXCEPTION 'Hay admin no contemplados en la reasignacion: %', extras USING ERRCODE = '23514';
  END IF;
END
$$;

UPDATE public.user_profiles
SET role = 'management'::public.access_role_enum,
    sub_role = 'administrative'::public.management_sub_role_enum,
    updated_at = now()
WHERE lower(email) = 'kevin.eduardo@bo.vindgroup.com.mx' AND role::text = 'admin';

UPDATE public.user_profiles
SET role = 'technician'::public.access_role_enum, sub_role = NULL, updated_at = now()
WHERE lower(email) IN ('jose.santiago@vindgroup.com.mx', 'osmar.orozco@vindgroup.com.mx')
  AND role::text = 'admin';

UPDATE public.user_profiles
SET role = 'client'::public.access_role_enum, sub_role = NULL, updated_at = now()
WHERE lower(email) = 'demo2@vindgroup.com' AND role::text = 'admin';

-- project_access.role copia el rol del perfil: mismo rol que el perfil; sin perfil, management.
UPDATE public.project_access AS pa
SET role = up.role
FROM public.user_profiles AS up
WHERE pa.user_id = up.id AND pa.role::text = 'admin';

UPDATE public.project_access SET role = 'management' WHERE role::text = 'admin';

-- Precondición real: ya no puede quedar ningún admin.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.user_profiles WHERE role::text = 'admin') THEN
    RAISE EXCEPTION 'Siguen existiendo usuarios admin' USING ERRCODE = '23514';
  END IF;
END
$$;

-- ============================== 1) CHECK de coherencia rol / sub-rol ==============================
-- management <=> sub_role presente.
ALTER TABLE public.user_profiles DROP CONSTRAINT IF EXISTS user_profiles_sub_role_chk;
ALTER TABLE public.user_profiles
  ADD CONSTRAINT user_profiles_sub_role_chk
  CHECK ((coalesce(role::text, '') = 'management') = (sub_role IS NOT NULL));

-- ============================== 2) Catálogo y matriz ==============================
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

-- Políticas con el literal 'admin' (producción: wtgmFile admin all + 4 de storage.objects del bucket wtgmFile).
-- Se reescriben sobre la definición viva: 'admin' -> 'management'.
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

-- ============================== 5) update_user_role FINAL ==============================
-- Una sola firma (3 parámetros, el 3.º con DEFAULT NULL): las llamadas con (target_user_id, new_role) siguen
-- resolviendo. Reglas: management o dev activo (o el Master) cambia roles; solo el Master asigna 'dev'; nadie cambia
-- su propio rol; la fila del Master está protegida; gerencia no toca cuentas dev; management exige sub_role válido
-- y el resto lo prohíbe (UPDATE atómico).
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

-- ============================== 5b) guard_user_profile_update: sin activar/desactivar ==============================
CREATE OR REPLACE FUNCTION private.guard_user_profile_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE
  master_email     constant text := 'enrique.hernandez@bo.vindgroup.com.mx';
  v_uid            uuid := (SELECT auth.uid());
  caller_is_master boolean := (lower(coalesce((SELECT auth.jwt() ->> 'email'), '')) = 'enrique.hernandez@bo.vindgroup.com.mx');
  v_api            boolean := (current_user IN ('authenticated', 'anon'));
BEGIN
  -- (1) Protección del Master Dev.
  IF v_uid IS NOT NULL
     AND lower(coalesce(OLD.email, '')) = master_email
     AND NOT caller_is_master
  THEN
    RAISE EXCEPTION 'No tienes permisos para modificar el perfil del Master Dev'
      USING ERRCODE = '42501';
  END IF;

  -- (N) Activar/desactivar ya no existe para ningún rol. Solo service role / SQL (auth.uid() nulo).
  IF v_uid IS NOT NULL AND OLD.is_active IS DISTINCT FROM NEW.is_active THEN
    RAISE EXCEPTION 'Activar o desactivar cuentas no esta permitido'
      USING ERRCODE = '42501';
  END IF;

  -- (2) Escritura directa de un no-dev: solo campos no protegidos.
  IF v_uid IS NOT NULL
     AND v_api
     AND NOT (SELECT private.is_dev())
  THEN
    IF (to_jsonb(NEW) - ARRAY['full_name', 'email', 'avatar_url', 'updated_at']::text[])
       IS DISTINCT FROM
       (to_jsonb(OLD) - ARRAY['full_name', 'email', 'avatar_url', 'updated_at']::text[])
    THEN
      RAISE EXCEPTION 'Only active dev users may change protected profile fields'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

REVOKE UPDATE (is_active) ON public.user_profiles FROM authenticated;

-- ============================== 6) handle_new_user: el rol nunca sale de la metadata ==============================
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

-- ============================== 8b) Aserción: nada suelto con 'admin' ==============================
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

COMMIT;

-- ============================== Verificación posterior (NO ejecutar con el script) ==============================
-- SELECT role, sub_role, count(*) FROM public.user_profiles GROUP BY 1,2;  -- sin 'admin'; 1 management/administrative
-- SELECT sub_role, count(*) FROM private.sub_role_registry_access GROUP BY 1; -- administrative 7, hr 3, quality 3
-- SELECT count(*) FROM private.admin_registries;                              -- 11
-- SELECT proname, pronargs FROM pg_proc WHERE proname = 'update_user_role';   -- una fila, 3 args
-- SELECT count(*) FROM public.project_access WHERE role::text = 'admin';      -- 0
