-- per_09_plataforma_de_dron.sql  (APLICADO en avances-norm-db 2026-12-17; pruebas 18 a 54 en verde)
-- Paso 3 de §1.4, última parte: la plataforma de inspección con dron (proyectos de inspección, equipo, parques, pilotos,
-- instrumentos, imágenes y versiones de la app) deja de decidir con «cualquier gerencia o dev» (is_admin) y con el rol grueso
-- «técnico», y pasa a permisos.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Fuentes validadas: RN-INS-01 a 03 (validación 17-dic) y el Excel de permisos (Inspecciones · Consultar: cliente,
-- coordinador y planner de palas, supervisor, Dirección y TI; Inspecciones · Crear y editar: coordinador y planner de palas,
-- supervisor y TI).
--
-- Qué cambia:
--   • Ver todos los proyectos de inspección: el personal con «Inspecciones · Consultar» (antes, cualquier gerencia o dev).
--     El cliente, aunque tiene ese permiso, sigue viendo solo los asignados (RN-INS-01).
--   • Escribir: «Inspecciones · Crear y editar» en todos; el personal asignado al proyecto, en los suyos (antes solo si su rol
--     grueso era técnico). El cliente asignado solo lee.
--   • Crear y borrar proyectos, administrar su equipo, parques, pilotos e instrumentos: «Inspecciones · Crear y editar».
--   • Imágenes: quien lee el proyecto (sin «cualquier gerencia»).
--   • Versiones de la app (APK): quien configura la app de campo (repairs:configure: coordinador de palas y TI).
--   • El cliente ya ve la información de reparación liberada de sus proyectos desde per_07 (comentario a RN-INS-01).
--   • HSE, Calidad, RH, comercial, Gestor documental y Almacén dejan de ver todos los proyectos de inspección; ven los que
--     tienen asignados.
-- Con esto ninguna política ni función usa is_admin; private.is_admin() se retira en el paso 4.
--
-- Pruebas: docker/local-db/tests/54_per_09_plataforma_de_dron.sql

BEGIN;

-- 1) Funciones de lectura y escritura de la plataforma ----------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.can_read_project(p uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  -- per_09 (RN-INS-01): el personal con «Inspecciones · Consultar» ve todos; el resto (cliente incluido), los asignados
  SELECT ((SELECT private.is_staff()) AND (SELECT private.has_permission('inspections', 'read'))) OR EXISTS (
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
  SELECT p.id FROM public.projects AS p WHERE (SELECT private.is_staff()) AND (SELECT private.has_permission('inspections', 'read'))  -- per_09
  UNION
  SELECT pa.project_id FROM public.project_access AS pa
  WHERE pa.user_id = (SELECT auth.uid()) AND private.is_active_user(pa.user_id);
$function$;

CREATE OR REPLACE FUNCTION private.can_write_project(p uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  -- per_09 (RN-INS-01): «Inspecciones · Crear y editar» en todos; el personal asignado, en los suyos (el cliente asignado solo lee)
  SELECT (SELECT private.has_permission('inspections', 'write')) OR EXISTS (
    SELECT 1 FROM public.project_access AS pa
    JOIN public.staff_members AS sm ON sm.user_id = pa.user_id
    WHERE pa.project_id = p AND pa.user_id = (SELECT auth.uid())
      AND sm.is_active
  );
$function$;

CREATE OR REPLACE FUNCTION private.writable_project_ids()
 RETURNS SETOF uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT p.id FROM public.projects AS p WHERE (SELECT private.has_permission('inspections', 'write'))  -- per_09
  UNION
  SELECT pa.project_id FROM public.project_access AS pa
  JOIN public.staff_members AS sm ON sm.user_id = pa.user_id
  WHERE pa.user_id = (SELECT auth.uid()) AND sm.is_active;  -- per_09: personal asignado
$function$;

CREATE OR REPLACE FUNCTION private.can_read_image(obj text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  -- per_09: sin «cualquier gerencia»; quien lee el proyecto lee sus imágenes
  select exists (select 1 from public.captures c
               where c.storage_path = obj
                 and private.can_read_project(private.project_id_of_blade(c.blade_id)))
    or exists (select 1 from public.turbines t
               where t.id_image_path = obj and private.can_read_project(t.project_id));
$function$;

-- 2) Políticas --------------------------------------------------------------------------------------------------------
-- Proyectos de inspección: crear y borrar, «Inspecciones · Crear y editar» (coordinador y planner de palas, supervisor y TI)
ALTER POLICY "projects_insert" ON public."projects"
  WITH CHECK ((SELECT private.has_permission('inspections', 'write')));
ALTER POLICY "projects_delete" ON public."projects"
  USING ((SELECT private.has_permission('inspections', 'write')));

-- Equipo del proyecto (project_access): lo administra quien crea y edita inspecciones; cada quien ve sus accesos y el personal
-- con «Inspecciones · Consultar» ve todos (RN-INS-02)
ALTER POLICY "access_select" ON public."project_access"
  USING (user_id = (SELECT auth.uid()) OR ((SELECT private.is_staff()) AND (SELECT private.has_permission('inspections', 'read'))));
ALTER POLICY "access_admin_insert" ON public."project_access"
  WITH CHECK ((SELECT private.has_permission('inspections', 'write')));
ALTER POLICY "access_admin_update" ON public."project_access"
  USING ((SELECT private.has_permission('inspections', 'write')))
  WITH CHECK ((SELECT private.has_permission('inspections', 'write')));
ALTER POLICY "access_admin_delete" ON public."project_access"
  USING ((SELECT private.has_permission('inspections', 'write')));

-- Parques del proyecto, pilotos e instrumentos de vuelo
ALTER POLICY "pfarms_admin_write" ON public."project_farms"
  USING ((SELECT private.has_permission('inspections', 'write')))
  WITH CHECK ((SELECT private.has_permission('inspections', 'write')));
ALTER POLICY "pilots_admin_write" ON public."pilots"
  USING ((SELECT private.has_permission('inspections', 'write')))
  WITH CHECK ((SELECT private.has_permission('inspections', 'write')));
ALTER POLICY "instruments_admin_write" ON public."instruments"
  USING ((SELECT private.has_permission('inspections', 'write')))
  WITH CHECK ((SELECT private.has_permission('inspections', 'write')));

-- Versiones de la app (APK): las publica quien configura la app de campo (coordinador de palas y TI, per_06)
ALTER POLICY "releases_admin_write" ON public."app-releases"
  USING ((SELECT private.has_permission('repairs', 'configure')))
  WITH CHECK ((SELECT private.has_permission('repairs', 'configure')));

-- 3) Seguro -----------------------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM pg_policies WHERE coalesce(qual, '') || coalesce(with_check, '') ~ 'is_admin\('),
         'per_09: quedó una política con is_admin';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                     WHERE n.nspname IN ('public', 'private') AND p.proname <> 'is_admin' AND p.prosrc ~ 'is_admin\('),
         'per_09: quedó una función con is_admin';
END $$;

COMMIT;

-- Reversa (solo Docker): volver a poner private.is_admin() y el rol 'technician' en las 5 funciones (definiciones previas en
-- el respaldo de normalización) y en las 10 políticas.
