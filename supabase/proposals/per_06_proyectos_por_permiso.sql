-- per_06_proyectos_por_permiso.sql  (APLICADO en avances-norm-db 2026-12-16; pruebas 18 a 49 en verde)
-- Paso 3 de §1.4, parte C (docs/REGLAS_DE_NEGOCIO.md): las 54 políticas que usaban el registro «proyectos» (96 usos, 45
-- tablas: administración de proyectos y la app de campo) dejan la matriz de sub-roles y pasan a permisos. Con esto ninguna
-- política usa ya la matriz de sub-roles (se retira en el paso 4). Cierra la brecha B1.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Decisiones del usuario (16-dic-2026):
--   C1 Administración de proyectos ............ projects:write (TI, planners, supervisor, comercial; Excel validado)
--   C2 Catálogos de la app de campo ............ repairs:configure (nueva) → coordinador de palas (y su auxiliar, mismo rol) y TI
--   C3 Datos de reparación ..................... repair_reviews:approve → quien revisa reparaciones (Master Dev, planner palas,
--                                                coordinador de palas, Calidad)
--   C4 Reportes diarios ........................ field_reports:write (nueva) → planners y TI
--   C5 Consumos de material de la app .......... warehouse:correct_consumption (nueva) → almacén, coordinador de palas y TI
--   C6 Requisiciones de ODOO e informes ........ projects:write
--   y el registro «Proyectos» del Centro Administrativo → projects:write.
--
-- Cómo: ALTER POLICY en su lugar. En cada política solo cambia la llamada can_access_registry('proyectos') por el permiso de
-- su grupo; lo demás de la política (lo que escribe la app por equipo: is_team_member, is_report_member,
-- is_project_team_member, is_damage_member; el acceso propio de almacén y calidad) queda igual. Las sentencias se generaron
-- del texto actual de cada política.
--
-- Quién deja de corregir desde la oficina: gestor documental, HSE, auxiliar de seguridad, almacén (salvo consumos) y dirección
-- en todo; el coordinador de palas en la administración de proyectos; el supervisor en datos de reparación; comercial y
-- supervisor en reportes diarios. Calidad GANA la corrección de datos de reparación (su sub-rol no tenía «proyectos»).
-- La lectura no cambia en esta parte (parte E).
--
-- Pruebas: docker/local-db/tests/49_per_06_proyectos_por_permiso.sql (y la 47, cuyo «proyectos» ahora sale del permiso)

BEGIN;

-- 1) Acciones nuevas y quién las tiene -----------------------------------------------------------------------------------
INSERT INTO public.module_actions (module_code, action, description) VALUES
  ('repairs',       'configure',           'Configurar la app de campo (tipos de daño, procesos, parámetros…)'),
  ('field_reports', 'write',               'Corregir reportes de campo'),
  ('warehouse',     'correct_consumption', 'Corregir consumos de material de campo');
INSERT INTO public.role_permissions (role_key, module_code, action) VALUES
  ('coord_palas',   'repairs',       'configure'), ('ti_lead', 'repairs', 'configure'), ('ti_dev', 'repairs', 'configure'),
  ('planner_palas', 'field_reports', 'write'), ('planner_mtto', 'field_reports', 'write'),
  ('ti_lead',       'field_reports', 'write'), ('ti_dev', 'field_reports', 'write'),
  ('almacen',       'warehouse',     'correct_consumption'), ('coord_palas', 'warehouse', 'correct_consumption'),
  ('ti_lead',       'warehouse',     'correct_consumption'), ('ti_dev', 'warehouse', 'correct_consumption');

-- 2) El registro «Proyectos» del Centro Administrativo, por permiso ---------------------------------------------------------
INSERT INTO private.registry_write_permissions (registry_id, module_code, action) VALUES ('proyectos', 'projects', 'write');

-- 3) Las 54 políticas, por grupo --------------------------------------------------------------------------------------------
-- C1 Administración de proyectos → Proyectos · Crear y editar
ALTER POLICY "projects_backoffice_admin_write" ON public.projects_backoffice
  USING (( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission));
ALTER POLICY "project_teams_admin_write" ON public.project_teams
  USING (( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission));
ALTER POLICY "project_technicians_admin_write" ON public.project_technicians
  USING (( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission));
ALTER POLICY "project_turbines_admin_write" ON public.project_turbines
  USING (( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission));
ALTER POLICY "project_wind_farms_admin_write" ON public.project_wind_farms
  USING (( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission));
ALTER POLICY "project_non_working_days_write" ON public.project_non_working_days
  USING (( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission));
ALTER POLICY "project_role_events_admin_write" ON public.project_role_events
  USING (( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission));
ALTER POLICY "project_role_event_members_admin_write" ON public.project_role_event_members
  USING (( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission));

-- C2 Catálogos de la app de campo → Informes de reparación · Configurar la app (coordinador de palas y TI)
ALTER POLICY "repair_damage_types_admin_write" ON public.repair_damage_types
  USING (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission));
ALTER POLICY "repair_damage_type_aliases_admin_write" ON public.repair_damage_type_aliases
  USING (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission));
ALTER POLICY "repair_locations_admin_write" ON public.repair_locations
  USING (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission));
ALTER POLICY "repair_parameters_admin_write" ON public.repair_parameters
  USING (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission));
ALTER POLICY "repair_photo_types_admin_write" ON public.repair_photo_types
  USING (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission));
ALTER POLICY "repair_processes_admin_write" ON public.repair_processes
  USING (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission));
ALTER POLICY "repair_process_parameters_admin_write" ON public.repair_process_parameters
  USING (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission));
ALTER POLICY "repair_process_material_roles_admin_write" ON public.repair_process_material_roles
  USING (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission));
ALTER POLICY "material_roles_admin_write" ON public.material_roles
  USING (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission));
ALTER POLICY "access_methods_admin_write" ON public.access_methods
  USING (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repairs'::text, 'configure'::text) AS has_permission));

-- C3 Datos de reparación → Revisión de reparaciones · Aprobar (quien revisa reparaciones)
ALTER POLICY "repair_damages_admin_write" ON public.repair_damages
  USING (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission));
ALTER POLICY "repair_damage_photos_admin_write" ON public.repair_damage_photos
  USING (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission));
ALTER POLICY "repair_damage_sections_admin_write" ON public.repair_damage_sections
  USING (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission));
ALTER POLICY "repair_damage_signoffs_admin_write" ON public.repair_damage_signoffs
  USING (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission));
ALTER POLICY "repair_blade_photos_admin_write" ON public.repair_blade_photos
  USING (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission));
ALTER POLICY "repair_photos_admin_write" ON public.repair_photos
  USING (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission));
ALTER POLICY "repair_process_runs_admin_write" ON public.repair_process_runs
  USING (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission));
ALTER POLICY "repair_process_run_materials_admin_write" ON public.repair_process_run_materials
  USING (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission));
ALTER POLICY "repair_process_run_material_lots_admin_write" ON public.repair_process_run_material_lots
  USING (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission));
ALTER POLICY "repair_process_run_measurements_admin_write" ON public.repair_process_run_measurements
  USING (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission));
ALTER POLICY "repair_process_run_sides_admin_write" ON public.repair_process_run_sides
  USING (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission));
ALTER POLICY "repair_material_usage_admin_write" ON public.repair_material_usage
  USING (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission));
ALTER POLICY "repair_material_usage_lots_admin_write" ON public.repair_material_usage_lots
  USING (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission));
ALTER POLICY "material_usage_merge_log_admin_write" ON public.material_usage_merge_log
  USING (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission))
  WITH CHECK (( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission));
ALTER POLICY "photos_insert" ON public.photos
  WITH CHECK ((private.is_project_team_member(project_id) OR ( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission)));
ALTER POLICY "photos_update" ON public.photos
  USING ((private.is_project_team_member(project_id) OR ( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission)))
  WITH CHECK ((private.is_project_team_member(project_id) OR ( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission)));
ALTER POLICY "process_runs_insert" ON public.process_runs
  WITH CHECK ((private.is_damage_member(damage_id) OR ( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission)));
ALTER POLICY "process_runs_update" ON public.process_runs
  USING ((private.is_damage_member(damage_id) OR ( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission) OR ( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission)))
  WITH CHECK ((private.is_damage_member(damage_id) OR ( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission) OR ( SELECT private.has_permission('repair_reviews'::text, 'approve'::text) AS has_permission)));

-- C4 Reportes diarios → Reportes diarios · Corregir (planners y TI)
ALTER POLICY "daily_reports_insert" ON public.daily_reports
  WITH CHECK ((private.is_team_member(team_id) OR ( SELECT private.has_permission('field_reports'::text, 'write'::text) AS has_permission)));
ALTER POLICY "daily_reports_update" ON public.daily_reports
  USING ((private.is_team_member(team_id) OR ( SELECT private.has_permission('field_reports'::text, 'write'::text) AS has_permission)))
  WITH CHECK ((private.is_team_member(team_id) OR ( SELECT private.has_permission('field_reports'::text, 'write'::text) AS has_permission)));
ALTER POLICY "daily_report_crew_insert" ON public.daily_report_crew
  WITH CHECK ((private.is_report_member(report_id) OR ( SELECT private.has_permission('field_reports'::text, 'write'::text) AS has_permission)));
ALTER POLICY "daily_report_crew_update" ON public.daily_report_crew
  USING ((private.is_report_member(report_id) OR ( SELECT private.has_permission('field_reports'::text, 'write'::text) AS has_permission)))
  WITH CHECK ((private.is_report_member(report_id) OR ( SELECT private.has_permission('field_reports'::text, 'write'::text) AS has_permission)));
ALTER POLICY "daily_report_milestones_insert" ON public.daily_report_milestones
  WITH CHECK ((private.is_report_member(report_id) OR ( SELECT private.has_permission('field_reports'::text, 'write'::text) AS has_permission)));
ALTER POLICY "daily_report_milestones_update" ON public.daily_report_milestones
  USING ((private.is_report_member(report_id) OR ( SELECT private.has_permission('field_reports'::text, 'write'::text) AS has_permission)))
  WITH CHECK ((private.is_report_member(report_id) OR ( SELECT private.has_permission('field_reports'::text, 'write'::text) AS has_permission)));
ALTER POLICY "daily_report_segments_insert" ON public.daily_report_segments
  WITH CHECK ((private.is_report_member(report_id) OR ( SELECT private.has_permission('field_reports'::text, 'write'::text) AS has_permission)));
ALTER POLICY "daily_report_segments_update" ON public.daily_report_segments
  USING ((private.is_report_member(report_id) OR ( SELECT private.has_permission('field_reports'::text, 'write'::text) AS has_permission)))
  WITH CHECK ((private.is_report_member(report_id) OR ( SELECT private.has_permission('field_reports'::text, 'write'::text) AS has_permission)));
ALTER POLICY "daily_report_time_totals_insert" ON public.daily_report_time_totals
  WITH CHECK ((private.is_report_member(report_id) OR ( SELECT private.has_permission('field_reports'::text, 'write'::text) AS has_permission)));
ALTER POLICY "daily_report_time_totals_update" ON public.daily_report_time_totals
  USING ((private.is_report_member(report_id) OR ( SELECT private.has_permission('field_reports'::text, 'write'::text) AS has_permission)))
  WITH CHECK ((private.is_report_member(report_id) OR ( SELECT private.has_permission('field_reports'::text, 'write'::text) AS has_permission)));
ALTER POLICY "report_signatures_insert" ON public.report_signatures
  WITH CHECK ((private.is_report_member(report_id) OR ( SELECT private.has_permission('field_reports'::text, 'write'::text) AS has_permission)));
ALTER POLICY "report_signatures_update" ON public.report_signatures
  USING ((private.is_report_member(report_id) OR ( SELECT private.has_permission('field_reports'::text, 'write'::text) AS has_permission)))
  WITH CHECK ((private.is_report_member(report_id) OR ( SELECT private.has_permission('field_reports'::text, 'write'::text) AS has_permission)));

-- C5 Consumos de material de la app → Almacén · Corregir consumos (almacén, coordinador de palas y TI)
ALTER POLICY "repair_material_consumptions_insert" ON public.repair_material_consumptions
  WITH CHECK ((private.is_project_team_member(project_id) OR ( SELECT private.has_permission('warehouse'::text, 'correct_consumption'::text) AS has_permission)));
ALTER POLICY "repair_material_consumptions_update" ON public.repair_material_consumptions
  USING ((private.is_project_team_member(project_id) OR ( SELECT private.has_permission('warehouse'::text, 'correct_consumption'::text) AS has_permission)))
  WITH CHECK ((private.is_project_team_member(project_id) OR ( SELECT private.has_permission('warehouse'::text, 'correct_consumption'::text) AS has_permission)));

-- C6 Requisiciones de ODOO (lectura y archivos) e informes de servicio → Proyectos · Crear y editar
ALTER POLICY "odoo_requisitions_select" ON public.odoo_requisitions
  USING ((( SELECT private.has_permission('warehouse'::text, 'read'::text) AS has_permission) OR ( SELECT private.can_register_requisition() AS can_register_requisition) OR ( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission)));
ALTER POLICY "stored_files_select_odoo_requisitions" ON public.stored_files
  USING (((bucket = 'odoo-requisitions'::text) AND (( SELECT private.has_permission('warehouse'::text, 'read'::text) AS has_permission) OR ( SELECT private.can_register_requisition() AS can_register_requisition) OR ( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission))));
ALTER POLICY "odoo_requisitions_files_select" ON storage.objects
  USING (((bucket_id = 'odoo-requisitions'::text) AND (( SELECT private.has_permission('warehouse'::text, 'read'::text) AS has_permission) OR ( SELECT private.can_register_requisition() AS can_register_requisition) OR ( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission))));
ALTER POLICY "service_reports_update" ON public.service_reports
  USING ((( SELECT private.has_permission('quality'::text, 'write'::text) AS has_permission) OR ( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission)))
  WITH CHECK ((( SELECT private.has_permission('quality'::text, 'write'::text) AS has_permission) OR ( SELECT private.has_permission('projects'::text, 'write'::text) AS has_permission)));

-- 3b) Funciones que usaban el registro «proyectos» por dentro ---------------------------------------------------------
-- can_author_report, can_read_report_of, can_request_replacement y guard_technician_access siguen llamando a
-- can_access_registry('proyectos'), que desde el paso 2 responde con projects:write (C1 y C6). La guarda de daños es C3:
CREATE OR REPLACE FUNCTION private.guard_app_damage_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
  -- per_06 (C3): corregir datos de reparación desde la oficina es de quien revisa reparaciones; la app solo finaliza
  IF current_user = 'authenticated' AND NOT (SELECT private.has_permission('repair_reviews', 'approve')) THEN
    IF NEW.status <> 'finalizado'
       OR (to_jsonb(NEW) - ARRAY['status', 'finalized_by', 'finalized_at', 'updated_at'])
          IS DISTINCT FROM (to_jsonb(OLD) - ARRAY['status', 'finalized_by', 'finalized_at', 'updated_at']) THEN
      RAISE EXCEPTION 'Desde la app solo se marca el daño como finalizado' USING ERRCODE = '42501';
    END IF;
  END IF;
  RETURN NEW;
END $function$;


-- 4) Seguro: ninguna política usa ya el registro «proyectos» ni la matriz de sub-roles -----------------------------------------
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM pg_policies WHERE coalesce(qual, '') || coalesce(with_check, '') ~ 'can_access_registry\(''proyectos'''),
         'per_06: quedó una política con el registro proyectos';
  ASSERT NOT EXISTS (SELECT 1 FROM private.admin_registries r
                      WHERE NOT EXISTS (SELECT 1 FROM private.registry_write_permissions w WHERE w.registry_id = r.registry_id)),
         'per_06: quedó un registro sin permiso (seguiría con la matriz de sub-roles)';
  ASSERT (SELECT prosrc FROM pg_proc WHERE oid = 'private.guard_app_damage_update()'::regprocedure) ~ 'repair_reviews',
         'per_06: la guarda de daños no pide revisar reparaciones';
END $$;

COMMIT;

-- Reversa (solo Docker): volver a poner can_access_registry('proyectos') en las 54 políticas (mismas sentencias con el
-- reemplazo al revés), borrar la fila 'proyectos' de private.registry_write_permissions y las 3 acciones nuevas.
