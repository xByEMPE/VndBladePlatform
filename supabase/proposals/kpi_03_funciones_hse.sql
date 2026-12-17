-- kpi_03_funciones_hse.sql  (APLICADO 2026-12-17 en avances-norm-db; regresión 18–68 en verde)
-- P-17, parte B: 7 indicadores de HSE sobre la base común de kpi_02 (documento «Indicadores de Calidad y HSE», 17-dic).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
--   SEG-02 NC de HSE con evidencias enviadas a más tardar en su fecha compromiso ÷ NC de HSE con fecha compromiso en el mes.
--   SEG-03 TRIR: incidentes y accidentes del mes (sin near miss y sin los de oficina, que no tienen proyecto) × 200,000 ÷
--          horas-hombre de campo de los reportes diarios firmados del mes (con los ajustes de las planners, vista de hrs_01).
--   SEG-04 accesos cuya documentación se envió al cliente antes de la fecha límite que fijó ÷ accesos con fecha límite en el
--          mes. «Enviada» = access_requested_at (supuesto de kpi_01). El mismo día cuenta solo si el parámetro
--          access_docs_same_day_on_time = 1 (P-02; hoy 0).
--   SEG-05 solicitudes con 7 días hábiles o más de anticipación y documentos completos ÷ solicitudes de acceso y de
--          reemplazo del mes. SUPUESTO: días hábiles = lunes a viernes sin los días no laborables del proyecto, contados
--          desde el día de la solicitud hasta el día anterior al arranque del técnico (project_technicians.start_date; en un
--          reemplazo, el del técnico que entra). Sin fecha de arranque queda fuera (dato incompleto).
--   SEG-07 acciones de NC de HSE terminadas a más tardar en su fecha vigente ÷ acciones de HSE que vencen en el mes
--          (misma función que CAL-06).
--   SEG-09 equipos de emergencia revisados en el mes, conformes y sin vencer a la fecha de la revisión ÷ equipos de
--          emergencia revisados en el mes (cuenta la última revisión del mes de cada equipo). SUPUESTO: equipos de
--          emergencia = extintores (PQS y CO2), botiquín y kit de salud con sus instrumentos; el equipo de alturas no.
--   SEG-10 suma de días entre el envío de evidencias y la validación del cliente ÷ NC de HSE validadas por el cliente en el mes.
-- Pendiente parte C: SEG-01 (checklists mensuales) y SEG-06 (evidencias diarias). SEG-08 espera la matriz.
--
-- Pruebas: docker/local-db/tests/68_kpi_03_funciones_hse.sql

BEGIN;

DO $$ BEGIN
  IF to_regprocedure('private.kpi_facts(text, date)') IS NULL OR to_regclass('public.daily_report_time_totals_effective') IS NULL THEN
    RAISE EXCEPTION 'Faltan kpi_02 y hrs_01';
  END IF;
END $$;

-- Días hábiles d con p_from <= d < p_to: lunes a viernes que no son día no laborable del proyecto (SEG-05)
CREATE FUNCTION private.kpi_business_days(p_project uuid, p_from date, p_to date) RETURNS integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT count(*)::integer
    FROM generate_series(p_from, p_to - 1, interval '1 day') AS g(d)
   WHERE extract(isodow FROM g.d) < 6
     AND NOT EXISTS (SELECT 1 FROM public.project_non_working_days w
                      WHERE w.project_id = p_project AND w.non_working_on = g.d::date);
$$;

CREATE FUNCTION private.kpi_seg_02(p_month date) RETURNS TABLE (project_id uuid, numerator numeric, denominator numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT n.project_id,
         CASE WHEN n.evidence_sent_at IS NOT NULL AND private.kpi_local_date(n.evidence_sent_at, n.project_id) <= n.response_due_on
              THEN 1 ELSE 0 END::numeric,
         1::numeric
    FROM public.nonconformities n
   WHERE n.area = 'hse' AND n.response_due_on >= p_month AND n.response_due_on < (p_month + interval '1 month')::date;
$$;

CREATE FUNCTION private.kpi_seg_03(p_month date) RETURNS TABLE (project_id uuid, numerator numeric, denominator numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT i.project_id, 1::numeric, 0::numeric
    FROM public.safety_incidents i
   WHERE i.kind IN ('accidente', 'incidente') AND i.project_id IS NOT NULL
     AND private.kpi_local_date(i.occurred_at, i.project_id) >= p_month
     AND private.kpi_local_date(i.occurred_at, i.project_id) < (p_month + interval '1 month')::date
  UNION ALL
  SELECT r.project_id, 0::numeric, (sum(t.man_minutes) / 60.0)::numeric
    FROM public.daily_reports r JOIN public.daily_report_time_totals_effective t ON t.report_id = r.id
   WHERE r.report_date >= p_month AND r.report_date < (p_month + interval '1 month')::date AND t.is_signed
   GROUP BY r.project_id;
$$;

CREATE FUNCTION private.kpi_seg_04(p_month date) RETURNS TABLE (project_id uuid, numerator numeric, denominator numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT pt.project_id,
         CASE WHEN x.sent_on < pt.client_docs_due_on OR (s.same_day AND x.sent_on = pt.client_docs_due_on) THEN 1 ELSE 0 END::numeric,
         1::numeric
    FROM public.project_technicians pt
    CROSS JOIN LATERAL (SELECT CASE WHEN pt.access_requested_at IS NOT NULL
                                    THEN private.kpi_local_date(pt.access_requested_at, pt.project_id) END AS sent_on) x
    CROSS JOIN LATERAL (SELECT coalesce((SELECT b.value FROM public.business_parameters b
                                          WHERE b.code = 'access_docs_same_day_on_time'), 0) = 1 AS same_day) s
   WHERE pt.client_docs_due_on >= p_month AND pt.client_docs_due_on < (p_month + interval '1 month')::date;
$$;

CREATE FUNCTION private.kpi_seg_05(p_month date) RETURNS TABLE (project_id uuid, numerator numeric, denominator numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  -- solicitudes de acceso
  SELECT pt.project_id,
         CASE WHEN coalesce(pt.access_docs_complete_at_request, false)
                   AND private.kpi_business_days(pt.project_id, x.req, pt.start_date) >= 7 THEN 1 ELSE 0 END::numeric,
         1::numeric
    FROM public.project_technicians pt
    CROSS JOIN LATERAL (SELECT private.kpi_local_date(pt.access_requested_at, pt.project_id) AS req) x
   WHERE pt.access_requested_at IS NOT NULL AND pt.start_date IS NOT NULL
     AND x.req >= p_month AND x.req < (p_month + interval '1 month')::date
  UNION ALL
  -- solicitudes de reemplazo: el arranque es el del técnico que entra
  SELECT r.project_id,
         CASE WHEN coalesce(r.docs_complete_at_request, false)
                   AND private.kpi_business_days(r.project_id, x.req, pt.start_date) >= 7 THEN 1 ELSE 0 END::numeric,
         1::numeric
    FROM public.personnel_replacements r
    JOIN public.project_technicians pt ON pt.project_id = r.project_id AND pt.collaborator_id = r.replacement_collaborator_id
    CROSS JOIN LATERAL (SELECT private.kpi_local_date(r.requested_at, r.project_id) AS req) x
   WHERE pt.start_date IS NOT NULL AND x.req >= p_month AND x.req < (p_month + interval '1 month')::date;
$$;

CREATE FUNCTION private.kpi_seg_09(p_month date) RETURNS TABLE (project_id uuid, numerator numeric, denominator numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT a.project_id,
         CASE WHEN c.result IN ('operable', 'completo') AND NOT coalesce(t.tracks_expiry AND e.expires_on < c.performed_on, false)
              THEN 1 ELSE 0 END::numeric,
         1::numeric
    FROM public.equipment e
    JOIN public.equipment_types t ON t.code = e.equipment_type_code
    CROSS JOIN LATERAL (SELECT ch.performed_on, ch.result FROM public.equipment_checks ch
                         WHERE ch.equipment_id = e.id AND ch.kind IN ('revision', 'verificacion')
                           AND ch.performed_on >= p_month AND ch.performed_on < (p_month + interval '1 month')::date
                         ORDER BY ch.performed_on DESC, ch.id DESC LIMIT 1) c
    LEFT JOIN LATERAL (SELECT ea.project_id FROM public.equipment_assignments ea
                        WHERE ea.equipment_id = e.id AND ea.assigned_on <= c.performed_on
                          AND (ea.returned_on IS NULL OR ea.returned_on > c.performed_on)
                        ORDER BY ea.assigned_on DESC LIMIT 1) a ON true
   WHERE e.equipment_type_code IN ('extintor_pqs', 'extintor_co2', 'botiquin', 'kit_salud', 'termometro', 'oximetro', 'baumanometro');
$$;

CREATE FUNCTION private.kpi_seg_10(p_month date) RETURNS TABLE (project_id uuid, numerator numeric, denominator numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT n.project_id, (n.client_validated_on - private.kpi_local_date(n.evidence_sent_at, n.project_id))::numeric, 1::numeric
    FROM public.nonconformities n
   WHERE n.area = 'hse' AND n.evidence_sent_at IS NOT NULL
     AND n.client_validated_on >= p_month AND n.client_validated_on < (p_month + interval '1 month')::date;
$$;

-- Elección del indicador: se agregan los de HSE
CREATE OR REPLACE FUNCTION private.kpi_facts(p_code text, p_month date) RETURNS TABLE (project_id uuid, numerator numeric, denominator numeric)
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
    WHEN 'SEG-02' THEN RETURN QUERY SELECT * FROM private.kpi_seg_02(p_month);
    WHEN 'SEG-03' THEN RETURN QUERY SELECT * FROM private.kpi_seg_03(p_month);
    WHEN 'SEG-04' THEN RETURN QUERY SELECT * FROM private.kpi_seg_04(p_month);
    WHEN 'SEG-05' THEN RETURN QUERY SELECT * FROM private.kpi_seg_05(p_month);
    WHEN 'SEG-07' THEN RETURN QUERY SELECT * FROM private.kpi_actions_on_time(p_month, 'hse');
    WHEN 'SEG-09' THEN RETURN QUERY SELECT * FROM private.kpi_seg_09(p_month);
    WHEN 'SEG-10' THEN RETURN QUERY SELECT * FROM private.kpi_seg_10(p_month);
    ELSE RETURN;  -- captura manual, o se calcula en la parte C (SEG-01, SEG-06); SEG-08 espera la matriz
  END CASE;
END $$;

REVOKE ALL ON FUNCTION private.kpi_business_days(uuid, date, date), private.kpi_seg_02(date), private.kpi_seg_03(date),
  private.kpi_seg_04(date), private.kpi_seg_05(date), private.kpi_seg_09(date), private.kpi_seg_10(date), private.kpi_facts(text, date)
  FROM PUBLIC, anon, authenticated;

COMMIT;

-- Reversa (solo Docker): volver a crear private.kpi_facts como en kpi_02 y
--   DROP FUNCTION private.kpi_seg_10(date), private.kpi_seg_09(date), private.kpi_seg_05(date), private.kpi_seg_04(date),
--     private.kpi_seg_03(date), private.kpi_seg_02(date), private.kpi_business_days(uuid, date, date);
