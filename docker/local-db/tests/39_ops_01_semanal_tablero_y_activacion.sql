-- Pruebas de supabase/proposals/ops_01_semanal_tablero_y_activacion.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/ops_01_semanal_tablero_y_activacion.sql; sed '' docker/local-db/tests/39_ops_01_semanal_tablero_y_activacion.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/39_ops_01_semanal_tablero_y_activacion.sql
-- ANNY = planner · KEVIN = supervisor del proyecto · PRUEBA pasa a HSE · DANY pasa a comercial · JOSE = técnico del equipo
-- demo = cliente, ligado a un contacto de la empresa del proyecto · DEV = TI (registro «proyectos»)

BEGIN;

-- rh_13 (17-dic) borró las fichas de colaborador de KEVIN y ANNY (sus cuentas siguen): la prueba las restaura del respaldo
INSERT INTO public.collaborators (id, first_name, last_name, second_last_name, job_position_id, hire_date, work_email, is_active,
                                  department_code, user_id)
SELECT b.id, b.first_name, b.last_name, b.second_last_name, b.job_position_id, b.hire_date, b.work_email, b.is_active,
       b.department_code, b.user_id
  FROM legacy_archive.collaborators_pre_rh13 b
 WHERE b.user_id IN ('02943747-e646-4f85-9513-79b789b53c7b', '77443e72-4006-4a46-97b6-67c015761db9')
   AND NOT EXISTS (SELECT 1 FROM public.collaborators c WHERE c.user_id = b.user_id);
UPDATE public.projects_backoffice p
   SET supervisor_id = CASE WHEN r.supervisor_id IN (SELECT c.id FROM public.collaborators c) THEN r.supervisor_id ELSE p.supervisor_id END,
       planner_id = CASE WHEN r.planner_id IN (SELECT c.id FROM public.collaborators c) THEN r.planner_id ELSE p.planner_id END,
       coordinator_id = CASE WHEN r.coordinator_id IN (SELECT c.id FROM public.collaborators c) THEN r.coordinator_id ELSE p.coordinator_id END
  FROM legacy_archive.projects_backoffice_roles_pre_rh13 r WHERE r.project_id = p.id;

-- Escenario: un proyecto programado con equipo activo y contactos de su cliente; JOSE en el equipo; KEVIN supervisor.
SELECT set_config('t.proy', (SELECT p.id::text FROM public.projects_backoffice p
         WHERE p.status = 'programado' AND EXISTS (SELECT 1 FROM public.project_teams t WHERE t.project_id = p.id AND t.is_active)
           AND EXISTS (SELECT 1 FROM public.company_contacts cc WHERE cc.company_id = p.client_id AND cc.is_active)
         ORDER BY p.id LIMIT 1), true);
SELECT set_config('t.t1', (SELECT id::text FROM public.project_teams WHERE project_id = current_setting('t.proy')::uuid AND is_active ORDER BY id LIMIT 1), true),
       set_config('t.otro', (SELECT id::text FROM public.projects_backoffice WHERE id <> current_setting('t.proy')::uuid ORDER BY id LIMIT 1), true),
       set_config('t.contacto', (SELECT cc.id::text FROM public.company_contacts cc JOIN public.projects_backoffice p ON p.client_id = cc.company_id
         WHERE p.id = current_setting('t.proy')::uuid AND cc.is_active ORDER BY cc.id LIMIT 1), true),
       set_config('t.jose', (SELECT id::text FROM public.collaborators WHERE user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64'), true),
       set_config('t.kevin', (SELECT id::text FROM public.collaborators WHERE user_id = '02943747-e646-4f85-9513-79b789b53c7b'), true),
       set_config('t.prueba', (SELECT user_id::text FROM public.staff_members WHERE email = 'prueba.nuevo@example.com'), true),
       set_config('t.lunes', (date_trunc('week', current_date)::date - 7)::text, true);
INSERT INTO public.project_technicians (project_id, collaborator_id, team_id, is_active)
VALUES (current_setting('t.proy')::uuid, current_setting('t.jose')::uuid, current_setting('t.t1')::uuid, true)
ON CONFLICT (project_id, collaborator_id) DO UPDATE SET team_id = EXCLUDED.team_id, is_active = true, access_status = NULL;
UPDATE public.projects_backoffice SET supervisor_id = current_setting('t.kevin')::uuid WHERE id = current_setting('t.proy')::uuid;
UPDATE public.company_contacts SET user_id = NULL WHERE user_id = 'ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6';
UPDATE public.company_contacts SET user_id = 'ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6' WHERE id = current_setting('t.contacto')::uuid;
-- Dos diarios de la semana pasada, cerrados; solo el del lunes firmado
INSERT INTO public.daily_reports (id, project_id, team_id, report_date, flow, status, planned_minutes, technician_count,
                                  is_non_working_day, opened_by, opened_at)
VALUES ('ffffffff-0000-5000-8000-000000000001', current_setting('t.proy')::uuid, current_setting('t.t1')::uuid, current_setting('t.lunes')::date,
        'MANTENIMIENTO', 'CLOSED', 480, 1, false, current_setting('t.jose')::uuid, now() - interval '8 days'),
       ('ffffffff-0000-5000-8000-000000000002', current_setting('t.proy')::uuid, current_setting('t.t1')::uuid, current_setting('t.lunes')::date + 1,
        'MANTENIMIENTO', 'CLOSED', 480, 1, false, current_setting('t.jose')::uuid, now() - interval '7 days');
INSERT INTO public.report_signatures (report_id, signer_role, signer_name, signature_sha256, signature_path, signed_at, unsynced_items_count)
VALUES ('ffffffff-0000-5000-8000-000000000001', 'ENCARGADO_PARQUE', 'Encargado de prueba', repeat('a', 64), 'x/firma1.png', now() - interval '8 days', 0);

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key(current_setting('t.prueba')::uuid, 'hse'),
       public.set_user_role_key('21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9', 'comercial');
RESET ROLE;

-- T1 estructura y privilegios ------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.weekly_report_signoffs'::regclass)
     AND (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.team_weekly_notes'::regclass), 'T1 tablas sin RLS';
  ASSERT NOT has_table_privilege('anon', 'public.weekly_report_signoffs', 'select')
     AND NOT has_table_privilege('authenticated', 'public.weekly_report_signoffs', 'insert'), 'T1 el semanal se firma sin la función';
  ASSERT (SELECT bool_and(reloptions::text LIKE '%security_invoker=true%') FROM pg_class
           WHERE oid IN ('public.weekly_report_status'::regclass, 'public.project_activation_checklist'::regclass,
                         'public.project_closing_checklist'::regclass)), 'T1 alguna vista no respeta la RLS';
  ASSERT NOT has_function_privilege('anon', 'public.sign_weekly_report(uuid, date, text, text, text, bigint, text)', 'execute'),
         'T1 anon puede firmar el semanal';
END $$;

-- T2 movilización por equipo y folio de la OV (RN-SRV-13, 16) ------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  UPDATE public.project_teams SET mobilized_on = current_date - 3, demobilized_on = NULL WHERE id = current_setting('t.t1')::uuid;
  BEGIN UPDATE public.project_teams SET demobilized_on = current_date - 4 WHERE id = current_setting('t.t1')::uuid;
    ASSERT false, 'T2 una desmovilización antes de la movilización';
  EXCEPTION WHEN check_violation THEN NULL; END;
  UPDATE public.projects_backoffice SET sales_order_folio = 'OV-PRUEBA-1' WHERE id = current_setting('t.proy')::uuid;
  BEGIN UPDATE public.projects_backoffice SET sales_order_folio = 'OV-PRUEBA-1' WHERE id = current_setting('t.otro')::uuid;
    ASSERT false, 'T2 se repitió el folio de la OV';
  EXCEPTION WHEN unique_violation THEN NULL; END;
END $$;
RESET ROLE;

-- T3 lista para activar y aviso de activación (RN-SRV-11, RN-HSE-01) -------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT technicians_without_access >= 1 AND teams_without_vehicle >= 1 AND teams_without_material >= 1 AND NOT ready_to_activate
            FROM public.project_activation_checklist WHERE project_id = current_setting('t.proy')::uuid),
         'T3 la lista para activar no advierte acceso, vehículo y material faltantes';
END $$;
RESET ROLE;
UPDATE public.projects_backoffice SET status = 'en_ejecucion' WHERE id = current_setting('t.proy')::uuid;
DO $$ BEGIN
  ASSERT EXISTS (SELECT 1 FROM public.notifications WHERE user_id = current_setting('t.prueba')::uuid AND title LIKE 'Servicio activado:%'),
         'T3 HSE no recibió el aviso de activación (RN-HSE-01)';
  ASSERT EXISTS (SELECT 1 FROM public.notifications WHERE user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64' AND title LIKE 'Servicio activado:%'),
         'T3 el técnico no recibió el aviso de activación (RN-SRV-05)';
END $$;

-- T4 semanal: incompleto no se firma; completo lo firma el cliente; la planner lo reabre ----------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","email":"demo@vindgroup.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE p uuid := current_setting('t.proy')::uuid; lunes date := current_setting('t.lunes')::date;
        ruta text := 'semanal/' || current_setting('t.proy') || '/' || current_setting('t.lunes') || '/firma.png';
BEGIN
  ASSERT (SELECT daily_reports = 2 AND signed_dailies = 1 AND missing_signatures = 1 AND NOT ready_to_sign
            FROM public.weekly_report_status WHERE project_id = p AND week_start = lunes),
         'T4 el cliente no ve su semana con 1 de 2 diarios firmados';
  ASSERT (SELECT count(DISTINCT project_id) FROM public.weekly_report_status) = 1, 'T4 el cliente ve semanas de otros proyectos';
  INSERT INTO storage.objects (bucket_id, name) VALUES ('signatures', ruta);
  BEGIN PERFORM public.sign_weekly_report(p, lunes, 'Cliente de prueba', ruta, 'image/png', 1000, repeat('c', 64));
    ASSERT false, 'T4 se firmó un semanal con un diario sin firmar (RN-HRS-07)';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.weekly_report_signoffs (project_id, week_start, signer_name, signed_by) VALUES (p, lunes, 'x', (SELECT auth.uid()));
    ASSERT false, 'T4 el cliente firmó sin la función';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
INSERT INTO public.report_signatures (report_id, signer_role, signer_name, signature_sha256, signature_path, signed_at, unsynced_items_count)
VALUES ('ffffffff-0000-5000-8000-000000000002', 'TECNICO_LIDER', 'Líder de prueba', repeat('b', 64), 'x/firma2.png', now() - interval '7 days', 0);

SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","email":"demo@vindgroup.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE p uuid := current_setting('t.proy')::uuid; lunes date := current_setting('t.lunes')::date;
        ruta text := 'semanal/' || current_setting('t.proy') || '/' || current_setting('t.lunes') || '/firma.png';
BEGIN
  ASSERT (SELECT ready_to_sign FROM public.weekly_report_status WHERE project_id = p AND week_start = lunes), 'T4 la semana completa no quedó lista para firma';
  PERFORM public.sign_weekly_report(p, lunes, 'Cliente de prueba', ruta, 'image/png', 1000, repeat('c', 64));
  ASSERT (SELECT signed_by = (SELECT auth.uid()) AND signer_name = 'Cliente de prueba' AND signature_file_id IS NOT NULL
            FROM public.weekly_report_signoffs WHERE project_id = p AND week_start = lunes), 'T4 no quedó la firma del cliente';
  BEGIN PERFORM public.sign_weekly_report(p, lunes, 'Cliente de prueba', ruta, 'image/png', 1000, repeat('c', 64));
    ASSERT false, 'T4 el cliente firmó dos veces la misma semana';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN PERFORM public.sign_weekly_report(p, lunes + 7, 'Cliente de prueba', ruta, 'image/png', 1000, repeat('c', 64));
    ASSERT false, 'T4 se firmó una semana que no ha terminado';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT EXISTS (SELECT 1 FROM public.notifications WHERE user_id = '21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9' AND title LIKE 'Semanal firmado:%'),
         'T4 el gestor comercial no recibió el aviso de la semana firmada';
END $$;

SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN PERFORM public.sign_weekly_report(current_setting('t.proy')::uuid, current_setting('t.lunes')::date - 7, 'x', 'semanal/x', 'image/png', 1, repeat('d', 64));
    ASSERT false, 'T4 un técnico firmó como cliente';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DELETE FROM public.weekly_report_signoffs WHERE project_id = current_setting('t.proy')::uuid;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.weekly_report_signoffs WHERE project_id = current_setting('t.proy')::uuid) = 1,
         'T4 el supervisor reabrió el semanal (solo las planners)';
END $$;
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  DELETE FROM public.weekly_report_signoffs WHERE project_id = current_setting('t.proy')::uuid;
  ASSERT (SELECT count(*) FROM public.weekly_report_signoffs WHERE project_id = current_setting('t.proy')::uuid) = 0,
         'T4 la planner no pudo reabrir el semanal';
  ASSERT (SELECT unsigned_weeks >= 1 AND NOT ready_to_close FROM public.project_closing_checklist WHERE project_id = current_setting('t.proy')::uuid),
         'T4 la lista para cerrar no advierte la semana sin firma (RN-SRV-12)';
END $$;
RESET ROLE;

-- T5 nota semanal por equipo (RN-SRV-17) -------------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE t1 uuid := current_setting('t.t1')::uuid; esta date := date_trunc('week', current_date)::date;
BEGIN
  INSERT INTO public.team_weekly_notes (team_id, week_start, note, stops_work, written_by)
  VALUES (t1, esta, 'Viento fuerte: no se pudo subir', true, '02943747-e646-4f85-9513-79b789b53c7b');
  ASSERT (SELECT written_by = (SELECT auth.uid()) FROM public.team_weekly_notes WHERE team_id = t1 AND week_start = esta), 'T5 no quedó quién escribió la nota';
  BEGIN INSERT INTO public.team_weekly_notes (team_id, week_start, note, written_by) VALUES (t1, esta, 'Otra', (SELECT auth.uid()));
    ASSERT false, 'T5 dos notas del mismo equipo en la misma semana';
  EXCEPTION WHEN unique_violation THEN NULL; END;
  UPDATE public.team_weekly_notes SET note = 'Viento fuerte: se reanudó el jueves' WHERE team_id = t1 AND week_start = esta;
  INSERT INTO public.team_weekly_notes (team_id, week_start, note, written_by) VALUES (t1, esta - 7, 'Semana sin incidencias', (SELECT auth.uid()));
  BEGIN UPDATE public.team_weekly_notes SET note = 'cambiada' WHERE team_id = t1 AND week_start = esta - 7;
    ASSERT false, 'T5 se cambió la nota de una semana que ya terminó';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT EXISTS (SELECT 1 FROM public.notifications WHERE user_id = '02943747-e646-4f85-9513-79b789b53c7b' AND title LIKE 'Trabajo detenido:%'),
         'T5 el supervisor no recibió el aviso del trabajo detenido';
END $$;

SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN INSERT INTO public.team_weekly_notes (team_id, week_start, note, written_by)
        VALUES (current_setting('t.t1')::uuid, date_trunc('week', current_date)::date + 7, 'x', (SELECT auth.uid()));
    ASSERT false, 'T5 un técnico escribió la nota semanal';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  -- T6 emailed_at lo marca solo el envío de correos; leída sí la marca el dueño
  UPDATE public.notifications SET read_at = now() WHERE user_id = (SELECT auth.uid());
  BEGIN UPDATE public.notifications SET emailed_at = now() WHERE user_id = (SELECT auth.uid());
    ASSERT false, 'T6 el dueño marcó la notificación como enviada por correo';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T7 el cliente no ve notas ni listas internas ------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","email":"demo@vindgroup.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.team_weekly_notes) + (SELECT count(*) FROM public.project_activation_checklist)
       + (SELECT count(*) FROM public.project_closing_checklist) = 0, 'T7 el cliente ve notas o listas internas';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de ops_01 (semanal, tablero y activación) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND (c.table_name IN ('weekly_report_signoffs', 'team_weekly_notes')
                    OR (c.table_name, c.column_name) IN (('projects_backoffice', 'sales_order_folio'), ('project_teams', 'mobilized_on'),
                                                         ('project_teams', 'demobilized_on'), ('notifications', 'emailed_at')))),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f')
              AND con.conrelid IN ('public.weekly_report_signoffs'::regclass, 'public.team_weekly_notes'::regclass)));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
