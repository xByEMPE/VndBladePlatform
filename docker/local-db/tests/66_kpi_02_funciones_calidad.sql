-- Pruebas de supabase/proposals/kpi_02_funciones_calidad.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/kpi_02_funciones_calidad.sql; sed '' docker/local-db/tests/66_kpi_02_funciones_calidad.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/66_kpi_02_funciones_calidad.sql
-- Mes de prueba: marzo de 2031 (sin datos reales). Los datos de prueba se cargan sin disparadores (session_replication_role)
-- para no depender de los flujos de NC, informes y app; las funciones se leen como TI (quality:read) y como técnico.

BEGIN;

-- Escenario: P3 tiene equipo (reporte diario); P1 y P2 son de clientes distintos
SELECT set_config('t.p3', (SELECT t.project_id::text FROM public.project_teams t WHERE t.is_active ORDER BY t.project_id LIMIT 1), true);
SELECT set_config('t.eq', (SELECT id::text FROM public.project_teams WHERE project_id = current_setting('t.p3')::uuid AND is_active ORDER BY id LIMIT 1), true),
       set_config('t.p1', (SELECT id::text FROM public.projects_backoffice WHERE id <> current_setting('t.p3')::uuid ORDER BY id LIMIT 1), true),
       set_config('t.p2', (SELECT id::text FROM public.projects_backoffice WHERE id <> current_setting('t.p3')::uuid ORDER BY id OFFSET 1 LIMIT 1), true),
       set_config('t.c1', (SELECT id::text FROM public.companies ORDER BY id LIMIT 1), true),
       set_config('t.c2', (SELECT id::text FROM public.companies ORDER BY id OFFSET 1 LIMIT 1), true),
       set_config('t.jose', (SELECT id::text FROM public.collaborators WHERE user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64'), true),
       set_config('t.dev', '00000000-0000-4000-8000-00000000d001', true);

SET LOCAL session_replication_role = replica;
UPDATE public.projects_backoffice SET status = 'finalizado', start_date = '2031-01-01', actual_start_date = '2031-01-01',
       end_date = '2031-03-20', actual_end_date = '2031-03-15', client_id = current_setting('t.c1')::uuid
 WHERE id = current_setting('t.p1')::uuid;
UPDATE public.projects_backoffice SET status = 'finalizado', start_date = '2031-01-01', actual_start_date = '2031-01-01',
       end_date = '2031-03-10', actual_end_date = '2031-03-12', client_id = current_setting('t.c2')::uuid
 WHERE id = current_setting('t.p2')::uuid;
UPDATE public.projects_backoffice SET status = 'en_ejecucion', start_date = '2031-02-01', actual_start_date = '2031-02-01',
       end_date = '2031-06-30', actual_end_date = NULL, time_zone = 'America/Mexico_City'
 WHERE id = current_setting('t.p3')::uuid;

-- NC de retrabajo en P3 y NC de Calidad en P1 con dos acciones (una en plazo y otra tarde)
INSERT INTO public.nonconformities (id, area, folio, origin_code, project_id, description, detected_on, reported_by)
VALUES ('aaaaaaaa-0000-5000-8000-0000000066e1', 'calidad', 'NC-CAL-2031-901', 'retrabajo', current_setting('t.p3')::uuid, 'Retrabajo de prueba', '2031-03-05', current_setting('t.dev')::uuid),
       ('aaaaaaaa-0000-5000-8000-0000000066e2', 'calidad', 'NC-CAL-2031-902', 'interna', current_setting('t.p1')::uuid, 'NC de prueba', '2031-03-01', current_setting('t.dev')::uuid);
INSERT INTO public.corrective_actions (id, nonconformity_id, description, responsible_id, due_on, completed_on)
VALUES (gen_random_uuid(), 'aaaaaaaa-0000-5000-8000-0000000066e2', 'Acción en plazo', current_setting('t.dev')::uuid, '2031-03-10', '2031-03-09'),
       (gen_random_uuid(), 'aaaaaaaa-0000-5000-8000-0000000066e2', 'Acción tarde', current_setting('t.dev')::uuid, '2031-03-15', '2031-03-20');
-- Calificaciones y queja de P1
INSERT INTO public.service_ratings (id, project_id, score, rated_on) VALUES (gen_random_uuid(), current_setting('t.p1')::uuid, 5, '2031-03-10'),
                                                                            (gen_random_uuid(), current_setting('t.p1')::uuid, 3, '2031-03-11');
INSERT INTO public.customer_complaints (id, company_id, project_id, received_on, description)
VALUES (gen_random_uuid(), current_setting('t.c1')::uuid, current_setting('t.p1')::uuid, '2031-03-07', 'Queja de prueba');
-- Informes de P3: R1 aceptado a la primera y a tiempo; R2 observado, aceptado en la versión 2 y tarde
INSERT INTO public.service_reports (id, project_id, report_type, folio, due_on)
VALUES ('aaaaaaaa-0000-5000-8000-0000000066f1', current_setting('t.p3')::uuid, 'inspeccion', 'INF-PRB-901', '2031-03-20'),
       ('aaaaaaaa-0000-5000-8000-0000000066f2', current_setting('t.p3')::uuid, 'inspeccion', 'INF-PRB-902', '2031-03-25');
INSERT INTO public.service_report_versions (report_id, version_no, status, created_by, created_at, released_by, released_at)
VALUES ('aaaaaaaa-0000-5000-8000-0000000066f1', 1, 'ACEPTADO', current_setting('t.dev')::uuid, '2031-03-15 16:00+00', current_setting('t.dev')::uuid, '2031-03-18 18:00+00'),
       ('aaaaaaaa-0000-5000-8000-0000000066f2', 1, 'RECHAZADO', current_setting('t.dev')::uuid, '2031-03-20 16:00+00', NULL, NULL),
       ('aaaaaaaa-0000-5000-8000-0000000066f2', 2, 'ACEPTADO', current_setting('t.dev')::uuid, '2031-03-26 16:00+00', current_setting('t.dev')::uuid, '2031-03-28 18:00+00');
INSERT INTO public.service_report_observations (id, report_id, version_no, comment, raised_by, raised_at)
VALUES (gen_random_uuid(), 'aaaaaaaa-0000-5000-8000-0000000066f2', 1, 'Faltan fotos', current_setting('t.dev')::uuid, '2031-03-22 18:00+00');
-- Reporte diario firmado de P3: 120 min de trabajo con retrabajo, 60 sin retrabajo y 30 de traslado; 2 técnicos
INSERT INTO public.daily_reports (id, project_id, team_id, report_date, flow, status, planned_minutes, technician_count,
                                  is_non_working_day, opened_by, opened_at)
VALUES ('aaaaaaaa-0000-5000-8000-0000000066d1', current_setting('t.p3')::uuid, current_setting('t.eq')::uuid, '2031-03-03',
        'REPARACION_PALAS', 'CLOSED', 562, 2, false, current_setting('t.jose')::uuid, '2031-03-03 14:00+00');
INSERT INTO public.daily_report_segments (report_id, seq, pdf_row, kind, started_at, ended_at, minutes, bucket, is_rework)
VALUES ('aaaaaaaa-0000-5000-8000-0000000066d1', 1, 1, 'TRASLADO', '2031-03-03 14:00+00', '2031-03-03 14:30+00', 30, 'ORDINARIA', false),
       ('aaaaaaaa-0000-5000-8000-0000000066d1', 2, 2, 'TRABAJO', '2031-03-03 14:30+00', '2031-03-03 16:30+00', 120, 'ORDINARIA', true),
       ('aaaaaaaa-0000-5000-8000-0000000066d1', 3, 3, 'TRABAJO', '2031-03-03 16:30+00', '2031-03-03 17:30+00', 60, 'ORDINARIA', false);
INSERT INTO public.report_signatures VALUES ('aaaaaaaa-0000-5000-8000-0000000066d1', 'ENCARGADO_PARQUE', 'Encargado', repeat('b', 64),
                                             'signatures/x/y.png', '2031-03-03 23:00+00', 0);
-- Captura manual de CAL-02 (85 %)
INSERT INTO public.kpi_monthly_snapshots (kpi_code, period_month, numerator, denominator, multiplier, target, warning_threshold, computed_at)
VALUES ('CAL-02', '2031-03-01', 17, 20, 100, 100, 85, now());
SET LOCAL session_replication_role = origin;

-- T1 hechos por indicador (solo de los proyectos de prueba) --------------------------------------------------------------
DO $$
DECLARE m date := '2031-03-01'; p1 uuid := current_setting('t.p1')::uuid; p2 uuid := current_setting('t.p2')::uuid; p3 uuid := current_setting('t.p3')::uuid;
BEGIN
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('CAL-01', m) WHERE project_id = p1) = '1/1', 'T1 CAL-01 P1 terminó a tiempo';
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('CAL-01', m) WHERE project_id = p2) = '0/1', 'T1 CAL-01 P2 terminó tarde';
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('CAL-03', m) WHERE project_id = p3) = '1/1', 'T1 CAL-03 P3 tuvo retrabajo';
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('CAL-03', m) WHERE project_id IN (p1, p2)) = '0/2',
         'T1 CAL-03 P1 y P2 estuvieron activos sin retrabajo';
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('CAL-04', m) WHERE project_id = p1) = '8/2', 'T1 CAL-04 calificaciones de P1';
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('CAL-05', m) WHERE project_id = p3) = '1/2', 'T1 CAL-05 un informe a tiempo de dos';
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('CAL-06', m) WHERE project_id = p1) = '1/2', 'T1 CAL-06 una acción en plazo de dos';
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('CAL-07', m) WHERE project_id = p1) = '1/1', 'T1 CAL-07 una queja en un servicio activo';
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('CAL-08', m) WHERE project_id = p3) = '240/360',
         'T1 CAL-08 minutos-hombre de retrabajo (120 × 2) contra trabajo (180 × 2); el traslado no cuenta';
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('CAL-09', m) WHERE project_id = p3) = '1/2', 'T1 CAL-09 uno aceptado a la primera de dos';
  ASSERT NOT EXISTS (SELECT 1 FROM private.kpi_facts('CAL-02', m)), 'T1 CAL-02 es de captura manual: no se calcula';
END $$;

-- T2 TI (quality:read) lee el valor con desglose y los 21 indicadores del mes -------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE m date := '2031-03-01';
BEGIN
  ASSERT (SELECT numerator || '/' || denominator FROM public.kpi_value('CAL-01', m)
           WHERE company_id IS NULL AND wind_farm_id IS NULL AND service_id IS NULL) = '1/2', 'T2 CAL-01 total del mes';
  ASSERT (SELECT numerator || '/' || denominator FROM public.kpi_value('CAL-01', m) WHERE company_id = current_setting('t.c1')::uuid) = '1/1',
         'T2 CAL-01 desglose del cliente 1';
  ASSERT (SELECT numerator || '/' || denominator FROM public.kpi_value('CAL-01', m) WHERE company_id = current_setting('t.c2')::uuid) = '0/1',
         'T2 CAL-01 desglose del cliente 2';
  ASSERT (SELECT count(*) FROM public.kpi_value('CAL-01', m) WHERE company_id IS NULL AND wind_farm_id IS NULL AND service_id IS NULL) = 1,
         'T2 hay más de un renglón de total';
  ASSERT (SELECT count(*) FROM public.kpi_month_results(m)) = 21, 'T2 deben salir los 21 indicadores';
  ASSERT (SELECT value = 50 AND status = 'FUERA_DE_META' AND source = 'calculado' FROM public.kpi_month_results(m) WHERE kpi_code = 'CAL-01'),
         'T2 CAL-01 50 % debe estar fuera de meta';
  ASSERT (SELECT value = 85 AND status = 'EN_ATENCION' AND source = 'captura' FROM public.kpi_month_results(m) WHERE kpi_code = 'CAL-02'),
         'T2 CAL-02 debe salir de la captura manual (85 %, en atención)';
  ASSERT (SELECT value IS NULL AND status = 'SIN_DATOS' AND source = 'sin_captura' FROM public.kpi_month_results(m) WHERE kpi_code = 'CAL-10'),
         'T2 CAL-10 sin captura debe decir sin datos';
  ASSERT (SELECT denominator = 0 AND status = 'SIN_DATOS' FROM public.kpi_month_results(m) WHERE kpi_code = 'SEG-08'),
         'T2 SEG-08 sin matriz debe decir sin datos';
  BEGIN
    PERFORM * FROM public.kpi_value('CAL-01', '2031-03-15');
    ASSERT false, 'T2 aceptó un mes que no es primer día';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END $$;
RESET ROLE;

-- T3 un técnico no lee indicadores ----------------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN
    PERFORM * FROM public.kpi_month_results('2031-03-01');
    ASSERT false, 'T3 un técnico leyó los indicadores';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    PERFORM * FROM private.kpi_facts('CAL-01', '2031-03-01');
    ASSERT false, 'T3 un técnico llamó la función interna';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de kpi_02 (funciones de Calidad) pasaron' AS resultado;

ROLLBACK;
