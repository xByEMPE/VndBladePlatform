-- kpi_04_checklists_y_evidencias.sql  (APLICADO 2026-12-17 en avances-norm-db; regresión 18–69 en verde)
-- P-17, parte C: SEG-01 (checklists mensuales a tiempo) y SEG-06 (evidencias diarias a tiempo), sobre los registros HSE de
-- la app (hse_06) y la base común de kpi_02. Documento «Indicadores de Calidad y HSE», 17-dic.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- SEG-01 checklists entregados del día 1 al 6 (a tiempo según la base: is_late falso; un equipo que entra después del 6 tiene
--        de plazo su primer día, regla de hse_06), completos (todas las preguntas del formato contestadas) y no duplicados
--        (ENTREGADA, no anulada) ÷ checklists esperados del mes:
--          • por equipo activo, uno por cada artículo asignado (hse_team_assets vigente en el mes: vehículo, extintor,
--            botiquín, cuerda); si el equipo no tiene artículos asignados, uno de cada tipo (comentario de hse_team_assets);
--          • un EPP por técnico del equipo.
--        Equipo activo: su proyecto está activo en el mes (servicio activo de kpi_02), la movilización del equipo (si la
--        tiene) cruza el mes y tiene al menos un técnico asignado en el mes.
-- SEG-06 evidencias diarias capturadas antes de las 20:00 (is_late falso) ÷ evidencias esperadas por cada día trabajado de
--        cada equipo: signos vitales, plática de seguridad (RS), PT (diario, o el semanal vigente: esos días cuentan como
--        entregados), JSA/AST, un LOTO por WTG trabajada y una cabecera por WTG trabajada en cuerdas.
--        Día trabajado = reporte diario de un día laborable con al menos un tramo de TRABAJO (no cuentan los días completos
--        en stand by o en pausa). WTG trabajada = torre de un tramo de TRABAJO. No cuentan las evidencias marcadas «no aplica»
--        (LOTO «no aplica en esta torre», cabecera «no se instaló»): salen del denominador.
--        SUPUESTO: «en cuerdas» = el método de acceso del proyecto es Cuerdas; sin método capturado no se espera cabecera.
-- Con esto quedan calculados 17 de 21: los 3 manuales (CAL-02, CAL-10, CAL-11) se capturan y SEG-08 espera la matriz.
--
-- Pruebas: docker/local-db/tests/69_kpi_04_checklists_y_evidencias.sql

BEGIN;

DO $$ BEGIN
  IF to_regprocedure('private.kpi_seg_10(date)') IS NULL OR to_regclass('public.hse_submissions') IS NULL THEN
    RAISE EXCEPTION 'Faltan kpi_03 y hse_06';
  END IF;
END $$;

CREATE FUNCTION private.kpi_seg_01(p_month date) RETURNS TABLE (project_id uuid, numerator numeric, denominator numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  WITH m AS (SELECT p_month AS ini, (p_month + interval '1 month')::date AS fin),
  tecnicos AS (   -- técnicos asignados a un equipo durante el mes
    SELECT DISTINCT pt.project_id, pt.team_id, pt.collaborator_id
      FROM public.project_technicians pt, m
     WHERE pt.team_id IS NOT NULL
       AND (pt.start_date IS NULL OR pt.start_date < m.fin) AND (pt.end_date IS NULL OR pt.end_date >= m.ini)
       AND (pt.is_active OR pt.end_date IS NOT NULL)
       AND pt.project_id IN (SELECT a.project_id FROM private.kpi_active_projects(p_month) a)
  ),
  equipos AS (    -- equipos activos en el mes
    SELECT DISTINCT t.project_id, t.team_id
      FROM tecnicos t JOIN public.project_teams pt ON pt.id = t.team_id, m
     WHERE (pt.mobilized_on IS NULL OR pt.mobilized_on < m.fin) AND (pt.demobilized_on IS NULL OR pt.demobilized_on >= m.ini)
  ),
  asignados AS (  -- artículos asignados al equipo y vigentes en el mes
    SELECT e.project_id, e.team_id, a.kind, a.id AS asset_id
      FROM equipos e
      JOIN public.hse_team_assets ta ON ta.team_id = e.team_id AND NOT ta.voided
      JOIN public.hse_assets a ON a.id = ta.asset_id AND NOT a.voided, m
     WHERE (ta.valid_from IS NULL OR ta.valid_from < m.fin) AND (ta.valid_to IS NULL OR ta.valid_to >= m.ini)
  ),
  esperados AS (
    SELECT s.project_id, s.team_id, s.kind, s.asset_id, NULL::uuid AS collaborator_id FROM asignados s
    UNION ALL
    SELECT e.project_id, e.team_id, k.kind, NULL::uuid, NULL::uuid
      FROM equipos e CROSS JOIN (VALUES ('VEHICULO'), ('EXTINTOR'), ('BOTIQUIN'), ('CUERDA')) AS k(kind)
     WHERE NOT EXISTS (SELECT 1 FROM asignados s WHERE s.team_id = e.team_id)
    UNION ALL
    SELECT DISTINCT t.project_id, NULL::uuid, 'EPP', NULL::uuid, t.collaborator_id
      FROM tecnicos t WHERE t.team_id IN (SELECT e.team_id FROM equipos e)
  ),
  buenas AS (     -- entregas que cuentan: ENTREGADA, no anulada, a tiempo y con todas sus preguntas contestadas
    SELECT s.project_id, s.team_id, s.asset_id, s.collaborator_id, f.code
      FROM public.hse_submissions s JOIN public.hse_form_templates f ON f.id = s.template_id, m
     WHERE f.frequency = 'MONTHLY' AND s.period = m.ini AND s.status = 'ENTREGADA' AND NOT s.voided AND NOT s.is_late
       AND (SELECT count(*) FROM public.hse_checklist_answers ans WHERE ans.submission_id = s.id AND NOT ans.voided)
           >= (SELECT count(*) FROM public.hse_checklist_items i WHERE i.template_id = s.template_id)
  )
  SELECT x.project_id,
         CASE WHEN EXISTS (SELECT 1 FROM buenas b
                            WHERE b.code = x.kind AND b.project_id = x.project_id
                              AND CASE WHEN x.kind = 'EPP' THEN b.collaborator_id = x.collaborator_id
                                       ELSE b.team_id = x.team_id AND (x.asset_id IS NULL OR b.asset_id = x.asset_id) END)
              THEN 1 ELSE 0 END::numeric,
         1::numeric
    FROM esperados x;
$$;

CREATE FUNCTION private.kpi_seg_06(p_month date) RETURNS TABLE (project_id uuid, numerator numeric, denominator numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  WITH dias AS (  -- días trabajados: laborables y con al menos un tramo de TRABAJO
    SELECT r.id AS report_id, r.project_id, r.team_id, r.report_date
      FROM public.daily_reports r
     WHERE r.report_date >= p_month AND r.report_date < (p_month + interval '1 month')::date AND NOT r.is_non_working_day
       AND EXISTS (SELECT 1 FROM public.daily_report_segments_effective s WHERE s.report_id = r.id AND s.kind = 'TRABAJO')
  ),
  torres AS (     -- WTG trabajadas cada día
    SELECT DISTINCT d.project_id, d.team_id, d.report_date, s.turbine_id
      FROM dias d JOIN public.daily_report_segments_effective s ON s.report_id = d.report_id
     WHERE s.kind = 'TRABAJO' AND s.turbine_id IS NOT NULL
  ),
  esperadas AS (
    SELECT d.project_id, d.team_id, d.report_date, c.code, NULL::uuid AS turbine_id
      FROM dias d CROSS JOIN (VALUES ('SIGNOS_VITALES'), ('PLATICA'), ('PT'), ('JSA_AST')) AS c(code)
    UNION ALL
    SELECT t.project_id, t.team_id, t.report_date, 'LOTO', t.turbine_id FROM torres t
    UNION ALL
    SELECT t.project_id, t.team_id, t.report_date, 'CABECERA', t.turbine_id
      FROM torres t JOIN public.projects_backoffice p ON p.id = t.project_id
     WHERE lower(btrim(p.access_method)) = 'cuerdas'
  ),
  entregas AS (   -- entregas vigentes de formatos diarios y por torre (desde una semana antes, por el PT semanal)
    SELECT s.team_id, s.report_date, s.turbine_id, s.not_applicable, s.is_late, s.coverage, s.valid_until, f.code
      FROM public.hse_submissions s JOIN public.hse_form_templates f ON f.id = s.template_id
     WHERE f.frequency IN ('DAILY', 'PER_TOWER') AND s.status = 'ENTREGADA' AND NOT s.voided
       AND s.report_date >= p_month - 7 AND s.report_date < (p_month + interval '1 month')::date
  )
  SELECT e.project_id,
         CASE WHEN EXISTS (SELECT 1 FROM entregas g
                            WHERE g.code = e.code AND g.team_id = e.team_id AND g.report_date = e.report_date
                              AND g.turbine_id IS NOT DISTINCT FROM e.turbine_id AND NOT g.is_late AND NOT g.not_applicable)
                OR (e.code = 'PT' AND EXISTS (SELECT 1 FROM entregas g
                                               WHERE g.code = 'PT' AND g.team_id = e.team_id AND g.coverage = 'SEMANAL'
                                                 AND g.report_date < e.report_date AND g.valid_until >= e.report_date))
              THEN 1 ELSE 0 END::numeric,
         1::numeric
    FROM esperadas e
   WHERE NOT EXISTS (SELECT 1 FROM entregas g     -- «no aplica» no cuenta
                      WHERE g.code = e.code AND g.team_id = e.team_id AND g.report_date = e.report_date
                        AND g.turbine_id IS NOT DISTINCT FROM e.turbine_id AND g.not_applicable);
$$;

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
    WHEN 'SEG-01' THEN RETURN QUERY SELECT * FROM private.kpi_seg_01(p_month);
    WHEN 'SEG-02' THEN RETURN QUERY SELECT * FROM private.kpi_seg_02(p_month);
    WHEN 'SEG-03' THEN RETURN QUERY SELECT * FROM private.kpi_seg_03(p_month);
    WHEN 'SEG-04' THEN RETURN QUERY SELECT * FROM private.kpi_seg_04(p_month);
    WHEN 'SEG-05' THEN RETURN QUERY SELECT * FROM private.kpi_seg_05(p_month);
    WHEN 'SEG-06' THEN RETURN QUERY SELECT * FROM private.kpi_seg_06(p_month);
    WHEN 'SEG-07' THEN RETURN QUERY SELECT * FROM private.kpi_actions_on_time(p_month, 'hse');
    WHEN 'SEG-09' THEN RETURN QUERY SELECT * FROM private.kpi_seg_09(p_month);
    WHEN 'SEG-10' THEN RETURN QUERY SELECT * FROM private.kpi_seg_10(p_month);
    ELSE RETURN;  -- captura manual (CAL-02, CAL-10, CAL-11); SEG-08 espera la matriz de capacitaciones
  END CASE;
END $$;

REVOKE ALL ON FUNCTION private.kpi_seg_01(date), private.kpi_seg_06(date), private.kpi_facts(text, date) FROM PUBLIC, anon, authenticated;

COMMIT;

-- Reversa (solo Docker): volver a crear private.kpi_facts como en kpi_03 y
--   DROP FUNCTION private.kpi_seg_06(date), private.kpi_seg_01(date);
