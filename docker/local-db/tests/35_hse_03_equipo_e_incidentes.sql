-- Pruebas de supabase/proposals/hse_03_equipo_e_incidentes.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/hse_03_equipo_e_incidentes.sql; sed '' docker/local-db/tests/35_hse_03_equipo_e_incidentes.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/35_hse_03_equipo_e_incidentes.sql
-- PRUEBA pasa a HSE (jefa) · KEVIN pasa a hse_aux · ANNY pasa a Dirección · DANY pasa a RH · DEV = TI · JOSE y FER = técnicos

BEGIN;

SELECT set_config('t.prueba', (SELECT user_id::text FROM public.staff_members WHERE email = 'prueba.nuevo@example.com'), true),
       set_config('t.jose', (SELECT id::text FROM public.collaborators WHERE user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64'), true),
       set_config('t.fer', (SELECT id::text FROM public.collaborators WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8'), true),
       set_config('t.proy', (SELECT id::text FROM public.projects_backoffice ORDER BY id LIMIT 1), true);

-- Piezas de prueba: un extintor, un kit por caducar y una laptop (equipo de RH)
INSERT INTO public.equipment (id, equipment_type_code, internal_code, expires_on) VALUES
  ('dddddddd-0000-5000-8000-000000000001', 'extintor_pqs', 'EXT-T-001', current_date + 200),
  ('dddddddd-0000-5000-8000-000000000002', 'kit_salud', 'KIT-T-001', current_date + 5),
  ('dddddddd-0000-5000-8000-000000000003', 'laptop', 'LAP-T-001', NULL);

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key(current_setting('t.prueba')::uuid, 'hse'),
       public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'hse_aux'),
       public.set_user_role_key('77443e72-4006-4a46-97b6-67c015761db9', 'direccion'),
       public.set_user_role_key('21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9', 'hr_admin');
RESET ROLE;

-- Una NC de HSE y una de Calidad (las registra el sistema)
INSERT INTO public.nonconformities (id, area, origin_code, description, detected_on, reported_by) VALUES
  ('dddddddd-0000-5000-8000-0000000000a1', 'hse', 'inspeccion_hse', 'Caída de objeto en nacelle', current_date, current_setting('t.prueba')::uuid),
  ('dddddddd-0000-5000-8000-0000000000a2', 'calidad', 'interna', 'Otra cosa', current_date, '21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9');

-- T1 estructura y privilegios ------------------------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['equipment_checks', 'safety_incidents', 'safety_incident_people', 'safety_incident_injuries',
                           'disciplinary_notices'] LOOP
    ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = ('public.' || t)::regclass), format('T1 %s sin RLS', t);
    ASSERT NOT has_table_privilege('anon', 'public.' || t, 'select'), format('T1 anon lee %s', t);
    ASSERT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = ('public.' || t)::regclass AND tgname = 'audit_capture_row_changes'),
           format('T1 %s sin auditoría', t);
  END LOOP;
  ASSERT NOT has_table_privilege('authenticated', 'public.equipment_checks', 'update')
     AND NOT has_table_privilege('authenticated', 'public.disciplinary_notices', 'update')
     AND NOT has_table_privilege('authenticated', 'public.safety_incidents', 'delete'), 'T1 se pueden editar revisiones, llamadas o borrar incidentes';
  ASSERT (SELECT reloptions::text FROM pg_class WHERE oid = 'public.equipment_condition'::regclass) LIKE '%security_invoker=true%',
         'T1 la vista no respeta la RLS de quien consulta';
  ASSERT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'equipment-checks' AND NOT public), 'T1 falta el bucket privado';
END $$;

-- T2 revisiones del equipo y su estado (RN-HSE-06, 07, 12) -------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE x uuid := 'dddddddd-0000-5000-8000-000000000001'; k uuid := 'dddddddd-0000-5000-8000-000000000002';
BEGIN
  ASSERT (SELECT condition FROM public.equipment_condition WHERE equipment_id = x) = 'SIN_REVISION', 'T2 un extintor sin revisiones no dice «sin revisión»';
  INSERT INTO public.equipment_checks (equipment_id, kind, performed_on, result) VALUES (x, 'servicio', current_date - 400, 'operable');
  INSERT INTO public.equipment_checks (equipment_id, kind, performed_on, result) VALUES (x, 'revision', current_date, 'operable');
  ASSERT (SELECT condition = 'NO_CONFORME' AND next_inspection_on = (current_date + interval '1 month')::date
            FROM public.equipment_condition WHERE equipment_id = x),
         'T2 un extintor con la recarga vencida no quedó no conforme aunque la revisión diga operable (RN-HSE-06)';
  INSERT INTO public.equipment_checks (equipment_id, kind, performed_on, result) VALUES (x, 'servicio', current_date, 'operable');
  ASSERT (SELECT condition = 'CONFORME' AND next_service_on = (current_date + interval '12 months')::date
            FROM public.equipment_condition WHERE equipment_id = x), 'T2 tras la recarga el extintor no quedó conforme';
  INSERT INTO public.equipment_checks (equipment_id, kind, performed_on, result) VALUES (k, 'revision', current_date, 'incompleto');
  ASSERT (SELECT condition = 'NO_CONFORME' AND expiring_soon FROM public.equipment_condition WHERE equipment_id = k),
         'T2 un kit incompleto y por caducar no quedó no conforme y por caducar (RN-HSE-07)';
  BEGIN INSERT INTO public.equipment_checks (equipment_id, kind, performed_on, result) VALUES (x, 'revision', current_date + 1, 'operable');
    ASSERT false, 'T2 una revisión en el futuro';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.equipment_checks (equipment_id, kind, performed_on, result)
        VALUES ('dddddddd-0000-5000-8000-000000000003', 'revision', current_date, 'operable');
    ASSERT false, 'T2 se revisó una laptop como equipo de HSE';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE public.equipment_checks SET result = 'no_operable' WHERE equipment_id = x;
    ASSERT false, 'T2 se editó una revisión';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  ASSERT NOT EXISTS (SELECT 1 FROM public.equipment_condition WHERE area = 'rh'), 'T2 el estado incluye equipo de RH';
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN INSERT INTO public.equipment_checks (equipment_id, kind, performed_on, result)
        VALUES ('dddddddd-0000-5000-8000-000000000001', 'revision', current_date, 'operable');
    ASSERT false, 'T2 RH revisó un extintor';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T3 incidentes: folio, near miss, NC de HSE, personas y lesiones; quién ve las lesiones -----------------------------------------
SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('t.prueba'), 'email', 'prueba.nuevo@example.com', 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE i uuid; n uuid;
BEGIN
  INSERT INTO public.safety_incidents (folio, kind, occurred_at, project_id, description, nonconformity_id)
  VALUES ('X', 'accidente', now() - interval '2 hours', current_setting('t.proy')::uuid, 'Golpe en la mano al bajar la herramienta',
          'dddddddd-0000-5000-8000-0000000000a1') RETURNING id INTO i;
  PERFORM set_config('t.incidente', i::text, false);
  ASSERT (SELECT folio ~ ('^INC-' || to_char(current_date, 'YYYY') || '-[0-9]{3}$') FROM public.safety_incidents WHERE id = i),
         'T3 el folio no es INC-AAAA-NNN';
  INSERT INTO public.safety_incidents (folio, kind, occurred_at, description) VALUES ('X', 'near_miss', now() - interval '1 day', 'Casi cae una llave')
  RETURNING id INTO n;
  BEGIN INSERT INTO public.safety_incidents (folio, kind, occurred_at, description) VALUES ('X', 'incidente', now() + interval '1 day', 'x');
    ASSERT false, 'T3 un incidente en el futuro';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.safety_incidents SET nonconformity_id = 'dddddddd-0000-5000-8000-0000000000a2' WHERE id = i;
    ASSERT false, 'T3 un incidente ligado a una NC de Calidad';
  EXCEPTION WHEN check_violation THEN NULL; END;
  ASSERT (SELECT count(*) FROM public.safety_incidents WHERE kind <> 'near_miss' AND id IN (i, n)) = 1, 'T3 el near miss cuenta como incidente del TRIR';

  INSERT INTO public.safety_incident_people (incident_id, collaborator_id, involvement)
  VALUES (i, current_setting('t.jose')::uuid, 'lesionado'), (i, current_setting('t.fer')::uuid, 'testigo');
  INSERT INTO public.safety_incident_injuries (incident_id, collaborator_id, injury_description, medical_attention, days_lost)
  VALUES (i, current_setting('t.jose')::uuid, 'Contusión en la mano derecha', 'Primeros auxilios en sitio', 0);
  BEGIN INSERT INTO public.safety_incident_injuries (incident_id, collaborator_id, injury_description)
        VALUES (i, current_setting('t.fer')::uuid, 'x');
    ASSERT false, 'T3 una lesión de un testigo';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.safety_incident_injuries (incident_id, collaborator_id, injury_description)
        VALUES (n, current_setting('t.jose')::uuid, 'x');
    ASSERT false, 'T3 una lesión de alguien que no está en el incidente';
  EXCEPTION WHEN check_violation OR foreign_key_violation THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.safety_incidents WHERE id = current_setting('t.incidente')::uuid) = 1
     AND (SELECT count(*) FROM public.safety_incident_people WHERE incident_id = current_setting('t.incidente')::uuid) = 2,
         'T3 TI no ve el incidente ni sus personas';
  ASSERT (SELECT count(*) FROM public.safety_incident_injuries) = 0, 'T3 TI ve las lesiones (datos de salud)';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.safety_incident_injuries) = 1, 'T3 Dirección no ve las lesiones';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.safety_incidents) + (SELECT count(*) FROM public.safety_incident_injuries)
       + (SELECT count(*) FROM public.equipment_checks) = 0, 'T3 un técnico ve incidentes, lesiones o revisiones';
  BEGIN INSERT INTO public.safety_incidents (folio, kind, occurred_at, description) VALUES ('X', 'incidente', now(), 'x');
    ASSERT false, 'T3 un técnico registró un incidente';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T4 llamadas de atención: HSE emite las suyas, RH las suyas; quién ve cuáles -------------------------------------------------
SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('t.prueba'), 'email', 'prueba.nuevo@example.com', 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  INSERT INTO public.disciplinary_notices (collaborator_id, kind, issued_on, issued_by, area, reason)
  VALUES (current_setting('t.jose')::uuid, 'llamada_verbal', current_date, '21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9', 'hse',
          'Checklist de EPP entregado el día 9');
  ASSERT (SELECT issued_by = (SELECT auth.uid()) FROM public.disciplinary_notices WHERE area = 'hse'), 'T4 no quedó quién la emitió';
  BEGIN INSERT INTO public.disciplinary_notices (collaborator_id, kind, issued_on, issued_by, area, reason)
        VALUES (current_setting('t.jose')::uuid, 'acta_administrativa', current_date, (SELECT auth.uid()), 'rh', 'x');
    ASSERT false, 'T4 HSE emitió una llamada de RH';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN INSERT INTO public.disciplinary_notices (collaborator_id, kind, issued_on, issued_by, area, reason)
        VALUES (current_setting('t.jose')::uuid, 'llamada_verbal', current_date + 1, (SELECT auth.uid()), 'hse', 'x');
    ASSERT false, 'T4 una llamada emitida en el futuro';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN INSERT INTO public.disciplinary_notices (collaborator_id, kind, issued_on, issued_by, area, reason)
        VALUES (current_setting('t.jose')::uuid, 'llamada_verbal', current_date, (SELECT auth.uid()), 'hse', 'x');
    ASSERT false, 'T4 hse_aux emitió una llamada de atención';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  INSERT INTO public.disciplinary_notices (collaborator_id, kind, issued_on, issued_by, area, reason)
  VALUES (current_setting('t.jose')::uuid, 'acta_administrativa', current_date, (SELECT auth.uid()), 'rh', 'Tercera reincidencia');
  ASSERT (SELECT count(*) FROM public.disciplinary_notices) = 2, 'T4 RH no ve todas las llamadas';
  BEGIN UPDATE public.disciplinary_notices SET reason = 'otra' WHERE area = 'rh';
    ASSERT false, 'T4 se editó una llamada de atención';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('t.prueba'), 'email', 'prueba.nuevo@example.com', 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT string_agg(area, ',') FROM public.disciplinary_notices) = 'hse', 'T4 HSE no ve solo las suyas';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.disciplinary_notices) = 2, 'T4 Dirección no ve todas las llamadas';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.disciplinary_notices) = 0, 'T4 TI ve llamadas de atención';
END $$;
RESET ROLE;

-- T5 el cliente no ve nada --------------------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","email":"demo@vindgroup.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.safety_incidents) + (SELECT count(*) FROM public.equipment_checks)
       + (SELECT count(*) FROM public.disciplinary_notices) + (SELECT count(*) FROM public.equipment_condition) = 0,
         'T5 el cliente ve información de HSE (RN-HSE-10)';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de hse_03 (equipo e incidentes) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND c.table_name IN ('equipment_checks', 'safety_incidents', 'safety_incident_people',
                                                                 'safety_incident_injuries', 'disciplinary_notices')),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f')
              AND con.conrelid IN ('public.equipment_checks'::regclass, 'public.safety_incidents'::regclass,
                                   'public.safety_incident_people'::regclass, 'public.safety_incident_injuries'::regclass,
                                   'public.disciplinary_notices'::regclass)));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
