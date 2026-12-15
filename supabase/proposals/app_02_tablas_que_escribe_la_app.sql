-- app_02_tablas_que_escribe_la_app.sql  (APLICADO en avances-norm-db el 2026-12-15; prueba 22 en verde)
-- Bloque 2 (App de campo), parte 2: las 9 tablas que escribe la app, tal cual el PDF «Tablas que usa la app de campo»
-- (decisión del 15-dic), y los permisos para que los técnicos escriban lo de su equipo. docs/MODELO_DATOS_PORTAL.md §6.8 y
-- §8; docs/REGLAS_DE_NEGOCIO.md §4.9 (RN-APP-01 a 10).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • 9 tablas: daily_reports, daily_report_crew, photos, daily_report_milestones, daily_report_segments,
--     daily_report_time_totals, report_signatures, process_runs y repair_material_consumptions. DDL generado del spec del
--     diagrama V5 (spec2sql.mjs app02), con los valores cerrados del PDF como CHECK.
--   • Permisos: el técnico activo de un equipo escribe lo de su equipo y de su proyecto; el portal escribe con el registro
--     «proyectos»; gerencia y dev leen todo. Los técnicos también pueden marcar un daño como finalizado.
--   • Reglas de los buckets field-photos y signatures (creados en base_02).
--   • No toca las tablas viejas de reparación (histórico): su migración va aparte.
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Los ids los genera el teléfono (UUID); las tablas no tienen DEFAULT para id. Todo envío es upsert por su llave.
--   D2 El proyecto que el PDF repite se queda, pero la base impide que se contradiga (FK compuestas): el equipo del reporte
--      es de ese proyecto, y el reporte o el daño de una foto, y el daño de un consumo, también.
--   D3 Escriben: los técnicos activos del equipo (project_technicians con equipo y collaborators.user_id = la cuenta) y,
--      desde el portal, quien tiene el registro «proyectos». Leen: gerencia y dev todo; el técnico solo lo de sus
--      equipos y proyectos (más cerrado que las tablas viejas, que lee todo el personal).
--   D4 Nada se borra desde la API (ningún rol tiene DELETE): el consumo se anula y la foto se reemplaza.
--   D5 Daño finalizado: el técnico ya no agrega ni cambia fotos, procesos ni consumos de ese daño. La app tiene que enviar
--      todo lo del daño antes de marcarlo finalizado.
--   D6 Procesos: solo quien tiene el permiso repair_reviews:approve (Calidad, coordinador y planner de palas, TI, como en
--      catalog.js) aprueba o rechaza; se sella quién y cuándo. Si la app reenvía un proceso, los campos de Calidad se
--      conservan. Un proceso aprobado ya no lo cambia la app.
--   D7 Daños: la app solo cambia el estado a «finalizado»; el resto del daño se edita desde el portal.
--   D8 Consumo anulado: queda quién y cuándo; no se reactiva ni se edita.
--   D9 Buckets: la ruta del archivo empieza con el id del proyecto ({project_id}/…); sube y lee el equipo del proyecto;
--      gerencia y dev leen todo. Si la app guarda la ruta con otro inicio, se ajusta la regla.
--   D10 Valores cerrados con CHECK según el PDF; los hitos se escriben INICIO_STANDBY, FIN_STANDBY, INICIO_COMIDA y
--       FIN_COMIDA (el PDF los abrevia «INICIO/FIN_…»). La unidad del consumo es una de las 7 de la app.
--   D11 Se crea private.has_permission(módulo, acción): lee user_roles + role_permissions (paso 2 del manejo de roles).
--
-- Pruebas: docker/local-db/tests/22_app_02_tablas_que_escribe_la_app.sql

BEGIN;

-- 0) Guardias y llaves que usan las FK compuestas ------------------------------------------------------------------------
DO $$
BEGIN
  IF to_regclass('public.service_profiles') IS NULL THEN RAISE EXCEPTION 'Falta app_01'; END IF;
  IF NOT EXISTS (SELECT 1 FROM storage.buckets WHERE id IN ('field-photos', 'signatures') HAVING count(*) = 2) THEN
    RAISE EXCEPTION 'Faltan los buckets de base_02';
  END IF;
END $$;

ALTER TABLE public.project_teams ADD CONSTRAINT project_teams_id_project_key UNIQUE (id, project_id);
ALTER TABLE public.repair_damages ADD CONSTRAINT repair_damages_id_project_key UNIQUE (id, project_id);

-- 1) Tablas (generadas de final_spec.mjs con spec2sql.mjs app02) ---------------------------------------------------------

CREATE TABLE public.daily_reports (
  id uuid PRIMARY KEY,
  project_id uuid NOT NULL REFERENCES public.projects_backoffice (id),
  team_id uuid NOT NULL REFERENCES public.project_teams (id),
  report_date date NOT NULL,
  flow text NOT NULL CHECK (flow IN ('MANTENIMIENTO', 'REPARACION_PALAS')),
  status text NOT NULL CHECK (status IN ('OPEN', 'CLOSED', 'INCOMPLETE')),
  planned_minutes integer NOT NULL CHECK (planned_minutes >= 0),
  technician_count smallint NOT NULL CHECK (technician_count >= 0),
  is_non_working_day boolean NOT NULL,
  opened_by uuid NOT NULL REFERENCES public.collaborators (id),
  opened_at timestamptz NOT NULL,
  closed_at timestamptz,
  closed_offline boolean NOT NULL DEFAULT false,
  device_id text,
  app_version text,
  UNIQUE (project_id, team_id, report_date),
  UNIQUE (id, project_id),
  FOREIGN KEY (team_id, project_id) REFERENCES public.project_teams (id, project_id)
);

CREATE TABLE public.daily_report_crew (
  report_id uuid NOT NULL REFERENCES public.daily_reports (id),
  collaborator_id uuid NOT NULL REFERENCES public.collaborators (id),
  day_role text NOT NULL CHECK (day_role IN ('PRINCIPAL', 'AYUDANTE', 'INTEGRANTE')),
  is_leader boolean NOT NULL,
  name_snapshot text NOT NULL,
  position_snapshot text NOT NULL,
  PRIMARY KEY (report_id, collaborator_id)
);

CREATE TABLE public.photos (
  id uuid PRIMARY KEY,
  context text NOT NULL CHECK (context IN ('DAILY_REPORT', 'REPAIR', 'HELPER_ASSIST')),
  project_id uuid NOT NULL REFERENCES public.projects_backoffice (id),
  report_id uuid REFERENCES public.daily_reports (id),
  turbine_id uuid REFERENCES public.wind_turbines (id),
  photo_kind text CHECK (photo_kind = 'HITO'),
  blade_position text CHECK (blade_position IN ('A', 'B', 'C')),
  damage_id uuid REFERENCES public.repair_damages (id),
  process_id smallint REFERENCES public.repair_processes (id),
  photo_type_id smallint REFERENCES public.repair_photo_types (id),
  taken_by uuid NOT NULL REFERENCES public.collaborators (id),
  taken_by_role text CHECK (taken_by_role IN ('PRINCIPAL', 'AYUDANTE')),
  captured_at timestamptz NOT NULL,
  capture_elapsed_ms bigint NOT NULL,
  capture_boot_count integer,
  gps_lat float8,
  gps_lon float8,
  gps_accuracy_m float8,
  storage_path text NOT NULL UNIQUE,
  sha256 text NOT NULL CHECK (sha256 ~ '^[0-9a-f]{64}$'),
  width_px integer NOT NULL CHECK (width_px > 0),
  height_px integer NOT NULL CHECK (height_px > 0),
  size_bytes bigint NOT NULL CHECK (size_bytes >= 0),
  watermark_applied boolean NOT NULL,
  watermark_text text NOT NULL,
  turbine_name_snapshot text,
  replaces_photo_id uuid REFERENCES public.photos (id),
  is_active boolean NOT NULL DEFAULT true,
  review_status text CHECK (review_status IN ('PENDING', 'APPROVED', 'REJECTED')),
  reviewed_by uuid REFERENCES public.collaborators (id),
  reviewed_at timestamptz,
  rejection_comment text,
  comment text,
  CHECK (context <> 'DAILY_REPORT' OR report_id IS NOT NULL),
  CHECK (context <> 'REPAIR' OR (damage_id IS NOT NULL AND process_id IS NOT NULL AND photo_type_id IS NOT NULL)),
  FOREIGN KEY (report_id, project_id) REFERENCES public.daily_reports (id, project_id),
  FOREIGN KEY (damage_id, project_id) REFERENCES public.repair_damages (id, project_id)
);

CREATE TABLE public.daily_report_milestones (
  id uuid PRIMARY KEY,
  report_id uuid NOT NULL REFERENCES public.daily_reports (id),
  seq integer NOT NULL,
  milestone text NOT NULL CHECK (milestone IN ('LLEGADA_PARQUE', 'LLEGADA_SUBESTACION', 'LLEGADA_TORRE', 'FIN_TRABAJO_WTG', 'REGRESO_SUBESTACION', 'SALIDA_PARQUE', 'INICIO_STANDBY', 'FIN_STANDBY', 'INICIO_COMIDA', 'FIN_COMIDA')),
  turbine_id uuid REFERENCES public.wind_turbines (id),
  photo_id uuid NOT NULL UNIQUE REFERENCES public.photos (id),
  occurred_at timestamptz NOT NULL,
  standby_reason text CHECK (standby_reason IN ('CLIMA', 'CLIENTE', 'MATERIAL', 'OTRO')),
  recorded_by uuid NOT NULL REFERENCES public.collaborators (id),
  counts_for_hours boolean NOT NULL,
  wtg_concluded boolean,
  UNIQUE (report_id, seq)
);

CREATE TABLE public.daily_report_segments (
  report_id uuid NOT NULL REFERENCES public.daily_reports (id),
  seq smallint NOT NULL,
  pdf_row integer NOT NULL,
  kind text NOT NULL CHECK (kind IN ('TRASLADO', 'TRABAJO', 'STANDBY', 'COMIDA')),
  detail text,
  activity_label text,
  turbine_id uuid REFERENCES public.wind_turbines (id),
  standby_reason text CHECK (standby_reason IN ('CLIMA', 'CLIENTE', 'MATERIAL', 'OTRO')),
  started_at timestamptz NOT NULL,
  ended_at timestamptz NOT NULL,
  minutes integer NOT NULL CHECK (minutes >= 0),
  bucket text NOT NULL CHECK (bucket IN ('ORDINARIA', 'HORAS_EXTRAS', 'STANDBY_FUERA_JORNADA', 'NO_COMPUTABLE')),
  PRIMARY KEY (report_id, seq),
  CHECK (ended_at >= started_at)
);

CREATE TABLE public.daily_report_time_totals (
  report_id uuid PRIMARY KEY REFERENCES public.daily_reports (id),
  base_minutes integer NOT NULL,
  travel_minutes integer NOT NULL,
  work_minutes integer NOT NULL,
  standby_minutes integer NOT NULL,
  overtime_minutes integer NOT NULL,
  offworkday_standby_minutes integer NOT NULL,
  non_computable_minutes integer NOT NULL,
  total_minutes integer NOT NULL,
  start_at timestamptz NOT NULL,
  ordinary_end_at timestamptz NOT NULL,
  end_at timestamptz NOT NULL,
  CHECK (least(base_minutes, travel_minutes, work_minutes, standby_minutes, overtime_minutes, offworkday_standby_minutes, non_computable_minutes, total_minutes) >= 0)
);

CREATE TABLE public.report_signatures (
  report_id uuid PRIMARY KEY REFERENCES public.daily_reports (id),
  signer_role text NOT NULL CHECK (signer_role IN ('TECNICO_LIDER', 'ENCARGADO_PARQUE')),
  signer_name text NOT NULL,
  signature_sha256 text NOT NULL CHECK (signature_sha256 ~ '^[0-9a-f]{64}$'),
  signature_path text NOT NULL,
  signed_at timestamptz NOT NULL,
  unsynced_items_count integer NOT NULL CHECK (unsynced_items_count >= 0)
);

CREATE TABLE public.process_runs (
  id uuid PRIMARY KEY,
  damage_id uuid NOT NULL REFERENCES public.repair_damages (id),
  process_id smallint NOT NULL REFERENCES public.repair_processes (id),
  collaborator_id uuid REFERENCES public.collaborators (id),
  status text NOT NULL CHECK (status IN ('BORRADOR', 'NO_REALIZADO', 'ENVIADO_A_CALIDAD', 'APROBADO', 'RECHAZADO')),
  params jsonb NOT NULL CHECK (jsonb_typeof(params) = 'object'),
  submitted_at timestamptz,
  attempt smallint NOT NULL DEFAULT 1 CHECK (attempt >= 1),
  quality_reviewed_by uuid REFERENCES public.staff_members (user_id) ON DELETE SET NULL,
  quality_reviewed_at timestamptz,
  quality_comment text,
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (damage_id, process_id)
);

CREATE TABLE public.repair_material_consumptions (
  id uuid PRIMARY KEY,
  project_id uuid NOT NULL REFERENCES public.projects_backoffice (id),
  turbine_id uuid NOT NULL REFERENCES public.wind_turbines (id),
  damage_id uuid NOT NULL REFERENCES public.repair_damages (id),
  material_id uuid NOT NULL REFERENCES public.materials (id),
  quantity numeric NOT NULL CHECK (quantity > 0),
  unit text NOT NULL CHECK (unit IN ('pza', 'm', 'kg', 'lts', 'galones', 'rollos', 'caja')),
  lot_serial text,
  comment text,
  photo_id uuid,
  photo_storage_path text,
  photo_captured_at timestamptz,
  recorded_by uuid NOT NULL REFERENCES public.collaborators (id),
  recorded_at timestamptz NOT NULL,
  voided boolean NOT NULL DEFAULT false,
  voided_at timestamptz,
  voided_by uuid REFERENCES public.collaborators (id),
  source text NOT NULL DEFAULT 'app' CHECK (source IN ('app', 'excel_almacen')),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (NOT voided OR voided_at IS NOT NULL),
  FOREIGN KEY (damage_id, project_id) REFERENCES public.repair_damages (id, project_id)
);


-- 2) Índices de las FK más consultadas ----------------------------------------------------------------------------------
CREATE INDEX daily_reports_team_id_idx ON public.daily_reports (team_id);
CREATE INDEX daily_reports_opened_by_idx ON public.daily_reports (opened_by);
CREATE INDEX daily_report_crew_collaborator_id_idx ON public.daily_report_crew (collaborator_id);
CREATE INDEX photos_project_id_idx ON public.photos (project_id);
CREATE INDEX photos_report_id_idx ON public.photos (report_id);
CREATE INDEX photos_damage_id_idx ON public.photos (damage_id);
CREATE INDEX photos_taken_by_idx ON public.photos (taken_by);
CREATE INDEX photos_replaces_photo_id_idx ON public.photos (replaces_photo_id);
CREATE INDEX daily_report_milestones_recorded_by_idx ON public.daily_report_milestones (recorded_by);
CREATE INDEX process_runs_collaborator_id_idx ON public.process_runs (collaborator_id);
CREATE INDEX repair_material_consumptions_project_id_idx ON public.repair_material_consumptions (project_id);
CREATE INDEX repair_material_consumptions_damage_id_idx ON public.repair_material_consumptions (damage_id);
CREATE INDEX repair_material_consumptions_material_id_idx ON public.repair_material_consumptions (material_id);
CREATE INDEX repair_material_consumptions_recorded_by_idx ON public.repair_material_consumptions (recorded_by);

-- 3) Funciones de pertenencia y permiso (D3, D11) ------------------------------------------------------------------------
CREATE FUNCTION private.my_collaborator_id() RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT c.id FROM public.collaborators c WHERE c.user_id = (SELECT auth.uid());
$$;

CREATE FUNCTION private.is_team_member(p_team uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.project_technicians pt JOIN public.collaborators c ON c.id = pt.collaborator_id
                  WHERE pt.team_id = p_team AND pt.is_active AND c.user_id = (SELECT auth.uid()));
$$;

CREATE FUNCTION private.is_project_team_member(p_project uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.project_technicians pt JOIN public.collaborators c ON c.id = pt.collaborator_id
                  WHERE pt.project_id = p_project AND pt.team_id IS NOT NULL AND pt.is_active AND c.user_id = (SELECT auth.uid()));
$$;

CREATE FUNCTION private.is_report_member(p_report uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.daily_reports r WHERE r.id = p_report AND private.is_team_member(r.team_id));
$$;

CREATE FUNCTION private.is_damage_member(p_damage uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.repair_damages d WHERE d.id = p_damage AND private.is_project_team_member(d.project_id));
$$;

CREATE FUNCTION private.has_permission(p_module text, p_action text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.user_roles ur JOIN public.role_permissions rp ON rp.role_key = ur.role_key
                  WHERE ur.user_id = (SELECT auth.uid()) AND rp.module_code = p_module AND rp.action = p_action);
$$;

-- Primer tramo de una ruta de Storage como uuid (nulo si no lo es)
CREATE FUNCTION private.try_uuid(p text) RETURNS uuid
LANGUAGE plpgsql IMMUTABLE SET search_path TO '' AS $$
BEGIN
  RETURN p::uuid;
EXCEPTION WHEN invalid_text_representation THEN
  RETURN NULL;
END $$;

REVOKE EXECUTE ON FUNCTION private.my_collaborator_id(), private.is_team_member(uuid), private.is_project_team_member(uuid),
  private.is_report_member(uuid), private.is_damage_member(uuid), private.has_permission(text, text), private.try_uuid(text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.my_collaborator_id(), private.is_team_member(uuid), private.is_project_team_member(uuid),
  private.is_report_member(uuid), private.is_damage_member(uuid), private.has_permission(text, text), private.try_uuid(text)
  TO authenticated;

-- 4) Guardas (D5 a D8). INVOKER a propósito: current_user es «authenticated» cuando llega por la API. ------------------
CREATE FUNCTION private.guard_finalized_damage_children() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF NEW.damage_id IS NOT NULL AND current_user = 'authenticated' AND NOT (SELECT private.is_admin())
     AND EXISTS (SELECT 1 FROM public.repair_damages d WHERE d.id = NEW.damage_id AND d.status = 'finalizado') THEN
    RAISE EXCEPTION 'El daño está finalizado y no admite cambios' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER photos_guard_finalized_damage BEFORE INSERT OR UPDATE ON public.photos
  FOR EACH ROW EXECUTE FUNCTION private.guard_finalized_damage_children();
CREATE TRIGGER process_runs_guard_finalized_damage BEFORE INSERT OR UPDATE ON public.process_runs
  FOR EACH ROW EXECUTE FUNCTION private.guard_finalized_damage_children();
CREATE TRIGGER repair_material_consumptions_guard_finalized_damage BEFORE INSERT OR UPDATE ON public.repair_material_consumptions
  FOR EACH ROW EXECUTE FUNCTION private.guard_finalized_damage_children();

CREATE FUNCTION private.guard_process_run_review() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  v_reviewer boolean := current_user <> 'authenticated' OR (SELECT private.has_permission('repair_reviews', 'approve'));
BEGIN
  IF NOT v_reviewer THEN
    IF TG_OP = 'UPDATE' AND OLD.status = 'APROBADO' THEN
      RAISE EXCEPTION 'El proceso ya está aprobado por Calidad' USING ERRCODE = '42501';
    END IF;
    IF NEW.status IN ('APROBADO', 'RECHAZADO') AND (TG_OP = 'INSERT' OR NEW.status IS DISTINCT FROM OLD.status) THEN
      RAISE EXCEPTION 'Solo Calidad aprueba o rechaza un proceso' USING ERRCODE = '42501';
    END IF;
    -- los campos de Calidad no los cambia la app: se conservan aunque los reenvíe
    IF TG_OP = 'UPDATE' THEN
      NEW.quality_reviewed_by := OLD.quality_reviewed_by;
      NEW.quality_reviewed_at := OLD.quality_reviewed_at;
      NEW.quality_comment := OLD.quality_comment;
    ELSE
      NEW.quality_reviewed_by := NULL;
      NEW.quality_reviewed_at := NULL;
      NEW.quality_comment := NULL;
    END IF;
  ELSIF NEW.status IN ('APROBADO', 'RECHAZADO') AND (TG_OP = 'INSERT' OR NEW.status IS DISTINCT FROM OLD.status) THEN
    NEW.quality_reviewed_by := coalesce(NEW.quality_reviewed_by,
                                        (SELECT s.user_id FROM public.staff_members s WHERE s.user_id = (SELECT auth.uid())));
    NEW.quality_reviewed_at := coalesce(NEW.quality_reviewed_at, now());
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER process_runs_guard_review BEFORE INSERT OR UPDATE ON public.process_runs
  FOR EACH ROW EXECUTE FUNCTION private.guard_process_run_review();

CREATE FUNCTION private.guard_app_damage_update() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user = 'authenticated' AND NOT (SELECT private.can_access_registry('proyectos')) THEN
    IF NEW.status <> 'finalizado'
       OR (to_jsonb(NEW) - ARRAY['status', 'finalized_by', 'finalized_at', 'updated_at'])
          IS DISTINCT FROM (to_jsonb(OLD) - ARRAY['status', 'finalized_by', 'finalized_at', 'updated_at']) THEN
      RAISE EXCEPTION 'Desde la app solo se marca el daño como finalizado' USING ERRCODE = '42501';
    END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER repair_damages_app_guard BEFORE UPDATE ON public.repair_damages
  FOR EACH ROW EXECUTE FUNCTION private.guard_app_damage_update();

CREATE FUNCTION private.consumption_void() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF TG_OP = 'UPDATE' AND OLD.voided THEN
    IF to_jsonb(NEW) IS DISTINCT FROM to_jsonb(OLD) THEN
      RAISE EXCEPTION 'Un consumo anulado no se reactiva ni se edita' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.voided THEN
    NEW.voided_at := coalesce(NEW.voided_at, now());
    NEW.voided_by := coalesce(NEW.voided_by, (SELECT private.my_collaborator_id()));
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER repair_material_consumptions_void BEFORE INSERT OR UPDATE ON public.repair_material_consumptions
  FOR EACH ROW EXECUTE FUNCTION private.consumption_void();

-- 5) RLS (D3, D4) --------------------------------------------------------------------------------------------------------
ALTER TABLE public.daily_reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.daily_report_crew ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.photos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.daily_report_milestones ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.daily_report_segments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.daily_report_time_totals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.report_signatures ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.process_runs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.repair_material_consumptions ENABLE ROW LEVEL SECURITY;

-- Reporte diario: el equipo; desde el portal, el registro «proyectos»
CREATE POLICY daily_reports_select ON public.daily_reports FOR SELECT TO authenticated
  USING ((SELECT private.is_admin()) OR private.is_team_member(team_id));
CREATE POLICY daily_reports_insert ON public.daily_reports FOR INSERT TO authenticated
  WITH CHECK (private.is_team_member(team_id) OR (SELECT private.can_access_registry('proyectos')));
CREATE POLICY daily_reports_update ON public.daily_reports FOR UPDATE TO authenticated
  USING (private.is_team_member(team_id) OR (SELECT private.can_access_registry('proyectos')))
  WITH CHECK (private.is_team_member(team_id) OR (SELECT private.can_access_registry('proyectos')));

-- Hijas del reporte: lo mismo, por el reporte
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['daily_report_crew', 'daily_report_milestones', 'daily_report_segments', 'daily_report_time_totals',
                           'report_signatures'] LOOP
    EXECUTE format('CREATE POLICY %I ON public.%I FOR SELECT TO authenticated
                      USING ((SELECT private.is_admin()) OR private.is_report_member(report_id))', t || '_select', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR INSERT TO authenticated
                      WITH CHECK (private.is_report_member(report_id) OR (SELECT private.can_access_registry(''proyectos'')))', t || '_insert', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR UPDATE TO authenticated
                      USING (private.is_report_member(report_id) OR (SELECT private.can_access_registry(''proyectos'')))
                      WITH CHECK (private.is_report_member(report_id) OR (SELECT private.can_access_registry(''proyectos'')))', t || '_update', t);
  END LOOP;
END $$;

-- Fotos y consumo: el equipo del proyecto
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['photos', 'repair_material_consumptions'] LOOP
    EXECUTE format('CREATE POLICY %I ON public.%I FOR SELECT TO authenticated
                      USING ((SELECT private.is_admin()) OR private.is_project_team_member(project_id))', t || '_select', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR INSERT TO authenticated
                      WITH CHECK (private.is_project_team_member(project_id) OR (SELECT private.can_access_registry(''proyectos'')))', t || '_insert', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR UPDATE TO authenticated
                      USING (private.is_project_team_member(project_id) OR (SELECT private.can_access_registry(''proyectos'')))
                      WITH CHECK (private.is_project_team_member(project_id) OR (SELECT private.can_access_registry(''proyectos'')))', t || '_update', t);
  END LOOP;
END $$;

-- Procesos: el equipo del proyecto del daño; Calidad revisa (D6)
CREATE POLICY process_runs_select ON public.process_runs FOR SELECT TO authenticated
  USING ((SELECT private.is_admin()) OR private.is_damage_member(damage_id));
CREATE POLICY process_runs_insert ON public.process_runs FOR INSERT TO authenticated
  WITH CHECK (private.is_damage_member(damage_id) OR (SELECT private.can_access_registry('proyectos')));
CREATE POLICY process_runs_update ON public.process_runs FOR UPDATE TO authenticated
  USING (private.is_damage_member(damage_id) OR (SELECT private.can_access_registry('proyectos'))
         OR (SELECT private.has_permission('repair_reviews', 'approve')))
  WITH CHECK (private.is_damage_member(damage_id) OR (SELECT private.can_access_registry('proyectos'))
              OR (SELECT private.has_permission('repair_reviews', 'approve')));

-- Daños: la app los marca finalizados (D7; la guarda deja cambiar solo el estado)
CREATE POLICY repair_damages_app_finalize ON public.repair_damages FOR UPDATE TO authenticated
  USING (private.is_project_team_member(project_id)) WITH CHECK (private.is_project_team_member(project_id));

-- Nadie borra ni trunca desde la API (D4)
REVOKE ALL ON public.daily_reports, public.daily_report_crew, public.photos, public.daily_report_milestones,
  public.daily_report_segments, public.daily_report_time_totals, public.report_signatures, public.process_runs,
  public.repair_material_consumptions FROM anon;
REVOKE DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.daily_reports, public.daily_report_crew, public.photos,
  public.daily_report_milestones, public.daily_report_segments, public.daily_report_time_totals, public.report_signatures,
  public.process_runs, public.repair_material_consumptions FROM authenticated;

-- 6) Buckets field-photos y signatures (D9) -----------------------------------------------------------------------------
-- Docker: el storage de prueba no trae los permisos que Supabase ya da a las cuentas con sesión; lo que decide es la RLS.
GRANT SELECT, INSERT, UPDATE ON storage.objects TO authenticated;
CREATE POLICY app_files_select ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id IN ('field-photos', 'signatures')
         AND ((SELECT private.is_admin()) OR private.is_project_team_member(private.try_uuid(split_part(name, '/', 1)))));
CREATE POLICY app_files_insert ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id IN ('field-photos', 'signatures')
              AND private.is_project_team_member(private.try_uuid(split_part(name, '/', 1))));
CREATE POLICY app_files_update ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id IN ('field-photos', 'signatures') AND private.is_project_team_member(private.try_uuid(split_part(name, '/', 1))))
  WITH CHECK (bucket_id IN ('field-photos', 'signatures') AND private.is_project_team_member(private.try_uuid(split_part(name, '/', 1))));

-- 7) Auditoría ----------------------------------------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['daily_reports', 'daily_report_crew', 'photos', 'daily_report_milestones', 'daily_report_segments',
                           'daily_report_time_totals', 'report_signatures', 'process_runs', 'repair_material_consumptions'] LOOP
    EXECUTE format('CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.%I
                      FOR EACH ROW EXECUTE FUNCTION private.audit_row_change()', t);
  END LOOP;
END $$;

-- 8) Verificación -------------------------------------------------------------------------------------------------------
DO $$
BEGIN
  ASSERT (SELECT count(*) FROM pg_class WHERE relnamespace = 'public'::regnamespace AND relrowsecurity AND relname IN ('daily_reports', 'daily_report_crew', 'photos', 'daily_report_milestones',
             'daily_report_segments', 'daily_report_time_totals', 'report_signatures', 'process_runs',
             'repair_material_consumptions')) = 9, 'V1 faltan tablas o RLS';
END $$;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP POLICY app_files_select ON storage.objects; DROP POLICY app_files_insert ON storage.objects;
--   DROP POLICY app_files_update ON storage.objects;
--   DROP POLICY repair_damages_app_finalize ON public.repair_damages;
--   DROP TRIGGER repair_damages_app_guard ON public.repair_damages;
--   DROP TABLE public.repair_material_consumptions, public.process_runs, public.report_signatures,
--     public.daily_report_time_totals, public.daily_report_segments, public.daily_report_milestones, public.photos,
--     public.daily_report_crew, public.daily_reports;
--   DROP FUNCTION private.consumption_void(), private.guard_app_damage_update(), private.guard_process_run_review(),
--     private.guard_finalized_damage_children(), private.try_uuid(text), private.has_permission(text, text),
--     private.is_damage_member(uuid), private.is_report_member(uuid), private.is_project_team_member(uuid),
--     private.is_team_member(uuid), private.my_collaborator_id();
--   ALTER TABLE public.repair_damages DROP CONSTRAINT repair_damages_id_project_key;
--   ALTER TABLE public.project_teams DROP CONSTRAINT project_teams_id_project_key;
-- COMMIT;
