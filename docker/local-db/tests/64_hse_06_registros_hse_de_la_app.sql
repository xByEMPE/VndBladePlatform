-- Pruebas de supabase/proposals/hse_06_registros_hse_de_la_app.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/hse_06_registros_hse_de_la_app.sql; sed '' docker/local-db/tests/64_hse_06_registros_hse_de_la_app.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/64_hse_06_registros_hse_de_la_app.sql
-- JOSE = técnico del equipo (la app) · FER = técnico fuera del proyecto · KEVIN = HSE · ANNY = RH (hr_admin)
-- dev.local = TI · DEMO = cliente. KEVIN y ANNY cambian de rol con set_user_role_key firmado por el Master Dev.

BEGIN;

-- Escenario: un proyecto con equipo activo; JOSE entra al equipo el día 15 del mes pasado; FER queda fuera.
SELECT set_config('t.proy', (SELECT t.project_id::text FROM public.project_teams t WHERE t.is_active ORDER BY t.project_id LIMIT 1), true);
SELECT set_config('t.equipo', (SELECT id::text FROM public.project_teams WHERE project_id = current_setting('t.proy')::uuid AND is_active ORDER BY id LIMIT 1), true),
       set_config('t.jose', (SELECT id::text FROM public.collaborators WHERE user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64'), true),
       set_config('t.fer', (SELECT id::text FROM public.collaborators WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8'), true),
       -- fechas en la zona del proyecto: ayer (diarios) y el mes pasado (mensuales)
       set_config('t.ayer', ((now() AT TIME ZONE 'America/Mexico_City')::date - 1)::text, true),
       set_config('t.mes', (date_trunc('month', (now() AT TIME ZONE 'America/Mexico_City')::date) - interval '1 month')::date::text, true);
UPDATE public.projects_backoffice SET time_zone = 'America/Mexico_City' WHERE id = current_setting('t.proy')::uuid;
INSERT INTO public.project_technicians (project_id, collaborator_id, team_id, is_active, start_date)
VALUES (current_setting('t.proy')::uuid, current_setting('t.jose')::uuid, current_setting('t.equipo')::uuid, true,
        current_setting('t.mes')::date + 14)
ON CONFLICT (project_id, collaborator_id) DO UPDATE SET team_id = EXCLUDED.team_id, is_active = true, start_date = EXCLUDED.start_date;
UPDATE public.project_technicians SET is_active = false
 WHERE project_id = current_setting('t.proy')::uuid AND collaborator_id = current_setting('t.fer')::uuid;
SELECT set_config('request.jwt.claims', '{"sub":"0c1c7b06-22c7-4140-bf16-24e2837ceca5","email":"enrique.hernandez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'hse'),
       public.set_user_role_key('77443e72-4006-4a46-97b6-67c015761db9', 'hr_admin');
RESET ROLE;

-- Ids que usan las pruebas (los genera el teléfono)
SELECT set_config('t.pla1', 'aaaaaaaa-0000-5000-8000-0000000064a1', true),
       set_config('t.pla2', 'aaaaaaaa-0000-5000-8000-0000000064a2', true),
       set_config('t.pla3', 'aaaaaaaa-0000-5000-8000-0000000064a3', true),
       set_config('t.sv', 'aaaaaaaa-0000-5000-8000-0000000064b1', true),
       set_config('t.vital', 'aaaaaaaa-0000-5000-8000-0000000064b2', true),
       set_config('t.veh', 'aaaaaaaa-0000-5000-8000-0000000064c1', true),
       set_config('t.epp', 'aaaaaaaa-0000-5000-8000-0000000064c2', true),
       set_config('t.ree', 'aaaaaaaa-0000-5000-8000-0000000064d1', true);

-- T1 estructura, catálogo e ids de la app ---------------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOR t IN SELECT relname FROM pg_class WHERE relnamespace = 'public'::regnamespace AND relkind = 'r' AND relname LIKE 'hse\_%' LOOP
    ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = ('public.' || t)::regclass), format('T1 %s sin RLS', t);
    ASSERT NOT has_table_privilege('anon', 'public.' || t, 'select'), format('T1 anon lee %s', t);
    ASSERT NOT has_table_privilege('authenticated', 'public.' || t, 'delete'), format('T1 se puede borrar en %s', t);
  END LOOP;
  ASSERT (SELECT count(*) FROM pg_class WHERE relnamespace = 'public'::regnamespace AND relkind = 'r' AND relname LIKE 'hse\_%') = 15,
         'T1 deben ser 15 tablas HSE';
  ASSERT (SELECT count(*) FROM public.hse_form_templates WHERE active) = 12 AND (SELECT count(*) FROM public.hse_checklist_items) = 150,
         'T1 el catálogo no tiene 12 formatos y 150 preguntas';
  -- los mismos ids que calcula la app (uuid5 de Python con el namespace de la app)
  ASSERT (SELECT id FROM public.hse_form_templates WHERE code = 'EPP') = '96b0f332-710b-5e06-ab14-fb08176910be', 'T1 id de EPP distinto al de la app';
  ASSERT (SELECT id FROM public.hse_checklist_items WHERE item_code = 'VEH-01') = 'e48f40a1-fabe-5872-894d-c8cd6ee1b8f0', 'T1 id de VEH-01 distinto al de la app';
  ASSERT (SELECT count(*) FROM public.hse_form_templates WHERE frequency = 'MONTHLY' AND due_day = 6) = 5, 'T1 los mensuales no cierran el día 6';
  ASSERT (SELECT count(*) FROM public.hse_form_templates WHERE frequency IN ('DAILY', 'PER_TOWER') AND due_time = '20:00') = 6,
         'T1 los diarios y por torre no cierran a las 20:00';
  ASSERT NOT has_table_privilege('authenticated', 'public.hse_form_templates', 'insert'), 'T1 una cuenta puede cambiar el catálogo';
END $$;

-- T2 JOSE (la app): entregas, duplicados, retardo, PT, mensuales, artículos, respuestas y signos vitales ------------------
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  p uuid := current_setting('t.proy')::uuid; eq uuid := current_setting('t.equipo')::uuid; j uuid := current_setting('t.jose')::uuid;
  ayer date := current_setting('t.ayer')::date; mes date := current_setting('t.mes')::date;
  tz text := 'America/Mexico_City'; yo uuid := 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64';
  pla uuid := (SELECT id FROM public.hse_form_templates WHERE code = 'PLATICA');
  sv uuid := (SELECT id FROM public.hse_form_templates WHERE code = 'SIGNOS_VITALES');
  pt uuid := (SELECT id FROM public.hse_form_templates WHERE code = 'PT');
  veh uuid := (SELECT id FROM public.hse_form_templates WHERE code = 'VEHICULO');
  epp uuid := (SELECT id FROM public.hse_form_templates WHERE code = 'EPP');
  ree uuid := (SELECT id FROM public.hse_form_templates WHERE code = 'REEMPLAZO_EPP');
  activo uuid; n int;
BEGIN
  -- plática de ayer a las 10:00: a tiempo
  INSERT INTO public.hse_submissions (id, template_id, project_id, team_id, report_date, submitted_by, signer_name, captured_at,
                                      capture_elapsed_ms, capture_boot_count)
  VALUES (current_setting('t.pla1')::uuid, pla, p, eq, ayer, yo, 'JOSE', (ayer + time '10:00') AT TIME ZONE tz, 1000, 3);
  ASSERT (SELECT status = 'ENTREGADA' AND NOT is_late AND NOT clock_suspect FROM public.hse_submissions WHERE id = current_setting('t.pla1')::uuid),
         'T2 la plática a tiempo no quedó ENTREGADA';
  -- otra del mismo día capturada antes (9:00): gana y la primera pasa a DUPLICADA
  INSERT INTO public.hse_submissions (id, template_id, project_id, team_id, report_date, submitted_by, signer_name, captured_at,
                                      capture_elapsed_ms, capture_boot_count)
  VALUES (current_setting('t.pla2')::uuid, pla, p, eq, ayer, yo, 'JOSE', (ayer + time '09:00') AT TIME ZONE tz, 900, 3);
  ASSERT (SELECT status FROM public.hse_submissions WHERE id = current_setting('t.pla2')::uuid) = 'ENTREGADA'
     AND (SELECT status FROM public.hse_submissions WHERE id = current_setting('t.pla1')::uuid) = 'DUPLICADA',
         'T2 no ganó la captura más temprana';
  -- una sospechosa (marcada por la app) capturada aún antes no desplaza a la normal
  INSERT INTO public.hse_submissions (id, template_id, project_id, team_id, report_date, submitted_by, signer_name, captured_at,
                                      capture_elapsed_ms, capture_boot_count, clock_suspect)
  VALUES (current_setting('t.pla3')::uuid, pla, p, eq, ayer, yo, 'JOSE', (ayer + time '08:00') AT TIME ZONE tz, 800, 3, true);
  ASSERT (SELECT status FROM public.hse_submissions WHERE id = current_setting('t.pla3')::uuid) = 'DUPLICADA',
         'T2 una entrega sospechosa desplazó a una normal';
  -- reenvío de la app (ON CONFLICT DO NOTHING): no cambia nada
  INSERT INTO public.hse_submissions (id, template_id, project_id, team_id, report_date, submitted_by, signer_name, captured_at,
                                      capture_elapsed_ms, capture_boot_count)
  VALUES (current_setting('t.pla1')::uuid, pla, p, eq, ayer, yo, 'JOSE', (ayer + time '07:00') AT TIME ZONE tz, 1000, 3)
  ON CONFLICT (id) DO NOTHING;
  ASSERT (SELECT count(*) FROM public.hse_submissions WHERE template_id = pla) = 3, 'T2 el reenvío duplicó la entrega';

  -- signos vitales capturados a las 21:00: tarde
  INSERT INTO public.hse_submissions (id, template_id, project_id, team_id, report_date, submitted_by, signer_name, captured_at,
                                      capture_elapsed_ms, capture_boot_count)
  VALUES (current_setting('t.sv')::uuid, sv, p, eq, ayer, yo, 'JOSE', (ayer + time '21:00') AT TIME ZONE tz, 1000, 3);
  ASSERT (SELECT is_late FROM public.hse_submissions WHERE id = current_setting('t.sv')::uuid), 'T2 una captura después de las 20:00 no quedó tarde';

  -- PT: exige cobertura; el semanal cubre por omisión 6 días más y nunca más
  BEGIN
    INSERT INTO public.hse_submissions (id, template_id, project_id, team_id, report_date, submitted_by, signer_name, captured_at,
                                        capture_elapsed_ms, capture_boot_count)
    VALUES (gen_random_uuid(), pt, p, eq, ayer, yo, 'JOSE', (ayer + time '10:00') AT TIME ZONE tz, 1000, 3);
    ASSERT false, 'T2 aceptó un PT sin cobertura';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN
    INSERT INTO public.hse_submissions (id, template_id, project_id, team_id, report_date, submitted_by, signer_name, captured_at,
                                        capture_elapsed_ms, capture_boot_count, coverage, valid_until)
    VALUES (gen_random_uuid(), pt, p, eq, ayer, yo, 'JOSE', (ayer + time '10:00') AT TIME ZONE tz, 1000, 3, 'SEMANAL', ayer + 7);
    ASSERT false, 'T2 aceptó un PT semanal de más de 7 días';
  EXCEPTION WHEN check_violation THEN NULL; END;
  INSERT INTO public.hse_submissions (id, template_id, project_id, team_id, report_date, submitted_by, signer_name, captured_at,
                                      capture_elapsed_ms, capture_boot_count, coverage)
  VALUES (gen_random_uuid(), pt, p, eq, ayer, yo, 'JOSE', (ayer + time '10:00') AT TIME ZONE tz, 1000, 3, 'SEMANAL');
  ASSERT (SELECT valid_until FROM public.hse_submissions WHERE template_id = pt) = ayer + 6, 'T2 el PT semanal no cubre 6 días más';

  -- artículo dado de alta por el técnico: el id lo calcula la base igual que la app
  INSERT INTO public.hse_assets (id, kind, code) VALUES (NULL, 'VEHICULO', 'abc-12 3') RETURNING id INTO activo;
  ASSERT activo = '82c85a2c-c8ec-5679-a5b6-c941c75eed79', 'T2 el id del artículo no es el UUIDv5 de la app';
  BEGIN
    INSERT INTO public.hse_assets (id, kind, code) VALUES (gen_random_uuid(), 'EXTINTOR', 'EXT001');
    ASSERT false, 'T2 aceptó un artículo con un id que no es el de la app';
  EXCEPTION WHEN check_violation THEN NULL; END;

  -- vehículo del mes pasado revisado el día 8: tarde (plazo día 6)
  INSERT INTO public.hse_submissions (id, template_id, project_id, team_id, period, asset_id, reason, submitted_by, signer_name,
                                      captured_at, capture_elapsed_ms, capture_boot_count)
  VALUES (current_setting('t.veh')::uuid, veh, p, eq, mes, activo, 'RUTINARIA', yo, 'JOSE', (mes + 7 + time '10:00') AT TIME ZONE tz, 1000, 3);
  ASSERT (SELECT is_late FROM public.hse_submissions WHERE id = current_setting('t.veh')::uuid), 'T2 el mensual del día 8 no quedó tarde';
  -- EPP de ingreso: JOSE entró el día 15, así que el día 14 está a tiempo
  INSERT INTO public.hse_submissions (id, template_id, project_id, team_id, collaborator_id, period, reason, submitted_by, signer_name,
                                      captured_at, capture_elapsed_ms, capture_boot_count)
  VALUES (current_setting('t.epp')::uuid, epp, p, eq, j, mes, 'INGRESO', yo, 'JOSE', (mes + 13 + time '10:00') AT TIME ZONE tz, 1000, 3);
  ASSERT NOT (SELECT is_late FROM public.hse_submissions WHERE id = current_setting('t.epp')::uuid), 'T2 el EPP de ingreso no tomó la fecha de arranque';

  -- respuestas validadas contra la pregunta
  INSERT INTO public.hse_checklist_answers (id, submission_id, item_id, state, validity_date)
  VALUES (gen_random_uuid(), current_setting('t.veh')::uuid, (SELECT id FROM public.hse_checklist_items WHERE item_code = 'VEH-01'), 'OK', DATE '2027-06-30');
  BEGIN
    INSERT INTO public.hse_checklist_answers (id, submission_id, item_id, state)
    VALUES (gen_random_uuid(), current_setting('t.veh')::uuid, (SELECT id FROM public.hse_checklist_items WHERE item_code = 'VEH-02'), 'B');
    ASSERT false, 'T2 aceptó un estado B en una pregunta OK/NO OK/NA';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN
    INSERT INTO public.hse_checklist_answers (id, submission_id, item_id, state)
    VALUES (gen_random_uuid(), current_setting('t.veh')::uuid, (SELECT id FROM public.hse_checklist_items WHERE item_code = 'EPP-01'), 'OK');
    ASSERT false, 'T2 aceptó una pregunta de otro formato';
  EXCEPTION WHEN check_violation THEN NULL; END;

  -- signos vitales: el técnico los manda pero no los vuelve a leer; el reenvío con INSERT simple no duplica
  INSERT INTO public.hse_vital_signs (id, submission_id, collaborator_id, person_name, systolic, diastolic, heart_rate, temperature_c, spo2)
  VALUES (current_setting('t.vital')::uuid, current_setting('t.sv')::uuid, j, 'JOSE', 150, 95, 80, 36.5, 97);
  INSERT INTO public.hse_vital_signs (id, submission_id, collaborator_id, person_name, systolic, diastolic, heart_rate, temperature_c, spo2)
  VALUES (current_setting('t.vital')::uuid, current_setting('t.sv')::uuid, j, 'JOSE', 150, 95, 80, 36.5, 97);
  ASSERT (SELECT count(*) FROM public.hse_vital_signs) = 0, 'T2 el técnico lee signos vitales';

  -- el técnico corrige comentarios de lo suyo, pero no la fecha ni aprueba
  UPDATE public.hse_submissions SET comments = 'Plática con el cliente' WHERE id = current_setting('t.pla2')::uuid;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, 'T2 el técnico no pudo corregir comentarios';
  BEGIN
    UPDATE public.hse_submissions SET report_date = ayer - 1 WHERE id = current_setting('t.pla2')::uuid;
    ASSERT false, 'T2 el técnico cambió la fecha de su entrega';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  INSERT INTO public.hse_submissions (id, template_id, project_id, team_id, collaborator_id, submitted_by, signer_name, captured_at,
                                      capture_elapsed_ms, capture_boot_count)
  VALUES (current_setting('t.ree')::uuid, ree, p, eq, j, yo, 'JOSE', now() - interval '1 hour', 1000, 3);
  ASSERT (SELECT status FROM public.hse_submissions WHERE id = current_setting('t.ree')::uuid) = 'PENDIENTE', 'T2 el reemplazo no quedó PENDIENTE';
  BEGIN
    UPDATE public.hse_submissions SET status = 'APROBADA' WHERE id = current_setting('t.ree')::uuid;
    ASSERT false, 'T2 el técnico aprobó su reemplazo de EPP';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.hse_vital_signs) = 1 AND (SELECT out_of_range FROM public.hse_vital_signs),
         'T2 los signos vitales no quedaron una vez y fuera de rango';
END $$;
INSERT INTO storage.objects (bucket_id, name)
VALUES ('field-photos', current_setting('t.proy') || '/hse/' || current_setting('t.pla2') || '/foto.jpg');

-- T3 FER (fuera del proyecto) no ve ni escribe ---------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.hse_submissions WHERE project_id = current_setting('t.proy')::uuid) = 0, 'T3 FER ve entregas de otro proyecto';
  BEGIN
    INSERT INTO public.hse_submissions (id, template_id, project_id, team_id, report_date, submitted_by, signer_name, captured_at,
                                        capture_elapsed_ms, capture_boot_count)
    VALUES (gen_random_uuid(), (SELECT id FROM public.hse_form_templates WHERE code = 'JSA_AST'), current_setting('t.proy')::uuid,
            current_setting('t.equipo')::uuid, current_setting('t.ayer')::date, '5f4615a4-c138-49ba-9485-710f46b6fdc8', 'FER', now(), 1, 1);
    ASSERT false, 'T3 FER registró en un proyecto que no es suyo';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T4 HSE: ve, lee signos vitales, anula (sube la siguiente) y aprueba el reemplazo ----------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.hse_submissions WHERE project_id = current_setting('t.proy')::uuid) >= 8, 'T4 HSE no ve las entregas';
  ASSERT (SELECT count(*) FROM public.hse_vital_signs) = 1, 'T4 HSE no lee los signos vitales';
  ASSERT (SELECT count(*) FROM storage.objects WHERE name LIKE '%/hse/%') = 1, 'T4 HSE no lee las fotos de Control HSE';
  UPDATE public.hse_submissions SET voided = true WHERE id = current_setting('t.pla2')::uuid;
  ASSERT (SELECT status FROM public.hse_submissions WHERE id = current_setting('t.pla1')::uuid) = 'ENTREGADA',
         'T4 al anular la ENTREGADA no subió la siguiente no sospechosa';
  ASSERT (SELECT status FROM public.hse_submissions WHERE id = current_setting('t.pla3')::uuid) = 'DUPLICADA',
         'T4 subió la sospechosa en lugar de la normal';
  UPDATE public.hse_submissions SET status = 'APROBADA' WHERE id = current_setting('t.ree')::uuid;
  ASSERT (SELECT verified_by = '02943747-e646-4f85-9513-79b789b53c7b' AND verified_at IS NOT NULL FROM public.hse_submissions
           WHERE id = current_setting('t.ree')::uuid), 'T4 la aprobación no dejó quién y cuándo';
END $$;
RESET ROLE;

-- T5 RH lee signos vitales; TI ve las entregas pero no los signos vitales (RN-PER-05); el cliente no ve nada ----------------
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.hse_vital_signs) = 1, 'T5 RH no lee los signos vitales';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.hse_submissions WHERE project_id = current_setting('t.proy')::uuid) >= 8, 'T5 TI no ve las entregas';
  ASSERT (SELECT count(*) FROM public.hse_vital_signs) = 0, 'T5 TI lee signos vitales';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","email":"demo@vindgroup.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.hse_submissions) + (SELECT count(*) FROM public.hse_assets)
       + (SELECT count(*) FROM public.hse_vital_signs) + (SELECT count(*) FROM storage.objects WHERE name LIKE '%/hse/%') = 0,
         'T5 el cliente ve registros HSE';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de hse_06 (registros HSE de la app) pasaron' AS resultado;

ROLLBACK;
