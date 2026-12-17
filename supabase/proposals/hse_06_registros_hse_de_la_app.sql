-- hse_06_registros_hse_de_la_app.sql  (APLICADO 2026-12-17 en avances-norm-db; regresión 18–64 en verde)
-- Registros HSE de la app de campo (Control HSE): las 15 tablas de las 3 migraciones de la rama feat/hse-base, tal cual las
-- probó el equipo de la app (17-dic), adaptadas a la base normalizada:
--   20261217100000_hse_records.sql         → secciones 1 a 6 (catálogo, artículos, entregas y sus reglas)
--   20261217101000_hse_record_details.sql  → secciones 7 a 10 (detalles, validaciones y privacidad de salud)
--   20261217102000_hse_catalog_seed.sql    → sección 11 (12 formatos y 150 preguntas, ids UUIDv5 de la app)
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Se conserva sin cambios: columnas, CHECK, ids UUIDv5 con el namespace de la app (0b1f3a00-feca-4360-8d1e-7a5e0b1f3a36),
-- llave de duplicado, «gana la captura más temprana y no sospechosa», promoción al anular, retardo con la zona del proyecto
-- (día 6 en mensuales, 20:00 en diarios y por torre, arranque si el equipo entra después del día 6), reloj sospechoso, PT
-- diario o semanal (máximo 6 días), el técnico solo corrige comentarios/veredicto/firma/report_id de lo suyo, reenvío de
-- signos vitales con INSERT simple, validación de respuestas contra la pregunta, sin borrados (se anula).
--
-- Adaptaciones a la base normalizada (marcadas «hse_06» en el código):
--   A1 Personal HSE = permiso «HSE · Crear y editar» (hse:write: hse, hse_aux y TI) en lugar de la lista provisional
--      private.hse_staff y de is_dev(), que ya no existen. private.hse_is_hse_staff() conserva su nombre.
--   A2 El técnico escribe por pertenencia al equipo del proyecto (private.is_project_team_member, igual que reportes, fotos y
--      consumos) en lugar de private.can_write_project, que en esta base es de la plataforma de dron (tabla projects).
--   A3 Leen las entregas el equipo del proyecto y quien tiene hse:read sobre proyectos que ve (visible_project_ids) en lugar
--      de is_admin(), que ya no existe. Los clientes no ven nada.
--   A4 Signos vitales (datos de salud): permiso nuevo «HSE · Ver signos vitales» (hse:read_health: hse y hse_aux) y RH con
--      personal_data:read (hr_admin y Dirección, como el expediente). TI ya no los ve (RN-PER-05). Solo HSE los corrige.
--   A5 Archivos: HSE (hse:read) lee las fotos y firmas de la carpeta /hse/ de los proyectos que ve; las demás reglas de los
--      buckets ya cubren al equipo (la ruta empieza con el id del proyecto).
--   A6 projects_backoffice.time_zone ya existe (app_01); se agrega la validación contra pg_timezone_names de la migración.
--   No cambia: report_id y turbine_id siguen sin FK (la app los manda cuando los conoce, sin orden garantizado).
--   Pendiente aparte (P-13): unir hse_assets con el inventario de equipos (equipment / vehicles).
--
-- Pruebas: docker/local-db/tests/64_hse_06_registros_hse_de_la_app.sql

BEGIN;

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pgcrypto' AND extnamespace = 'extensions'::regnamespace)
     OR to_regprocedure('private.is_project_team_member(uuid)') IS NULL OR to_regprocedure('private.visible_project_ids()') IS NULL THEN
    RAISE EXCEPTION 'Faltan pgcrypto en extensions, app_02 o per_07';
  END IF;
END $$;

-- ============================== 1) Utilidades (100000 §1) ==============================
-- UUID versión 5 (RFC 4122): SHA-1 de los 16 bytes del namespace + el nombre en UTF-8; 16 primeros bytes, versión 5, variante 10.
-- Misma regla que ReportIds de la app (vind-campo-android): dos teléfonos sin red generan el mismo id para el mismo nombre.
CREATE OR REPLACE FUNCTION private.uuid_v5(p_namespace uuid, p_name text) RETURNS uuid
  LANGUAGE sql IMMUTABLE STRICT SET search_path TO ''
AS $$
  SELECT encode(
           set_byte(set_byte(h, 6, (get_byte(h, 6) & 15) | 80), 8, (get_byte(h, 8) & 63) | 128),
           'hex')::uuid
  FROM (SELECT substring(extensions.digest(decode(replace(p_namespace::text, '-', ''), 'hex') || convert_to(p_name, 'UTF8'), 'sha1')
                         FROM 1 FOR 16) AS h) s;
$$;
COMMENT ON FUNCTION private.uuid_v5(uuid, text) IS 'UUID versión 5 (RFC 4122). Namespace de la app: 0b1f3a00-feca-4360-8d1e-7a5e0b1f3a36 (ReportIds.NAMESPACE de vind-campo-android).';

CREATE OR REPLACE FUNCTION private.is_valid_time_zone(p_name text) RETURNS boolean
  LANGUAGE sql STABLE SET search_path TO ''
AS $$ SELECT EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = p_name); $$;

-- hse_06 A6: la columna ya existe (app_01); solo se agrega la validación de la migración
ALTER TABLE public.projects_backoffice ADD CONSTRAINT projects_backoffice_time_zone_valid
  CHECK (private.is_valid_time_zone(time_zone));
COMMENT ON COLUMN public.projects_backoffice.time_zone IS 'Zona horaria IANA del proyecto (pg_timezone_names): define el periodo y el retardo de los registros HSE';

-- hse_06 A1: personal HSE por permiso (sin private.hse_staff ni is_dev)
CREATE FUNCTION private.hse_is_hse_staff() RETURNS boolean
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT private.has_permission('hse', 'write');
$$;
COMMENT ON FUNCTION private.hse_is_hse_staff() IS 'Personal HSE (hse:write): aprueba o rechaza reemplazos de EPP, anula y corrige entregas y detalles, asigna artículos.';
REVOKE ALL ON FUNCTION private.hse_is_hse_staff() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.hse_is_hse_staff() TO authenticated, service_role;

-- hse_06 A3: quién ve un proyecto en Control HSE (el equipo del proyecto o HSE sobre proyectos que ve)
CREATE FUNCTION private.hse_can_see_project(p_project uuid) RETURNS boolean
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT private.is_project_team_member(p_project)
      OR (private.has_permission('hse', 'read') AND p_project IN (SELECT private.visible_project_ids()));
$$;
REVOKE ALL ON FUNCTION private.hse_can_see_project(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.hse_can_see_project(uuid) TO authenticated, service_role;

-- ============================== 2) Catálogo de formatos (100000 §2) ==============================
CREATE TABLE public.hse_form_templates (
  id uuid PRIMARY KEY,
  code text NOT NULL,
  version text NOT NULL,
  official_code text,
  title text NOT NULL,
  frequency text NOT NULL CHECK (frequency IN ('DAILY', 'PER_TOWER', 'MONTHLY', 'ON_DEMAND')),
  scope text NOT NULL CHECK (scope IN ('TEAM', 'PERSON')),
  due_day smallint,
  due_time time,
  active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT hse_form_templates_code_version_key UNIQUE (code, version),
  CONSTRAINT hse_form_templates_due_day_monthly CHECK ((frequency = 'MONTHLY') = (due_day IS NOT NULL) AND (due_day IS NULL OR due_day BETWEEN 1 AND 28)),
  CONSTRAINT hse_form_templates_code_check
    CHECK (code IN ('SIGNOS_VITALES', 'PLATICA', 'CABECERA', 'VEHICULO', 'EPP', 'EXTINTOR', 'BOTIQUIN', 'CUERDA', 'REEMPLAZO_EPP', 'PT', 'JSA_AST', 'LOTO')),
  CONSTRAINT hse_form_templates_due_time_daily CHECK ((frequency IN ('DAILY', 'PER_TOWER')) = (due_time IS NOT NULL)));
CREATE UNIQUE INDEX hse_form_templates_one_active_per_code ON public.hse_form_templates (code) WHERE active;
COMMENT ON TABLE public.hse_form_templates IS 'Catálogo de formatos HSE, un renglón por formato y versión. Solo escribe service_role.';

CREATE TABLE public.hse_checklist_items (
  id uuid PRIMARY KEY,
  template_id uuid NOT NULL REFERENCES public.hse_form_templates(id),
  section text,
  position integer NOT NULL,
  item_code text NOT NULL,
  label text NOT NULL,
  answer_kind text NOT NULL CHECK (answer_kind IN ('OK_NOK_NA', 'BVRD_NA', 'OK_NOK', 'CHOICE', 'MULTI', 'TEXT')),
  options jsonb,
  asks_quantity boolean NOT NULL DEFAULT false,
  asks_expiry boolean NOT NULL DEFAULT false,
  asks_serial boolean NOT NULL DEFAULT false,
  asks_dates boolean NOT NULL DEFAULT false,
  asks_validity boolean NOT NULL DEFAULT false,
  non_negotiable boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT hse_checklist_items_template_item_key UNIQUE (template_id, item_code));
CREATE INDEX hse_checklist_items_template_idx ON public.hse_checklist_items (template_id, position);
COMMENT ON TABLE public.hse_checklist_items IS 'Preguntas de cada lista de verificación HSE. Solo escribe service_role.';
COMMENT ON COLUMN public.hse_checklist_items.item_code IS 'Estable entre versiones cuando la pregunta no cambia';
COMMENT ON COLUMN public.hse_checklist_items.non_negotiable IS 'Punto NN del vehículo: con NO OK, aviso "no mover el vehículo"';

-- ============================== 3) Artículos y su asignación (100000 §3) ==============================
CREATE TABLE public.hse_assets (
  id uuid PRIMARY KEY,
  kind text NOT NULL CHECK (kind IN ('VEHICULO', 'EXTINTOR', 'BOTIQUIN', 'CUERDA')),
  vehicle_id uuid REFERENCES public.vehicles(id),
  code text NOT NULL,
  code_normalized text GENERATED ALWAYS AS (upper(regexp_replace(code, '[[:space:]-]', '', 'g'))) STORED,
  description text,
  active boolean NOT NULL DEFAULT true,
  voided boolean NOT NULL DEFAULT false,
  voided_at timestamptz,
  voided_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT hse_assets_vehicle_only_vehiculo CHECK (vehicle_id IS NULL OR kind = 'VEHICULO'),
  CONSTRAINT hse_assets_code_not_empty CHECK (upper(regexp_replace(code, '[[:space:]-]', '', 'g')) <> ''),
  CONSTRAINT hse_assets_void_needs_timestamp CHECK (NOT voided OR voided_at IS NOT NULL));
CREATE UNIQUE INDEX hse_assets_kind_code_normalized_key ON public.hse_assets (kind, code_normalized);
COMMENT ON TABLE public.hse_assets IS 'Artículos inspeccionados cada mes (vehículo, extintor, botiquín, cuerda). '
  'id = private.uuid_v5(''0b1f3a00-feca-4360-8d1e-7a5e0b1f3a36'', ''hse-asset|'' || kind || ''|'' || code_normalized), '
  'con code_normalized = upper(regexp_replace(code, ''[[:space:]-]'', '''', ''g'')); p. ej. VEHICULO + "abc-12 3" -> nombre "hse-asset|VEHICULO|ABC123". '
  'Así dos teléfonos sin red generan el mismo id. Lo exige el trigger hse_assets_id_contract: id NULL se llena, id distinto da 23514; id, kind y code no cambian.';
COMMENT ON COLUMN public.hse_assets.code IS 'Placas del vehículo, código del extintor o botiquín, serie de la cuerda, como la escribió el técnico';
COMMENT ON COLUMN public.hse_assets.code_normalized IS 'code en mayúsculas, sin espacios ni guiones (generada); misma expresión que usa el id';

-- Contrato del id. SECURITY DEFINER: authenticated no tiene USAGE en el esquema extensions (digest de private.uuid_v5).
CREATE FUNCTION private.hse_asset_id_contract() RETURNS trigger
  LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_expected uuid;
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF NEW.id IS DISTINCT FROM OLD.id OR NEW.kind IS DISTINCT FROM OLD.kind OR NEW.code IS DISTINCT FROM OLD.code THEN
      RAISE EXCEPTION 'hse_assets: id, kind y code no cambian (el id es el UUIDv5 de kind y code)' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
  END IF;
  v_expected := private.uuid_v5('0b1f3a00-feca-4360-8d1e-7a5e0b1f3a36',
                                'hse-asset|' || NEW.kind || '|' || upper(regexp_replace(NEW.code, '[[:space:]-]', '', 'g')));
  IF NEW.id IS NULL THEN
    NEW.id := v_expected;
  ELSIF NEW.id IS DISTINCT FROM v_expected THEN
    RAISE EXCEPTION 'hse_assets: el id % no es el UUIDv5 de (%, %): se esperaba %', NEW.id, NEW.kind, NEW.code, v_expected
      USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.hse_asset_id_contract() FROM PUBLIC;
CREATE TRIGGER hse_assets_id_contract BEFORE INSERT OR UPDATE ON public.hse_assets
  FOR EACH ROW EXECUTE FUNCTION private.hse_asset_id_contract();

CREATE TABLE public.hse_team_assets (
  id uuid PRIMARY KEY,
  team_id uuid NOT NULL REFERENCES public.project_teams(id),
  asset_id uuid NOT NULL REFERENCES public.hse_assets(id),
  valid_from date,
  valid_to date,
  voided boolean NOT NULL DEFAULT false,
  voided_at timestamptz,
  voided_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT hse_team_assets_valid_range CHECK (valid_to IS NULL OR valid_from IS NULL OR valid_to >= valid_from),
  CONSTRAINT hse_team_assets_void_needs_timestamp CHECK (NOT voided OR voided_at IS NOT NULL));
CREATE INDEX hse_team_assets_team_idx ON public.hse_team_assets (team_id);
CREATE INDEX hse_team_assets_asset_idx ON public.hse_team_assets (asset_id);
COMMENT ON TABLE public.hse_team_assets IS 'Artículos que el portal asigna a cada equipo (los esperados cada mes). Mientras esté vacía, se espera uno de cada tipo.';

-- ============================== 4) Entregas (100000 §4) ==============================
CREATE TABLE public.hse_submissions (
  id uuid PRIMARY KEY,
  template_id uuid NOT NULL REFERENCES public.hse_form_templates(id),
  project_id uuid NOT NULL REFERENCES public.projects_backoffice(id),
  team_id uuid REFERENCES public.project_teams(id),
  collaborator_id uuid REFERENCES public.collaborators(id),
  report_id uuid,
  report_date date,
  turbine_id uuid,
  period date,
  asset_id uuid REFERENCES public.hse_assets(id),
  reason text CHECK (reason IS NULL OR reason IN ('INGRESO', 'RUTINARIA', 'EXTRAORDINARIA')),
  comments text,
  verdict text CHECK (verdict IS NULL OR verdict IN ('APTO', 'NO_APTO')),
  not_applicable boolean NOT NULL DEFAULT false,
  coverage text CONSTRAINT hse_submissions_coverage_check CHECK (coverage IS NULL OR coverage IN ('DIARIO', 'SEMANAL')),
  valid_until date,
  submitted_by uuid NOT NULL,
  signer_name text NOT NULL,
  signature_path text,
  captured_at timestamptz NOT NULL,
  capture_elapsed_ms bigint NOT NULL,
  capture_boot_count integer NOT NULL,
  is_late boolean NOT NULL DEFAULT false,
  clock_suspect boolean NOT NULL DEFAULT false,
  status text NOT NULL DEFAULT 'ENTREGADA' CHECK (status IN ('ENTREGADA', 'DUPLICADA', 'PENDIENTE', 'APROBADA', 'RECHAZADA')),
  verified_by uuid,
  verified_at timestamptz,
  dedupe_key text,
  created_by uuid DEFAULT auth.uid(),
  voided boolean NOT NULL DEFAULT false,
  voided_at timestamptz,
  voided_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT hse_submissions_void_needs_timestamp CHECK (NOT voided OR voided_at IS NOT NULL));

COMMENT ON TABLE public.hse_submissions IS 'Entrega de un formato HSE desde la app de campo. Las reglas (campos por frecuencia, retardo, duplicados, aprobación) las aplica el trigger private.hse_submission_rules. No se borra: se anula (voided).';
COMMENT ON COLUMN public.hse_submissions.report_id IS 'Reporte diario de la app (daily_reports.id), sin FK: se llena cuando el teléfono lo conoce';
COMMENT ON COLUMN public.hse_submissions.turbine_id IS 'Aerogenerador de la cabecera o del LOTO (wind_turbines.id), sin FK';
COMMENT ON COLUMN public.hse_submissions.report_date IS 'Día del registro diario, en la zona horaria del proyecto';
COMMENT ON COLUMN public.hse_submissions.period IS 'Primer día del mes (formatos mensuales)';
COMMENT ON COLUMN public.hse_submissions.submitted_by IS 'auth.users.id de quien la llenó (sin FK: el teléfono lo manda tal cual)';
COMMENT ON COLUMN public.hse_submissions.captured_at IS 'Hora del teléfono al guardar: base del retardo (no la de llegada al servidor)';
COMMENT ON COLUMN public.hse_submissions.is_late IS 'Lo escribe el trigger, en la zona del proyecto y con captured_at (no la llegada al servidor). Mensuales: fecha local de captura posterior al día due_day del periodo (en INGRESO, al mayor entre ese día y la fecha de arranque en project_technicians, si es del mismo mes). Diarios y por torre: captura posterior a due_time de report_date. Bajo demanda: nunca';
COMMENT ON COLUMN public.hse_submissions.clock_suspect IS 'Reloj del teléfono dudoso: captured_at en el futuro; fecha local de captura (zona del proyecto) antes de period o más de 31 días después del fin de su mes (mensuales); a más de 1 día de report_date (diarios y por torre); o marcado por la app (capture_elapsed_ms / capture_boot_count). HSE lo revisa; no se rechaza, pero una sospechosa nunca desplaza a una no sospechosa';
COMMENT ON COLUMN public.hse_submissions.dedupe_key IS 'Llave de cierre (la calcula el trigger): una sola ENTREGADA por llave. NULL en EXTRAORDINARIA (solo mensuales) y ON_DEMAND. EPP: P|proyecto|colaborador|plantilla|periodo';
COMMENT ON COLUMN public.hse_submissions.coverage IS 'Solo en el permiso de trabajo (PT, obligatorio): DIARIO o SEMANAL. NULL en los demás formatos (23514)';
COMMENT ON COLUMN public.hse_submissions.valid_until IS 'Solo en el PT: último día que cubre. DIARIO = report_date; SEMANAL = por omisión report_date + 6 y entre report_date y report_date + 6. El retardo se juzga solo con report_date';
COMMENT ON COLUMN public.hse_submissions.reason IS 'Motivo de la inspección; solo en formatos mensuales (23514 en los demás)';
COMMENT ON COLUMN public.hse_submissions.created_by IS 'Usuario autenticado que insertó la fila (la fija el trigger). Solo él corrige las columnas editables, mientras no esté anulada, aprobada ni rechazada';
COMMENT ON COLUMN public.hse_submissions.created_at IS 'Hora del servidor al insertar (la fija el trigger; no la del teléfono)';
COMMENT ON COLUMN public.hse_submissions.verified_by IS 'Usuario HSE que aprobó o rechazó (Reemplazo EPP); lo llena el trigger';
COMMENT ON COLUMN public.hse_submissions.signature_path IS 'Firma de quien llena la entrega. Storage: signatures/{project_id}/hse/{submission_id}.png';

CREATE UNIQUE INDEX hse_submissions_dedupe_key_entregada
  ON public.hse_submissions (dedupe_key) WHERE status = 'ENTREGADA' AND NOT voided AND dedupe_key IS NOT NULL;
CREATE INDEX hse_submissions_project_idx ON public.hse_submissions (project_id);
CREATE INDEX hse_submissions_team_idx ON public.hse_submissions (team_id);
CREATE INDEX hse_submissions_period_idx ON public.hse_submissions (period);
CREATE INDEX hse_submissions_collaborator_idx ON public.hse_submissions (collaborator_id);

-- ============================== 5) Reglas de las entregas (100000 §5, sin cambios) ==============================
CREATE FUNCTION private.hse_submission_rules() RETURNS trigger
  LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  t record;
  v_tz text;
  v_local date;
  v_deadline date;
  v_start date;
  v_uid uuid := auth.uid();
  v_may_verify boolean;
  v_exist record;
  v_missing text;
  v_status text;
BEGIN
  -- Reintento de la app (INSERT ... ON CONFLICT (id) DO NOTHING): si el id ya existe no se toca nada ni se demota a nadie.
  IF TG_OP = 'INSERT' AND EXISTS (SELECT 1 FROM public.hse_submissions WHERE id = NEW.id) THEN
    RETURN NEW;
  END IF;

  -- Cambios internos de estado hechos por estos mismos triggers (bandera local a la transacción, solo a profundidad > 1).
  IF TG_OP = 'UPDATE' AND pg_trigger_depth() > 1 AND coalesce(current_setting('hse.demoting', true), '') = 'on'
     AND ((OLD.status = 'ENTREGADA' AND NEW.status = 'DUPLICADA') OR (OLD.status = 'DUPLICADA' AND NEW.status = 'ENTREGADA')) THEN
    v_status := NEW.status;
    NEW := OLD;
    NEW.status := v_status;
    RETURN NEW;
  END IF;

  v_may_verify := v_uid IS NULL OR private.hse_is_hse_staff();

  -- Quien no es HSE solo corrige su propia entrega, mientras no esté anulada, aprobada ni rechazada, y solo estas columnas.
  IF TG_OP = 'UPDATE' AND NOT v_may_verify THEN
    IF OLD.created_by IS DISTINCT FROM v_uid OR OLD.voided OR OLD.status IN ('APROBADA', 'RECHAZADA') THEN
      RAISE EXCEPTION 'hse_submissions: solo quien creó la entrega la corrige, y solo mientras no esté anulada, aprobada ni rechazada'
        USING ERRCODE = '42501';
    END IF;
    IF (to_jsonb(NEW) - ARRAY['comments', 'verdict', 'not_applicable', 'signer_name', 'signature_path', 'report_id', 'updated_at'])
       IS DISTINCT FROM
       (to_jsonb(OLD) - ARRAY['comments', 'verdict', 'not_applicable', 'signer_name', 'signature_path', 'report_id', 'updated_at']) THEN
      RAISE EXCEPTION 'hse_submissions: solo HSE puede cambiar columnas distintas de comments, verdict, not_applicable, signer_name, signature_path y report_id'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  -- 1) Plantilla
  SELECT * INTO t FROM public.hse_form_templates WHERE id = NEW.template_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'hse_submissions: la plantilla % no existe', NEW.template_id USING ERRCODE = '23503';
  END IF;

  IF NEW.team_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.project_teams WHERE id = NEW.team_id AND project_id = NEW.project_id) THEN
    RAISE EXCEPTION 'hse_submissions: el equipo % no pertenece al proyecto %', NEW.team_id, NEW.project_id USING ERRCODE = '23514';
  END IF;

  SELECT time_zone INTO v_tz FROM public.projects_backoffice WHERE id = NEW.project_id;
  v_tz := coalesce(v_tz, 'America/Mexico_City');
  v_local := (NEW.captured_at AT TIME ZONE v_tz)::date;

  -- 2) Campos según frecuencia y alcance
  IF NEW.reason IS NOT NULL AND t.frequency <> 'MONTHLY' THEN
    RAISE EXCEPTION 'hse_submissions: reason solo aplica a formatos mensuales (% es %)', t.code, t.frequency USING ERRCODE = '23514';
  END IF;
  v_missing := CASE
    WHEN t.frequency = 'DAILY' AND NEW.team_id IS NULL THEN 'team_id'
    WHEN t.frequency = 'DAILY' AND NEW.report_date IS NULL THEN 'report_date'
    WHEN t.frequency = 'PER_TOWER' AND NEW.team_id IS NULL THEN 'team_id'
    WHEN t.frequency = 'PER_TOWER' AND NEW.report_date IS NULL THEN 'report_date'
    WHEN t.frequency = 'PER_TOWER' AND NEW.turbine_id IS NULL THEN 'turbine_id'
    WHEN t.frequency = 'MONTHLY' AND NEW.period IS NULL THEN 'period'
    WHEN t.frequency = 'MONTHLY' AND t.scope = 'TEAM' AND NEW.team_id IS NULL THEN 'team_id'
    WHEN t.frequency = 'MONTHLY' AND t.scope = 'TEAM' AND NEW.asset_id IS NULL THEN 'asset_id'
    WHEN t.frequency = 'MONTHLY' AND t.scope = 'PERSON' AND NEW.team_id IS NULL THEN 'team_id'
    WHEN t.frequency = 'MONTHLY' AND t.scope = 'PERSON' AND NEW.collaborator_id IS NULL THEN 'collaborator_id'
    WHEN t.frequency = 'ON_DEMAND' AND NEW.collaborator_id IS NULL THEN 'collaborator_id'
  END;
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'hse_submissions: el formato % (%/%) exige %', t.code, t.frequency, t.scope, v_missing USING ERRCODE = '23514';
  END IF;
  IF t.code = 'PT' THEN
    IF NEW.coverage IS NULL THEN
      RAISE EXCEPTION 'hse_submissions: el PT exige coverage (DIARIO o SEMANAL)' USING ERRCODE = '23514';
    ELSIF NEW.coverage = 'DIARIO' THEN
      NEW.valid_until := NEW.report_date;
    ELSE
      NEW.valid_until := coalesce(NEW.valid_until, NEW.report_date + 6);
      IF NEW.valid_until < NEW.report_date OR NEW.valid_until > NEW.report_date + 6 THEN
        RAISE EXCEPTION 'hse_submissions: valid_until % debe estar entre report_date % y report_date + 6', NEW.valid_until, NEW.report_date
          USING ERRCODE = '23514';
      END IF;
    END IF;
  ELSIF NEW.coverage IS NOT NULL OR NEW.valid_until IS NOT NULL THEN
    RAISE EXCEPTION 'hse_submissions: coverage y valid_until solo aplican al PT (% no los lleva)', t.code USING ERRCODE = '23514';
  END IF;
  IF NEW.period IS NOT NULL AND NEW.period <> date_trunc('month', NEW.period)::date THEN
    RAISE EXCEPTION 'hse_submissions: period % debe ser el primer día del mes', NEW.period USING ERRCODE = '23514';
  END IF;
  IF NEW.period IS NOT NULL AND NEW.period > date_trunc('month', now() AT TIME ZONE v_tz)::date THEN
    RAISE EXCEPTION 'hse_submissions: period % es posterior al mes en curso en la zona del proyecto (%)', NEW.period, v_tz
      USING ERRCODE = '23514';
  END IF;

  -- 3) Llave de duplicado (EPP: por proyecto, el mismo colaborador puede estar en dos proyectos)
  NEW.dedupe_key := CASE
    WHEN t.frequency = 'ON_DEMAND' OR (t.frequency = 'MONTHLY' AND NEW.reason = 'EXTRAORDINARIA') THEN NULL
    WHEN t.frequency = 'DAILY' THEN 'D|' || NEW.team_id::text || '|' || NEW.report_date::text || '|' || NEW.template_id::text
    WHEN t.frequency = 'PER_TOWER' THEN 'T|' || NEW.team_id::text || '|' || NEW.report_date::text || '|' || NEW.turbine_id::text || '|' || NEW.template_id::text
    WHEN t.scope = 'TEAM' THEN 'M|' || NEW.team_id::text || '|' || NEW.template_id::text || '|' || NEW.period::text || '|' || NEW.asset_id::text
    ELSE 'P|' || NEW.project_id::text || '|' || NEW.collaborator_id::text || '|' || NEW.template_id::text || '|' || NEW.period::text
  END;

  -- 4) Retardo (zona del proyecto, hora de captura)
  NEW.is_late := false;
  IF t.frequency = 'MONTHLY' THEN
    v_deadline := NEW.period + (t.due_day - 1);
    IF NEW.reason = 'INGRESO' THEN
      IF t.scope = 'PERSON' THEN
        SELECT min(pt.start_date) INTO v_start FROM public.project_technicians pt
         WHERE pt.project_id = NEW.project_id AND pt.collaborator_id = NEW.collaborator_id;
      ELSE
        SELECT min(pt.start_date) INTO v_start FROM public.project_technicians pt
         WHERE pt.project_id = NEW.project_id AND pt.team_id = NEW.team_id;
      END IF;
      IF v_start IS NOT NULL AND date_trunc('month', v_start)::date = NEW.period THEN
        v_deadline := greatest(v_deadline, v_start);
      END IF;
    END IF;
    NEW.is_late := v_local > v_deadline;
  ELSIF t.frequency IN ('DAILY', 'PER_TOWER') THEN
    NEW.is_late := NEW.captured_at > ((NEW.report_date + t.due_time) AT TIME ZONE v_tz);
  END IF;

  -- 5) Reloj sospechoso (pegajoso)
  NEW.clock_suspect := NEW.clock_suspect
    OR NEW.captured_at > now() + interval '10 minutes'
    OR (t.frequency = 'MONTHLY' AND (v_local < NEW.period OR v_local > (NEW.period + interval '1 month')::date - 1 + 31))
    OR (t.frequency IN ('DAILY', 'PER_TOWER') AND abs(v_local - NEW.report_date) > 1)
    OR (TG_OP = 'UPDATE' AND OLD.clock_suspect);

  -- Autor y fechas del servidor
  IF TG_OP = 'INSERT' THEN
    IF v_uid IS NOT NULL THEN NEW.created_by := v_uid; END IF;
    NEW.created_at := now();
    NEW.updated_at := now();
  ELSE
    NEW.created_by := OLD.created_by;
    NEW.created_at := OLD.created_at;
  END IF;

  -- 7a) Aprobar / rechazar: solo HSE (o sin sesión de usuario)
  IF TG_OP = 'INSERT' THEN
    IF NOT v_may_verify THEN
      IF NEW.status IN ('APROBADA', 'RECHAZADA') THEN
        RAISE EXCEPTION 'hse_submissions: solo HSE puede crear una entrega APROBADA o RECHAZADA' USING ERRCODE = '42501';
      END IF;
      NEW.verified_by := NULL;
      NEW.verified_at := NULL;
    END IF;
  ELSIF NEW.status IS DISTINCT FROM OLD.status AND NEW.status IN ('APROBADA', 'RECHAZADA') THEN
    IF NOT v_may_verify THEN
      RAISE EXCEPTION 'hse_submissions: solo HSE puede aprobar o rechazar' USING ERRCODE = '42501';
    END IF;
    NEW.verified_by := coalesce(v_uid, NEW.verified_by);
    NEW.verified_at := now();
  END IF;

  -- Anulación (solo llega aquí HSE o sin sesión): quién y cuándo
  IF TG_OP = 'UPDATE' AND NEW.voided AND NOT OLD.voided THEN
    NEW.voided_by := coalesce(v_uid, NEW.voided_by);
    NEW.voided_at := coalesce(NEW.voided_at, now());
  END IF;

  -- 6) y 7b) Estado: duplicados (solo INSERT) y estados permitidos por frecuencia
  IF t.frequency = 'ON_DEMAND' THEN
    IF TG_OP = 'INSERT' THEN
      IF NOT (NEW.status IN ('APROBADA', 'RECHAZADA') AND v_may_verify) THEN NEW.status := 'PENDIENTE'; END IF;
    ELSIF NEW.status NOT IN ('PENDIENTE', 'APROBADA', 'RECHAZADA') THEN
      RAISE EXCEPTION 'hse_submissions: estado % no válido para %', NEW.status, t.code USING ERRCODE = '23514';
    END IF;
  ELSIF TG_OP = 'INSERT' THEN
    NEW.status := 'ENTREGADA';
    IF NEW.dedupe_key IS NOT NULL AND NOT NEW.voided THEN
      PERFORM pg_advisory_xact_lock(hashtextextended(NEW.dedupe_key, 0));
      SELECT id, captured_at, clock_suspect INTO v_exist FROM public.hse_submissions
        WHERE dedupe_key = NEW.dedupe_key AND status = 'ENTREGADA' AND NOT voided
        FOR UPDATE;
      IF FOUND THEN
        IF (NEW.clock_suspect, NEW.captured_at) < (v_exist.clock_suspect, v_exist.captured_at) THEN
          PERFORM set_config('hse.demoting', 'on', true);
          UPDATE public.hse_submissions SET status = 'DUPLICADA' WHERE id = v_exist.id;
          PERFORM set_config('hse.demoting', 'off', true);
        ELSE
          NEW.status := 'DUPLICADA';
        END IF;
      END IF;
    END IF;
  ELSIF NEW.status NOT IN ('ENTREGADA', 'DUPLICADA') THEN
    RAISE EXCEPTION 'hse_submissions: estado % no válido para %', NEW.status, t.code USING ERRCODE = '23514';
  END IF;

  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.hse_submission_rules() FROM PUBLIC;
CREATE TRIGGER hse_submissions_rules BEFORE INSERT OR UPDATE ON public.hse_submissions
  FOR EACH ROW EXECUTE FUNCTION private.hse_submission_rules();

-- Al anular la ENTREGADA de una llave, sube la siguiente DUPLICADA (las no sospechosas primero, luego la captura más temprana)
CREATE FUNCTION private.hse_submission_promote() RETURNS trigger
  LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_next uuid;
BEGIN
  IF pg_trigger_depth() > 1 AND coalesce(current_setting('hse.demoting', true), '') = 'on' THEN
    RETURN NULL;
  END IF;
  IF OLD.dedupe_key IS NULL OR OLD.status <> 'ENTREGADA' OR OLD.voided
     OR (NEW.status = 'ENTREGADA' AND NOT NEW.voided AND NEW.dedupe_key IS NOT DISTINCT FROM OLD.dedupe_key) THEN
    RETURN NULL;
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(OLD.dedupe_key, 0));
  IF EXISTS (SELECT 1 FROM public.hse_submissions WHERE dedupe_key = OLD.dedupe_key AND status = 'ENTREGADA' AND NOT voided) THEN
    RETURN NULL;
  END IF;
  SELECT id INTO v_next FROM public.hse_submissions
    WHERE dedupe_key = OLD.dedupe_key AND status = 'DUPLICADA' AND NOT voided AND id <> NEW.id
    ORDER BY clock_suspect, captured_at, created_at, id
    LIMIT 1
    FOR UPDATE;
  IF FOUND THEN
    PERFORM set_config('hse.demoting', 'on', true);
    UPDATE public.hse_submissions SET status = 'ENTREGADA' WHERE id = v_next;
    PERFORM set_config('hse.demoting', 'off', true);
  END IF;
  RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION private.hse_submission_promote() FROM PUBLIC;
CREATE TRIGGER hse_submissions_promote AFTER UPDATE ON public.hse_submissions
  FOR EACH ROW EXECUTE FUNCTION private.hse_submission_promote();

-- hse_06 A2: ¿puede quien llama escribir sobre esta entrega? (existe, no está anulada, y es del equipo del proyecto o HSE)
CREATE FUNCTION private.hse_can_write_submission(p_submission_id uuid) RETURNS boolean
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT EXISTS (SELECT 1 FROM public.hse_submissions s
                 WHERE s.id = p_submission_id AND NOT s.voided
                   AND (private.is_project_team_member(s.project_id) OR private.hse_is_hse_staff()));
$$;
REVOKE ALL ON FUNCTION private.hse_can_write_submission(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.hse_can_write_submission(uuid) TO authenticated, service_role;

-- hse_06 A2: ¿es técnico activo de algún equipo de campo, o HSE? Puede dar de alta artículos.
CREATE FUNCTION private.hse_is_team_member() RETURNS boolean
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT private.hse_is_hse_staff()
      OR EXISTS (SELECT 1 FROM public.project_technicians pt JOIN public.collaborators c ON c.id = pt.collaborator_id
                  WHERE pt.team_id IS NOT NULL AND pt.is_active AND c.user_id = (SELECT auth.uid()));
$$;
REVOKE ALL ON FUNCTION private.hse_is_team_member() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.hse_is_team_member() TO authenticated, service_role;

-- ============================== 6) RLS y permisos de catálogo, artículos y entregas ==============================
ALTER TABLE public.hse_form_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hse_checklist_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hse_assets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hse_team_assets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hse_submissions ENABLE ROW LEVEL SECURITY;

CREATE POLICY hse_form_templates_select ON public.hse_form_templates FOR SELECT TO authenticated USING (true);
CREATE POLICY hse_checklist_items_select ON public.hse_checklist_items FOR SELECT TO authenticated USING (true);

-- hse_06 A3: artículos y asignaciones los ven los técnicos de campo y quien tiene hse:read (no los clientes)
CREATE POLICY hse_assets_select ON public.hse_assets FOR SELECT TO authenticated
  USING ((SELECT private.hse_is_team_member()) OR (SELECT private.has_permission('hse', 'read')));
CREATE POLICY hse_assets_insert ON public.hse_assets FOR INSERT TO authenticated WITH CHECK ((SELECT private.hse_is_team_member()));
CREATE POLICY hse_assets_update ON public.hse_assets FOR UPDATE TO authenticated
  USING ((SELECT private.hse_is_hse_staff())) WITH CHECK ((SELECT private.hse_is_hse_staff()));

CREATE POLICY hse_team_assets_select ON public.hse_team_assets FOR SELECT TO authenticated
  USING ((SELECT private.hse_is_team_member()) OR (SELECT private.has_permission('hse', 'read')));
CREATE POLICY hse_team_assets_insert ON public.hse_team_assets FOR INSERT TO authenticated WITH CHECK ((SELECT private.hse_is_hse_staff()));
CREATE POLICY hse_team_assets_update ON public.hse_team_assets FOR UPDATE TO authenticated
  USING ((SELECT private.hse_is_hse_staff())) WITH CHECK ((SELECT private.hse_is_hse_staff()));

-- hse_06 A2/A3: entregas. Leen el equipo y HSE; escriben el equipo y HSE; qué columnas y estados, lo decide el trigger.
CREATE POLICY hse_submissions_select ON public.hse_submissions FOR SELECT TO authenticated
  USING (private.hse_can_see_project(project_id));
CREATE POLICY hse_submissions_insert ON public.hse_submissions FOR INSERT TO authenticated
  WITH CHECK (private.is_project_team_member(project_id) OR (SELECT private.hse_is_hse_staff()));
CREATE POLICY hse_submissions_update ON public.hse_submissions FOR UPDATE TO authenticated
  USING (private.is_project_team_member(project_id) OR (SELECT private.hse_is_hse_staff()))
  WITH CHECK (private.is_project_team_member(project_id) OR (SELECT private.hse_is_hse_staff()));

REVOKE ALL ON public.hse_form_templates, public.hse_checklist_items, public.hse_assets, public.hse_team_assets, public.hse_submissions FROM anon;
REVOKE ALL ON public.hse_form_templates, public.hse_checklist_items, public.hse_assets, public.hse_team_assets, public.hse_submissions FROM authenticated;
GRANT SELECT ON public.hse_form_templates, public.hse_checklist_items TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.hse_assets, public.hse_team_assets, public.hse_submissions TO authenticated;
GRANT ALL ON public.hse_form_templates, public.hse_checklist_items, public.hse_assets, public.hse_team_assets, public.hse_submissions TO service_role;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['hse_form_templates', 'hse_checklist_items', 'hse_assets', 'hse_team_assets', 'hse_submissions'] LOOP
    EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column()',
                   'update_' || t || '_modtime', t);
    EXECUTE format('CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION private.audit_row_change()', t);
  END LOOP;
END $$;

-- ============================== 7) Tablas de detalle (101000 §1) ==============================
CREATE TABLE public.hse_submission_photos (
  id uuid PRIMARY KEY,
  submission_id uuid NOT NULL REFERENCES public.hse_submissions(id),
  photo_id uuid NOT NULL,
  position integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT hse_submission_photos_submission_photo_key UNIQUE (submission_id, photo_id));
COMMENT ON TABLE public.hse_submission_photos IS 'Fotos de una entrega HSE (opcionales; obligatorias en Reemplazo EPP; únicas evidencias de PT, JSA/AST y LOTO).';
COMMENT ON COLUMN public.hse_submission_photos.photo_id IS 'photos.id de la app, sin FK. Storage: field-photos/{project_id}/hse/{submission_id}/{photo_id}.jpg';

CREATE TABLE public.hse_checklist_answers (
  id uuid PRIMARY KEY,
  submission_id uuid NOT NULL REFERENCES public.hse_submissions(id),
  item_id uuid NOT NULL REFERENCES public.hse_checklist_items(id),
  state text,
  choice text[],
  text_value text,
  quantity numeric,
  expiry_date date,
  validity_date date,
  serial_number text,
  delivery_date date,
  manufacture_date date,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT hse_checklist_answers_state_valid CHECK (state IS NULL OR state IN ('OK', 'NO_OK', 'NA', 'B', 'V', 'R', 'D')),
  CONSTRAINT hse_checklist_answers_submission_item_key UNIQUE (submission_id, item_id));
CREATE INDEX hse_checklist_answers_item_idx ON public.hse_checklist_answers (item_id);
COMMENT ON TABLE public.hse_checklist_answers IS 'Respuestas de las listas de verificación HSE. El trigger hse_checklist_answers_state valida state contra answer_kind de la pregunta.';
COMMENT ON COLUMN public.hse_checklist_answers.state IS 'OK, NO_OK, NA (OK_NOK_NA); B, V, R, D, NA (BVRD_NA, cuerda); OK, NO_OK (OK_NOK); NULL en CHOICE, MULTI y TEXT';
COMMENT ON COLUMN public.hse_checklist_answers.validity_date IS 'Vigencia (documentos del vehículo); expiry_date es la caducidad (botiquín)';

CREATE TABLE public.hse_vital_signs (
  id uuid PRIMARY KEY,
  submission_id uuid NOT NULL REFERENCES public.hse_submissions(id),
  collaborator_id uuid REFERENCES public.collaborators(id),
  person_name text NOT NULL,
  company text,
  age smallint CHECK (age IS NULL OR age BETWEEN 0 AND 120),
  systolic smallint,
  diastolic smallint,
  heart_rate smallint,
  temperature_c numeric(4,1),
  spo2 smallint,
  out_of_range boolean NOT NULL DEFAULT false,
  signature_path text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT hse_vital_signs_sanity CHECK (
        (systolic IS NULL OR systolic BETWEEN 40 AND 300)
    AND (diastolic IS NULL OR diastolic BETWEEN 20 AND 200)
    AND (heart_rate IS NULL OR heart_rate BETWEEN 20 AND 250)
    AND (temperature_c IS NULL OR temperature_c BETWEEN 30 AND 45)
    AND (spo2 IS NULL OR spo2 BETWEEN 0 AND 100)));
CREATE INDEX hse_vital_signs_submission_idx ON public.hse_vital_signs (submission_id);
COMMENT ON TABLE public.hse_vital_signs IS 'Signos vitales por persona evaluada. Datos sensibles: SELECT solo para private.hse_can_read_health() (HSE con hse:read_health y RH con personal_data:read); UPDATE y anulación solo HSE. El técnico que registra puede insertar pero no leer; reenvía con INSERT simple, el trigger hse_vital_signs_resend ignora ids ya enviados.';
COMMENT ON COLUMN public.hse_vital_signs.collaborator_id IS 'NULL si la persona es externa';
COMMENT ON COLUMN public.hse_vital_signs.out_of_range IS 'Lo calcula el trigger hse_vital_signs_range: T/A 90/60 a 130/90, FC 60 a 90, temperatura 35.5 a 37.5, SpO2 >= 90 (límites inclusivos)';
COMMENT ON COLUMN public.hse_vital_signs.signature_path IS 'Firma de la persona evaluada. Storage: signatures/{project_id}/hse/{submission_id}/{id}.png';

CREATE TABLE public.hse_safety_talks (
  submission_id uuid PRIMARY KEY REFERENCES public.hse_submissions(id),
  instructor_name text NOT NULL,
  topic text NOT NULL,
  event_type text NOT NULL CHECK (event_type IN ('DIFUSION', 'CAMPANA', 'ATENCION_NC', 'RUTINA')),
  work_center text,
  duration_min integer CHECK (duration_min IS NULL OR duration_min >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now());
COMMENT ON TABLE public.hse_safety_talks IS 'Plática de seguridad (RS), 1:1 con la entrega. La firma del instructor es hse_submissions.signature_path.';

CREATE TABLE public.hse_safety_talk_attendees (
  id uuid PRIMARY KEY,
  submission_id uuid NOT NULL REFERENCES public.hse_submissions(id),
  collaborator_id uuid REFERENCES public.collaborators(id),
  full_name text NOT NULL,
  position text,
  company text,
  signature_path text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now());
CREATE INDEX hse_safety_talk_attendees_submission_idx ON public.hse_safety_talk_attendees (submission_id);
COMMENT ON TABLE public.hse_safety_talk_attendees IS 'Asistentes de la plática; cada uno firma su renglón en el teléfono de quien registra.';
COMMENT ON COLUMN public.hse_safety_talk_attendees.collaborator_id IS 'NULL si el asistente es externo';
COMMENT ON COLUMN public.hse_safety_talk_attendees.signature_path IS 'Storage: signatures/{project_id}/hse/{submission_id}/{id}.png';

CREATE TABLE public.hse_anchor_installations (
  submission_id uuid PRIMARY KEY REFERENCES public.hse_submissions(id),
  client text,
  project_activity text,
  turbine_height_m numeric(6,1) CHECK (turbine_height_m IS NULL OR turbine_height_m >= 0),
  vertical_technician_id uuid REFERENCES public.collaborators(id),
  rope_model text,
  rope_serial text,
  rope_year smallint,
  carabiner_model text,
  carabiner_serial text,
  carabiner_year smallint,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now());
COMMENT ON TABLE public.hse_anchor_installations IS 'Cabecera (instalación de anclaje) por torre, 1:1 con la entrega. Las 15 verificaciones van en hse_checklist_answers.';

CREATE TABLE public.hse_vehicle_inspections (
  submission_id uuid PRIMARY KEY REFERENCES public.hse_submissions(id),
  vehicle_id uuid REFERENCES public.vehicles(id),
  brand_model_year text,
  plates text,
  odometer_km integer CHECK (odometer_km IS NULL OR odometer_km >= 0),
  fuel_level text CHECK (fuel_level IS NULL OR fuel_level IN ('E', '1/4', '1/2', '3/4', 'F')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now());
COMMENT ON TABLE public.hse_vehicle_inspections IS 'Inspección de vehículo, 1:1 con la entrega. Documentos y puntos van en hse_checklist_answers.';

CREATE TABLE public.hse_extinguisher_inspections (
  submission_id uuid PRIMARY KEY REFERENCES public.hse_submissions(id),
  extinguisher_code text,
  area text,
  capacity text,
  agent text,
  current_service date,
  next_service date,
  hydro_last date,
  hydro_next date,
  anomalies text,
  corrective_actions text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now());
COMMENT ON TABLE public.hse_extinguisher_inspections IS 'Inspección de extintor, 1:1 con la entrega. Las 8 casillas van en hse_checklist_answers.';

CREATE TABLE public.hse_rope_inspections (
  submission_id uuid PRIMARY KEY REFERENCES public.hse_submissions(id),
  model text,
  serial_number text,
  manufacture_year smallint,
  purchase_date date,
  first_use_date date,
  manufacturer text,
  next_review_date date,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now());
COMMENT ON TABLE public.hse_rope_inspections IS 'Inspección de cuerda, 1:1 con la entrega. Los puntos B/V/R/D van en hse_checklist_answers.';

CREATE TABLE public.hse_ppe_replacement_items (
  id uuid PRIMARY KEY,
  submission_id uuid NOT NULL REFERENCES public.hse_submissions(id),
  equipment text NOT NULL,
  size text,
  reason text NOT NULL CHECK (reason IN ('DESGASTE', 'DANO_ACCIDENTAL', 'PERDIDA', 'DEFECTO_FABRICA', 'FIN_VIDA_UTIL', 'CAMBIO_TALLA', 'OTRO')),
  reason_other text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT hse_ppe_replacement_items_other_needs_text CHECK (reason <> 'OTRO' OR nullif(btrim(reason_other), '') IS NOT NULL));
CREATE INDEX hse_ppe_replacement_items_submission_idx ON public.hse_ppe_replacement_items (submission_id);
COMMENT ON TABLE public.hse_ppe_replacement_items IS 'Equipos solicitados en un Reemplazo de EPP (uno o varios por entrega).';
COMMENT ON COLUMN public.hse_ppe_replacement_items.reason_other IS 'Obligatorio (no vacío) cuando reason = OTRO';

-- Anulación de los renglones N:1 (no se borran)
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['hse_submission_photos', 'hse_checklist_answers', 'hse_vital_signs', 'hse_safety_talk_attendees',
                           'hse_ppe_replacement_items'] LOOP
    EXECUTE format('ALTER TABLE public.%I ADD COLUMN voided boolean NOT NULL DEFAULT false, '
                   'ADD COLUMN voided_at timestamptz, ADD COLUMN voided_by uuid', t);
    EXECUTE format('ALTER TABLE public.%I ADD CONSTRAINT %I CHECK (NOT voided OR voided_at IS NOT NULL)', t, t || '_void_needs_timestamp');
  END LOOP;
END $$;

-- ============================== 8) Validaciones de los detalles (101000 §2, sin cambios) ==============================
CREATE FUNCTION private.hse_checklist_answer_state() RETURNS trigger
  LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
DECLARE
  v_kind text;
  v_options jsonb;
  v_allowed text[];
  v_item_template uuid;
  v_ok boolean;
BEGIN
  SELECT answer_kind, options, template_id INTO v_kind, v_options, v_item_template FROM public.hse_checklist_items WHERE id = NEW.item_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'hse_checklist_answers: la pregunta % no existe', NEW.item_id USING ERRCODE = '23503';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.hse_submissions WHERE id = NEW.submission_id AND template_id = v_item_template) THEN
    RAISE EXCEPTION 'hse_checklist_answers: la pregunta % no pertenece a la plantilla de la entrega %', NEW.item_id, NEW.submission_id
      USING ERRCODE = '23514';
  END IF;
  v_ok := CASE v_kind
    WHEN 'OK_NOK_NA' THEN NEW.state IN ('OK', 'NO_OK', 'NA')
    WHEN 'BVRD_NA'   THEN NEW.state IN ('B', 'V', 'R', 'D', 'NA')
    WHEN 'OK_NOK'    THEN NEW.state IN ('OK', 'NO_OK')
    ELSE NEW.state IS NULL
  END;
  IF NOT coalesce(v_ok, false) THEN
    RAISE EXCEPTION 'hse_checklist_answers: state % no es válido para una pregunta %', coalesce(NEW.state, 'NULL'), v_kind
      USING ERRCODE = '23514';
  END IF;
  v_allowed := CASE WHEN jsonb_typeof(v_options) = 'array' THEN ARRAY(SELECT jsonb_array_elements_text(v_options)) ELSE '{}'::text[] END;
  v_ok := CASE v_kind
    WHEN 'CHOICE' THEN cardinality(NEW.choice) = 1 AND NEW.choice <@ v_allowed
    WHEN 'MULTI'  THEN NEW.choice IS NULL OR NEW.choice <@ v_allowed
    ELSE NEW.choice IS NULL
  END;
  IF NOT coalesce(v_ok, false) THEN
    RAISE EXCEPTION 'hse_checklist_answers: choice % no es válido para una pregunta % con opciones %', coalesce(NEW.choice::text, 'NULL'), v_kind,
      coalesce(v_options::text, 'NULL') USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.hse_checklist_answer_state() FROM PUBLIC;
CREATE TRIGGER hse_checklist_answers_state BEFORE INSERT OR UPDATE ON public.hse_checklist_answers
  FOR EACH ROW EXECUTE FUNCTION private.hse_checklist_answer_state();

CREATE FUNCTION private.hse_vital_signs_range() RETURNS trigger
  LANGUAGE plpgsql SET search_path TO ''
AS $$
BEGIN
  NEW.out_of_range :=
       coalesce(NEW.systolic NOT BETWEEN 90 AND 130, false)
    OR coalesce(NEW.diastolic NOT BETWEEN 60 AND 90, false)
    OR coalesce(NEW.heart_rate NOT BETWEEN 60 AND 90, false)
    OR coalesce(NEW.temperature_c NOT BETWEEN 35.5 AND 37.5, false)
    OR coalesce(NEW.spo2 < 90, false);
  RETURN NEW;
END;
$$;
CREATE TRIGGER hse_vital_signs_range BEFORE INSERT OR UPDATE ON public.hse_vital_signs
  FOR EACH ROW EXECUTE FUNCTION private.hse_vital_signs_range();

-- Reenvío idempotente de signos vitales con INSERT simple (ON CONFLICT exigiría SELECT, que el técnico no tiene)
CREATE FUNCTION private.hse_vital_signs_resend() RETURNS trigger
  LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.hse_vital_signs WHERE id = NEW.id AND submission_id = NEW.submission_id)
     AND private.hse_can_write_submission(NEW.submission_id) THEN
    RETURN NULL;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.hse_vital_signs_resend() FROM PUBLIC;
CREATE TRIGGER hse_vital_signs_resend BEFORE INSERT ON public.hse_vital_signs
  FOR EACH ROW EXECUTE FUNCTION private.hse_vital_signs_resend();

CREATE FUNCTION private.hse_detail_void_stamp() RETURNS trigger
  LANGUAGE plpgsql SET search_path TO ''
AS $$
BEGIN
  IF NEW.voided AND (TG_OP = 'INSERT' OR NOT OLD.voided) THEN
    NEW.voided_by := coalesce(auth.uid(), NEW.voided_by);
    NEW.voided_at := now();
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.hse_detail_void_stamp() FROM PUBLIC;
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['hse_submission_photos', 'hse_checklist_answers', 'hse_vital_signs', 'hse_safety_talk_attendees',
                           'hse_ppe_replacement_items'] LOOP
    EXECUTE format('CREATE TRIGGER hse_detail_void_stamp BEFORE INSERT OR UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION private.hse_detail_void_stamp()', t);
  END LOOP;
END $$;

-- ============================== 9) Funciones de acceso de los detalles (101000 §3, adaptadas) ==============================
-- hse_06 A3: leen los detalles quienes ven la entrega (equipo del proyecto o HSE)
CREATE FUNCTION private.hse_can_read_submission(p_submission_id uuid) RETURNS boolean
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT EXISTS (SELECT 1 FROM public.hse_submissions s
                 WHERE s.id = p_submission_id AND private.hse_can_see_project(s.project_id));
$$;
REVOKE ALL ON FUNCTION private.hse_can_read_submission(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.hse_can_read_submission(uuid) TO authenticated, service_role;

-- hse_06 A4: datos de salud = HSE con «Ver signos vitales» o RH con datos personales (TI no, RN-PER-05)
CREATE FUNCTION private.hse_can_read_health() RETURNS boolean
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $$
  SELECT private.has_permission('hse', 'read_health') OR private.has_permission('personal_data', 'read');
$$;
REVOKE ALL ON FUNCTION private.hse_can_read_health() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.hse_can_read_health() TO authenticated, service_role;
COMMENT ON FUNCTION private.hse_can_read_health() IS 'HSE (hse:read_health) o RH (personal_data:read). Solo ellos ven signos vitales; TI no (RN-PER-05).';

-- ============================== 10) RLS de los detalles (101000 §4, adaptada) ==============================
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['hse_submission_photos', 'hse_checklist_answers', 'hse_vital_signs', 'hse_safety_talks', 'hse_safety_talk_attendees',
                           'hse_anchor_installations', 'hse_vehicle_inspections', 'hse_extinguisher_inspections',
                           'hse_rope_inspections', 'hse_ppe_replacement_items'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON public.%I FROM anon, authenticated', t);
    EXECUTE format('GRANT SELECT, INSERT, UPDATE ON public.%I TO authenticated', t);
    EXECUTE format('GRANT ALL ON public.%I TO service_role', t);
    EXECUTE format('CREATE TRIGGER %I BEFORE UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column()',
                   'update_' || t || '_modtime', t);
    EXECUTE format('CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION private.audit_row_change()', t);
    IF t <> 'hse_vital_signs' THEN
      EXECUTE format('CREATE POLICY %I ON public.%I FOR SELECT TO authenticated USING ((SELECT private.hse_can_read_submission(submission_id)))',
                     t || '_select', t);
      EXECUTE format('CREATE POLICY %I ON public.%I FOR INSERT TO authenticated WITH CHECK ((SELECT private.hse_can_write_submission(submission_id)))',
                     t || '_insert', t);
      EXECUTE format('CREATE POLICY %I ON public.%I FOR UPDATE TO authenticated USING ((SELECT private.hse_is_hse_staff())) WITH CHECK ((SELECT private.hse_is_hse_staff()))',
                     t || '_update', t);
    END IF;
  END LOOP;
END $$;

-- Signos vitales: el técnico inserta; leen HSE y RH; corrige y anula HSE con «Ver signos vitales» (hse_06 A4)
CREATE POLICY hse_vital_signs_select ON public.hse_vital_signs FOR SELECT TO authenticated
  USING ((SELECT private.hse_can_read_health()));
CREATE POLICY hse_vital_signs_insert ON public.hse_vital_signs FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.hse_can_write_submission(submission_id)));
CREATE POLICY hse_vital_signs_update ON public.hse_vital_signs FOR UPDATE TO authenticated
  USING ((SELECT private.has_permission('hse', 'read_health'))) WITH CHECK ((SELECT private.has_permission('hse', 'read_health')));

-- ============================== 11) Catálogo inicial (102000, sin cambios) ==============================
CREATE FUNCTION private.hse_seed_catalog() RETURNS void
  LANGUAGE plpgsql SET search_path TO ''
AS $$
DECLARE
  ns constant uuid := '0b1f3a00-feca-4360-8d1e-7a5e0b1f3a36';
BEGIN
  INSERT INTO public.hse_form_templates (id, code, version, official_code, title, frequency, scope, due_day, due_time, active)
  SELECT private.uuid_v5(ns, 'hse-template|' || v.code || '|' || v.version), v.code, v.version, v.official_code, v.title, v.frequency, v.scope, v.due_day, v.due_time, true
  FROM (VALUES
    ('SIGNOS_VITALES', '00', 'VND-F11-PLN-SST-02', 'Control de signos vitales',                           'DAILY',     'TEAM',   NULL::smallint, '20:00'::time),
    ('PLATICA',        '01', 'VND-F04-PLN-SST-02', 'Plática de seguridad (RS)',                           'DAILY',     'TEAM',   NULL,           '20:00'),
    ('CABECERA',       '01', 'VND-F09-PLN-SST-02', 'Lista de verificación de instalación de cabeceras',   'PER_TOWER', 'TEAM',   NULL,           '20:00'),
    ('VEHICULO',       '00', NULL,                 'Revisión de vehículo',                                'MONTHLY',   'TEAM',   6,              NULL),
    ('EPP',            '03', 'VND-F03-PLN-SST-02', 'Revisión de equipos',                                 'MONTHLY',   'PERSON', 6,              NULL),
    ('EXTINTOR',       '02', 'GS-F16-PLN-SST-02',  'Programa de revisión de los equipos contra incendios', 'MONTHLY',   'TEAM',   6,              NULL),
    ('BOTIQUIN',       '05', 'VND-F07-PLN-SST-02', 'Revisión botiquín completo',                          'MONTHLY',   'TEAM',   6,              NULL),
    ('CUERDA',         '00', 'VND-F19-PLN-SST-02', 'Inspección de cuerda',                                'MONTHLY',   'TEAM',   6,              NULL),
    ('REEMPLAZO_EPP',  '00', NULL,                 'Reemplazo de EPP',                                    'ON_DEMAND', 'PERSON', NULL,           NULL),
    ('PT',             '00', NULL,                 'Permiso de trabajo (PT)',                             'DAILY',     'TEAM',   NULL,           '20:00'),
    ('JSA_AST',        '00', NULL,                 'JSA / AST',                                           'DAILY',     'TEAM',   NULL,           '20:00'),
    ('LOTO',           '00', NULL,                 'LOTO (bloqueo y etiquetado)',                         'PER_TOWER', 'TEAM',   NULL,           '20:00')
  ) AS v(code, version, official_code, title, frequency, scope, due_day, due_time)
  ON CONFLICT (id) DO UPDATE SET
    official_code = EXCLUDED.official_code, title = EXCLUDED.title, frequency = EXCLUDED.frequency,
    scope = EXCLUDED.scope, due_day = EXCLUDED.due_day, due_time = EXCLUDED.due_time, updated_at = now();

  INSERT INTO public.hse_checklist_items
    (id, template_id, section, position, item_code, label, answer_kind, options,
     asks_quantity, asks_expiry, asks_serial, asks_dates, asks_validity, non_negotiable)
  SELECT private.uuid_v5(ns, 'hse-item|' || s.code || '|' || s.version || '|' || s.prefix || '-' || lpad(x.pos::text, 2, '0')),
         private.uuid_v5(ns, 'hse-template|' || s.code || '|' || s.version),
         split_part(x.raw, '^', 1),
         x.pos,
         s.prefix || '-' || lpad(x.pos::text, 2, '0'),
         split_part(x.raw, '^', 2),
         coalesce(nullif(split_part(x.raw, '^', 4), ''), s.kind),
         nullif(split_part(x.raw, '^', 5), '')::jsonb,
         split_part(x.raw, '^', 3) LIKE '%Q%',
         split_part(x.raw, '^', 3) LIKE '%E%',
         split_part(x.raw, '^', 3) LIKE '%S%',
         split_part(x.raw, '^', 3) LIKE '%D%',
         split_part(x.raw, '^', 3) LIKE '%V%',
         split_part(x.raw, '^', 3) LIKE '%N%'
  FROM (VALUES
    ('VEHICULO', '00', 'VEH', 'OK_NOK_NA', ARRAY[
      'Documentos^Licencia de conducir^V',
      'Documentos^Póliza de seguro^V',
      'Documentos^Tarjeta de circulación^V',
      'Documentos^Verificación ambiental^V',
      'Documentos^Comprobante de último mantenimiento^V',
      'Elementos de puertas^Manijas',
      'Elementos de puertas^Seguros',
      'Elementos de puertas^Elevadores del cristal',
      'Elementos de puertas^Bisagras',
      'Elementos de exterior^Medallón',
      'Elementos de exterior^Parabrisas',
      'Elementos de exterior^Espejo retrovisor',
      'Elementos de exterior^Espejos laterales',
      'Elementos de exterior^Limpia parabrisas',
      'Elementos de exterior^Neumáticos',
      'Elementos de exterior^Rines',
      'Elementos de exterior^Tuercas/birlos de las llantas',
      'Elementos de exterior^Tapones de llantas',
      'Elementos de exterior^Tapón del tanque de combustible',
      'Elementos de exterior^Placas',
      'Elementos de exterior^Carrocería en buenas condiciones',
      'Combustible^Aceite de motor',
      'Combustible^Anticongelante',
      'Combustible^Gasolina/Diesel',
      'Combustible^Nivel del agua',
      'Combustible^Nivel de líquido de freno',
      'Elementos interior^Indicadores de tablero funcional (tacómetro, medidor de combustible, luces de alarma, etc.) / Indicadores operativos',
      'Elementos interior^Cinturones de seguridad^N',
      'Elementos interior^Asientos',
      'Elementos interior^Tapetes',
      'Elementos interior^Claxon^N',
      'Elementos interior^Clutch',
      'Elementos interior^Freno de servicio^N',
      'Elementos interior^Freno estacionario^N',
      'Elementos interior^Radio',
      'Elementos interior^Orden y limpieza de cabina',
      'Elementos interior^Manijas y elevadores de cristal',
      'Sistema de luces^Direccionales',
      'Sistema de luces^Luces intermitentes',
      'Sistema de luces^Luces cortas',
      'Sistema de luces^Luz baja y alta^N',
      'Sistema de luces^Luces de freno^N',
      'Sistema de luces^Luces reversas',
      'Sistema de luces^Calaveras delanteras',
      'Sistema de luces^Calaveras traseras',
      'Accesorios de seguridad^Neumático de repuesto',
      'Accesorios de seguridad^Extintor',
      'Accesorios de seguridad^Botiquín de primeros auxilios',
      'Accesorios de seguridad^Gato hidráulico y llave',
      'Accesorios de seguridad^Señalización de emergencia (triángulo de seguridad) o conos de seguridad',
      'Accesorios de seguridad^Alarma de retroceso']),
    ('EPP', '03', 'EPP', 'OK_NOK_NA', ARRAY[
      'Equipo^Casco con barbuquejo para trabajos en alturas^SD',
      'Equipo^Arnés^SD',
      'Equipo^Cabos de anclaje^SD',
      'Equipo^Anticaídas^SD',
      'Equipo^Posicionador de trabajo^SD',
      'Equipo^Retráctil^SD',
      'Equipo^Guantes de protección mecánica e impacto^SD',
      'Equipo^Guantes para cuerdas^SD',
      'Equipo^Mascarilla^SD',
      'Equipo^Lentes de seguridad^SD',
      'Equipo^Protectores auditivos^SD',
      'Equipo^Polainas o viboreras^SD',
      'Equipo^Chaleco de seguridad^SD',
      'Equipo^Rodilleras^SD',
      'Equipo^Linterna frontal^SD',
      'Equipo^Mosquetón (12)^SD',
      'Equipo^Cintas anti trauma^SD',
      'Equipo^Mochila o bolsa porta equipos^SD',
      'Equipo^Ropa de trabajo^SD',
      'Equipo^Calzado de seguridad^SD',
      'Equipo^Eslinga^SD',
      'Equipo^Dispositivo anticaída para línea flexible^SD',
      'Equipo^Absorbedor de energía^SD',
      'Equipo^Descensor autofrenante o de palanca^SD',
      'Equipo^Bloqueador tipo puño^SD',
      'Equipo^Pedal de ascensión^SD',
      'Equipo^Bloqueador ventral de sujeción^SD',
      'Equipo^Elemento de amarre^SD',
      'Equipo^Asiento para trabajos en alturas^SD',
      'Equipo^Sujetador de herramientas^SD',
      'Equipo^Polea simple^SD',
      'Equipo^Polea bloqueadora^SD',
      'Equipo^Bolsa porta herramientas^SD',
      'Equipo^Guantes dieléctricos clase 0^SD',
      'Equipo^Careta dieléctrica^SD',
      'Equipo^Traje contra arco eléctrico^SD']),
    ('BOTIQUIN', '05', 'BOT', 'OK_NOK_NA', ARRAY[
      'Material seco^Paquete de algodón torunda estéril^Q',
      'Material seco^Paquete de algodón absorbente^Q',
      'Material seco^Apósito de tela o vendas adhesivas^Q',
      'Material seco^Gasas de 10x10 cm^Q',
      'Material seco^Gasas de 5x7.5 cm^Q',
      'Material seco^Compresas de gasa de 10x10 cm^Q',
      'Material seco^Tela adhesiva^Q',
      'Material seco^Abatelenguas^Q',
      'Material seco^Gasa con algodón absorbente^Q',
      'Material seco^Vendas de rollo elástica de 10x5 cm^Q',
      'Material seco^Venda de rollo elástica de 5x5 cm^Q',
      'Material seco^Paquete de curitas^Q',
      'Material seco^Caja de isótopos^Q',
      'Material seco^Cinta micropore^Q',
      'Material líquido^Solución antiséptica^QE',
      'Material líquido^Agua oxigenada^QE',
      'Material líquido^Violeta de genciana/tintura de yodo^QE',
      'Material líquido^Alcohol^QE',
      'Material líquido^Jabón neutro líquido / jabón quirúrgico^QE',
      'Material líquido^Vaselina^QE',
      'Material líquido^Solución estéril inyectable/lava ojos^QE',
      'Adicionales^Gel antibacterial^QE',
      'Adicionales^Manta térmica^QE',
      'Adicionales^Compresa fría/caliente desechables^QE',
      'Equipo de protección personal^Guantes de látex^Q',
      'Equipo de protección personal^Cubrebocas^Q',
      'Instrumental^Tijeras Mayo recta^Q',
      'Instrumental^Pinza recta Kelly^Q',
      'Instrumental^Tijera de botón^Q',
      'Instrumental^Pinzas de disección sin dientes^Q',
      'Instrumental^Ligadura de hule^Q',
      'Instrumental^Jeringas desechables con agujas^Q',
      'Instrumental^Lava ojos^Q',
      'Instrumental^Férula moldeable^Q']),
    ('CUERDA', '00', 'CUE', 'BVRD_NA', ARRAY[
      'Observaciones previas^Comprobar la presencia y la legibilidad del número de serie y del marcado CE. Compruebe que no se haya superado la vida útil del producto. Compare con un aparato nuevo la ausencia de modificación o pérdida de un elemento.',
      'Observaciones previas^Comprobar que no se haya superado la vida útil del producto.',
      'Revisión del estado de la funda^Revisar el estado de la funda en toda la longitud de la cuerda. Asegurar que no presenta ningún corte, quemadura, hilos deshilachados, zonas despeluchadas o rastros de productos químicos.',
      'Revisión del estado del alma^Realizar un control táctil del alma, en toda la longitud de la cuerda, esto permitirá detectar las zonas donde el alma está deteriorada (puntos duros, abultamientos, zonas blandas o aplastadas).',
      'Revisión de las fundas plásticas y de los terminales cosidos^Comprobar el estado de las fundas plásticas (desgaste, cortes).',
      'Revisión de las fundas plásticas y de los terminales cosidos^Comprobar el estado de los terminales cosidos y de las costuras de seguridad (por encima/por debajo). Detecte cualquier hilo flojo, desgastado o cortado.']),
    ('CABECERA', '01', 'CAB', 'OK_NOK', ARRAY[
      'Listado de verificación^La cinta cosida se encuentra en buen estado, inspeccionados y dentro del periodo de su vida útil.',
      'Listado de verificación^Los conectores se encuentran en buen estado, inspeccionados y dentro del periodo de su vida útil.',
      'Listado de verificación^La cuerda se encuentra en buen estado, inspeccionados y dentro del periodo de su vida útil.',
      'Listado de verificación^El nudo de cabecera está bien hecho (bien tejido, no hay cuerdas sobrepuestas, el chicote sobrante es al menos del mismo tamaño del nudo).',
      'Listado de verificación^El tendido de cuerdas se encuentra protegido de aristas, bordes cortantes o tornillería que pudiera generar daños en la misma.',
      'Listado de verificación^Garantizar que la longitud de cuerda sea igual o mayor a la altura de la turbina y que estas lleguen al piso (para el caso de palas y/o torre).',
      'Listado de verificación^Estructura de anclaje de cabecera^^MULTI^["Orejetas de multiplicadora","Viga estructural de nacelle","Soporte de polipasto","Puntos fijos en exterior de nacelle"]',
      'Listado de verificación^Tipo de anclaje a utilizar con cinta^^MULTI^["Tipo canasta","Alondra","Ahorque","Otro"]',
      'Listado de verificación^Material de conector^^CHOICE^["Acero","Aluminio"]',
      'Listado de verificación^Tipo de conector^^CHOICE^["Manual","Dual-lock","Triact-lock","Ball-lock"]',
      'Listado de verificación^Diseño del conector^^CHOICE^["Simétrico","Asimétrico","Tipo pera"]',
      'Listado de verificación^Nudo de cabecera^^CHOICE^["Ocho simple","Ocho doble oreja","Nueve"]',
      'Listado de verificación^El tendido de trabajo requiere de^^MULTI^["Ecualización de carga","Desvío de cuerda","Fraccionamiento"]',
      'Listado de verificación^Ecualización, describa el punto auxiliar y el nudo utilizado.^^TEXT',
      'Listado de verificación^Desvío de cuerda, describa el punto auxiliar y verifique que el ángulo no sea menor a 120º.^^TEXT']),
    ('EXTINTOR', '02', 'EXT', 'OK_NOK_NA', ARRAY[
      'Revisión^Ubicación y accesibilidad',
      'Revisión^Señalizado',
      'Revisión^Precinto',
      'Revisión^Manómetro',
      'Revisión^Accionamiento',
      'Revisión^Daños físicos',
      'Revisión^Etiqueta informativa',
      'Revisión^Collarín'])
  ) AS s(code, version, prefix, kind, items)
  CROSS JOIN LATERAL unnest(s.items) WITH ORDINALITY AS x(raw, pos)
  ON CONFLICT (id) DO UPDATE SET
    template_id = EXCLUDED.template_id, section = EXCLUDED.section, position = EXCLUDED.position, item_code = EXCLUDED.item_code,
    label = EXCLUDED.label, answer_kind = EXCLUDED.answer_kind, options = EXCLUDED.options,
    asks_quantity = EXCLUDED.asks_quantity, asks_expiry = EXCLUDED.asks_expiry, asks_serial = EXCLUDED.asks_serial,
    asks_dates = EXCLUDED.asks_dates, asks_validity = EXCLUDED.asks_validity, non_negotiable = EXCLUDED.non_negotiable,
    updated_at = now();
END
$$;
COMMENT ON FUNCTION private.hse_seed_catalog() IS 'Siembra (UPSERT idempotente) el catálogo de los formatos HSE con ids UUIDv5 deterministas';
REVOKE ALL ON FUNCTION private.hse_seed_catalog() FROM PUBLIC, anon, authenticated;

SELECT private.hse_seed_catalog();

-- ============================== 12) Permiso de signos vitales y archivos de HSE (hse_06 A4, A5) ==============================
INSERT INTO public.module_actions (module_code, action, description) VALUES ('hse', 'read_health', 'Ver signos vitales');
INSERT INTO public.role_permissions (role_key, module_code, action) VALUES ('hse', 'hse', 'read_health'), ('hse_aux', 'hse', 'read_health');

-- HSE lee las fotos y firmas de la carpeta /hse/ de los proyectos que ve
CREATE POLICY hse_files_select ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id IN ('field-photos', 'signatures') AND split_part(name, '/', 2) = 'hse'
         AND (SELECT private.has_permission('hse', 'read'))
         AND private.try_uuid(split_part(name, '/', 1)) IN (SELECT private.visible_project_ids()));

-- ============================== 13) Verificación ==============================
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM pg_class WHERE relnamespace = 'public'::regnamespace AND relrowsecurity AND relname LIKE 'hse\_%') = 15,
         'hse_06: no quedaron las 15 tablas con RLS';
  ASSERT (SELECT count(*) FROM public.hse_form_templates) = 12 AND (SELECT count(*) FROM public.hse_checklist_items) = 150,
         'hse_06: el catálogo no tiene 12 formatos y 150 preguntas';
  -- mismos ids que calcula la app (uuid5 de Python con el namespace de la app)
  ASSERT (SELECT id FROM public.hse_form_templates WHERE code = 'PLATICA') = 'c1ce0c71-ebde-58ac-8deb-7945dc644c0f',
         'hse_06: el UUIDv5 de la plantilla no coincide con el de la app';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'private'::regnamespace AND p.proname LIKE 'hse\_%'
                       AND p.prosrc ~ '\mis_admin\M|\mis_dev\M|can_write_project\(|private\.hse_staff\M'),
         'hse_06: una función HSE usa is_admin, is_dev, can_write_project o hse_staff';
END $$;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP POLICY hse_files_select ON storage.objects;
--   DELETE FROM public.role_permissions WHERE module_code = 'hse' AND action = 'read_health';
--   DELETE FROM public.module_actions WHERE module_code = 'hse' AND action = 'read_health';
--   DROP TABLE public.hse_submission_photos, public.hse_checklist_answers, public.hse_vital_signs, public.hse_safety_talks,
--     public.hse_safety_talk_attendees, public.hse_anchor_installations, public.hse_vehicle_inspections,
--     public.hse_extinguisher_inspections, public.hse_rope_inspections, public.hse_ppe_replacement_items,
--     public.hse_submissions, public.hse_team_assets, public.hse_assets, public.hse_checklist_items, public.hse_form_templates;
--   ALTER TABLE public.projects_backoffice DROP CONSTRAINT projects_backoffice_time_zone_valid;
--   DROP FUNCTION private.hse_seed_catalog(), private.hse_can_read_health(), private.hse_can_read_submission(uuid),
--     private.hse_detail_void_stamp(), private.hse_vital_signs_resend(), private.hse_vital_signs_range(),
--     private.hse_checklist_answer_state(), private.hse_is_team_member(), private.hse_can_write_submission(uuid),
--     private.hse_submission_promote(), private.hse_submission_rules(), private.hse_asset_id_contract(),
--     private.hse_can_see_project(uuid), private.hse_is_hse_staff(), private.is_valid_time_zone(text), private.uuid_v5(uuid, text);
-- COMMIT;
