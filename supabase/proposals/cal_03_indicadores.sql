-- cal_03_indicadores.sql  (APLICADO en avances-norm-db el 2026-12-16; pruebas 18 a 31 en verde)
-- Bloque 4 (Calidad), parte 3: indicadores de Calidad y HSE y reporte mensual a Dirección. docs/MODELO_DATOS_PORTAL.md
-- §6.3; docs/REGLAS_DE_NEGOCIO.md RN-KPI-01 a 14 y la tabla de los 21 indicadores (libro de KPI del 15-dic).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • 4 tablas: kpi_definitions (con los 21 indicadores), kpi_monthly_snapshots (foto del mes), kpi_monthly_reports y
--     kpi_report_signoffs. DDL generado del spec del diagrama V6 (spec2sql.mjs cal03).
--   • Vista kpi_monthly_results: valor, semáforo y acumulado del año de cada foto (RN-KPI-02 a 05).
--   • Bucket privado kpi-reports para el PDF del reporte mensual.
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Los 21 indicadores del libro con su meta y umbral de arranque (RN-KPI-08). Los porcentajes llevan multiplicador 100,
--      así meta y umbral se escriben como en el libro (100 y 90, no 1 y 0.9). CAL-04 va en puntos (×1), CAL-07 por cada
--      100 servicios (×100), SEG-03 por 200,000 horas-hombre y SEG-10 en días (×1). Manuales: CAL-02, CAL-10 y CAL-11
--      (RN-KPI-09); los demás se calculan.
--   D2 Metas, umbrales, nombre, unidad y referencia los editan la cabeza de Calidad (rol quality) en los CAL y la de HSE
--      (rol hse) en los SEG. Código, área, dirección y modo de captura no cambian. La base del TRIR vive en
--      business_parameters (trir_base_hours): el multiplicador de SEG-03 la sigue solo y no se edita aparte.
--   D3 Foto del mes: guarda numerador, denominador, multiplicador, meta y umbral de ese mes, para que el color no cambie si
--      después se mueve la meta (RN-KPI-06). Los manuales los captura quien escribe en el área; los calculados los guarda
--      el portal al cerrar el mes (las funciones de cálculo llegan con cada fuente: NC, accesos, app, HSE). Sin
--      denominador = «sin datos», nunca 0 (RN-KPI-03). Acumulado = suma de numeradores ÷ suma de denominadores (RN-KPI-04).
--      Desglose opcional por cliente, parque y servicio; todo vacío = total del mes (RN-KPI-05).
--   D4 Reporte mensual (RN-KPI-14): lo escriben Calidad y HSE; firman «elaboró Calidad» (rol quality), «elaboró HSE»
--      (rol hse, no hse_aux) y al final «revisó y aprobó Dirección» (rol direccion), solo después de las dos. Cada firma
--      sella quién y cuándo y ya no cambia.
--   D5 Mes cerrado = reporte aprobado por Dirección. Desde ahí ni las fotos ni el reporte cambian por el portal; el
--      recálculo explícito queda solo para el sistema (RN-KPI-06).
--   D6 Ven los indicadores de su área quienes leen Calidad (quality:read) o HSE (hse:read); Dirección y TI ven los dos.
--      El reporte y sus firmas los ven los dos lados. El personal en general y el cliente no ven nada.
--
-- Pruebas: docker/local-db/tests/31_cal_03_indicadores.sql

BEGIN;

-- 1) Tablas (generadas de final_spec.mjs con spec2sql.mjs cal03) ---------------------------------------------------------

CREATE TABLE public.kpi_definitions (
  code text PRIMARY KEY CHECK (code ~ '^(CAL|SEG)-[0-9]{2}$'),
  area text NOT NULL CHECK (area IN ('calidad', 'hse')),
  name text NOT NULL,
  unit text NOT NULL,
  direction text NOT NULL CHECK (direction IN ('mayor_mejor', 'menor_mejor')),
  multiplier numeric NOT NULL CHECK (multiplier > 0),
  capture_mode text NOT NULL CHECK (capture_mode IN ('calculado', 'manual')),
  target numeric,
  warning_threshold numeric,
  standard_ref text,
  CHECK (target IS NULL OR warning_threshold IS NULL OR CASE direction WHEN 'mayor_mejor' THEN warning_threshold <= target ELSE warning_threshold >= target END)
);

CREATE TABLE public.kpi_monthly_snapshots (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  kpi_code text NOT NULL REFERENCES public.kpi_definitions (code) ON UPDATE CASCADE,
  period_month date NOT NULL CHECK (period_month = date_trunc('month', period_month)::date),
  company_id uuid REFERENCES public.companies (id),
  wind_farm_id uuid REFERENCES public.wind_farms (id),
  service_id uuid REFERENCES public.services (id),
  numerator numeric NOT NULL CHECK (numerator >= 0),
  denominator numeric NOT NULL CHECK (denominator >= 0),
  multiplier numeric NOT NULL CHECK (multiplier > 0),
  target numeric,
  warning_threshold numeric,
  comment text,
  captured_by uuid REFERENCES public.staff_members (user_id) ON DELETE SET NULL,
  computed_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE NULLS NOT DISTINCT (kpi_code, period_month, company_id, wind_farm_id, service_id)
);

CREATE TABLE public.kpi_monthly_reports (
  period_month date PRIMARY KEY CHECK (period_month = date_trunc('month', period_month)::date),
  key_message text,
  relevant_facts text,
  file_id uuid REFERENCES public.stored_files (id),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.kpi_report_signoffs (
  period_month date NOT NULL REFERENCES public.kpi_monthly_reports (period_month) ON DELETE CASCADE,
  role text NOT NULL CHECK (role IN ('elaboro_calidad', 'elaboro_hse', 'aprobo_direccion')),
  signed_by uuid NOT NULL REFERENCES public.staff_members (user_id),
  signed_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (period_month, role)
);


CREATE INDEX kpi_monthly_snapshots_period_idx ON public.kpi_monthly_snapshots (period_month);
CREATE INDEX kpi_monthly_snapshots_company_idx ON public.kpi_monthly_snapshots (company_id);
CREATE INDEX kpi_monthly_snapshots_wind_farm_idx ON public.kpi_monthly_snapshots (wind_farm_id);
CREATE INDEX kpi_monthly_snapshots_service_idx ON public.kpi_monthly_snapshots (service_id);
CREATE INDEX kpi_monthly_snapshots_captured_by_idx ON public.kpi_monthly_snapshots (captured_by);
CREATE INDEX kpi_monthly_reports_file_idx ON public.kpi_monthly_reports (file_id);
CREATE INDEX kpi_report_signoffs_signed_by_idx ON public.kpi_report_signoffs (signed_by);

-- 2) Los 21 indicadores del libro (D1) -----------------------------------------------------------------------------------
INSERT INTO public.kpi_definitions (code, area, name, unit, direction, multiplier, capture_mode, target, warning_threshold, standard_ref)
VALUES
  ('CAL-01', 'calidad', 'Cumplimiento de plazos', '%', 'mayor_mejor', 100, 'calculado', 100, 90, NULL),
  ('CAL-02', 'calidad', 'Cumplimiento del SGI', '%', 'mayor_mejor', 100, 'manual', 100, 85, NULL),
  ('CAL-03', 'calidad', 'Tasa de retrabajos', '%', 'menor_mejor', 100, 'calculado', 0, 5, NULL),
  ('CAL-04', 'calidad', 'Calificación del cliente', 'puntos (1 a 5)', 'mayor_mejor', 1, 'calculado', 5, 4, NULL),
  ('CAL-05', 'calidad', 'Entrega de informes', '%', 'mayor_mejor', 100, 'calculado', 100, 90, NULL),
  ('CAL-06', 'calidad', 'NC cerradas en plazo', '%', 'mayor_mejor', 100, 'calculado', 100, 80, NULL),
  ('CAL-07', 'calidad', 'Quejas por cada 100 servicios', 'quejas por cada 100 servicios', 'menor_mejor', 100, 'calculado', 0, 4, NULL),
  ('CAL-08', 'calidad', 'Horas de retrabajo', '%', 'menor_mejor', 100, 'calculado', 0, 5, NULL),
  ('CAL-09', 'calidad', 'Informes aprobados a la primera', '%', 'mayor_mejor', 100, 'calculado', 100, 75, NULL),
  ('CAL-10', 'calidad', 'Programa de auditorías internas', '%', 'mayor_mejor', 100, 'manual', 100, 90, NULL),
  ('CAL-11', 'calidad', 'Calibración vigente', '%', 'mayor_mejor', 100, 'manual', 100, 95, NULL),
  ('SEG-01', 'hse', 'Checklists del 1 al 6', '%', 'mayor_mejor', 100, 'calculado', 100, 90, NULL),
  ('SEG-02', 'hse', 'NC HSE atendidas en plazo', '%', 'mayor_mejor', 100, 'calculado', 100, 80, NULL),
  ('SEG-03', 'hse', 'TRIR', 'casos por 200,000 horas-hombre', 'menor_mejor',
   (SELECT value FROM public.business_parameters WHERE code = 'trir_base_hours'), 'calculado', 0, 1, 'OSHA'),
  ('SEG-04', 'hse', 'Accesos en tiempo y forma', '%', 'mayor_mejor', 100, 'calculado', 100, 90, NULL),
  ('SEG-05', 'hse', 'Solicitudes con anticipación', '%', 'mayor_mejor', 100, 'calculado', 100, 80, NULL),
  ('SEG-06', 'hse', 'Evidencias diarias en tiempo', '%', 'mayor_mejor', 100, 'calculado', 100, 90, NULL),
  ('SEG-07', 'hse', 'Acciones HSE cerradas en plazo', '%', 'mayor_mejor', 100, 'calculado', 100, 80, NULL),
  ('SEG-08', 'hse', 'Capacitación vigente en campo', '%', 'mayor_mejor', 100, 'calculado', 100, 95, NULL),
  ('SEG-09', 'hse', 'Equipos de emergencia conformes', '%', 'mayor_mejor', 100, 'calculado', 100, 95, NULL),
  ('SEG-10', 'hse', 'Días de validación del cliente', 'días', 'menor_mejor', 1, 'calculado', 10, 15, NULL);

-- La base del TRIR vive en business_parameters; SEG-03 la sigue (D2). DEFINER: es el sistema quien la copia.
CREATE FUNCTION private.sync_trir_multiplier() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  UPDATE public.kpi_definitions SET multiplier = NEW.value WHERE code = 'SEG-03';
  RETURN NULL;
END $$;
CREATE TRIGGER business_parameters_sync_trir AFTER UPDATE OF value ON public.business_parameters
  FOR EACH ROW WHEN (NEW.code = 'trir_base_hours' AND NEW.value IS DISTINCT FROM OLD.value)
  EXECUTE FUNCTION private.sync_trir_multiplier();

-- 3) Funciones (D3, D5, D6). Las reglas por área son las de cal_02: calidad → quality, hse → hse. ----------------------------
CREATE FUNCTION private.kpi_area(p_kpi text) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT k.area FROM public.kpi_definitions k WHERE k.code = p_kpi;
$$;

CREATE FUNCTION private.can_read_kpis() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.has_permission('quality', 'read') OR private.has_permission('hse', 'read');
$$;

CREATE FUNCTION private.can_write_kpi_report() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.has_permission('quality', 'write') OR private.has_permission('hse', 'write');
$$;

CREATE FUNCTION private.can_sign_kpi_report(p_role text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT CASE p_role WHEN 'elaboro_calidad' THEN private.has_role('quality') WHEN 'elaboro_hse' THEN private.has_role('hse')
                     WHEN 'aprobo_direccion' THEN private.has_role('direccion') ELSE false END;
$$;

-- Mes cerrado = reporte aprobado por Dirección (D5)
CREATE FUNCTION private.is_kpi_month_closed(p_month date) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.kpi_report_signoffs s WHERE s.period_month = p_month AND s.role = 'aprobo_direccion');
$$;

-- Semáforo (RN-KPI-02, 03): sin valor = sin datos; meta = verde; hasta el umbral = amarillo; más allá = rojo.
CREATE FUNCTION private.kpi_status(p_direction text, p_value numeric, p_target numeric, p_threshold numeric) RETURNS text
LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT CASE
    WHEN p_value IS NULL THEN 'SIN_DATOS'
    WHEN p_target IS NULL THEN 'SIN_META'
    WHEN (p_direction = 'mayor_mejor' AND p_value >= p_target) OR (p_direction = 'menor_mejor' AND p_value <= p_target) THEN 'CUMPLE'
    WHEN p_threshold IS NOT NULL
         AND ((p_direction = 'mayor_mejor' AND p_value >= p_threshold) OR (p_direction = 'menor_mejor' AND p_value <= p_threshold))
      THEN 'EN_ATENCION'
    ELSE 'FUERA_DE_META' END;
$$;

REVOKE EXECUTE ON FUNCTION private.kpi_area(text), private.can_read_kpis(), private.can_write_kpi_report(),
  private.can_sign_kpi_report(text), private.is_kpi_month_closed(date), private.kpi_status(text, numeric, numeric, numeric)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.kpi_area(text), private.can_read_kpis(), private.can_write_kpi_report(),
  private.can_sign_kpi_report(text), private.is_kpi_month_closed(date), private.kpi_status(text, numeric, numeric, numeric)
  TO authenticated;
REVOKE EXECUTE ON FUNCTION private.sync_trir_multiplier() FROM PUBLIC, anon, authenticated;

-- 4) Guardas. INVOKER a propósito: current_user es «authenticated» cuando llega por la API. -------------------------------
CREATE FUNCTION private.guard_kpi_definition() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  IF (NEW.code, NEW.area, NEW.direction, NEW.capture_mode) IS DISTINCT FROM (OLD.code, OLD.area, OLD.direction, OLD.capture_mode) THEN
    RAISE EXCEPTION 'El código, el área, la dirección y el modo de captura de un indicador no cambian' USING ERRCODE = '42501';
  END IF;
  IF NEW.code = 'SEG-03' AND NEW.multiplier IS DISTINCT FROM OLD.multiplier THEN
    RAISE EXCEPTION 'La base del TRIR se cambia en business_parameters (trir_base_hours)' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER kpi_definitions_guard BEFORE UPDATE ON public.kpi_definitions
  FOR EACH ROW EXECUTE FUNCTION private.guard_kpi_definition();

-- Foto del mes (D3, D5)
CREATE FUNCTION private.guard_kpi_snapshot() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  k public.kpi_definitions%ROWTYPE;
BEGIN
  SELECT * INTO k FROM public.kpi_definitions WHERE code = NEW.kpi_code;
  IF current_user <> 'authenticated' THEN
    -- El sistema (cierre o recálculo explícito) puede pasar la meta de ese mes; si no la pasa, se toma la vigente.
    IF TG_OP = 'INSERT' THEN
      NEW.multiplier := coalesce(NEW.multiplier, k.multiplier);
      NEW.target := coalesce(NEW.target, k.target);
      NEW.warning_threshold := coalesce(NEW.warning_threshold, k.warning_threshold);
    END IF;
    RETURN NEW;
  END IF;

  IF (SELECT private.is_kpi_month_closed(NEW.period_month))
     OR (TG_OP = 'UPDATE' AND (SELECT private.is_kpi_month_closed(OLD.period_month))) THEN
    RAISE EXCEPTION 'El mes ya está cerrado (reporte aprobado por Dirección)' USING ERRCODE = '42501';
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF k.capture_mode <> 'manual' THEN
      RAISE EXCEPTION 'El indicador % se calcula: su foto la guarda el portal al cerrar el mes', NEW.kpi_code USING ERRCODE = '42501';
    END IF;
    NEW.multiplier := k.multiplier;
    NEW.target := k.target;
    NEW.warning_threshold := k.warning_threshold;
    NEW.captured_by := (SELECT auth.uid());
    NEW.computed_at := now();
    RETURN NEW;
  END IF;

  IF k.capture_mode = 'manual'
     AND (to_jsonb(NEW) - ARRAY['numerator', 'denominator', 'comment', 'captured_by', 'computed_at'])
         = (to_jsonb(OLD) - ARRAY['numerator', 'denominator', 'comment', 'captured_by', 'computed_at']) THEN
    IF (NEW.numerator, NEW.denominator) IS DISTINCT FROM (OLD.numerator, OLD.denominator) THEN
      NEW.captured_by := (SELECT auth.uid());
      NEW.computed_at := now();
    ELSE
      NEW.captured_by := OLD.captured_by;
      NEW.computed_at := OLD.computed_at;
    END IF;
  ELSIF (to_jsonb(NEW) - 'comment') IS DISTINCT FROM (to_jsonb(OLD) - 'comment') THEN
    RAISE EXCEPTION 'De la foto solo se cambian el comentario y, en los manuales, los dos datos' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER kpi_monthly_snapshots_guard BEFORE INSERT OR UPDATE ON public.kpi_monthly_snapshots
  FOR EACH ROW EXECUTE FUNCTION private.guard_kpi_snapshot();

CREATE FUNCTION private.guard_kpi_report() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  IF TG_OP = 'UPDATE' AND ((SELECT private.is_kpi_month_closed(OLD.period_month)) OR NEW.period_month IS DISTINCT FROM OLD.period_month) THEN
    RAISE EXCEPTION 'El reporte de un mes cerrado no cambia, ni el mes de un reporte' USING ERRCODE = '42501';
  END IF;
  IF TG_OP = 'INSERT' THEN NEW.created_at := now(); END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER kpi_monthly_reports_guard BEFORE INSERT OR UPDATE ON public.kpi_monthly_reports
  FOR EACH ROW EXECUTE FUNCTION private.guard_kpi_report();

CREATE FUNCTION private.guard_kpi_signoff() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  IF NEW.role = 'aprobo_direccion'
     AND (SELECT count(*) FROM public.kpi_report_signoffs s
           WHERE s.period_month = NEW.period_month AND s.role IN ('elaboro_calidad', 'elaboro_hse')) < 2 THEN
    RAISE EXCEPTION 'Dirección aprueba después de las firmas de Calidad y de HSE' USING ERRCODE = '23514';
  END IF;
  NEW.signed_by := (SELECT auth.uid());
  NEW.signed_at := now();
  RETURN NEW;
END $$;
CREATE TRIGGER kpi_report_signoffs_guard BEFORE INSERT ON public.kpi_report_signoffs
  FOR EACH ROW EXECUTE FUNCTION private.guard_kpi_signoff();

-- 5) Resultados del mes y acumulado del año (RN-KPI-02 a 05, 14). security_invoker: cada quien ve lo de su área. -----------
CREATE VIEW public.kpi_monthly_results WITH (security_invoker = true) AS
WITH s AS (
  SELECT s.*, k.area, k.name, k.unit, k.direction, k.capture_mode,
         CASE WHEN s.denominator > 0 THEN s.numerator * s.multiplier / s.denominator END AS value,
         sum(s.numerator) OVER ytd AS ytd_numerator,
         sum(s.denominator) OVER ytd AS ytd_denominator
    FROM public.kpi_monthly_snapshots s
    JOIN public.kpi_definitions k ON k.code = s.kpi_code
  WINDOW ytd AS (PARTITION BY s.kpi_code, s.company_id, s.wind_farm_id, s.service_id, date_trunc('year', s.period_month)
                 ORDER BY s.period_month ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
)
SELECT s.id AS snapshot_id, s.kpi_code, s.area, s.name, s.unit, s.direction, s.capture_mode, s.period_month,
       s.company_id, s.wind_farm_id, s.service_id, s.numerator, s.denominator, s.multiplier, s.target, s.warning_threshold,
       s.value, private.kpi_status(s.direction, s.value, s.target, s.warning_threshold) AS status,
       s.ytd_numerator, s.ytd_denominator,
       CASE WHEN s.ytd_denominator > 0 THEN s.ytd_numerator * s.multiplier / s.ytd_denominator END AS ytd_value,
       private.kpi_status(s.direction, CASE WHEN s.ytd_denominator > 0 THEN s.ytd_numerator * s.multiplier / s.ytd_denominator END,
                          s.target, s.warning_threshold) AS ytd_status,
       s.comment, s.captured_by, s.computed_at, private.is_kpi_month_closed(s.period_month) AS month_closed
  FROM s;

-- 6) RLS, privilegios, archivos y auditoría (D2, D4, D6) -----------------------------------------------------------------
ALTER TABLE public.kpi_definitions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.kpi_monthly_snapshots ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.kpi_monthly_reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.kpi_report_signoffs ENABLE ROW LEVEL SECURITY;

CREATE POLICY kpi_definitions_select ON public.kpi_definitions FOR SELECT TO authenticated
  USING (private.can_read_documents(area));
CREATE POLICY kpi_definitions_insert ON public.kpi_definitions FOR INSERT TO authenticated
  WITH CHECK (private.is_document_area_head(area));
CREATE POLICY kpi_definitions_update ON public.kpi_definitions FOR UPDATE TO authenticated
  USING (private.is_document_area_head(area)) WITH CHECK (private.is_document_area_head(area));

CREATE POLICY kpi_monthly_snapshots_select ON public.kpi_monthly_snapshots FOR SELECT TO authenticated
  USING (private.can_read_documents(private.kpi_area(kpi_code)));
CREATE POLICY kpi_monthly_snapshots_insert ON public.kpi_monthly_snapshots FOR INSERT TO authenticated
  WITH CHECK (private.can_write_documents(private.kpi_area(kpi_code)));
CREATE POLICY kpi_monthly_snapshots_update ON public.kpi_monthly_snapshots FOR UPDATE TO authenticated
  USING (private.can_write_documents(private.kpi_area(kpi_code))) WITH CHECK (private.can_write_documents(private.kpi_area(kpi_code)));

CREATE POLICY kpi_monthly_reports_select ON public.kpi_monthly_reports FOR SELECT TO authenticated
  USING ((SELECT private.can_read_kpis()));
CREATE POLICY kpi_monthly_reports_insert ON public.kpi_monthly_reports FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.can_write_kpi_report()));
CREATE POLICY kpi_monthly_reports_update ON public.kpi_monthly_reports FOR UPDATE TO authenticated
  USING ((SELECT private.can_write_kpi_report())) WITH CHECK ((SELECT private.can_write_kpi_report()));

CREATE POLICY kpi_report_signoffs_select ON public.kpi_report_signoffs FOR SELECT TO authenticated
  USING ((SELECT private.can_read_kpis()));
CREATE POLICY kpi_report_signoffs_insert ON public.kpi_report_signoffs FOR INSERT TO authenticated
  WITH CHECK (private.can_sign_kpi_report(role));

REVOKE ALL ON public.kpi_definitions, public.kpi_monthly_snapshots, public.kpi_monthly_reports, public.kpi_report_signoffs,
  public.kpi_monthly_results FROM anon;
REVOKE DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.kpi_definitions, public.kpi_monthly_snapshots,
  public.kpi_monthly_reports FROM authenticated;
REVOKE UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.kpi_report_signoffs FROM authenticated;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['kpi_definitions', 'kpi_monthly_snapshots', 'kpi_monthly_reports', 'kpi_report_signoffs'] LOOP
    EXECUTE format('CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.%I
                      FOR EACH ROW EXECUTE FUNCTION private.audit_row_change()', t);
  END LOOP;
END $$;

-- PDF del reporte mensual: kpi-reports/{AAAA-MM}/… Regla de lectura de stored_files que base_01 (D6) deja a cada módulo.
INSERT INTO storage.buckets (id, name, public) VALUES ('kpi-reports', 'kpi-reports', false) ON CONFLICT (id) DO NOTHING;
CREATE POLICY kpi_reports_files_select ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'kpi-reports' AND (SELECT private.can_read_kpis()));
CREATE POLICY kpi_reports_files_insert ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'kpi-reports' AND (SELECT private.can_write_kpi_report()));
CREATE POLICY stored_files_select_kpi_reports ON public.stored_files FOR SELECT TO authenticated
  USING (bucket = 'kpi-reports' AND (SELECT private.can_read_kpis()));

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP POLICY stored_files_select_kpi_reports ON public.stored_files;
--   DROP POLICY kpi_reports_files_select ON storage.objects; DROP POLICY kpi_reports_files_insert ON storage.objects;
--   DROP VIEW public.kpi_monthly_results;
--   DROP TRIGGER business_parameters_sync_trir ON public.business_parameters;
--   DROP TABLE public.kpi_report_signoffs, public.kpi_monthly_reports, public.kpi_monthly_snapshots, public.kpi_definitions;
--   DELETE FROM public.stored_files WHERE bucket = 'kpi-reports'; DELETE FROM storage.buckets WHERE id = 'kpi-reports';
--   DROP FUNCTION private.guard_kpi_signoff(), private.guard_kpi_report(), private.guard_kpi_snapshot(),
--     private.guard_kpi_definition(), private.kpi_status(text, numeric, numeric, numeric), private.is_kpi_month_closed(date),
--     private.can_sign_kpi_report(text), private.can_write_kpi_report(), private.can_read_kpis(), private.kpi_area(text),
--     private.sync_trir_multiplier();
-- COMMIT;
