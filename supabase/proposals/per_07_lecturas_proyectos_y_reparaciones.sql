-- per_07_lecturas_proyectos_y_reparaciones.sql  (APLICADO en avances-norm-db 2026-12-16; pruebas 18 a 50 en verde)
-- Paso 3 de §1.4, parte E (E1 y E2): quién LEE proyectos y datos de reparación. Cierra la brecha B3 en esas 35 tablas: hoy
-- cualquier persona del personal las lee todas (is_staff) o cualquier gerencia (is_admin).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Fuentes (todas validadas): Excel de permisos (16-dic), RN-PER-06 y RN-PRY-05 (alcance), RN-PER-03 (reparaciones a roles
-- afines; HSE solo lo liberado), RN-INS-01 (el cliente ve la información de reparación), mockups aprobados (supervisor = Palas),
-- RN-APP-05 (la app baja solo los proyectos del técnico) y la pregunta 8 de la app (reabre el coordinador de palas).
--
-- E1 Proyectos y su alcance (RN-PER-06), private.visible_project_ids():
--   • Con «Proyectos · Consultar»: todos, salvo los roles con regla de alcance en private.role_project_scopes:
--       técnico y auxiliar → solo los de su equipo · planner de palas y supervisor → línea PALAS ·
--       planner de mantenimiento → línea MANTENIMIENTO.  (Cambiar el alcance de un rol es un cambio de datos.)
--   • Además, siempre: los proyectos donde la persona es planner, supervisor o coordinador, y los de su equipo.
--   • Reportes diarios: «Reportes diarios · Consultar» dentro del alcance, más el equipo (la app).
-- E2 Datos de reparación (RN-PER-03), private.visible_damage_ids():
--   • Quien captura o revisa reparaciones (repairs:capture, repair_reviews:approve): todo lo de sus proyectos visibles.
--   • «Consultar lo publicado» (cliente y, desde aquí, HSE y auxiliar de seguridad): solo lo LIBERADO de sus proyectos.
--     Liberado = el informe del daño está ACEPTADO por Calidad; en lo histórico (Clever/Salvacon), daño finalizado con la
--     firma de Calidad.
--   • El equipo del proyecto (la app) siempre.
--   • No leen reparaciones: planner de mantenimiento, supervisor, comercial, gestor documental, almacén, RH ni dirección.
-- Avance (RN-PRY-07): public.project_repair_progress() da solo los conteos (terminados y total) de los proyectos visibles, sin
-- exponer los daños; así el avance sigue para quien no lee reparaciones.
-- Reabrir un daño finalizado: acción nueva repair_reviews:reopen (coordinador de palas y TI).
-- Escrituras «para todo» (FOR ALL, 22 políticas de proyectos y reparaciones): en PostgreSQL también dan lectura, así que piden el
-- mismo alcance que la lectura de su tabla (quien escribe solo ve y edita lo de su alcance; dar de alta sigue igual).
-- Reemplazos de personal: la guarda primero revisa quién los pide y después valida los datos (que ya se leen por alcance).
--
-- Pruebas: docker/local-db/tests/50_per_07_lecturas_proyectos_y_reparaciones.sql

BEGIN;

-- 1) Permisos que salen de lo validado ----------------------------------------------------------------------------------
INSERT INTO public.module_actions (module_code, action, description) VALUES ('repair_reviews', 'reopen', 'Reabrir un daño finalizado');
INSERT INTO public.role_permissions (role_key, module_code, action) VALUES
  ('coord_palas', 'repair_reviews', 'reopen'), ('ti_lead', 'repair_reviews', 'reopen'), ('ti_dev', 'repair_reviews', 'reopen'),
  ('hse',         'repair_reviews', 'read_published'),   -- RN-PER-03: HSE ve lo liberado
  ('hse_aux',     'repair_reviews', 'read_published');

-- 2) Alcance por rol (RN-PER-06): dato, no código ---------------------------------------------------------------------------
CREATE TABLE private.role_project_scopes (
  role_key text PRIMARY KEY REFERENCES public.role_keys (key) ON UPDATE CASCADE,
  scope text NOT NULL CHECK (scope IN ('equipo', 'linea')),
  service_line text CHECK (service_line IN ('PALAS', 'MANTENIMIENTO')),
  CHECK ((scope = 'linea') = (service_line IS NOT NULL))
);
COMMENT ON TABLE private.role_project_scopes IS
  'Alcance de proyectos por rol (RN-PER-06). Sin fila: el rol ve todos los proyectos que su permiso abre';
REVOKE ALL ON private.role_project_scopes FROM PUBLIC, anon, authenticated;
INSERT INTO private.role_project_scopes (role_key, scope, service_line) VALUES
  ('repairer', 'equipo', NULL), ('auxiliar', 'equipo', NULL),
  ('planner_palas', 'linea', 'PALAS'), ('supervisor', 'linea', 'PALAS'),   -- supervisor = Palas (mockups aprobados)
  ('planner_mtto', 'linea', 'MANTENIMIENTO');

-- 3) Qué ve cada quien (cada función se calcula una vez por consulta) ---------------------------------------------------------
CREATE FUNCTION private.visible_project_ids() RETURNS SETOF uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  WITH yo AS (
    SELECT (SELECT auth.uid()) AS uid, (SELECT private.my_collaborator_id()) AS colab,
           (SELECT private.has_permission('projects', 'read')) AS lee
  ), todos AS (   -- algún rol de la cuenta sin regla de alcance
    SELECT EXISTS (SELECT 1 FROM public.user_roles ur, yo WHERE ur.user_id = yo.uid
                    AND NOT EXISTS (SELECT 1 FROM private.role_project_scopes s WHERE s.role_key = ur.role_key)) AS si
  ), lineas AS (
    SELECT s.service_line FROM public.user_roles ur JOIN private.role_project_scopes s ON s.role_key = ur.role_key, yo
     WHERE ur.user_id = yo.uid AND s.scope = 'linea'
  ), equipo AS (   -- mismo criterio que private.is_project_team_member
    SELECT pt.project_id FROM public.project_technicians pt JOIN public.collaborators c ON c.id = pt.collaborator_id, yo
     WHERE pt.team_id IS NOT NULL AND pt.is_active AND c.user_id = yo.uid
  )
  SELECT p.id FROM public.projects_backoffice p, yo, todos
   WHERE (yo.lee AND (todos.si OR p.service_line IN (SELECT service_line FROM lineas)))
      OR (yo.colab IS NOT NULL AND yo.colab IN (p.planner_id, p.supervisor_id, p.coordinator_id))
      OR p.id IN (SELECT project_id FROM equipo)
$$;

CREATE FUNCTION private.repair_released(p_damage uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.service_reports r JOIN public.service_report_versions v ON v.report_id = r.id
                  WHERE r.repair_damage_id = p_damage AND v.status = 'ACEPTADO')
      OR EXISTS (SELECT 1 FROM public.repair_damages d
                  WHERE d.id = p_damage AND d.status = 'finalizado'
                    AND EXISTS (SELECT 1 FROM public.repair_damage_signoffs s WHERE s.damage_id = d.id AND s.signer_role = 'calidad'))
$$;

CREATE FUNCTION private.visible_damage_ids() RETURNS SETOF uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  WITH yo AS (
    SELECT ((SELECT private.has_permission('repairs', 'capture')) OR (SELECT private.has_permission('repair_reviews', 'approve'))) AS afin,
           (SELECT private.has_permission('repair_reviews', 'read_published')) AS publicado
  ), proyectos AS (SELECT private.visible_project_ids() AS id)
  SELECT d.id FROM public.repair_damages d, yo
   WHERE private.is_project_team_member(d.project_id)
      OR (d.project_id IN (SELECT id FROM proyectos) AND (yo.afin OR (yo.publicado AND private.repair_released(d.id))))
      OR (yo.publicado AND private.is_project_client(d.project_id) AND private.repair_released(d.id))
$$;

CREATE FUNCTION private.repair_project_ids() RETURNS SETOF uuid   -- filas de reparación sin daño: solo quien captura o revisa
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT p FROM private.visible_project_ids() p
   WHERE (SELECT private.has_permission('repairs', 'capture')) OR (SELECT private.has_permission('repair_reviews', 'approve'))
$$;

CREATE FUNCTION private.visible_repair_run_ids() RETURNS SETOF uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT r.id FROM public.repair_process_runs r WHERE r.damage_id IN (SELECT private.visible_damage_ids())
$$;

CREATE FUNCTION private.visible_material_usage_ids() RETURNS SETOF uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT u.id FROM public.repair_material_usage u WHERE u.damage_id IN (SELECT private.visible_damage_ids())
$$;

CREATE FUNCTION private.visible_daily_report_ids() RETURNS SETOF uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT r.id FROM public.daily_reports r
   WHERE (SELECT private.has_permission('field_reports', 'read')) AND r.project_id IN (SELECT private.visible_project_ids())
$$;

REVOKE ALL ON FUNCTION private.visible_project_ids(), private.repair_released(uuid), private.visible_damage_ids(),
  private.repair_project_ids(), private.visible_repair_run_ids(), private.visible_material_usage_ids(),
  private.visible_daily_report_ids() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.visible_project_ids(), private.repair_released(uuid), private.visible_damage_ids(),
  private.repair_project_ids(), private.visible_repair_run_ids(), private.visible_material_usage_ids(),
  private.visible_daily_report_ids() TO authenticated;

-- Avance sin exponer los daños (RN-PRY-07): conteos de los proyectos que la persona ve
CREATE FUNCTION public.project_repair_progress(p_projects uuid[]) RETURNS TABLE (project_id uuid, done integer, total integer)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT d.project_id, (count(*) FILTER (WHERE d.status = 'finalizado'))::integer, count(*)::integer
    FROM public.repair_damages d
   WHERE d.project_id = ANY (p_projects) AND d.project_id IN (SELECT private.visible_project_ids())
   GROUP BY d.project_id
$$;
REVOKE ALL ON FUNCTION public.project_repair_progress(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.project_repair_progress(uuid[]) TO authenticated;

-- 4) E1: proyectos y lo que cuelga de ellos --------------------------------------------------------------------------------
ALTER POLICY "projects_backoffice_select" ON public.projects_backoffice USING (id IN (SELECT private.visible_project_ids()));
ALTER POLICY "project_teams_select" ON public.project_teams USING (project_id IN (SELECT private.visible_project_ids()));
ALTER POLICY "project_technicians_select" ON public.project_technicians USING (project_id IN (SELECT private.visible_project_ids()));
ALTER POLICY "project_turbines_select" ON public.project_turbines USING (project_id IN (SELECT private.visible_project_ids()));
ALTER POLICY "project_wind_farms_select" ON public.project_wind_farms USING (project_id IN (SELECT private.visible_project_ids()));
ALTER POLICY "project_non_working_days_select" ON public.project_non_working_days USING (project_id IN (SELECT private.visible_project_ids()));
ALTER POLICY "project_role_events_select" ON public.project_role_events USING (project_id IN (SELECT private.visible_project_ids()));
ALTER POLICY "planning_drafts_select" ON public.planning_drafts USING (project_id IN (SELECT private.visible_project_ids()));
ALTER POLICY "planning_versions_select" ON public.planning_versions USING (project_id IN (SELECT private.visible_project_ids()));
ALTER POLICY "weekly_report_signoffs_select" ON public.weekly_report_signoffs USING (project_id IN (SELECT private.visible_project_ids()) OR private.is_project_client(project_id));
ALTER POLICY "project_role_event_members_select" ON public.project_role_event_members USING (event_id IN (SELECT e.id FROM public.project_role_events e WHERE e.project_id IN (SELECT private.visible_project_ids())));
ALTER POLICY "team_weekly_notes_select" ON public.team_weekly_notes USING (team_id IN (SELECT t.id FROM public.project_teams t WHERE t.project_id IN (SELECT private.visible_project_ids())));
ALTER POLICY "daily_reports_select" ON public.daily_reports USING (private.is_team_member(team_id) OR id IN (SELECT private.visible_daily_report_ids()));
ALTER POLICY "daily_report_crew_select" ON public.daily_report_crew USING (private.is_report_member(report_id) OR report_id IN (SELECT private.visible_daily_report_ids()));
ALTER POLICY "daily_report_milestones_select" ON public.daily_report_milestones USING (private.is_report_member(report_id) OR report_id IN (SELECT private.visible_daily_report_ids()));
ALTER POLICY "daily_report_segments_select" ON public.daily_report_segments USING (private.is_report_member(report_id) OR report_id IN (SELECT private.visible_daily_report_ids()));
ALTER POLICY "daily_report_time_totals_select" ON public.daily_report_time_totals USING (private.is_report_member(report_id) OR report_id IN (SELECT private.visible_daily_report_ids()));
ALTER POLICY "report_signatures_select" ON public.report_signatures USING (private.is_report_member(report_id) OR report_id IN (SELECT private.visible_daily_report_ids()));

-- 5) E2: datos de reparación -----------------------------------------------------------------------------------------------
ALTER POLICY "repair_damages_select" ON public.repair_damages USING (id IN (SELECT private.visible_damage_ids()));
ALTER POLICY "repair_damage_photos_select" ON public.repair_damage_photos USING (damage_id IN (SELECT private.visible_damage_ids()));
ALTER POLICY "repair_damage_sections_select" ON public.repair_damage_sections USING (damage_id IN (SELECT private.visible_damage_ids()));
ALTER POLICY "repair_damage_signoffs_select" ON public.repair_damage_signoffs USING (damage_id IN (SELECT private.visible_damage_ids()));
ALTER POLICY "repair_process_runs_select" ON public.repair_process_runs USING (damage_id IN (SELECT private.visible_damage_ids()));
ALTER POLICY "repair_material_usage_select" ON public.repair_material_usage USING (damage_id IN (SELECT private.visible_damage_ids()));
ALTER POLICY "material_usage_merge_log_select" ON public.material_usage_merge_log USING (damage_id IN (SELECT private.visible_damage_ids()));
ALTER POLICY "repair_photos_select" ON public.repair_photos USING (damage_id IN (SELECT private.visible_damage_ids()) OR (damage_id IS NULL AND project_id IN (SELECT private.repair_project_ids())));
ALTER POLICY "repair_blade_photos_select" ON public.repair_blade_photos USING (damage_id IN (SELECT private.visible_damage_ids()) OR (damage_id IS NULL AND project_id IN (SELECT private.repair_project_ids())));
ALTER POLICY "repair_process_run_materials_select" ON public.repair_process_run_materials USING (run_id IN (SELECT private.visible_repair_run_ids()));
ALTER POLICY "repair_process_run_material_lots_select" ON public.repair_process_run_material_lots USING (run_id IN (SELECT private.visible_repair_run_ids()));
ALTER POLICY "repair_process_run_measurements_select" ON public.repair_process_run_measurements USING (run_id IN (SELECT private.visible_repair_run_ids()));
ALTER POLICY "repair_process_run_sides_select" ON public.repair_process_run_sides USING (run_id IN (SELECT private.visible_repair_run_ids()));
ALTER POLICY "repair_material_usage_lots_select" ON public.repair_material_usage_lots USING (usage_id IN (SELECT private.visible_material_usage_ids()));
ALTER POLICY "process_runs_select" ON public.process_runs USING (private.is_damage_member(damage_id) OR damage_id IN (SELECT private.visible_damage_ids()));
ALTER POLICY "photos_select" ON public.photos USING (private.is_project_team_member(project_id) OR (damage_id IS NOT NULL AND damage_id IN (SELECT private.visible_damage_ids())) OR (report_id IS NOT NULL AND report_id IN (SELECT private.visible_daily_report_ids())) OR (damage_id IS NULL AND report_id IS NULL AND project_id IN (SELECT private.repair_project_ids())));
ALTER POLICY "repair_material_consumptions_select" ON public.repair_material_consumptions USING (private.is_project_team_member(project_id) OR damage_id IN (SELECT private.visible_damage_ids()) OR ((SELECT private.has_permission('warehouse'::text, 'read'::text)) AND project_id IN (SELECT private.visible_project_ids())));

-- 5b) Escrituras «para todo» (FOR ALL): también dan lectura, así que piden el mismo alcance (WITH CHECK igual) --------
ALTER POLICY "projects_backoffice_admin_write" ON public.projects_backoffice
  USING ((SELECT private.has_permission('projects'::text, 'write'::text)) AND (id IN (SELECT private.visible_project_ids())));
ALTER POLICY "project_teams_admin_write" ON public.project_teams
  USING ((SELECT private.has_permission('projects'::text, 'write'::text)) AND (project_id IN (SELECT private.visible_project_ids())));
ALTER POLICY "project_technicians_admin_write" ON public.project_technicians
  USING ((SELECT private.has_permission('projects'::text, 'write'::text)) AND (project_id IN (SELECT private.visible_project_ids())));
ALTER POLICY "project_turbines_admin_write" ON public.project_turbines
  USING ((SELECT private.has_permission('projects'::text, 'write'::text)) AND (project_id IN (SELECT private.visible_project_ids())));
ALTER POLICY "project_wind_farms_admin_write" ON public.project_wind_farms
  USING ((SELECT private.has_permission('projects'::text, 'write'::text)) AND (project_id IN (SELECT private.visible_project_ids())));
ALTER POLICY "project_non_working_days_write" ON public.project_non_working_days
  USING ((SELECT private.has_permission('projects'::text, 'write'::text)) AND (project_id IN (SELECT private.visible_project_ids())));
ALTER POLICY "project_role_events_admin_write" ON public.project_role_events
  USING ((SELECT private.has_permission('projects'::text, 'write'::text)) AND (project_id IN (SELECT private.visible_project_ids())));
ALTER POLICY "project_role_event_members_admin_write" ON public.project_role_event_members
  USING ((SELECT private.has_permission('projects'::text, 'write'::text)) AND (event_id IN (SELECT e.id FROM public.project_role_events e WHERE e.project_id IN (SELECT private.visible_project_ids()))));
ALTER POLICY "repair_blade_photos_admin_write" ON public.repair_blade_photos
  USING ((SELECT private.has_permission('repair_reviews'::text, 'approve'::text)) AND (damage_id IN (SELECT private.visible_damage_ids()) OR (damage_id IS NULL AND project_id IN (SELECT private.repair_project_ids()))));
ALTER POLICY "repair_damage_photos_admin_write" ON public.repair_damage_photos
  USING ((SELECT private.has_permission('repair_reviews'::text, 'approve'::text)) AND (damage_id IN (SELECT private.visible_damage_ids())));
ALTER POLICY "repair_damage_sections_admin_write" ON public.repair_damage_sections
  USING ((SELECT private.has_permission('repair_reviews'::text, 'approve'::text)) AND (damage_id IN (SELECT private.visible_damage_ids())));
ALTER POLICY "repair_damage_signoffs_admin_write" ON public.repair_damage_signoffs
  USING ((SELECT private.has_permission('repair_reviews'::text, 'approve'::text)) AND (damage_id IN (SELECT private.visible_damage_ids())));
ALTER POLICY "repair_damages_admin_write" ON public.repair_damages
  USING ((SELECT private.has_permission('repair_reviews'::text, 'approve'::text)) AND (id IN (SELECT private.visible_damage_ids())));
ALTER POLICY "repair_material_usage_admin_write" ON public.repair_material_usage
  USING ((SELECT private.has_permission('repair_reviews'::text, 'approve'::text)) AND (damage_id IN (SELECT private.visible_damage_ids())));
ALTER POLICY "repair_material_usage_lots_admin_write" ON public.repair_material_usage_lots
  USING ((SELECT private.has_permission('repair_reviews'::text, 'approve'::text)) AND (usage_id IN (SELECT private.visible_material_usage_ids())));
ALTER POLICY "repair_photos_admin_write" ON public.repair_photos
  USING ((SELECT private.has_permission('repair_reviews'::text, 'approve'::text)) AND (damage_id IN (SELECT private.visible_damage_ids()) OR (damage_id IS NULL AND project_id IN (SELECT private.repair_project_ids()))));
ALTER POLICY "repair_process_run_material_lots_admin_write" ON public.repair_process_run_material_lots
  USING ((SELECT private.has_permission('repair_reviews'::text, 'approve'::text)) AND (run_id IN (SELECT private.visible_repair_run_ids())));
ALTER POLICY "repair_process_run_materials_admin_write" ON public.repair_process_run_materials
  USING ((SELECT private.has_permission('repair_reviews'::text, 'approve'::text)) AND (run_id IN (SELECT private.visible_repair_run_ids())));
ALTER POLICY "repair_process_run_measurements_admin_write" ON public.repair_process_run_measurements
  USING ((SELECT private.has_permission('repair_reviews'::text, 'approve'::text)) AND (run_id IN (SELECT private.visible_repair_run_ids())));
ALTER POLICY "repair_process_run_sides_admin_write" ON public.repair_process_run_sides
  USING ((SELECT private.has_permission('repair_reviews'::text, 'approve'::text)) AND (run_id IN (SELECT private.visible_repair_run_ids())));
ALTER POLICY "repair_process_runs_admin_write" ON public.repair_process_runs
  USING ((SELECT private.has_permission('repair_reviews'::text, 'approve'::text)) AND (damage_id IN (SELECT private.visible_damage_ids())));
ALTER POLICY "material_usage_merge_log_admin_write" ON public.material_usage_merge_log
  USING ((SELECT private.has_permission('repair_reviews'::text, 'approve'::text)) AND (damage_id IN (SELECT private.visible_damage_ids())));

-- 6) Reabrir un daño finalizado: solo el coordinador de palas (y TI) --------------------------------------------------
CREATE OR REPLACE FUNCTION private.guard_app_damage_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
  -- per_07 (app de campo, pregunta 8): un daño finalizado solo lo reabre el coordinador de palas (y TI)
  IF current_user = 'authenticated' AND OLD.status = 'finalizado' AND NEW.status IS DISTINCT FROM 'finalizado'
     AND NOT (SELECT private.has_permission('repair_reviews', 'reopen')) THEN
    RAISE EXCEPTION 'Un daño finalizado solo lo reabre el coordinador de palas' USING ERRCODE = '42501';
  END IF;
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

-- 6b) Reemplazos: primero quién los pide, después los datos (que ya se leen por alcance) ------------------------------
CREATE OR REPLACE FUNCTION private.guard_personnel_replacement()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;

  IF TG_OP = 'INSERT' THEN
    -- per_07: primero quién puede pedirlo (planners, supervisor; RN-HSE-03); los datos se validan después, ya dentro de su alcance
    IF NOT (SELECT private.can_request_replacement()) THEN
      RAISE EXCEPTION 'Solo planners y supervisor piden un reemplazo' USING ERRCODE = '42501';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.project_technicians pt WHERE pt.project_id = NEW.project_id
                      AND pt.collaborator_id = NEW.replaced_collaborator_id AND pt.is_active) THEN
      RAISE EXCEPTION 'Solo se reemplaza a un técnico activo del proyecto' USING ERRCODE = '23514';
    END IF;
    IF EXISTS (SELECT 1 FROM public.project_technicians pt WHERE pt.project_id = NEW.project_id
                  AND pt.collaborator_id = NEW.replacement_collaborator_id AND pt.is_active) THEN
      RAISE EXCEPTION 'El reemplazo ya está activo en el proyecto' USING ERRCODE = '23514';
    END IF;
    IF NEW.status <> 'SOLICITADO' OR num_nonnulls(NEW.authorized_by, NEW.authorized_at) > 0 THEN
      RAISE EXCEPTION 'Un reemplazo nace solicitado' USING ERRCODE = '23514';
    END IF;
    NEW.requested_by := (SELECT auth.uid());
    NEW.requested_at := now();
    NEW.docs_complete_at_request := (SELECT private.is_fit_for_project(NEW.replacement_collaborator_id, NEW.project_id));
    RETURN NEW;
  END IF;

  IF OLD.status <> 'SOLICITADO' THEN
    RAISE EXCEPTION 'Un reemplazo ya decidido no cambia' USING ERRCODE = '42501';
  END IF;
  IF NEW.status NOT IN ('AUTORIZADO', 'RECHAZADO')
     OR (to_jsonb(NEW) - ARRAY['status', 'authorized_by', 'authorized_at'])
        IS DISTINCT FROM (to_jsonb(OLD) - ARRAY['status', 'authorized_by', 'authorized_at']) THEN
    RAISE EXCEPTION 'De un reemplazo solo se decide si se autoriza o se rechaza' USING ERRCODE = '42501';
  END IF;
  IF NEW.status = 'AUTORIZADO' AND NOT (SELECT private.is_fit_for_project(NEW.replacement_collaborator_id, NEW.project_id)) THEN
    RAISE EXCEPTION 'Con documentos incompletos el reemplazo no se autoriza (RN-HSE-03)' USING ERRCODE = '23514';
  END IF;
  NEW.authorized_by := (SELECT auth.uid());
  NEW.authorized_at := now();
  RETURN NEW;
END $function$;

-- 7) Seguro: ninguna de estas tablas se lee ya con is_staff ni is_admin ------------------------------------------------
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND cmd = 'SELECT'
                       AND tablename IN ('projects_backoffice', 'project_teams', 'project_technicians', 'project_turbines', 'project_wind_farms', 'project_non_working_days', 'project_role_events', 'project_role_event_members', 'planning_drafts', 'planning_versions', 'team_weekly_notes', 'weekly_report_signoffs', 'daily_reports', 'daily_report_crew', 'daily_report_milestones', 'daily_report_segments', 'daily_report_time_totals', 'report_signatures', 'photos', 'process_runs', 'repair_material_consumptions', 'repair_damages', 'repair_damage_photos', 'repair_damage_sections', 'repair_damage_signoffs', 'repair_blade_photos', 'repair_photos', 'repair_process_runs', 'repair_process_run_materials', 'repair_process_run_material_lots', 'repair_process_run_measurements', 'repair_process_run_sides', 'repair_material_usage', 'repair_material_usage_lots', 'material_usage_merge_log')
                       AND qual ~ '(is_staff|is_admin)\('),
         'per_07: quedó una lectura con is_staff o is_admin';
END $$;

COMMIT;

-- Reversa (solo Docker): volver a poner las lecturas con private.is_staff() / is_admin() como estaban, borrar las funciones,
-- private.role_project_scopes, project_repair_progress, la acción reopen y los permisos agregados, y la guarda de per_06.
