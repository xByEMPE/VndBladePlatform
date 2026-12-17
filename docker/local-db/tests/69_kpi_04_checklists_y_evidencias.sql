-- Pruebas de supabase/proposals/kpi_04_checklists_y_evidencias.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/kpi_04_checklists_y_evidencias.sql; sed '' docker/local-db/tests/69_kpi_04_checklists_y_evidencias.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/69_kpi_04_checklists_y_evidencias.sql
-- Mes de prueba: mayo de 2031. Un equipo de P3 con JOSE y FER; datos cargados sin disparadores (session_replication_role).

BEGIN;

SELECT set_config('t.p3', (SELECT t.project_id::text FROM public.project_teams t WHERE t.is_active ORDER BY t.project_id LIMIT 1), true);
SELECT set_config('t.eq', (SELECT id::text FROM public.project_teams WHERE project_id = current_setting('t.p3')::uuid AND is_active ORDER BY id LIMIT 1), true),
       set_config('t.jose', (SELECT id::text FROM public.collaborators WHERE user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64'), true),
       set_config('t.fer', (SELECT id::text FROM public.collaborators WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8'), true),
       set_config('t.wtg1', (SELECT id::text FROM public.wind_turbines ORDER BY id LIMIT 1), true),
       set_config('t.wtg2', (SELECT id::text FROM public.wind_turbines ORDER BY id OFFSET 1 LIMIT 1), true);

-- Entrega HSE de prueba (sin disparadores: el estado y el retardo se ponen a mano)
CREATE FUNCTION pg_temp.entrega(p_code text, p_day date, p_period date, p_turbine uuid, p_late boolean, p_na boolean,
                                p_coverage text, p_valid_until date, p_asset uuid, p_collaborator uuid) RETURNS uuid
LANGUAGE sql AS $$
  INSERT INTO public.hse_submissions (id, template_id, project_id, team_id, collaborator_id, report_date, period, turbine_id, asset_id,
                                      not_applicable, coverage, valid_until, submitted_by, signer_name, captured_at,
                                      capture_elapsed_ms, capture_boot_count, is_late, status)
  SELECT gen_random_uuid(), f.id, current_setting('t.p3')::uuid, current_setting('t.eq')::uuid, p_collaborator, p_day, p_period, p_turbine,
         p_asset, p_na, p_coverage, p_valid_until, 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64', 'JOSE',
         coalesce(p_day, p_period)::timestamp AT TIME ZONE 'America/Mexico_City', 1, 1, p_late, 'ENTREGADA'
    FROM public.hse_form_templates f WHERE f.code = p_code AND f.active
  RETURNING id;
$$;
-- Contesta n preguntas del formato de la entrega (todas si n es nulo)
CREATE FUNCTION pg_temp.contesta(p_sub uuid, p_n integer) RETURNS void
LANGUAGE sql AS $$
  INSERT INTO public.hse_checklist_answers (id, submission_id, item_id, state)
  SELECT gen_random_uuid(), p_sub, i.id, 'OK'
    FROM public.hse_checklist_items i JOIN public.hse_submissions s ON s.template_id = i.template_id
   WHERE s.id = p_sub ORDER BY i.position LIMIT p_n;
$$;

SET LOCAL session_replication_role = replica;
UPDATE public.projects_backoffice SET status = 'en_ejecucion', start_date = '2031-01-01', actual_start_date = '2031-01-01',
       end_date = '2031-12-31', actual_end_date = NULL, access_method = 'Cuerdas', time_zone = 'America/Mexico_City'
 WHERE id = current_setting('t.p3')::uuid;
UPDATE public.project_teams SET mobilized_on = NULL, demobilized_on = NULL WHERE id = current_setting('t.eq')::uuid;
-- solo JOSE y FER en el proyecto durante mayo
UPDATE public.project_technicians SET is_active = false, end_date = '2030-12-31' WHERE project_id = current_setting('t.p3')::uuid;
INSERT INTO public.project_technicians (project_id, collaborator_id, team_id, is_active, start_date, end_date)
VALUES (current_setting('t.p3')::uuid, current_setting('t.jose')::uuid, current_setting('t.eq')::uuid, true, '2031-05-01', NULL),
       (current_setting('t.p3')::uuid, current_setting('t.fer')::uuid, current_setting('t.eq')::uuid, true, '2031-05-01', NULL)
ON CONFLICT (project_id, collaborator_id) DO UPDATE SET team_id = EXCLUDED.team_id, is_active = true, start_date = EXCLUDED.start_date, end_date = NULL;
INSERT INTO public.hse_assets (id, kind, code) VALUES ('aaaaaaaa-0000-5000-8000-0000000069a1', 'VEHICULO', 'PRB069'),
                                                      ('aaaaaaaa-0000-5000-8000-0000000069a2', 'EXTINTOR', 'EXT069');

-- SEG-01 (mayo): vehículo a tiempo y completo; extintor a tiempo pero incompleto; botiquín tarde; cuerda sin entregar;
-- EPP de JOSE a tiempo y completo; EPP de FER sin entregar
SELECT pg_temp.contesta(pg_temp.entrega('VEHICULO', NULL, '2031-05-01', NULL, false, false, NULL, NULL, 'aaaaaaaa-0000-5000-8000-0000000069a1', NULL), NULL);
SELECT pg_temp.contesta(pg_temp.entrega('EXTINTOR', NULL, '2031-05-01', NULL, false, false, NULL, NULL, 'aaaaaaaa-0000-5000-8000-0000000069a2', NULL), 1);
SELECT pg_temp.contesta(pg_temp.entrega('BOTIQUIN', NULL, '2031-05-01', NULL, true, false, NULL, NULL, NULL, NULL), NULL);
SELECT pg_temp.contesta(pg_temp.entrega('EPP', NULL, '2031-05-01', NULL, false, false, NULL, NULL, NULL, current_setting('t.jose')::uuid), NULL);

-- SEG-06: el 5 de mayo se trabaja la WTG1; el 6 la WTG1 y la WTG2; el 7 solo stand by; el 8 es día no laborable
INSERT INTO public.daily_reports (id, project_id, team_id, report_date, flow, status, planned_minutes, technician_count,
                                  is_non_working_day, opened_by, opened_at)
SELECT ('aaaaaaaa-0000-5000-8000-00000000690' || n)::uuid, current_setting('t.p3')::uuid, current_setting('t.eq')::uuid,
       ('2031-05-0' || (4 + n))::date, 'REPARACION_PALAS', 'CLOSED', 562, 2, n = 4, current_setting('t.jose')::uuid, now()
  FROM generate_series(1, 4) n;
INSERT INTO public.daily_report_segments (report_id, seq, pdf_row, kind, turbine_id, started_at, ended_at, minutes, bucket)
VALUES ('aaaaaaaa-0000-5000-8000-000000006901', 1, 1, 'TRABAJO', current_setting('t.wtg1')::uuid, '2031-05-05 15:00+00', '2031-05-05 17:00+00', 120, 'ORDINARIA'),
       ('aaaaaaaa-0000-5000-8000-000000006902', 1, 1, 'TRABAJO', current_setting('t.wtg1')::uuid, '2031-05-06 15:00+00', '2031-05-06 17:00+00', 120, 'ORDINARIA'),
       ('aaaaaaaa-0000-5000-8000-000000006902', 2, 2, 'TRABAJO', current_setting('t.wtg2')::uuid, '2031-05-06 17:00+00', '2031-05-06 19:00+00', 120, 'ORDINARIA'),
       ('aaaaaaaa-0000-5000-8000-000000006903', 1, 1, 'STANDBY', NULL, '2031-05-07 15:00+00', '2031-05-07 23:00+00', 480, 'ORDINARIA'),
       ('aaaaaaaa-0000-5000-8000-000000006904', 1, 1, 'TRABAJO', current_setting('t.wtg1')::uuid, '2031-05-08 15:00+00', '2031-05-08 17:00+00', 120, 'STANDBY_FUERA_JORNADA');
-- día 5: signos a tiempo, plática tarde, PT semanal, JSA, LOTO y cabecera de la WTG1
SELECT pg_temp.entrega('SIGNOS_VITALES', '2031-05-05', NULL, NULL, false, false, NULL, NULL, NULL, NULL),
       pg_temp.entrega('PLATICA', '2031-05-05', NULL, NULL, true, false, NULL, NULL, NULL, NULL),
       pg_temp.entrega('PT', '2031-05-05', NULL, NULL, false, false, 'SEMANAL', '2031-05-11', NULL, NULL),
       pg_temp.entrega('JSA_AST', '2031-05-05', NULL, NULL, false, false, NULL, NULL, NULL, NULL),
       pg_temp.entrega('LOTO', '2031-05-05', NULL, current_setting('t.wtg1')::uuid, false, false, NULL, NULL, NULL, NULL),
       pg_temp.entrega('CABECERA', '2031-05-05', NULL, current_setting('t.wtg1')::uuid, false, false, NULL, NULL, NULL, NULL);
-- día 6: signos y plática a tiempo, PT cubierto por el semanal, sin JSA, LOTO de la WTG1, LOTO «no aplica» en la WTG2,
-- cabecera de la WTG1 y sin cabecera de la WTG2
SELECT pg_temp.entrega('SIGNOS_VITALES', '2031-05-06', NULL, NULL, false, false, NULL, NULL, NULL, NULL),
       pg_temp.entrega('PLATICA', '2031-05-06', NULL, NULL, false, false, NULL, NULL, NULL, NULL),
       pg_temp.entrega('LOTO', '2031-05-06', NULL, current_setting('t.wtg1')::uuid, false, false, NULL, NULL, NULL, NULL),
       pg_temp.entrega('LOTO', '2031-05-06', NULL, current_setting('t.wtg2')::uuid, false, true, NULL, NULL, NULL, NULL),
       pg_temp.entrega('CABECERA', '2031-05-06', NULL, current_setting('t.wtg1')::uuid, false, false, NULL, NULL, NULL, NULL);
SET LOCAL session_replication_role = origin;

-- T1 SEG-01 sin artículos asignados: 4 checklists del equipo (uno de cada tipo) + 2 EPP; cuentan el vehículo y el EPP de JOSE --
DO $$ BEGIN
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('SEG-01', '2031-05-01')
           WHERE project_id = current_setting('t.p3')::uuid) = '2/6',
         'T1 SEG-01 sin artículos asignados: 2 de 6 (el incompleto y el tardío no cuentan)';
END $$;

-- T2 SEG-01 con artículos asignados: el vehículo y el extintor del equipo + 2 EPP ------------------------------------------
INSERT INTO public.hse_team_assets (id, team_id, asset_id, valid_from)
VALUES (gen_random_uuid(), current_setting('t.eq')::uuid, 'aaaaaaaa-0000-5000-8000-0000000069a1', '2031-01-01'),
       (gen_random_uuid(), current_setting('t.eq')::uuid, 'aaaaaaaa-0000-5000-8000-0000000069a2', '2031-01-01');
DO $$ BEGIN
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('SEG-01', '2031-05-01')
           WHERE project_id = current_setting('t.p3')::uuid) = '2/4',
         'T2 SEG-01 con artículos asignados: 2 de 4';
END $$;

-- T3 SEG-06: día 5 cuenta 5 de 6 (plática tarde); día 6 cuenta 5 de 7 (LOTO «no aplica» fuera; PT cubierto por el semanal;
-- sin JSA ni cabecera de la WTG2); el día solo de stand by y el no laborable no cuentan --------------------------------------
DO $$ BEGIN
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('SEG-06', '2031-05-01')
           WHERE project_id = current_setting('t.p3')::uuid) = '10/13',
         'T3 SEG-06 debían ser 10 evidencias a tiempo de 13 esperadas';
END $$;

-- T4 los 21 indicadores: ya no queda ninguno calculado sin función (solo SEG-08 y los manuales) -----------------------------
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT round(value, 2) FROM public.kpi_month_results('2031-05-01') WHERE kpi_code = 'SEG-06') = 76.92,
         'T4 SEG-06 10 ÷ 13 = 76.92 %';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de kpi_04 (checklists y evidencias) pasaron' AS resultado;

ROLLBACK;
