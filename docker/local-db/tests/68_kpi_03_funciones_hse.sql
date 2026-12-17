-- Pruebas de supabase/proposals/kpi_03_funciones_hse.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/kpi_03_funciones_hse.sql; sed '' docker/local-db/tests/68_kpi_03_funciones_hse.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/68_kpi_03_funciones_hse.sql
-- Mes de prueba: abril de 2031 (sin datos reales). Datos de prueba sin disparadores (session_replication_role); se lee como TI.

BEGIN;

SELECT set_config('t.p3', (SELECT t.project_id::text FROM public.project_teams t WHERE t.is_active ORDER BY t.project_id LIMIT 1), true);
SELECT set_config('t.eq', (SELECT id::text FROM public.project_teams WHERE project_id = current_setting('t.p3')::uuid AND is_active ORDER BY id LIMIT 1), true),
       set_config('t.p1', (SELECT id::text FROM public.projects_backoffice WHERE id <> current_setting('t.p3')::uuid ORDER BY id LIMIT 1), true),
       set_config('t.jose', (SELECT id::text FROM public.collaborators WHERE user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64'), true),
       set_config('t.fer', (SELECT id::text FROM public.collaborators WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8'), true),
       set_config('t.x', (SELECT id::text FROM public.collaborators WHERE is_active AND user_id IS NULL ORDER BY id LIMIT 1), true),
       set_config('t.dev', '00000000-0000-4000-8000-00000000d001', true);

SET LOCAL session_replication_role = replica;
UPDATE public.projects_backoffice SET time_zone = 'America/Mexico_City' WHERE id IN (current_setting('t.p1')::uuid, current_setting('t.p3')::uuid);

-- SEG-02, SEG-07 y SEG-10: tres NC de HSE en P1
INSERT INTO public.nonconformities (id, area, folio, origin_code, project_id, description, detected_on, reported_by, response_due_on,
                                    evidence_sent_at, client_validated_on)
VALUES ('aaaaaaaa-0000-5000-8000-0000000068e1', 'hse', 'NC-HSE-2031-901', 'inspeccion_hse', current_setting('t.p1')::uuid, 'A tiempo', '2031-04-01',
        current_setting('t.dev')::uuid, '2031-04-10', '2031-04-09 18:00+00', '2031-04-19'),
       ('aaaaaaaa-0000-5000-8000-0000000068e2', 'hse', 'NC-HSE-2031-902', 'inspeccion_hse', current_setting('t.p1')::uuid, 'Tarde', '2031-04-01',
        current_setting('t.dev')::uuid, '2031-04-15', '2031-04-16 18:00+00', '2031-04-21'),
       ('aaaaaaaa-0000-5000-8000-0000000068e3', 'hse', 'NC-HSE-2031-903', 'inspeccion_hse', current_setting('t.p1')::uuid, 'Sin evidencias', '2031-04-01',
        current_setting('t.dev')::uuid, '2031-04-20', NULL, NULL);
INSERT INTO public.corrective_actions (id, nonconformity_id, description, responsible_id, due_on, completed_on)
VALUES (gen_random_uuid(), 'aaaaaaaa-0000-5000-8000-0000000068e1', 'Acción HSE', current_setting('t.dev')::uuid, '2031-04-12', '2031-04-11');

-- SEG-03: un accidente en P3, un near miss y uno de oficina (no cuentan); 10 h × 2 técnicos firmadas = 20 h-hombre
INSERT INTO public.safety_incidents (id, folio, kind, occurred_at, project_id, description)
VALUES (gen_random_uuid(), 'INC-PRB-1', 'accidente', '2031-04-05 18:00+00', current_setting('t.p3')::uuid, 'Accidente de prueba'),
       (gen_random_uuid(), 'INC-PRB-2', 'near_miss', '2031-04-06 18:00+00', current_setting('t.p3')::uuid, 'Casi accidente'),
       (gen_random_uuid(), 'INC-PRB-3', 'incidente', '2031-04-07 18:00+00', NULL, 'En oficina');
INSERT INTO public.daily_reports (id, project_id, team_id, report_date, flow, status, planned_minutes, technician_count,
                                  is_non_working_day, opened_by, opened_at)
VALUES ('aaaaaaaa-0000-5000-8000-0000000068d1', current_setting('t.p3')::uuid, current_setting('t.eq')::uuid, '2031-04-02',
        'REPARACION_PALAS', 'CLOSED', 562, 2, false, current_setting('t.jose')::uuid, '2031-04-02 14:00+00');
INSERT INTO public.daily_report_time_totals VALUES ('aaaaaaaa-0000-5000-8000-0000000068d1', 562, 60, 480, 60, 0, 0, 60, 600,
        '2031-04-02 14:00+00', '2031-04-02 23:22+00', '2031-04-03 01:00+00');
INSERT INTO public.report_signatures VALUES ('aaaaaaaa-0000-5000-8000-0000000068d1', 'ENCARGADO_PARQUE', 'Encargado', repeat('b', 64),
                                             'signatures/x/y.png', '2031-04-03 01:00+00', 0);

-- SEG-04 y SEG-05: JOSE (enviado 8-abr, límite 10-abr, arranca 21-abr) y FER (enviado el mismo día del límite, arranca 15-abr);
-- reemplazo de FER por X pedido el 1-abr (X arranca 15-abr). El 14-abr es día no laborable del proyecto.
INSERT INTO public.project_technicians (project_id, collaborator_id, team_id, is_active, start_date, access_status, access_requested_at,
                                        access_docs_complete_at_request, client_docs_due_on)
VALUES (current_setting('t.p3')::uuid, current_setting('t.jose')::uuid, current_setting('t.eq')::uuid, true, '2031-04-21', 'ENVIADO_CLIENTE',
        '2031-04-08 18:00+00', true, '2031-04-10'),
       (current_setting('t.p3')::uuid, current_setting('t.fer')::uuid, current_setting('t.eq')::uuid, true, '2031-04-15', 'ENVIADO_CLIENTE',
        '2031-04-10 18:00+00', true, '2031-04-10'),
       (current_setting('t.p3')::uuid, current_setting('t.x')::uuid, current_setting('t.eq')::uuid, true, '2031-04-15', NULL, NULL, NULL, NULL)
ON CONFLICT (project_id, collaborator_id) DO UPDATE SET team_id = EXCLUDED.team_id, is_active = true, start_date = EXCLUDED.start_date,
  access_status = EXCLUDED.access_status, access_requested_at = EXCLUDED.access_requested_at,
  access_docs_complete_at_request = EXCLUDED.access_docs_complete_at_request, client_docs_due_on = EXCLUDED.client_docs_due_on;
INSERT INTO public.project_non_working_days (project_id, non_working_on, reason) VALUES (current_setting('t.p3')::uuid, '2031-04-14', 'Prueba');
INSERT INTO public.personnel_replacements (id, project_id, replaced_collaborator_id, replacement_collaborator_id, requested_by, requested_at,
                                           docs_complete_at_request, status)
VALUES (gen_random_uuid(), current_setting('t.p3')::uuid, current_setting('t.fer')::uuid, current_setting('t.x')::uuid,
        current_setting('t.dev')::uuid, '2031-04-01 18:00+00', true, 'SOLICITADO');

-- SEG-09: extintor conforme (asignado a P1), botiquín incompleto, extintor vencido y una eslinga (no es de emergencia)
INSERT INTO public.equipment (id, equipment_type_code, internal_code, expires_on)
VALUES ('aaaaaaaa-0000-5000-8000-0000000068b1', 'extintor_pqs', 'EXT-PRB-1', '2031-12-31'),
       ('aaaaaaaa-0000-5000-8000-0000000068b2', 'botiquin', 'BOT-PRB-1', '2031-12-31'),
       ('aaaaaaaa-0000-5000-8000-0000000068b3', 'extintor_co2', 'EXT-PRB-2', '2031-03-31'),
       ('aaaaaaaa-0000-5000-8000-0000000068b4', 'eslinga', 'ESL-PRB-1', NULL);
INSERT INTO public.equipment_assignments (id, equipment_id, project_id, assigned_on)
VALUES (gen_random_uuid(), 'aaaaaaaa-0000-5000-8000-0000000068b1', current_setting('t.p1')::uuid, '2031-01-01');
INSERT INTO public.equipment_checks (id, equipment_id, kind, performed_on, result)
VALUES (gen_random_uuid(), 'aaaaaaaa-0000-5000-8000-0000000068b1', 'revision', '2031-04-03', 'operable'),
       (gen_random_uuid(), 'aaaaaaaa-0000-5000-8000-0000000068b2', 'revision', '2031-04-04', 'incompleto'),
       (gen_random_uuid(), 'aaaaaaaa-0000-5000-8000-0000000068b3', 'revision', '2031-04-05', 'operable'),
       (gen_random_uuid(), 'aaaaaaaa-0000-5000-8000-0000000068b4', 'revision', '2031-04-05', 'operable');
SET LOCAL session_replication_role = origin;

-- T1 hechos por indicador (solo de los datos de prueba) --------------------------------------------------------------------
DO $$
DECLARE m date := '2031-04-01'; p1 uuid := current_setting('t.p1')::uuid; p3 uuid := current_setting('t.p3')::uuid;
BEGIN
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('SEG-02', m) WHERE project_id = p1) = '1/3',
         'T1 SEG-02 una NC atendida a tiempo de tres';
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('SEG-03', m) WHERE project_id = p3) = '1/20.0000000000000000',
         'T1 SEG-03 un accidente (sin near miss ni oficina) contra 20 h-hombre';
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('SEG-04', m) WHERE project_id = p3) = '1/2',
         'T1 SEG-04 el envío del mismo día no cuenta en tiempo';
  ASSERT private.kpi_business_days(p3, '2031-04-08', '2031-04-21') = 8, 'T1 días hábiles del 8 al 20 de abril sin el día no laborable';
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('SEG-05', m) WHERE project_id = p3) = '2/3',
         'T1 SEG-05 dos solicitudes con anticipación (acceso de JOSE y reemplazo) de tres';
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('SEG-07', m) WHERE project_id = p1) = '1/1',
         'T1 SEG-07 la acción de HSE se cerró en plazo';
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('SEG-09', m)) = '1/3',
         'T1 SEG-09 un equipo conforme de tres de emergencia (la eslinga no cuenta)';
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('SEG-09', m) WHERE project_id = p1) = '1/1',
         'T1 SEG-09 el extintor asignado cuenta para su proyecto';
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('SEG-10', m) WHERE project_id = p1) = '15/2',
         'T1 SEG-10 10 + 5 días de validación del cliente en dos NC';
END $$;

-- T2 con el parámetro P-02 en 1, el mismo día cuenta en tiempo --------------------------------------------------------------
UPDATE public.business_parameters SET value = 1 WHERE code = 'access_docs_same_day_on_time';
DO $$ BEGIN
  ASSERT (SELECT sum(numerator) || '/' || sum(denominator) FROM private.kpi_facts('SEG-04', '2031-04-01') WHERE project_id = current_setting('t.p3')::uuid) = '2/2',
         'T2 SEG-04 con el parámetro en 1 el mismo día no contó en tiempo';
END $$;

-- T3 TI lee los resultados del mes ------------------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT value = 10000 AND status = 'FUERA_DE_META' FROM public.kpi_month_results('2031-04-01') WHERE kpi_code = 'SEG-03'),
         'T3 SEG-03 TRIR = 1 × 200,000 ÷ 20 = 10,000 y fuera de meta';
  ASSERT (SELECT value = 7.5 AND status = 'CUMPLE' FROM public.kpi_month_results('2031-04-01') WHERE kpi_code = 'SEG-10'),
         'T3 SEG-10 7.5 días cumple la meta de 10';
  ASSERT (SELECT status = 'SIN_DATOS' FROM public.kpi_month_results('2031-04-01') WHERE kpi_code = 'SEG-08'),
         'T3 SEG-08 (espera la matriz) dice sin datos';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de kpi_03 (funciones de HSE) pasaron' AS resultado;

ROLLBACK;
