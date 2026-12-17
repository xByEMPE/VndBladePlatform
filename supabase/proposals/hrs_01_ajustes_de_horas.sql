-- hrs_01_ajustes_de_horas.sql  (APLICADO 2026-12-17 en avances-norm-db; regresión 18–64 en verde)
-- Ajuste de horas con control de cambios: RN-HRS-05 y P-16 del documento de indicadores (17-dic). Las planners corrigen desde
-- el portal sin sobrescribir lo que mandó la app; SEG-03 (TRIR) y CAL-08 (horas de retrabajo) leen «dato de la app + ajustes».
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   1 Catálogo hour_adjustment_reasons (motivos). Empieza VACÍO: lo llena Operaciones (quien tiene field_reports:write) desde
--     el portal; un motivo no se borra, se desactiva.
--   2 Bitácora daily_report_adjustments: reporte, renglón, campo (minutos, retrabajo o tipo de tramo), valor anterior,
--     valor nuevo, motivo, justificación (10 caracteres o más), quién y cuándo. Solo se agregan renglones: un ajuste no se
--     edita ni se borra; para corregirlo se registra otro. El valor anterior, quién y cuándo los pone el sistema.
--   3 Quién: solo quien tiene «Reportes diarios · Crear y editar» (field_reports:write = planners y TI), sobre reportes que ve
--     (decisión del usuario, 17-dic: solo planners). Leen los ajustes el equipo del reporte y quien ve el reporte.
--   4 Vistas para los indicadores (con la RLS de quien consulta):
--       • daily_report_segments_effective: cada renglón con su último ajuste (y el valor de la app al lado), reclasificado
--         con las reglas de la app y repartido en las columnas de los totales.
--       • daily_report_time_totals_effective: los totales del día SE RECALCULAN SOLOS con los renglones ajustados (decisión
--         del usuario, 17-dic): cada columna de la app + la diferencia de los renglones ajustados; minutos-hombre = total ×
--         daily_reports.technician_count; y si el reporte está firmado.
--     Reglas de la app (respuestas del equipo de la app, 17-dic), que el portal aplica igual a un renglón ajustado:
--       • Fin de la jornada = daily_report_time_totals.ordinary_end_at (primera marca del día + planned_minutes; en día no
--         laborable planned_minutes = 0 y todo el día queda fuera). Un tramo que cruza ese punto se parte en dos.
--       • Clasificación: comida → NO_COMPUTABLE (a cualquier hora); lo que empieza antes del fin → ORDINARIA; stand by después
--         → STANDBY_FUERA_JORNADA; traslado o trabajo después → HORAS_EXTRAS. Sin límite de extras.
--       • Columnas: ORDINARIA por tipo (traslado, trabajo, stand by); HORAS_EXTRAS → extra; STANDBY_FUERA_JORNADA → stand by
--         fuera de jornada; NO_COMPUTABLE → no computable. Total = traslado + trabajo + stand by + extra + stand by fuera de
--         jornada (no computable no suma; no hay doble conteo).
--       • Un ajuste de minutos conserva la hora de inicio del renglón y mueve su fin (inicio + minutos nuevos).
--     La clasificación ya no se ajusta a mano: sale de esas reglas.
--   5 El dato de la app ya no se sobrescribe desde el portal: las planners dejan de poder EDITAR renglones, totales,
--     integrantes y firma del reporte (siguen pudiendo darlos de alta). La app los sigue reenviando como hasta ahora.
--     La firma se conserva (RN-HRS-07).
--
-- Pruebas: docker/local-db/tests/63_hrs_01_ajustes_de_horas.sql

BEGIN;

DO $$ BEGIN
  IF to_regclass('public.daily_report_segments') IS NULL OR NOT EXISTS (
       SELECT 1 FROM information_schema.columns WHERE table_name = 'daily_report_segments' AND column_name = 'is_rework') THEN
    RAISE EXCEPTION 'Faltan app_02 y kpi_01';
  END IF;
END $$;

-- 1 y 2) Tablas (generadas de final_spec.mjs con spec2sql.mjs hrs01) ----------------------------------------------------------
CREATE TABLE public.hour_adjustment_reasons (
  code text PRIMARY KEY CHECK (code ~ '^[a-z][a-z0-9_]*$'),
  name text NOT NULL UNIQUE CHECK (char_length(btrim(name)) >= 3),
  is_active boolean NOT NULL DEFAULT true,
  sort_order integer NOT NULL DEFAULT 0
);
COMMENT ON TABLE public.hour_adjustment_reasons IS 'Motivos del ajuste de horas (RN-HRS-05). Los da de alta Operaciones; se desactivan, no se borran.';

CREATE TABLE public.daily_report_adjustments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  report_id uuid NOT NULL REFERENCES public.daily_reports (id),
  seq smallint NOT NULL,
  field text NOT NULL CHECK (field IN ('minutes', 'is_rework', 'kind')),
  old_value text,
  new_value text NOT NULL,
  reason_code text NOT NULL REFERENCES public.hour_adjustment_reasons (code),
  justification text NOT NULL CHECK (char_length(btrim(justification)) >= 10),
  adjusted_by uuid NOT NULL REFERENCES public.staff_members (user_id),
  adjusted_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  FOREIGN KEY (report_id, seq) REFERENCES public.daily_report_segments (report_id, seq)
);
COMMENT ON TABLE public.daily_report_adjustments IS
  'Ajustes de horas de las planners por renglón (RN-HRS-05, P-16). No sobrescriben el dato de la app; solo se agregan. Los totales del día se recalculan en daily_report_time_totals_effective.';

CREATE INDEX daily_report_adjustments_target_idx ON public.daily_report_adjustments (report_id, seq, field, adjusted_at DESC);
CREATE INDEX daily_report_adjustments_reason_idx ON public.daily_report_adjustments (reason_code);
CREATE INDEX daily_report_adjustments_adjusted_by_idx ON public.daily_report_adjustments (adjusted_by);

-- Guarda: valida el valor nuevo según el campo y pone valor anterior, quién y cuándo
CREATE FUNCTION private.guard_report_adjustment() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_new text := btrim(NEW.new_value);
  v_app text;
  v_prev text;
BEGIN
  -- un ajuste a la vez por renglón y campo, para que el valor anterior sea el correcto
  PERFORM pg_advisory_xact_lock(hashtextextended(NEW.report_id::text || ':' || NEW.seq::text || ':' || NEW.field, 0));

  IF (SELECT auth.uid()) IS NOT NULL THEN NEW.adjusted_by := (SELECT auth.uid()); END IF;
  NEW.adjusted_at := clock_timestamp();

  IF NOT EXISTS (SELECT 1 FROM public.hour_adjustment_reasons r WHERE r.code = NEW.reason_code AND r.is_active) THEN
    RAISE EXCEPTION 'El motivo no está vigente en el catálogo' USING ERRCODE = '23514';
  END IF;

  IF NEW.field = 'is_rework' THEN
    v_new := lower(v_new);
    IF v_new NOT IN ('true', 'false') THEN
      RAISE EXCEPTION 'is_rework va como true o false' USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.field = 'kind' THEN
    v_new := upper(v_new);
    IF v_new NOT IN ('TRASLADO', 'TRABAJO', 'STANDBY', 'COMIDA') THEN
      RAISE EXCEPTION 'Tipo de renglón no válido: %', v_new USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.field <> 'minutes' THEN
    RAISE EXCEPTION 'El campo % no se ajusta (la clasificación sale de las reglas de la app)', NEW.field USING ERRCODE = '23514';
  ELSE
    IF v_new !~ '^[0-9]{1,4}$' THEN
      RAISE EXCEPTION 'Los minutos van como número entero de 0 a 9999' USING ERRCODE = '22023';
    END IF;
    v_new := (v_new::integer)::text;
  END IF;
  NEW.new_value := v_new;

  SELECT to_jsonb(s) ->> NEW.field INTO v_app FROM public.daily_report_segments s
   WHERE s.report_id = NEW.report_id AND s.seq = NEW.seq;
  SELECT a.new_value INTO v_prev FROM public.daily_report_adjustments a
   WHERE a.report_id = NEW.report_id AND a.seq = NEW.seq AND a.field = NEW.field
   ORDER BY a.adjusted_at DESC, a.id DESC LIMIT 1;
  NEW.old_value := coalesce(v_prev, v_app);
  IF NEW.old_value IS NOT DISTINCT FROM NEW.new_value THEN
    RAISE EXCEPTION 'El valor nuevo es igual al vigente (%)', NEW.old_value USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
REVOKE EXECUTE ON FUNCTION private.guard_report_adjustment() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER daily_report_adjustments_guard BEFORE INSERT ON public.daily_report_adjustments
  FOR EACH ROW EXECUTE FUNCTION private.guard_report_adjustment();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.daily_report_adjustments
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.hour_adjustment_reasons
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

-- 3) RLS ---------------------------------------------------------------------------------------------------------------------
ALTER TABLE public.hour_adjustment_reasons ENABLE ROW LEVEL SECURITY;
CREATE POLICY hour_adjustment_reasons_select ON public.hour_adjustment_reasons FOR SELECT TO authenticated
  USING ((SELECT private.is_staff()));
CREATE POLICY hour_adjustment_reasons_insert ON public.hour_adjustment_reasons FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.has_permission('field_reports', 'write')));
CREATE POLICY hour_adjustment_reasons_update ON public.hour_adjustment_reasons FOR UPDATE TO authenticated
  USING ((SELECT private.has_permission('field_reports', 'write')))
  WITH CHECK ((SELECT private.has_permission('field_reports', 'write')));

ALTER TABLE public.daily_report_adjustments ENABLE ROW LEVEL SECURITY;
CREATE POLICY daily_report_adjustments_select ON public.daily_report_adjustments FOR SELECT TO authenticated
  USING (private.is_report_member(report_id) OR report_id IN (SELECT private.visible_daily_report_ids()));
CREATE POLICY daily_report_adjustments_insert ON public.daily_report_adjustments FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.has_permission('field_reports', 'write'))
              AND report_id IN (SELECT private.visible_daily_report_ids()));

REVOKE ALL ON public.hour_adjustment_reasons, public.daily_report_adjustments FROM anon;
REVOKE DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.hour_adjustment_reasons FROM authenticated;
REVOKE UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.daily_report_adjustments FROM authenticated;
GRANT SELECT, INSERT, UPDATE ON public.hour_adjustment_reasons TO authenticated;
GRANT SELECT, INSERT ON public.daily_report_adjustments TO authenticated;

-- 4) Vistas: dato de la app + ajustes; los renglones ajustados se reclasifican y los totales se recalculan ------------------
-- Columna de daily_report_time_totals a la que va un renglón de la app según tipo y clasificación (reparto de la app).
CREATE FUNCTION private.hour_component(p_kind text, p_bucket text) RETURNS text
LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT CASE
    WHEN p_kind = 'COMIDA' OR p_bucket = 'NO_COMPUTABLE' THEN 'non_computable'
    WHEN p_bucket = 'HORAS_EXTRAS' THEN 'overtime'
    WHEN p_bucket = 'STANDBY_FUERA_JORNADA' THEN 'offworkday_standby'
    WHEN p_bucket = 'ORDINARIA' THEN CASE p_kind WHEN 'TRASLADO' THEN 'travel' WHEN 'TRABAJO' THEN 'work' WHEN 'STANDBY' THEN 'standby' END
  END;
$$;
COMMENT ON FUNCTION private.hour_component(text, text) IS
  'Columna de daily_report_time_totals a la que va un renglón (reparto de la app, 17-dic). La comida siempre es no computable.';
GRANT EXECUTE ON FUNCTION private.hour_component(text, text) TO authenticated;

CREATE VIEW public.daily_report_segments_effective WITH (security_invoker = true) AS
WITH base AS (
  SELECT s.report_id, s.seq, s.pdf_row, s.detail, s.activity_label, s.turbine_id, s.standby_reason, s.started_at, s.ended_at,
         s.kind AS app_kind, s.bucket AS app_bucket, s.minutes AS app_minutes, s.is_rework AS app_is_rework,
         coalesce(a.kind, s.kind) AS kind,
         coalesce(a.minutes, s.minutes) AS minutes,
         coalesce(a.is_rework, s.is_rework) AS is_rework,
         (a.kind IS NOT NULL OR a.minutes IS NOT NULL) AS reclassified,
         a.n AS adjustments,
         tt.ordinary_end_at
    FROM public.daily_report_segments s
    LEFT JOIN public.daily_report_time_totals tt ON tt.report_id = s.report_id
    CROSS JOIN LATERAL (
      SELECT count(*)::integer AS n,
             (array_agg(x.new_value ORDER BY x.adjusted_at DESC, x.id DESC) FILTER (WHERE x.field = 'kind'))[1] AS kind,
             ((array_agg(x.new_value ORDER BY x.adjusted_at DESC, x.id DESC) FILTER (WHERE x.field = 'minutes'))[1])::integer AS minutes,
             ((array_agg(x.new_value ORDER BY x.adjusted_at DESC, x.id DESC) FILTER (WHERE x.field = 'is_rework'))[1])::boolean AS is_rework
        FROM public.daily_report_adjustments x
       WHERE x.report_id = s.report_id AND x.seq = s.seq) a
), partido AS (
  -- Minutos dentro y fuera de la jornada. Sin ajuste de minutos o tipo, lo que dijo la app; con ajuste, las reglas de la app:
  -- el renglón empieza donde empezaba, dura los minutos nuevos y se parte en el fin de la jornada.
  SELECT b.*,
         CASE
           WHEN NOT b.reclassified THEN CASE WHEN private.hour_component(b.app_kind, b.app_bucket) IN ('travel', 'work', 'standby')
                                             THEN b.app_minutes ELSE 0 END
           WHEN b.kind = 'COMIDA' THEN 0
           WHEN b.ordinary_end_at IS NULL THEN b.minutes
           ELSE greatest(0, least(b.minutes, round(extract(epoch FROM (b.ordinary_end_at - b.started_at)) / 60)::integer))
         END AS ordinary_minutes
    FROM base b
)
SELECT p.report_id, p.seq, p.pdf_row, p.detail, p.activity_label, p.turbine_id, p.standby_reason, p.started_at, p.ended_at,
       p.kind, p.minutes, p.is_rework,
       -- clasificación vigente; nula si el renglón ajustado cruza el fin de la jornada (ver ordinary_minutes y extra_minutes)
       CASE
         WHEN NOT p.reclassified THEN p.app_bucket
         WHEN p.kind = 'COMIDA' THEN 'NO_COMPUTABLE'
         WHEN p.minutes = p.ordinary_minutes THEN 'ORDINARIA'
         WHEN p.ordinary_minutes = 0 THEN CASE WHEN p.kind = 'STANDBY' THEN 'STANDBY_FUERA_JORNADA' ELSE 'HORAS_EXTRAS' END
       END AS bucket,
       p.ordinary_minutes,
       CASE WHEN p.kind = 'COMIDA' AND p.reclassified THEN 0
            WHEN NOT p.reclassified THEN CASE WHEN private.hour_component(p.app_kind, p.app_bucket) IN ('overtime', 'offworkday_standby')
                                              THEN p.app_minutes ELSE 0 END
            ELSE p.minutes - p.ordinary_minutes END AS extra_minutes,
       -- reparto en las columnas de los totales
       CASE WHEN p.reclassified THEN CASE WHEN p.kind = 'TRASLADO' THEN p.ordinary_minutes ELSE 0 END
            WHEN private.hour_component(p.app_kind, p.app_bucket) = 'travel' THEN p.app_minutes ELSE 0 END AS travel_minutes,
       CASE WHEN p.reclassified THEN CASE WHEN p.kind = 'TRABAJO' THEN p.ordinary_minutes ELSE 0 END
            WHEN private.hour_component(p.app_kind, p.app_bucket) = 'work' THEN p.app_minutes ELSE 0 END AS work_minutes,
       CASE WHEN p.reclassified THEN CASE WHEN p.kind = 'STANDBY' THEN p.ordinary_minutes ELSE 0 END
            WHEN private.hour_component(p.app_kind, p.app_bucket) = 'standby' THEN p.app_minutes ELSE 0 END AS standby_minutes,
       CASE WHEN p.reclassified THEN CASE WHEN p.kind IN ('TRASLADO', 'TRABAJO') THEN p.minutes - p.ordinary_minutes ELSE 0 END
            WHEN private.hour_component(p.app_kind, p.app_bucket) = 'overtime' THEN p.app_minutes ELSE 0 END AS overtime_minutes,
       CASE WHEN p.reclassified THEN CASE WHEN p.kind = 'STANDBY' THEN p.minutes - p.ordinary_minutes ELSE 0 END
            WHEN private.hour_component(p.app_kind, p.app_bucket) = 'offworkday_standby' THEN p.app_minutes ELSE 0 END AS offworkday_standby_minutes,
       CASE WHEN p.reclassified THEN CASE WHEN p.kind = 'COMIDA' THEN p.minutes ELSE 0 END
            WHEN private.hour_component(p.app_kind, p.app_bucket) = 'non_computable' THEN p.app_minutes ELSE 0 END AS non_computable_minutes,
       p.app_kind, p.app_bucket, p.app_minutes, p.app_is_rework, p.reclassified, p.adjustments
  FROM partido p;
COMMENT ON VIEW public.daily_report_segments_effective IS
  'Renglones de horas con su último ajuste de la planner (CAL-08), reclasificados con las reglas de la app y repartidos en las columnas de los totales. app_* = lo que mandó la app.';

CREATE VIEW public.daily_report_time_totals_effective WITH (security_invoker = true) AS
SELECT t.report_id, t.base_minutes, t.start_at, t.ordinary_end_at, t.end_at,
       t.travel_minutes + d.travel AS travel_minutes,
       t.work_minutes + d.work AS work_minutes,
       t.standby_minutes + d.standby AS standby_minutes,
       t.overtime_minutes + d.overtime AS overtime_minutes,
       t.offworkday_standby_minutes + d.offworkday_standby AS offworkday_standby_minutes,
       t.non_computable_minutes + d.non_computable AS non_computable_minutes,
       t.total_minutes + d.travel + d.work + d.standby + d.overtime + d.offworkday_standby AS total_minutes,
       t.total_minutes AS app_total_minutes,
       r.technician_count,
       (t.total_minutes + d.travel + d.work + d.standby + d.overtime + d.offworkday_standby) * r.technician_count AS man_minutes,
       EXISTS (SELECT 1 FROM public.report_signatures rs WHERE rs.report_id = t.report_id) AS is_signed,
       d.adjusted_rows
  FROM public.daily_report_time_totals t
  JOIN public.daily_reports r ON r.id = t.report_id
  CROSS JOIN LATERAL (
    -- diferencia de los renglones reclasificados contra lo que la app ya había sumado
    SELECT coalesce(sum(e.travel_minutes - CASE WHEN e.app = 'travel' THEN e.app_minutes ELSE 0 END), 0)::integer AS travel,
           coalesce(sum(e.work_minutes - CASE WHEN e.app = 'work' THEN e.app_minutes ELSE 0 END), 0)::integer AS work,
           coalesce(sum(e.standby_minutes - CASE WHEN e.app = 'standby' THEN e.app_minutes ELSE 0 END), 0)::integer AS standby,
           coalesce(sum(e.overtime_minutes - CASE WHEN e.app = 'overtime' THEN e.app_minutes ELSE 0 END), 0)::integer AS overtime,
           coalesce(sum(e.offworkday_standby_minutes - CASE WHEN e.app = 'offworkday_standby' THEN e.app_minutes ELSE 0 END), 0)::integer AS offworkday_standby,
           coalesce(sum(e.non_computable_minutes - CASE WHEN e.app = 'non_computable' THEN e.app_minutes ELSE 0 END), 0)::integer AS non_computable,
           count(*)::integer AS adjusted_rows
      FROM (SELECT se.*, private.hour_component(se.app_kind, se.app_bucket) AS app
              FROM public.daily_report_segments_effective se
             WHERE se.report_id = t.report_id AND se.reclassified) e) d;
COMMENT ON VIEW public.daily_report_time_totals_effective IS
  'Totales de horas recalculados con los renglones ajustados y las reglas de la app; minutos-hombre = total × technician_count (SEG-03). app_total_minutes = lo que mandó la app.';

REVOKE ALL ON public.daily_report_segments_effective, public.daily_report_time_totals_effective FROM anon;
GRANT SELECT ON public.daily_report_segments_effective, public.daily_report_time_totals_effective TO authenticated;

-- 5) El portal ya no edita lo que mandó la app (renglones, totales, integrantes, firma) -------------------------------------
ALTER POLICY daily_report_segments_update ON public.daily_report_segments
  USING (private.is_report_member(report_id)) WITH CHECK (private.is_report_member(report_id));
ALTER POLICY daily_report_time_totals_update ON public.daily_report_time_totals
  USING (private.is_report_member(report_id)) WITH CHECK (private.is_report_member(report_id));
ALTER POLICY daily_report_crew_update ON public.daily_report_crew
  USING (private.is_report_member(report_id)) WITH CHECK (private.is_report_member(report_id));
ALTER POLICY report_signatures_update ON public.report_signatures
  USING (private.is_report_member(report_id)) WITH CHECK (private.is_report_member(report_id));

-- 6) Verificación ------------------------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM pg_class WHERE relnamespace = 'public'::regnamespace AND relrowsecurity
            AND relname IN ('hour_adjustment_reasons', 'daily_report_adjustments')) = 2, 'hrs_01: faltan tablas o RLS';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename IN ('daily_report_segments', 'daily_report_time_totals',
                       'daily_report_crew', 'report_signatures') AND cmd = 'UPDATE'
                       AND coalesce(qual, '') || coalesce(with_check, '') ~ 'field_reports'),
         'hrs_01: el portal todavía puede sobrescribir el dato de la app';
END $$;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP VIEW public.daily_report_time_totals_effective, public.daily_report_segments_effective;
--   DROP TABLE public.daily_report_adjustments, public.hour_adjustment_reasons;
--   DROP FUNCTION private.guard_report_adjustment(), private.hour_component(text, text);
--   -- y devolver a las 4 políticas *_update: OR (SELECT private.has_permission('field_reports', 'write'))
-- COMMIT;
