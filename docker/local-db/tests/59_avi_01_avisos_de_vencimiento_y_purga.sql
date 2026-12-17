-- Pruebas de supabase/proposals/avi_01_avisos_de_vencimiento_y_purga.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/avi_01_avisos_de_vencimiento_y_purga.sql; sed '' docker/local-db/tests/59_avi_01_avisos_de_vencimiento_y_purga.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/59_avi_01_avisos_de_vencimiento_y_purga.sql
-- KEVIN cambia de rol (lo asigna el Master Dev) · JOSE = técnico con cuenta

BEGIN;

CREATE FUNCTION pg_temp.como_kevin(p_rol text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', '{"sub":"0c1c7b06-22c7-4140-bf16-24e2837ceca5","email":"enrique.hernandez@bo.vindgroup.com.mx","role":"authenticated"}', true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', p_rol);
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', '', true);
END $$;
CREATE FUNCTION pg_temp.avisos(p_user uuid, p_title_like text) RETURNS bigint LANGUAGE sql AS $$
  SELECT count(*) FROM public.notifications WHERE user_id = p_user AND kind = 'sistema' AND title LIKE p_title_like;
$$;

-- Datos de prueba (y se limpia la bitácora de avisos para empezar de cero)
DELETE FROM private.alert_log;
SELECT pg_temp.como_kevin('gestor_doc');
INSERT INTO public.courses (code, name) VALUES ('curso_prb_059', 'Curso de prueba 059');
INSERT INTO public.collaborator_trainings (collaborator_id, course_code, completed_on, expires_on)
VALUES ('2db846e5-9b47-4b67-9db7-6fdd2ad13715', 'curso_prb_059', current_date - 300, current_date + 10);
INSERT INTO public.vehicles (license_plate, year) VALUES ('PRB-059', 2024);
INSERT INTO public.vehicle_insurance_policies (vehicle_id, insurer_company_id, policy_number, starts_on, expires_on)
SELECT v.id, (SELECT id FROM public.companies ORDER BY id LIMIT 1), 'POL-059', current_date - 360, current_date + 5
  FROM public.vehicles v WHERE v.license_plate = 'PRB-059';
INSERT INTO public.planning_versions (project_id, version_no, snapshot, created_by, created_at)
SELECT (SELECT id FROM public.projects_backoffice ORDER BY id LIMIT 1), 9001, '{}'::jsonb, '00000000-0000-4000-8000-00000000d001', now() - interval '4 months';
INSERT INTO public.planning_versions (project_id, version_no, snapshot, created_by, created_at)
SELECT (SELECT id FROM public.projects_backoffice ORDER BY id LIMIT 1), 9002, '{}'::jsonb, '00000000-0000-4000-8000-00000000d001', now() - interval '1 month';

-- T1 constancia por vencer: RH, Gestor documental (KEVIN) y la persona (JOSE); una sola vez ---------------------------------
DO $$
DECLARE res jsonb;
BEGIN
  res := private.run_daily_alerts();
  ASSERT (res ->> 'cursos')::int >= 1, format('T1 no avisó la constancia por vencer: %s', res);
  ASSERT pg_temp.avisos('c0738b61-0f7f-45a7-b57f-d643bfa2fd64', 'Constancia por vencer:%') = 1, 'T1 la persona no recibió el aviso';
  ASSERT pg_temp.avisos('02943747-e646-4f85-9513-79b789b53c7b', 'Constancia por vencer:%') >= 1, 'T1 el Gestor documental no recibió el aviso';
  -- T2 póliza por vencer: el Gestor documental
  ASSERT pg_temp.avisos('02943747-e646-4f85-9513-79b789b53c7b', 'Póliza por vencer: PRB-059') = 1, 'T2 no avisó la póliza por vencer';
  -- T5 purga: la versión de 4 meses se borra; la de 1 mes se queda (retención de 3 meses)
  ASSERT NOT EXISTS (SELECT 1 FROM public.planning_versions WHERE version_no = 9001), 'T5 no se borró la versión vieja';
  ASSERT EXISTS (SELECT 1 FROM public.planning_versions WHERE version_no = 9002), 'T5 se borró una versión reciente';
END $$;

-- T3 el mismo día no se repite nada; a los 7 días la póliza (no atendida) se repite y la constancia no -------------------
DO $$ BEGIN
  PERFORM private.run_daily_alerts();
  ASSERT pg_temp.avisos('c0738b61-0f7f-45a7-b57f-d643bfa2fd64', 'Constancia por vencer:%') = 1, 'T3 se repitió el aviso de la constancia';
  ASSERT pg_temp.avisos('02943747-e646-4f85-9513-79b789b53c7b', 'Póliza por vencer: PRB-059') = 1, 'T3 se repitió la póliza el mismo día';
  UPDATE private.alert_log SET last_sent_on = current_date - 7;
  PERFORM private.run_daily_alerts();
  ASSERT pg_temp.avisos('02943747-e646-4f85-9513-79b789b53c7b', 'Póliza por vencer: PRB-059') = 2, 'T3 la póliza no atendida no se repitió';
  ASSERT pg_temp.avisos('c0738b61-0f7f-45a7-b57f-d643bfa2fd64', 'Constancia por vencer:%') = 1, 'T3 la constancia se avisó dos veces';
  ASSERT (SELECT sent_count FROM private.alert_log WHERE alert_code = 'poliza') = 2, 'T3 la bitácora no contó la repetición';
END $$;

-- T4 con la póliza nueva ya no avisa; el equipo de HSE por caducar avisa a HSE -----------------------------------------------
INSERT INTO public.vehicle_insurance_policies (vehicle_id, insurer_company_id, policy_number, starts_on, expires_on)
SELECT v.id, (SELECT id FROM public.companies ORDER BY id LIMIT 1), 'POL-059-B', current_date, current_date + 365
  FROM public.vehicles v WHERE v.license_plate = 'PRB-059';
SELECT pg_temp.como_kevin('hse');
INSERT INTO public.equipment (equipment_type_code, internal_code, expires_on) VALUES ('extintor_pqs', 'VND-PRB-059', current_date + 3);
DO $$
DECLARE res jsonb;
BEGIN
  UPDATE private.alert_log SET last_sent_on = current_date - 7;
  res := private.run_daily_alerts();
  ASSERT (res ->> 'polizas')::int = 0, format('T4 avisó una póliza ya renovada: %s', res);
  ASSERT pg_temp.avisos('02943747-e646-4f85-9513-79b789b53c7b', 'Caducidad próxima: VND-PRB-059') = 1, 'T4 HSE no recibió el aviso de caducidad';
END $$;

-- T6 una cuenta de la app no puede correr la revisión -------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN PERFORM private.run_daily_alerts(); ASSERT false, 'T6 una cuenta de la app corrió la revisión diaria';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de avi_01 (avisos de vencimiento y purga) pasaron' AS resultado;

ROLLBACK;
