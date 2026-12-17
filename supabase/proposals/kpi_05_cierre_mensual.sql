-- kpi_05_cierre_mensual.sql  (APLICADO 2026-12-17 en avances-norm-db; regresión 18–70 en verde)
-- P-18: cierre mensual de los indicadores (documento «Indicadores de Calidad y HSE», 17-dic; RN-KPI-06 y RN-KPI-07).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- public.kpi_close_month(mes, área, motivo):
--   • Lo usa Calidad o HSE, cada área sus indicadores (quality:write o hse:write, como la foto de cal_03).
--   • Se habilita desde el día 7 del mes siguiente (hora del centro), ya cerrado el plazo de checklists.
--   • Guarda la foto de los indicadores calculados del área en kpi_monthly_snapshots: total y desglose por cliente, parque y
--     servicio, con el multiplicador, la meta y el umbral vigentes (quedan congelados). Los manuales ya tienen su captura.
--   • Si el mes ya tiene foto, cerrar otra vez es un recálculo: exige motivo (10 caracteres o más) y lo deja en el
--     comentario de la foto; la auditoría guarda el antes y el después (RN-KPI-06).
--   • Indicador del área fuera de meta (calculado o capturado): se crea una NC en borrador del área, origen «interna», ligada
--     al indicador (kpi_code), para que el área complete contención, causa, responsable y fecha (RN-KPI-07). Una sola por
--     indicador y mes, aunque se recalcule.
--   • Devuelve cada indicador del área con su valor, su semáforo y el folio de la NC si la hubo.
-- El reporte a Dirección (firmas elaboro_calidad, elaboro_hse y aprobo_direccion) ya existe desde cal_03; con la firma de
-- Dirección el mes queda cerrado y kpi_month_results lee la foto.
--
-- Pruebas: docker/local-db/tests/70_kpi_05_cierre_mensual.sql

BEGIN;

DO $$ BEGIN
  IF to_regprocedure('public.kpi_value(text, date)') IS NULL OR to_regprocedure('private.kpi_seg_06(date)') IS NULL THEN
    RAISE EXCEPTION 'Faltan kpi_02 a kpi_04';
  END IF;
END $$;

CREATE FUNCTION public.kpi_close_month(p_month date, p_area text, p_reason text DEFAULT NULL)
RETURNS TABLE (indicator text, total_numerator numeric, total_denominator numeric, value numeric, status text, nc_folio text)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO '' AS $$
#variable_conflict use_column
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_today date := (now() AT TIME ZONE 'America/Mexico_City')::date;
  v_recalc boolean;
  v_tag text;
  v_value numeric;
  v_status text;
  v_folio text;
  k record;
  s record;
BEGIN
  IF p_area IS NULL OR p_area NOT IN ('calidad', 'hse') THEN
    RAISE EXCEPTION 'El área va como calidad o hse' USING ERRCODE = '22023';
  END IF;
  IF v_uid IS NULL OR NOT (SELECT private.can_write_documents(p_area)) THEN
    RAISE EXCEPTION 'Cierran el mes Calidad o HSE, cada área sus indicadores' USING ERRCODE = '42501';
  END IF;
  IF p_month IS NULL OR p_month <> date_trunc('month', p_month)::date THEN
    RAISE EXCEPTION 'El mes va como su primer día (AAAA-MM-01)' USING ERRCODE = '22023';
  END IF;
  IF v_today < (p_month + interval '1 month')::date + 6 THEN
    RAISE EXCEPTION 'El cierre de % se habilita el día 7 del mes siguiente', to_char(p_month, 'YYYY-MM') USING ERRCODE = '23514';
  END IF;

  v_recalc := EXISTS (SELECT 1 FROM public.kpi_monthly_snapshots x JOIN public.kpi_definitions d ON d.code = x.kpi_code
                       WHERE x.period_month = p_month AND d.area = p_area AND d.capture_mode = 'calculado');
  IF v_recalc AND char_length(btrim(coalesce(p_reason, ''))) < 10 THEN
    RAISE EXCEPTION 'El mes ya tiene foto: para recalcular se escribe el motivo (10 caracteres o más)' USING ERRCODE = '23514';
  END IF;

  -- Foto de los indicadores calculados del área (total y desglose)
  FOR k IN SELECT d.code, d.multiplier, d.target, d.warning_threshold FROM public.kpi_definitions d
            WHERE d.area = p_area AND d.capture_mode = 'calculado' ORDER BY d.code LOOP
    DELETE FROM public.kpi_monthly_snapshots x WHERE x.kpi_code = k.code AND x.period_month = p_month;
    INSERT INTO public.kpi_monthly_snapshots (kpi_code, period_month, company_id, wind_farm_id, service_id, numerator, denominator,
                                              multiplier, target, warning_threshold, comment, captured_by, computed_at)
    SELECT k.code, p_month, v.company_id, v.wind_farm_id, v.service_id, v.numerator, v.denominator,
           k.multiplier, k.target, k.warning_threshold,
           CASE WHEN v_recalc THEN 'Recálculo: ' || btrim(p_reason) END, v_uid, now()
      FROM public.kpi_value(k.code, p_month) v;
  END LOOP;

  -- Semáforo de cada indicador del área y NC en borrador si quedó fuera de meta
  FOR s IN SELECT d.code, d.name, d.direction, x.numerator AS num, x.denominator AS den, x.multiplier AS mult,
                  x.target AS tgt, x.warning_threshold AS thr
             FROM public.kpi_definitions d
             JOIN public.kpi_monthly_snapshots x ON x.kpi_code = d.code AND x.period_month = p_month
                  AND x.company_id IS NULL AND x.wind_farm_id IS NULL AND x.service_id IS NULL
            WHERE d.area = p_area ORDER BY d.code LOOP
    v_value := CASE WHEN s.den > 0 THEN s.num * s.mult / s.den END;
    v_status := private.kpi_status(s.direction, v_value, s.tgt, s.thr);
    v_folio := NULL;
    IF v_status = 'FUERA_DE_META' THEN
      v_tag := '[' || s.code || ' ' || to_char(p_month, 'YYYY-MM') || ']';
      SELECT n.folio INTO v_folio FROM public.nonconformities n
       WHERE n.kpi_code = s.code AND n.description LIKE v_tag || '%' LIMIT 1;
      IF v_folio IS NULL THEN
        INSERT INTO public.nonconformities (area, origin_code, kpi_code, description, detected_on, reported_by)
        VALUES (p_area, 'interna', s.code,
                v_tag || ' ' || s.name || ' fuera de meta: ' || round(v_value, 2) || ' (meta ' || s.tgt || ', umbral ' || s.thr
                  || '). NC en borrador del cierre mensual: el área completa contención, causa, responsable y fecha.',
                v_today, v_uid)
        RETURNING folio INTO v_folio;
      END IF;
    END IF;
    indicator := s.code; total_numerator := s.num; total_denominator := s.den; value := v_value; status := v_status; nc_folio := v_folio;
    RETURN NEXT;
  END LOOP;
END $$;
COMMENT ON FUNCTION public.kpi_close_month(date, text, text) IS
  'Cierre mensual de los indicadores de un área (P-18): foto desde el día 7 del mes siguiente, recálculo con motivo y NC en borrador por indicador fuera de meta (RN-KPI-06, RN-KPI-07).';
REVOKE ALL ON FUNCTION public.kpi_close_month(date, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.kpi_close_month(date, text, text) TO authenticated;

COMMIT;

-- Reversa (solo Docker): BEGIN; DROP FUNCTION public.kpi_close_month(date, text, text); COMMIT;
