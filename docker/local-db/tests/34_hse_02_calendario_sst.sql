-- Pruebas de supabase/proposals/hse_02_calendario_sst.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/hse_02_calendario_sst.sql; sed '' docker/local-db/tests/34_hse_02_calendario_sst.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/34_hse_02_calendario_sst.sql
-- PRUEBA pasa a HSE · KEVIN = supervisor (gerencia) · JOSE = técnico · DEV = TI (registro de parques) · demo = cliente

BEGIN;

SELECT set_config('t.proy', (SELECT p.id::text FROM public.projects_backoffice p JOIN public.wind_farms w ON w.id = p.wind_farm_id
         WHERE w.state_code IS NOT NULL ORDER BY p.id LIMIT 1), true);
SELECT set_config('t.zona', (SELECT s.zone_code FROM public.projects_backoffice p JOIN public.wind_farms w ON w.id = p.wind_farm_id
         JOIN public.mx_states s ON s.code = w.state_code WHERE p.id = current_setting('t.proy')::uuid), true),
       set_config('t.parque', (SELECT wind_farm_id::text FROM public.projects_backoffice WHERE id = current_setting('t.proy')::uuid), true),
       set_config('t.prueba', (SELECT user_id::text FROM public.staff_members WHERE email = 'prueba.nuevo@example.com'), true);

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key(current_setting('t.prueba')::uuid, 'hse');
RESET ROLE;

-- T1 estructura, catálogos y parques ligados a su estado ----------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['operating_zones', 'mx_states', 'hospitals', 'sst_activity_types', 'sst_calendar_events'] LOOP
    ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = ('public.' || t)::regclass), format('T1 %s sin RLS', t);
    ASSERT NOT has_table_privilege('anon', 'public.' || t, 'select'), format('T1 anon lee %s', t);
    ASSERT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = ('public.' || t)::regclass AND tgname = 'audit_capture_row_changes'),
           format('T1 %s sin auditoría', t);
  END LOOP;
  ASSERT (SELECT reloptions::text FROM pg_class WHERE oid = 'public.sst_calendar_compliance'::regclass) LIKE '%security_invoker=true%',
         'T1 la vista no respeta la RLS de quien consulta';
  ASSERT (SELECT string_agg(code, ',' ORDER BY code) FROM public.operating_zones) = 'norte,sur', 'T1 las zonas no son Norte y Sur';
  ASSERT (SELECT count(*) FROM public.mx_states) = 32 AND (SELECT count(*) FROM public.sst_activity_types) = 8,
         'T1 faltan estados o tipos de actividad';
  ASSERT (SELECT zone_code FROM public.mx_states WHERE code = 'OAX') = 'sur' AND (SELECT zone_code FROM public.mx_states WHERE code = 'TAM') = 'norte',
         'T1 Oaxaca (Istmo) debe ser Sur y Tamaulipas Norte';
  ASSERT NOT EXISTS (SELECT 1 FROM public.wind_farms WHERE state_code IS NULL), 'T1 un parque quedó sin clave de estado';
END $$;

-- T2 el estado del parque se captura por clave del catálogo (desde hse_04 ya no hay texto) ------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE w uuid := current_setting('t.parque')::uuid;
BEGIN
  UPDATE public.wind_farms SET state_code = 'ZAC' WHERE id = w;
  ASSERT (SELECT s.zone_code FROM public.wind_farms f JOIN public.mx_states s ON s.code = f.state_code WHERE f.id = w) = 'norte',
         'T2 Zacatecas no quedó en la zona Norte';
  BEGIN UPDATE public.wind_farms SET state_code = 'XXX' WHERE id = w;
    ASSERT false, 'T2 se guardó una clave de estado que no existe';
  EXCEPTION WHEN foreign_key_violation THEN NULL; END;
END $$;
RESET ROLE;
UPDATE public.wind_farms SET state_code = (SELECT code FROM public.mx_states WHERE zone_code = current_setting('t.zona') ORDER BY code LIMIT 1)
 WHERE id = current_setting('t.parque')::uuid;

-- T3 hospitales: HSE los captura y liga el parque; todo el personal los ve -----------------------------------------------------
SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('t.prueba'), 'email', 'prueba.nuevo@example.com', 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE h uuid; w uuid := current_setting('t.parque')::uuid;
BEGIN
  INSERT INTO public.hospitals (name, address, maps_url) VALUES ('HGZ IMSS de prueba', 'Av. Principal 1', 'https://maps.example.com/x') RETURNING id INTO h;
  BEGIN INSERT INTO public.hospitals (name, address, maps_url) VALUES ('Otro', 'x', 'http://inseguro');
    ASSERT false, 'T3 un mapa sin https';
  EXCEPTION WHEN check_violation THEN NULL; END;
  PERFORM set_config('t.hospital', h::text, false);
  UPDATE public.mx_states SET zone_code = 'norte' WHERE code = 'JAL';
  ASSERT (SELECT zone_code FROM public.mx_states WHERE code = 'JAL') = 'norte', 'T3 la jefa de HSE no pudo mover un estado de zona';
END $$;
RESET ROLE;

-- En la transición todo HSE entra como administrativo y conserva el registro de parques. FER simula el paso 4: su rol en
-- user_roles es hse y su cuenta sigue de técnico (sin registros); solo puede ligar el hospital. Romper la regla RN-CTA-04
-- es justo lo que simula: se salta la guarda de user_roles (rol_01) solo para este cambio.
SET LOCAL session_replication_role = replica;
UPDATE public.user_roles SET role_key = 'hse' WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8';
SET LOCAL session_replication_role = origin;
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE w uuid := current_setting('t.parque')::uuid; h uuid := current_setting('t.hospital')::uuid;
BEGIN
  ASSERT NOT private.can_access_registry('pe'), 'T3 la simulación del paso 4 no quitó el registro de parques';
  UPDATE public.wind_farms SET nearest_hospital_id = h WHERE id = w;
  ASSERT (SELECT nearest_hospital_id FROM public.wind_farms WHERE id = w) = h, 'T3 HSE no pudo ligar el hospital del parque';
  BEGIN UPDATE public.wind_farms SET name = 'Otro nombre' WHERE id = w;
    ASSERT false, 'T3 HSE cambió otro dato del parque';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.hospitals) >= 1, 'T3 un técnico no ve los hospitales (información de emergencia)';
  BEGIN INSERT INTO public.hospitals (name, address) VALUES ('x', 'x');
    ASSERT false, 'T3 un técnico capturó un hospital';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T4 Calendario SST: visitas con su zona, realizadas, cumplimiento; quién ve y quién captura ---------------------------------
SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('t.prueba'), 'email', 'prueba.nuevo@example.com', 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE s uuid; v uuid; x uuid; otra text := CASE current_setting('t.zona') WHEN 'norte' THEN 'sur' ELSE 'norte' END;
BEGIN
  INSERT INTO public.sst_calendar_events (activity_type_code, planned_on) VALUES ('simulacro', '2027-03-10') RETURNING id INTO s;
  INSERT INTO public.sst_calendar_events (activity_type_code, planned_on, project_id)
  VALUES ('visita_proyectos', '2027-03-20', current_setting('t.proy')::uuid) RETURNING id INTO v;
  ASSERT (SELECT zone_code FROM public.sst_calendar_events WHERE id = v) = current_setting('t.zona'), 'T4 la visita no tomó la zona del parque';
  BEGIN INSERT INTO public.sst_calendar_events (activity_type_code, planned_on, project_id, zone_code)
        VALUES ('visita_proyectos', '2027-03-21', current_setting('t.proy')::uuid, otra);
    ASSERT false, 'T4 una visita con una zona distinta a la de su proyecto';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.sst_calendar_events (activity_type_code, planned_on) VALUES ('visita_proyectos', '2027-03-22');
    ASSERT false, 'T4 una visita sin zona';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.sst_calendar_events SET completed_on = current_date + 1 WHERE id = s;
    ASSERT false, 'T4 una actividad realizada en el futuro';
  EXCEPTION WHEN check_violation THEN NULL; END;
  UPDATE public.sst_calendar_events SET completed_on = current_date WHERE id = s;
  ASSERT (SELECT sum(planned) = 2 AND sum(completed) = 1 FROM public.sst_calendar_compliance WHERE plan_year = 2027 AND plan_month = 3),
         'T4 el cumplimiento de marzo no es 1 de 2 (RN-HSE-14)';
  DELETE FROM public.sst_calendar_events WHERE id = s;
  ASSERT EXISTS (SELECT 1 FROM public.sst_calendar_events WHERE id = s), 'T4 se borró una actividad realizada';
  INSERT INTO public.sst_calendar_events (activity_type_code, planned_on, zone_code) VALUES ('reunion', '2027-03-25', 'sur') RETURNING id INTO x;
  DELETE FROM public.sst_calendar_events WHERE id = x;
  ASSERT NOT EXISTS (SELECT 1 FROM public.sst_calendar_events WHERE id = x), 'T4 no se pudo quitar una actividad pendiente';
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  -- per_08: el calendario lo consulta HSE (y el responsable de cada actividad); el supervisor no tiene «HSE · Consultar»
  ASSERT (SELECT count(*) FROM public.sst_calendar_events WHERE planned_on >= '2027-03-01') = 0, 'T4 el supervisor ve el calendario de HSE';
  UPDATE public.mx_states SET zone_code = 'norte' WHERE code = 'OAX';
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT zone_code FROM public.mx_states WHERE code = 'OAX') = 'sur', 'T4 el supervisor movió un estado de zona';
END $$;

SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.sst_calendar_events) = 0, 'T4 un técnico ve el calendario SST';
  BEGIN INSERT INTO public.sst_calendar_events (activity_type_code, planned_on) VALUES ('curso', '2027-04-01');
    ASSERT false, 'T4 un técnico capturó una actividad';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T5 el cliente no ve catálogos, hospitales ni calendario --------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","email":"demo@vindgroup.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.mx_states) + (SELECT count(*) FROM public.hospitals) + (SELECT count(*) FROM public.sst_calendar_events) = 0,
         'T5 el cliente ve estados, hospitales o el calendario';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de hse_02 (calendario SST) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND (c.table_name IN ('operating_zones', 'mx_states', 'hospitals', 'sst_activity_types',
                                                                  'sst_calendar_events')
                                                 OR (c.table_name = 'wind_farms' AND c.column_name IN ('state_code', 'nearest_hospital_id')))),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f')
              AND (con.conrelid IN ('public.operating_zones'::regclass, 'public.mx_states'::regclass, 'public.hospitals'::regclass,
                                    'public.sst_activity_types'::regclass, 'public.sst_calendar_events'::regclass)
                   OR (con.conrelid = 'public.wind_farms'::regclass AND con.confrelid IN ('public.mx_states'::regclass, 'public.hospitals'::regclass)))));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
