-- ops_01_semanal_tablero_y_activacion.sql  (APLICADO en avances-norm-db el 2026-12-16; pruebas 18 a 39 en verde)
-- Bloque 8 (Operaciones), parte 1: semanal firmado por el cliente, nota semanal por equipo, movilización, folio de la OV,
-- aviso de activación y listas para activar y cerrar. docs/MODELO_DATOS_PORTAL.md §6.5; docs/REGLAS_DE_NEGOCIO.md
-- RN-HRS-07, RN-SRV-05, 11, 12, 13, 15, 16 y 17, RN-HSE-01.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • 2 tablas: weekly_report_signoffs y team_weekly_notes; columnas projects_backoffice.sales_order_folio,
--     project_teams.mobilized_on y demobilized_on, notifications.emailed_at. DDL generado del spec del diagrama V6
--     (spec2sql.mjs ops01).
--   • sign_weekly_report: el cliente firma el semanal con su cuenta (como sign_service_report de cal_01).
--   • Vistas: weekly_report_status (semana por semana), project_activation_checklist y project_closing_checklist.
--   • Avisos en la campana: activación del servicio, nota que detiene el trabajo y semana firmada.
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Semanal (RN-HRS-07): semana de lunes a domingo, calculada de los diarios de la app (daily_reports). Se firma
--      cuando la semana terminó y todos sus diarios están cerrados y firmados en la app (técnico líder o encargado del
--      parque); si no, la vista dice cuántos faltan. La firma el cliente del proyecto con su cuenta (liga de cal_01): sube
--      su firma a signatures/semanal/{proyecto}/{lunes}/… y sign_weekly_report la registra con su nombre, quién y cuándo.
--      Firmada = no se edita; si hay que corregir, una planner la reabre (se borra, queda en la auditoría) y vuelve a
--      firma. Al firmarse se avisa al gestor comercial (rol comercial) para facturar.
--   D2 Nota semanal por equipo (RN-SRV-17): una por equipo y semana; la escriben las planners; se edita mientras la
--      semana no termina y después queda como historial. Si detiene el trabajo, avisa al supervisor del proyecto.
--   D3 Movilización y desmovilización por equipo (RN-SRV-16); la desmovilización no va antes de la movilización. Folio de la
--      OV único por proyecto (RN-SRV-13). Las capturan quienes ya editan proyectos y equipos (registro «proyectos»).
--   D4 Activación (RN-HSE-01, RN-SRV-05): al pasar de programado a en ejecución se avisa en la campana a HSE, al Gestor
--      documental y a los técnicos activos del proyecto. El correo lo manda un envío aparte que marca emailed_at; desde el
--      portal nadie cambia emailed_at.
--   D5 Listas (calculadas, advierten y no bloquean): para activar (RN-SRV-11) técnicos sin acceso liberado, equipos sin
--      vehículo esta semana y equipos sin material entregado; para cerrar (RN-SRV-12) semanas con diarios y sin firma del
--      cliente y herramientas o piezas de EPP sin devolver. El reporte de la unidad rentada llega con la app.
--
-- Pruebas: docker/local-db/tests/39_ops_01_semanal_tablero_y_activacion.sql

BEGIN;

-- 1) Tablas y columnas (generadas de final_spec.mjs con spec2sql.mjs ops01) -----------------------------------------------

CREATE TABLE public.weekly_report_signoffs (
  project_id uuid NOT NULL REFERENCES public.projects_backoffice (id) ON DELETE CASCADE,
  week_start date NOT NULL CHECK (extract(isodow FROM week_start) = 1),
  signer_name text NOT NULL CHECK (btrim(signer_name) <> ''),
  signed_by uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  signature_file_id uuid UNIQUE REFERENCES public.stored_files (id),
  signed_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (project_id, week_start)
);

CREATE TABLE public.team_weekly_notes (
  team_id uuid NOT NULL REFERENCES public.project_teams (id) ON DELETE CASCADE,
  week_start date NOT NULL CHECK (extract(isodow FROM week_start) = 1),
  note text NOT NULL CHECK (btrim(note) <> ''),
  stops_work boolean NOT NULL DEFAULT false,
  written_by uuid NOT NULL REFERENCES public.staff_members (user_id),
  written_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (team_id, week_start)
);

ALTER TABLE public.projects_backoffice ADD COLUMN sales_order_folio text UNIQUE CHECK (sales_order_folio ~ '^\S+$');

ALTER TABLE public.project_teams ADD COLUMN mobilized_on date;

ALTER TABLE public.project_teams ADD COLUMN demobilized_on date;

ALTER TABLE public.notifications ADD COLUMN emailed_at timestamptz;


ALTER TABLE public.project_teams ADD CONSTRAINT project_teams_mobilization_order
  CHECK (demobilized_on IS NULL OR mobilized_on IS NULL OR demobilized_on >= mobilized_on);
CREATE INDEX weekly_report_signoffs_signed_by_idx ON public.weekly_report_signoffs (signed_by);
CREATE INDEX team_weekly_notes_written_by_idx ON public.team_weekly_notes (written_by);

-- 2) Funciones (D1, D2, D5) ---------------------------------------------------------------------------------------------
CREATE FUNCTION private.is_planner() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.has_role('planner_palas') OR private.has_role('planner_mtto');
$$;

-- Diarios de la semana: cuántos hay, cuántos firmados y cuántos siguen abiertos (sin filtro: solo para el sistema)
CREATE FUNCTION private.weekly_dailies(p_project uuid, p_week_start date,
  OUT daily_reports integer, OUT signed_dailies integer, OUT open_dailies integer)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT count(*)::integer, count(s.report_id)::integer, count(*) FILTER (WHERE d.status = 'OPEN')::integer
    FROM public.daily_reports d LEFT JOIN public.report_signatures s ON s.report_id = d.id
   WHERE d.project_id = p_project AND d.report_date BETWEEN p_week_start AND p_week_start + 6;
$$;
REVOKE EXECUTE ON FUNCTION private.weekly_dailies(uuid, date) FROM PUBLIC, anon, authenticated;

-- Semana por semana de cada proyecto, para el personal y para el cliente de ese proyecto
CREATE FUNCTION private.weekly_report_rows()
RETURNS TABLE (project_id uuid, week_start date, daily_reports integer, signed_dailies integer, open_dailies integer)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT d.project_id, date_trunc('week', d.report_date)::date, count(*)::integer, count(s.report_id)::integer,
         count(*) FILTER (WHERE d.status = 'OPEN')::integer
    FROM public.daily_reports d LEFT JOIN public.report_signatures s ON s.report_id = d.id
   WHERE private.is_staff() OR private.is_project_client(d.project_id)
   GROUP BY 1, 2;
$$;

-- Lista para activar (RN-SRV-11)
CREATE FUNCTION private.project_activation_rows()
RETURNS TABLE (project_id uuid, technicians_without_access integer, teams_without_vehicle integer, teams_without_material integer)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT p.id,
         (SELECT count(*)::integer FROM public.project_technicians pt
           WHERE pt.project_id = p.id AND pt.is_active AND pt.team_id IS NOT NULL
             AND pt.access_status IS DISTINCT FROM 'LIBERADO'),
         (SELECT count(*)::integer FROM public.project_teams t
           WHERE t.project_id = p.id AND t.is_active
             AND NOT EXISTS (SELECT 1 FROM public.vehicle_assignments a
                              WHERE a.team_id = t.id AND a.week_start = date_trunc('week', current_date)::date)),
         (SELECT count(*)::integer FROM public.project_teams t
           WHERE t.project_id = p.id AND t.is_active
             AND NOT EXISTS (SELECT 1 FROM public.team_material_movements m WHERE m.to_team_id = t.id))
    FROM public.projects_backoffice p
   WHERE p.status IN ('programado', 'en_ejecucion') AND private.is_staff();
$$;

-- Lista para cerrar (RN-SRV-12)
CREATE FUNCTION private.project_closing_rows()
RETURNS TABLE (project_id uuid, unsigned_weeks integer, tools_not_returned integer, pieces_not_returned integer)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT p.id,
         (SELECT count(DISTINCT date_trunc('week', d.report_date))::integer FROM public.daily_reports d
           WHERE d.project_id = p.id
             AND NOT EXISTS (SELECT 1 FROM public.weekly_report_signoffs w
                              WHERE w.project_id = p.id AND w.week_start = date_trunc('week', d.report_date)::date)),
         (SELECT count(*)::integer FROM (
            SELECT f.team_id, f.material_id FROM private.team_material_flows_all() f
              JOIN public.project_teams t ON t.id = f.team_id JOIN public.materials m ON m.id = f.material_id
             WHERE t.project_id = p.id AND m.category = 'tool'
             GROUP BY f.team_id, f.material_id HAVING sum(f.received - f.sent - f.consumed) > 0) x),
         (SELECT count(*)::integer FROM public.equipment e
           WHERE e.material_id IS NOT NULL
             AND private.piece_location(e.id) IN (SELECT t.id FROM public.project_teams t WHERE t.project_id = p.id))
    FROM public.projects_backoffice p
   WHERE p.status IN ('en_ejecucion', 'pausado') AND private.is_staff();
$$;

REVOKE EXECUTE ON FUNCTION private.is_planner(), private.weekly_report_rows(), private.project_activation_rows(),
  private.project_closing_rows() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_planner(), private.weekly_report_rows(), private.project_activation_rows(),
  private.project_closing_rows() TO authenticated;

-- 3) Firma del semanal (D1). stored_files solo acepta archivos del personal: el cliente sube su firma a
--    signatures/semanal/{proyecto}/{lunes}/… y esta función la registra y sella quién y cuándo.
CREATE FUNCTION public.sign_weekly_report(p_project uuid, p_week_start date, p_signer_name text, p_path text,
                                          p_mime_type text, p_size_bytes bigint, p_sha256 text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  w record;
  f uuid;
BEGIN
  IF NOT private.is_project_client(p_project) THEN
    RAISE EXCEPTION 'Solo el cliente del proyecto firma el semanal' USING ERRCODE = '42501';
  END IF;
  IF extract(isodow FROM p_week_start) <> 1 OR p_week_start + 6 > current_date THEN
    RAISE EXCEPTION 'Se firma una semana completa (de lunes a domingo) que ya terminó' USING ERRCODE = '23514';
  END IF;
  IF EXISTS (SELECT 1 FROM public.weekly_report_signoffs s WHERE s.project_id = p_project AND s.week_start = p_week_start) THEN
    RAISE EXCEPTION 'Esa semana ya está firmada' USING ERRCODE = '23514';
  END IF;
  SELECT * INTO w FROM private.weekly_dailies(p_project, p_week_start);
  IF w.daily_reports = 0 OR w.signed_dailies < w.daily_reports OR w.open_dailies > 0 THEN
    RAISE EXCEPTION 'Faltan % diarios firmados de % (RN-HRS-07)', w.daily_reports - w.signed_dailies, w.daily_reports
      USING ERRCODE = '23514';
  END IF;
  IF split_part(p_path, '/', 1) <> 'semanal' OR split_part(p_path, '/', 2) <> p_project::text
     OR split_part(p_path, '/', 3) <> p_week_start::text
     OR NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'signatures' AND o.name = p_path) THEN
    RAISE EXCEPTION 'Primero se sube la firma a signatures/semanal/%/%/…', p_project, p_week_start USING ERRCODE = '23514';
  END IF;
  INSERT INTO public.stored_files (bucket, path, original_name, mime_type, size_bytes, sha256)
  VALUES ('signatures', p_path, regexp_replace(p_path, '^.*/', ''), p_mime_type, p_size_bytes, lower(p_sha256))
  RETURNING id INTO f;
  INSERT INTO public.weekly_report_signoffs (project_id, week_start, signer_name, signed_by, signature_file_id, signed_at)
  VALUES (p_project, p_week_start, btrim(p_signer_name), (SELECT auth.uid()), f, now());
  -- Aviso al gestor comercial para facturar (RN-HRS-07)
  PERFORM private.notify_user(ur.user_id, 'sistema',
                              'Semanal firmado: ' || coalesce(p.code, p.name, 'proyecto') || ', semana ' || extract(week FROM p_week_start),
                              'Ya se puede juntar lo necesario para facturar.', NULL)
     FROM public.user_roles ur, public.projects_backoffice p
    WHERE ur.role_key = 'comercial' AND p.id = p_project;
END $$;
REVOKE EXECUTE ON FUNCTION public.sign_weekly_report(uuid, date, text, text, text, bigint, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.sign_weekly_report(uuid, date, text, text, text, bigint, text) TO authenticated;

-- 4) Guardas y avisos. INVOKER donde importa current_user; DEFINER donde avisa el sistema. -------------------------------
CREATE FUNCTION private.guard_team_weekly_note() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  IF TG_OP = 'UPDATE' AND ((NEW.team_id, NEW.week_start) IS DISTINCT FROM (OLD.team_id, OLD.week_start)
                           OR OLD.week_start + 6 < current_date) THEN
    RAISE EXCEPTION 'La nota de una semana que ya terminó queda como historial' USING ERRCODE = '42501';
  END IF;
  NEW.written_by := (SELECT auth.uid());
  NEW.written_at := now();
  RETURN NEW;
END $$;
CREATE TRIGGER team_weekly_notes_guard BEFORE INSERT OR UPDATE ON public.team_weekly_notes
  FOR EACH ROW EXECUTE FUNCTION private.guard_team_weekly_note();

CREATE FUNCTION private.notify_work_stopped() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NEW.stops_work AND (TG_OP = 'INSERT' OR NOT OLD.stops_work) THEN
    PERFORM private.notify_user(c.user_id, 'sistema', 'Trabajo detenido: ' || t.name || ' (' || coalesce(p.code, p.name, 'proyecto') || ')',
                                left(NEW.note, 300), NULL)
       FROM public.project_teams t JOIN public.projects_backoffice p ON p.id = t.project_id
       JOIN public.collaborators c ON c.id = p.supervisor_id
      WHERE t.id = NEW.team_id;
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER team_weekly_notes_notify AFTER INSERT OR UPDATE OF stops_work ON public.team_weekly_notes
  FOR EACH ROW EXECUTE FUNCTION private.notify_work_stopped();

-- Activación del servicio (D4)
CREATE FUNCTION private.notify_service_activated() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  PERFORM private.notify_user(r.user_id, 'sistema', 'Servicio activado: ' || coalesce(NEW.code, NEW.name, 'proyecto'),
                              'El servicio pasó a en ejecución.', NULL)
     FROM (SELECT ur.user_id FROM public.user_roles ur WHERE ur.role_key IN ('hse', 'gestor_doc')
           UNION
           SELECT c.user_id FROM public.project_technicians pt JOIN public.collaborators c ON c.id = pt.collaborator_id
            WHERE pt.project_id = NEW.id AND pt.is_active AND c.user_id IS NOT NULL) r;
  RETURN NULL;
END $$;
CREATE TRIGGER projects_backoffice_notify_activation AFTER UPDATE OF status ON public.projects_backoffice
  FOR EACH ROW WHEN (OLD.status = 'programado' AND NEW.status = 'en_ejecucion')
  EXECUTE FUNCTION private.notify_service_activated();

-- emailed_at lo marca el envío de correos, no el portal (D4)
CREATE FUNCTION private.guard_notification_email() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user = 'authenticated' AND NEW.emailed_at IS DISTINCT FROM OLD.emailed_at THEN
    RAISE EXCEPTION 'Solo el envío de correos marca emailed_at' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER notifications_guard_email BEFORE UPDATE ON public.notifications
  FOR EACH ROW EXECUTE FUNCTION private.guard_notification_email();

REVOKE EXECUTE ON FUNCTION private.notify_work_stopped(), private.notify_service_activated() FROM PUBLIC, anon, authenticated;

-- 5) Vistas (D1, D5). Los datos salen de funciones que ya filtran quién ve qué. --------------------------------------------
CREATE VIEW public.weekly_report_status WITH (security_invoker = true) AS
SELECT r.project_id, r.week_start, r.week_start + 6 AS week_end, extract(isoyear FROM r.week_start)::integer AS iso_year,
       extract(week FROM r.week_start)::integer AS week_no, r.daily_reports, r.signed_dailies, r.open_dailies,
       r.daily_reports - r.signed_dailies AS missing_signatures,
       s.signer_name, s.signed_at, s.signed_at IS NOT NULL AS signed,
       s.signed_at IS NULL AND r.week_start + 6 <= current_date AND r.open_dailies = 0
         AND r.signed_dailies = r.daily_reports AS ready_to_sign
  FROM private.weekly_report_rows() r
  LEFT JOIN public.weekly_report_signoffs s ON s.project_id = r.project_id AND s.week_start = r.week_start;

CREATE VIEW public.project_activation_checklist WITH (security_invoker = true) AS
SELECT a.*, a.technicians_without_access = 0 AND a.teams_without_vehicle = 0 AND a.teams_without_material = 0 AS ready_to_activate
  FROM private.project_activation_rows() a;

CREATE VIEW public.project_closing_checklist WITH (security_invoker = true) AS
SELECT c.*, c.unsigned_weeks = 0 AND c.tools_not_returned = 0 AND c.pieces_not_returned = 0 AS ready_to_close
  FROM private.project_closing_rows() c;

-- 6) RLS, privilegios, archivos y auditoría (D1 a D3) ---------------------------------------------------------------------
ALTER TABLE public.weekly_report_signoffs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.team_weekly_notes ENABLE ROW LEVEL SECURITY;

CREATE POLICY weekly_report_signoffs_select ON public.weekly_report_signoffs FOR SELECT TO authenticated
  USING ((SELECT private.is_staff()) OR private.is_project_client(project_id));
CREATE POLICY weekly_report_signoffs_reopen ON public.weekly_report_signoffs FOR DELETE TO authenticated
  USING ((SELECT private.is_planner()));

CREATE POLICY team_weekly_notes_select ON public.team_weekly_notes FOR SELECT TO authenticated USING ((SELECT private.is_staff()));
CREATE POLICY team_weekly_notes_insert ON public.team_weekly_notes FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_planner()) OR (SELECT private.is_dev()));
CREATE POLICY team_weekly_notes_update ON public.team_weekly_notes FOR UPDATE TO authenticated
  USING ((SELECT private.is_planner()) OR (SELECT private.is_dev())) WITH CHECK ((SELECT private.is_planner()) OR (SELECT private.is_dev()));

REVOKE ALL ON public.weekly_report_signoffs, public.team_weekly_notes, public.weekly_report_status,
  public.project_activation_checklist, public.project_closing_checklist FROM anon;
REVOKE INSERT, UPDATE, TRUNCATE, REFERENCES, TRIGGER ON public.weekly_report_signoffs FROM authenticated;
REVOKE DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.team_weekly_notes FROM authenticated;

CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.weekly_report_signoffs
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.team_weekly_notes
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

-- Firma del semanal en el bucket signatures (base_02): semanal/{proyecto}/{lunes}/…
CREATE POLICY signatures_weekly_select ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'signatures' AND split_part(name, '/', 1) = 'semanal'
         AND ((SELECT private.is_staff()) OR private.is_project_client(private.try_uuid(split_part(name, '/', 2)))));
CREATE POLICY signatures_weekly_insert ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'signatures' AND split_part(name, '/', 1) = 'semanal'
              AND private.is_project_client(private.try_uuid(split_part(name, '/', 2))));
CREATE POLICY stored_files_select_weekly_signatures ON public.stored_files FOR SELECT TO authenticated
  USING (bucket = 'signatures' AND split_part(path, '/', 1) = 'semanal'
         AND ((SELECT private.is_staff()) OR private.is_project_client(private.try_uuid(split_part(path, '/', 2)))));

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP POLICY stored_files_select_weekly_signatures ON public.stored_files;
--   DROP POLICY signatures_weekly_select ON storage.objects; DROP POLICY signatures_weekly_insert ON storage.objects;
--   DROP VIEW public.project_closing_checklist, public.project_activation_checklist, public.weekly_report_status;
--   DROP TRIGGER notifications_guard_email ON public.notifications;
--   DROP TRIGGER projects_backoffice_notify_activation ON public.projects_backoffice;
--   DROP TABLE public.team_weekly_notes, public.weekly_report_signoffs;
--   ALTER TABLE public.project_teams DROP CONSTRAINT project_teams_mobilization_order, DROP COLUMN mobilized_on, DROP COLUMN demobilized_on;
--   ALTER TABLE public.projects_backoffice DROP COLUMN sales_order_folio;
--   ALTER TABLE public.notifications DROP COLUMN emailed_at;
--   DROP FUNCTION public.sign_weekly_report(uuid, date, text, text, text, bigint, text), private.guard_notification_email(),
--     private.notify_service_activated(), private.notify_work_stopped(), private.guard_team_weekly_note(),
--     private.project_closing_rows(), private.project_activation_rows(), private.weekly_report_rows(),
--     private.weekly_dailies(uuid, date), private.is_planner();
-- COMMIT;
