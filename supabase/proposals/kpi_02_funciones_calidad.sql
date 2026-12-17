-- kpi_02_funciones_calidad.sql  (APLICADO 2026-12-17 en avances-norm-db; regresión 18–67 en verde)
-- P-17, parte A: base común de las funciones de indicadores y los 8 indicadores calculados de Calidad (documento
-- «Indicadores de Calidad y HSE: fórmulas, responsables y pendientes», 17-dic; las fórmulas son definitivas).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Base común:
--   • Una función por indicador (private.kpi_cal_NN) que devuelve sus «hechos» del mes: proyecto, numerador y denominador.
--   • private.kpi_facts(código, mes) elige la función; los indicadores sin cálculo todavía (partes B y C) o manuales
--     no devuelven nada.
--   • public.kpi_value(código, mes): total del mes (dimensiones vacías) y desglose por cliente, parque y servicio
--     (RN-KPI-05). Sin denominador el valor es «sin datos», nunca 0 (RN-KPI-03).
--   • public.kpi_month_results(mes): los 21 indicadores del mes con valor, meta, umbral y semáforo. Mes cerrado → la foto
--     (kpi_monthly_snapshots); captura manual (CAL-02, CAL-10, CAL-11) → lo capturado; los demás → el cálculo.
--   • Solo los lee quien puede ver indicadores (private.can_read_kpis: quality:read o hse:read).
--   • Cada dato cuenta en el mes de su propia fecha. Las horas (timestamptz) se pasan a fecha en la zona del proyecto.
--
-- Indicadores de esta parte:
--   CAL-01 proyectos terminados en o antes de la fecha fin comprometida ÷ proyectos terminados en el mes (sin fecha
--          comprometida queda fuera del denominador: dato incompleto, no se vuelve 0).
--   CAL-03 servicios activos con al menos una NC de origen «retrabajo» detectada en el mes ÷ servicios activos.
--   CAL-04 suma de calificaciones del mes ÷ número de calificaciones.
--   CAL-05 informes con versión aceptada (liberada) a más tardar en su fecha comprometida ÷ informes que vencen en el mes.
--   CAL-06 acciones de NC de Calidad terminadas a más tardar en su fecha vigente ÷ acciones de Calidad que vencen en el mes.
--   CAL-07 quejas recibidas en el mes (× 100 en la definición) ÷ servicios activos (los mismos de CAL-03).
--   CAL-08 minutos-hombre de tramos de TRABAJO marcados como retrabajo ÷ minutos-hombre de tramos de TRABAJO, de los
--          reportes diarios firmados del mes, con los ajustes de las planners (vista de hrs_01) × technician_count.
--   CAL-09 informes cuya primera versión se aceptó sin observaciones ÷ informes cuya primera versión se revisó en el mes
--          (revisión = primera observación, o la aceptación, o la creación de la versión 2).
-- SUPUESTO (servicio activo): proyecto no cancelado, rechazado ni en planificación, ya iniciado en el mes, y que en el mes
--   no había llegado a su fecha de término o no estaba cerrado (fecha real de término vacía o dentro del mes o después).
--
-- Pruebas: docker/local-db/tests/66_kpi_02_funciones_calidad.sql

BEGIN;

DO $$ BEGIN
  IF to_regclass('public.daily_report_segments_effective') IS NULL OR to_regprocedure('private.can_read_kpis()') IS NULL THEN
    RAISE EXCEPTION 'Faltan cal_03 y hrs_01';
  END IF;
END $$;

-- 1) Utilidades ------------------------------------------------------------------------------------------------------------
-- Fecha local de una hora, en la zona del proyecto (o la del centro)
CREATE FUNCTION private.kpi_local_date(p_ts timestamptz, p_project uuid) RETURNS date
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT (p_ts AT TIME ZONE coalesce((SELECT p.time_zone FROM public.projects_backoffice p WHERE p.id = p_project),
                                     'America/Mexico_City'))::date;
$$;

-- Servicios activos en el mes (CAL-03 y CAL-07)
CREATE FUNCTION private.kpi_active_projects(p_month date) RETURNS TABLE (project_id uuid)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT p.id
    FROM public.projects_backoffice p
    CROSS JOIN LATERAL (SELECT coalesce(p.actual_end_date,
                                        CASE WHEN p.status = 'finalizado' THEN coalesce(p.end_date, p.actual_start_date, p.start_date) END) AS closed_on) c
   WHERE p.status NOT IN ('cancelado', 'rechazado', 'planificacion')
     AND coalesce(p.actual_start_date, p.start_date) < (p_month + interval '1 month')::date
     AND (p.end_date >= p_month OR c.closed_on IS NULL OR c.closed_on >= p_month);
$$;

-- 2) Hechos de cada indicador: proyecto, numerador y denominador -----------------------------------------------------------
CREATE FUNCTION private.kpi_cal_01(p_month date) RETURNS TABLE (project_id uuid, numerator numeric, denominator numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT p.id, CASE WHEN p.actual_end_date <= p.end_date THEN 1 ELSE 0 END::numeric, 1::numeric
    FROM public.projects_backoffice p
   WHERE p.actual_end_date >= p_month AND p.actual_end_date < (p_month + interval '1 month')::date
     AND p.end_date IS NOT NULL AND p.status NOT IN ('cancelado', 'rechazado');
$$;

CREATE FUNCTION private.kpi_cal_03(p_month date) RETURNS TABLE (project_id uuid, numerator numeric, denominator numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT a.project_id,
         CASE WHEN EXISTS (SELECT 1 FROM public.nonconformities n
                            WHERE n.project_id = a.project_id AND n.origin_code = 'retrabajo'
                              AND n.detected_on >= p_month AND n.detected_on < (p_month + interval '1 month')::date)
              THEN 1 ELSE 0 END::numeric,
         1::numeric
    FROM private.kpi_active_projects(p_month) a;
$$;

CREATE FUNCTION private.kpi_cal_04(p_month date) RETURNS TABLE (project_id uuid, numerator numeric, denominator numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT r.project_id, r.score::numeric, 1::numeric
    FROM public.service_ratings r
   WHERE r.score IS NOT NULL AND r.rated_on >= p_month AND r.rated_on < (p_month + interval '1 month')::date;
$$;

CREATE FUNCTION private.kpi_cal_05(p_month date) RETURNS TABLE (project_id uuid, numerator numeric, denominator numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT x.project_id,
         CASE WHEN EXISTS (SELECT 1 FROM public.service_report_versions v
                            WHERE v.report_id = x.id AND v.status = 'ACEPTADO'
                              AND private.kpi_local_date(v.released_at, x.project_id) <= x.due_on)
              THEN 1 ELSE 0 END::numeric,
         1::numeric
    FROM (SELECT r.id, r.due_on, coalesce(r.project_id, d.project_id) AS project_id
            FROM public.service_reports r LEFT JOIN public.repair_damages d ON d.id = r.repair_damage_id
           WHERE r.due_on >= p_month AND r.due_on < (p_month + interval '1 month')::date) x;
$$;

-- CAL-06 y SEG-07: acciones de NC del área que vencen en el mes (fecha vigente, después de reprogramar)
CREATE FUNCTION private.kpi_actions_on_time(p_month date, p_area text) RETURNS TABLE (project_id uuid, numerator numeric, denominator numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT n.project_id, CASE WHEN a.completed_on IS NOT NULL AND a.completed_on <= a.due_on THEN 1 ELSE 0 END::numeric, 1::numeric
    FROM public.corrective_actions a JOIN public.nonconformities n ON n.id = a.nonconformity_id
   WHERE n.area = p_area AND a.due_on >= p_month AND a.due_on < (p_month + interval '1 month')::date;
$$;

CREATE FUNCTION private.kpi_cal_07(p_month date) RETURNS TABLE (project_id uuid, numerator numeric, denominator numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT c.project_id, 1::numeric, 0::numeric
    FROM public.customer_complaints c
   WHERE c.received_on >= p_month AND c.received_on < (p_month + interval '1 month')::date
  UNION ALL
  SELECT a.project_id, 0::numeric, 1::numeric FROM private.kpi_active_projects(p_month) a;
$$;

CREATE FUNCTION private.kpi_cal_08(p_month date) RETURNS TABLE (project_id uuid, numerator numeric, denominator numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT r.project_id,
         sum(CASE WHEN s.is_rework THEN s.minutes ELSE 0 END * r.technician_count)::numeric,
         sum(s.minutes * r.technician_count)::numeric
    FROM public.daily_reports r
    JOIN public.daily_report_segments_effective s ON s.report_id = r.id
   WHERE r.report_date >= p_month AND r.report_date < (p_month + interval '1 month')::date
     AND s.kind = 'TRABAJO'
     AND EXISTS (SELECT 1 FROM public.report_signatures rs WHERE rs.report_id = r.id)
   GROUP BY r.project_id;
$$;

CREATE FUNCTION private.kpi_cal_09(p_month date) RETURNS TABLE (project_id uuid, numerator numeric, denominator numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT x.project_id, CASE WHEN x.status = 'ACEPTADO' AND x.first_obs IS NULL THEN 1 ELSE 0 END::numeric, 1::numeric
    FROM (SELECT coalesce(r.project_id, d.project_id) AS project_id, v.status, o.first_obs,
                 private.kpi_local_date(coalesce(o.first_obs, v.released_at, v2.created_at), coalesce(r.project_id, d.project_id)) AS reviewed_on
            FROM public.service_reports r
            JOIN public.service_report_versions v ON v.report_id = r.id AND v.version_no = 1
            LEFT JOIN public.repair_damages d ON d.id = r.repair_damage_id
            LEFT JOIN public.service_report_versions v2 ON v2.report_id = r.id AND v2.version_no = 2
            CROSS JOIN LATERAL (SELECT min(ob.raised_at) AS first_obs FROM public.service_report_observations ob
                                 WHERE ob.report_id = r.id AND ob.version_no = 1) o) x
   WHERE x.reviewed_on >= p_month AND x.reviewed_on < (p_month + interval '1 month')::date;
$$;

-- 3) Elección del indicador ------------------------------------------------------------------------------------------------
CREATE FUNCTION private.kpi_facts(p_code text, p_month date) RETURNS TABLE (project_id uuid, numerator numeric, denominator numeric)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  CASE p_code
    WHEN 'CAL-01' THEN RETURN QUERY SELECT * FROM private.kpi_cal_01(p_month);
    WHEN 'CAL-03' THEN RETURN QUERY SELECT * FROM private.kpi_cal_03(p_month);
    WHEN 'CAL-04' THEN RETURN QUERY SELECT * FROM private.kpi_cal_04(p_month);
    WHEN 'CAL-05' THEN RETURN QUERY SELECT * FROM private.kpi_cal_05(p_month);
    WHEN 'CAL-06' THEN RETURN QUERY SELECT * FROM private.kpi_actions_on_time(p_month, 'calidad');
    WHEN 'CAL-07' THEN RETURN QUERY SELECT * FROM private.kpi_cal_07(p_month);
    WHEN 'CAL-08' THEN RETURN QUERY SELECT * FROM private.kpi_cal_08(p_month);
    WHEN 'CAL-09' THEN RETURN QUERY SELECT * FROM private.kpi_cal_09(p_month);
    ELSE RETURN;  -- captura manual, o se calcula en las partes B y C
  END CASE;
END $$;

-- 4) Valor del mes con desglose (RN-KPI-05) --------------------------------------------------------------------------------
CREATE FUNCTION public.kpi_value(p_code text, p_month date)
RETURNS TABLE (company_id uuid, wind_farm_id uuid, service_id uuid, numerator numeric, denominator numeric)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NOT (SELECT private.can_read_kpis()) THEN
    RAISE EXCEPTION 'Sin permiso para ver indicadores' USING ERRCODE = '42501';
  END IF;
  IF p_month IS NULL OR p_month <> date_trunc('month', p_month)::date THEN
    RAISE EXCEPTION 'El mes va como su primer día (AAAA-MM-01)' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.kpi_definitions k WHERE k.code = p_code) THEN
    RAISE EXCEPTION 'Indicador desconocido: %', p_code USING ERRCODE = '22023';
  END IF;
  RETURN QUERY
  SELECT g.company_id, g.wind_farm_id, g.service_id, g.numerator, g.denominator
    FROM (SELECT p.client_id AS company_id, p.wind_farm_id, p.service_id,
                 coalesce(sum(f.numerator), 0) AS numerator, coalesce(sum(f.denominator), 0) AS denominator,
                 GROUPING(p.client_id, p.wind_farm_id, p.service_id) AS g
            FROM private.kpi_facts(p_code, p_month) f
            LEFT JOIN public.projects_backoffice p ON p.id = f.project_id
           GROUP BY GROUPING SETS ((), (p.client_id), (p.wind_farm_id), (p.service_id))) g
   WHERE g.g = 7                                     -- total del mes
      OR (g.g = 3 AND g.company_id IS NOT NULL)      -- por cliente
      OR (g.g = 5 AND g.wind_farm_id IS NOT NULL)    -- por parque
      OR (g.g = 6 AND g.service_id IS NOT NULL);     -- por servicio
END $$;
COMMENT ON FUNCTION public.kpi_value(text, date) IS
  'Numerador y denominador de un indicador en un mes: total (dimensiones vacías) y desglose por cliente, parque y servicio. Sin denominador = sin datos.';

-- 5) Los 21 indicadores del mes ---------------------------------------------------------------------------------------------
CREATE FUNCTION public.kpi_month_results(p_month date)
RETURNS TABLE (kpi_code text, area text, name text, unit text, direction text, capture_mode text,
               numerator numeric, denominator numeric, multiplier numeric, value numeric,
               target numeric, warning_threshold numeric, status text, source text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_closed boolean;
BEGIN
  IF NOT (SELECT private.can_read_kpis()) THEN
    RAISE EXCEPTION 'Sin permiso para ver indicadores' USING ERRCODE = '42501';
  END IF;
  IF p_month IS NULL OR p_month <> date_trunc('month', p_month)::date THEN
    RAISE EXCEPTION 'El mes va como su primer día (AAAA-MM-01)' USING ERRCODE = '22023';
  END IF;
  v_closed := private.is_kpi_month_closed(p_month);
  RETURN QUERY
  SELECT k.code, k.area, k.name, k.unit, k.direction, k.capture_mode,
         coalesce(x.num, 0), coalesce(x.den, 0), coalesce(x.mult, k.multiplier),
         CASE WHEN coalesce(x.den, 0) > 0 THEN x.num * coalesce(x.mult, k.multiplier) / x.den END,
         coalesce(x.tgt, k.target), coalesce(x.thr, k.warning_threshold),
         private.kpi_status(k.direction,
                            CASE WHEN coalesce(x.den, 0) > 0 THEN x.num * coalesce(x.mult, k.multiplier) / x.den END,
                            coalesce(x.tgt, k.target), coalesce(x.thr, k.warning_threshold)),
         coalesce(x.src, CASE WHEN v_closed THEN 'sin_foto' WHEN k.capture_mode = 'manual' THEN 'sin_captura' ELSE 'calculado' END)
    FROM public.kpi_definitions k
    LEFT JOIN LATERAL (
      SELECT s.numerator AS num, s.denominator AS den, s.multiplier AS mult, s.target AS tgt, s.warning_threshold AS thr,
             CASE WHEN v_closed THEN 'foto' ELSE 'captura' END AS src
        FROM public.kpi_monthly_snapshots s
       WHERE (v_closed OR k.capture_mode = 'manual') AND s.kpi_code = k.code AND s.period_month = p_month
         AND s.company_id IS NULL AND s.wind_farm_id IS NULL AND s.service_id IS NULL
      UNION ALL
      SELECT v.numerator, v.denominator, NULL::numeric, NULL::numeric, NULL::numeric, 'calculado'
        FROM public.kpi_value(k.code, p_month) v
       WHERE NOT v_closed AND k.capture_mode <> 'manual'
         AND v.company_id IS NULL AND v.wind_farm_id IS NULL AND v.service_id IS NULL
      LIMIT 1) x ON true
   ORDER BY k.code;
END $$;
COMMENT ON FUNCTION public.kpi_month_results(date) IS
  'Los indicadores de un mes: foto si el mes está cerrado, captura en los manuales y cálculo en los demás; con valor, meta, umbral y semáforo.';

-- 6) Permisos ---------------------------------------------------------------------------------------------------------------
REVOKE ALL ON FUNCTION private.kpi_local_date(timestamptz, uuid), private.kpi_active_projects(date), private.kpi_cal_01(date),
  private.kpi_cal_03(date), private.kpi_cal_04(date), private.kpi_cal_05(date), private.kpi_actions_on_time(date, text),
  private.kpi_cal_07(date), private.kpi_cal_08(date), private.kpi_cal_09(date), private.kpi_facts(text, date)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.kpi_value(text, date), public.kpi_month_results(date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.kpi_value(text, date), public.kpi_month_results(date) TO authenticated;

DO $$ BEGIN
  ASSERT to_regprocedure('public.kpi_value(text, date)') IS NOT NULL AND to_regprocedure('public.kpi_month_results(date)') IS NOT NULL,
         'kpi_02: faltan las funciones públicas';
END $$;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP FUNCTION public.kpi_month_results(date), public.kpi_value(text, date), private.kpi_facts(text, date),
--     private.kpi_cal_09(date), private.kpi_cal_08(date), private.kpi_cal_07(date), private.kpi_actions_on_time(date, text),
--     private.kpi_cal_05(date), private.kpi_cal_04(date), private.kpi_cal_03(date), private.kpi_cal_01(date),
--     private.kpi_active_projects(date), private.kpi_local_date(timestamptz, uuid);
-- COMMIT;
