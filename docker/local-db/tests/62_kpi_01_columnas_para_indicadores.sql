-- Pruebas de supabase/proposals/kpi_01_columnas_para_indicadores.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/kpi_01_columnas_para_indicadores.sql; sed '' docker/local-db/tests/62_kpi_01_columnas_para_indicadores.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/62_kpi_01_columnas_para_indicadores.sql
-- KEVIN = supervisor (projects:write) y luego Gestor documental (documents:write), cambiado por el Master Dev (ENRIQUE).

BEGIN;

-- T1 columnas, valores por omisión y parámetro -----------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT column_default = 'false' AND is_nullable = 'NO' FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = 'daily_report_segments' AND column_name = 'is_rework'),
         'T1 is_rework debe ser no nulo y falso por omisión (la app vieja no lo manda)';
  ASSERT NOT EXISTS (SELECT 1 FROM public.project_technicians WHERE is_assigned_driver OR client_docs_due_on IS NOT NULL),
         'T1 las asignaciones existentes debían quedar sin conductor ni fecha límite';
  ASSERT NOT EXISTS (SELECT 1 FROM public.projects_backoffice WHERE requires_lockout OR involves_loads OR has_branded_elevator),
         'T1 los proyectos existentes debían quedar sin condiciones';
  ASSERT (SELECT value = 0 AND area = 'HSE' FROM public.business_parameters WHERE code = 'access_docs_same_day_on_time'),
         'T1 el parámetro de SEG-04 debe empezar en 0 (el mismo día no cuenta) y ser de HSE';
END $$;

-- Escenario: una asignación que KEVIN (supervisor) ve, y un colaborador activo que no está en ese proyecto
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT set_config('t.proy', (SELECT project_id::text FROM public.project_technicians ORDER BY project_id, collaborator_id LIMIT 1), true);
SELECT set_config('t.colab', (SELECT collaborator_id::text FROM public.project_technicians
                               WHERE project_id = current_setting('t.proy')::uuid ORDER BY collaborator_id LIMIT 1), true);
RESET ROLE;
SELECT set_config('t.nuevo', (SELECT c.id::text FROM public.collaborators c WHERE c.is_active
                               AND NOT EXISTS (SELECT 1 FROM public.project_technicians pt
                                                WHERE pt.project_id = current_setting('t.proy')::uuid AND pt.collaborator_id = c.id)
                               ORDER BY c.id LIMIT 1), true);
DO $$ BEGIN
  ASSERT current_setting('t.proy', true) <> '' AND current_setting('t.nuevo', true) <> '', 'T0 no hay datos para la prueba';
END $$;

-- T2 el supervisor marca al conductor, pero no captura la fecha límite del cliente -------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE p uuid := current_setting('t.proy')::uuid; c uuid := current_setting('t.colab')::uuid; n int;
BEGIN
  UPDATE public.project_technicians SET is_assigned_driver = true WHERE project_id = p AND collaborator_id = c;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, 'T2 el supervisor no pudo marcar al conductor asignado';
  BEGIN
    UPDATE public.project_technicians SET client_docs_due_on = DATE '2027-01-10' WHERE project_id = p AND collaborator_id = c;
    ASSERT false, 'T2 el supervisor capturó la fecha límite del cliente';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    INSERT INTO public.project_technicians (project_id, collaborator_id, is_active, client_docs_due_on)
    VALUES (p, current_setting('t.nuevo')::uuid, true, DATE '2027-01-10');
    ASSERT false, 'T2 el supervisor dio de alta una asignación con fecha límite del cliente';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  INSERT INTO public.project_technicians (project_id, collaborator_id, is_active, is_assigned_driver)
  VALUES (p, current_setting('t.nuevo')::uuid, true, true);
  ASSERT (SELECT is_assigned_driver AND client_docs_due_on IS NULL FROM public.project_technicians
           WHERE project_id = p AND collaborator_id = current_setting('t.nuevo')::uuid), 'T2 no quedó el alta como se pidió';
END $$;
RESET ROLE;

-- T3 el Gestor documental captura la fecha límite, pero no cambia al conductor ----------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"0c1c7b06-22c7-4140-bf16-24e2837ceca5","email":"enrique.hernandez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'gestor_doc');
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE p uuid := current_setting('t.proy')::uuid; c uuid := current_setting('t.colab')::uuid; n int;
BEGIN
  UPDATE public.project_technicians SET client_docs_due_on = DATE '2027-01-10' WHERE project_id = p AND collaborator_id = c;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, 'T3 el Gestor documental no pudo capturar la fecha límite del cliente';
  -- la fecha de subida (access_requested_at) la sigue sellando el sistema al enviar al cliente
  UPDATE public.project_technicians SET access_status = 'ENVIADO_CLIENTE', access_requested_at = '2020-01-01'
   WHERE project_id = p AND collaborator_id = c AND coalesce(access_status, 'PENDIENTE_DOCUMENTOS') IN ('PENDIENTE_DOCUMENTOS', 'RECHAZADO');
  ASSERT NOT EXISTS (SELECT 1 FROM public.project_technicians WHERE project_id = p AND collaborator_id = c
                      AND access_requested_at = '2020-01-01'), 'T3 se pudo escribir a mano la fecha de envío';
  BEGIN
    UPDATE public.project_technicians SET is_assigned_driver = false WHERE project_id = p AND collaborator_id = c;
    ASSERT false, 'T3 el Gestor documental cambió al conductor asignado';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT client_docs_due_on = DATE '2027-01-10' AND is_assigned_driver FROM public.project_technicians
           WHERE project_id = current_setting('t.proy')::uuid AND collaborator_id = current_setting('t.colab')::uuid),
         'T3 no quedó la fecha límite o se perdió el conductor';
END $$;

SELECT 'OK: todas las pruebas de kpi_01 (columnas para indicadores) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND (c.table_name, c.column_name) IN (('daily_report_segments', 'is_rework'),
                    ('project_technicians', 'is_assigned_driver'), ('project_technicians', 'client_docs_due_on'),
                    ('projects_backoffice', 'requires_lockout'), ('projects_backoffice', 'involves_loads'),
                    ('projects_backoffice', 'has_branded_elevator'))),
  'cons', '[]'::json);
\echo FIN_SPEC_DB_JSON

ROLLBACK;
