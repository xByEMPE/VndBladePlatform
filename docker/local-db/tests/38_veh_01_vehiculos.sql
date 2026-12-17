-- Pruebas de supabase/proposals/veh_01_vehiculos.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/veh_01_vehiculos.sql; sed '' docker/local-db/tests/38_veh_01_vehiculos.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/38_veh_01_vehiculos.sql
-- KEVIN y ANNY pasan a Gestor documental (desde per_04 escribe vehículos; RH solo consulta) · PRUEBA = supervisor (asigna) · JOSE = técnico

BEGIN;

-- Dos equipos activos de proyectos distintos; el de T1 con parque y estado (para la zona)
SELECT set_config('t.t1', (SELECT t.id::text FROM public.project_teams t JOIN public.projects_backoffice p ON p.id = t.project_id
         JOIN public.wind_farms w ON w.id = p.wind_farm_id WHERE t.is_active AND w.state_code IS NOT NULL ORDER BY t.id LIMIT 1), true);
SELECT set_config('t.t2', (SELECT id::text FROM public.project_teams WHERE is_active AND id <> current_setting('t.t1')::uuid
         AND project_id <> (SELECT project_id FROM public.project_teams WHERE id = current_setting('t.t1')::uuid) ORDER BY id LIMIT 1), true),
       set_config('t.zona', (SELECT private.project_zone(project_id) FROM public.project_teams WHERE id = current_setting('t.t1')::uuid), true),
       set_config('t.aseguradora', (SELECT id::text FROM public.companies ORDER BY id LIMIT 1), true),
       set_config('t.lunes', date_trunc('week', current_date)::date::text, true),
       set_config('t.prueba', (SELECT user_id::text FROM public.staff_members WHERE email = 'prueba.nuevo@example.com'), true);

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'gestor_doc'),
       public.set_user_role_key('77443e72-4006-4a46-97b6-67c015761db9', 'gestor_doc');
RESET ROLE;

-- T1 estructura y tipos de documento -------------------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['vehicle_models', 'vehicle_insurance_policies', 'vehicle_services', 'vehicle_documents', 'vehicle_assignments'] LOOP
    ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = ('public.' || t)::regclass), format('T1 %s sin RLS', t);
    ASSERT NOT has_table_privilege('anon', 'public.' || t, 'select'), format('T1 anon lee %s', t);
    ASSERT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = ('public.' || t)::regclass AND tgname = 'audit_capture_row_changes'),
           format('T1 %s sin auditoría', t);
  END LOOP;
  ASSERT NOT has_table_privilege('authenticated', 'public.vehicle_services', 'update'), 'T1 un servicio se puede editar';
  ASSERT (SELECT count(*) FROM public.document_types WHERE applies_to = 'vehicle') = 2, 'T1 faltan los tipos de documento de vehículo';
  ASSERT (SELECT reloptions::text FROM pg_class WHERE oid = 'public.vehicle_status'::regclass) LIKE '%security_invoker=true%',
         'T1 la vista no respeta la RLS de quien consulta';
  ASSERT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'vehicle-files' AND NOT public), 'T1 falta el bucket privado';
END $$;

-- T2 el Gestor documental da de alta modelo, vehículos, póliza y servicio; estado del vehículo -------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE m uuid; v1 uuid; v2 uuid; v3 uuid; c uuid := current_setting('t.aseguradora')::uuid;
BEGIN
  ASSERT private.can_access_registry('vehiculos'), 'T2 el Gestor documental no tiene el registro de vehículos';
  INSERT INTO public.vehicle_models (brand, model, service_interval_km, service_interval_months) VALUES ('Toyota', 'Hilux', 10000, 6) RETURNING id INTO m;
  BEGIN INSERT INTO public.vehicle_models (brand, model) VALUES ('Toyota', 'Hilux');
    ASSERT false, 'T2 se repitió un modelo';
  EXCEPTION WHEN unique_violation THEN NULL; END;
  INSERT INTO public.vehicles (license_plate, vehicle_model_id, year) VALUES ('PRB-001', m, 2024) RETURNING id INTO v1;
  INSERT INTO public.vehicles (license_plate, vehicle_model_id, rental_company_id) VALUES ('PRB-002', m, c) RETURNING id INTO v2;
  INSERT INTO public.vehicles (license_plate, vehicle_model_id) VALUES ('PRB-003', m) RETURNING id INTO v3;
  INSERT INTO public.vehicles (license_plate, vehicle_model_id) VALUES ('PRB-004', m);
  PERFORM set_config('t.v1', v1::text, false), set_config('t.v2', v2::text, false), set_config('t.v3', v3::text, false);
  ASSERT (SELECT operational_status FROM public.vehicles WHERE id = v1) = 'activo', 'T2 el vehículo no arranca activo';

  INSERT INTO public.vehicle_insurance_policies (vehicle_id, insurer_company_id, policy_number, starts_on, expires_on)
  VALUES (v1, c, 'POL-1', current_date - 340, current_date + 20),
         (v3, c, 'POL-3', current_date - 400, current_date - 35);
  BEGIN INSERT INTO public.vehicle_insurance_policies (vehicle_id, insurer_company_id, policy_number, starts_on, expires_on)
        VALUES (v1, c, 'POL-X', current_date, current_date - 1);
    ASSERT false, 'T2 una póliza que vence antes de empezar';
  EXCEPTION WHEN check_violation THEN NULL; END;
  INSERT INTO public.vehicle_services (vehicle_id, serviced_on, odometer_km) VALUES (v1, current_date - 200, 50000);
  BEGIN INSERT INTO public.vehicle_services (vehicle_id, serviced_on, odometer_km) VALUES (v1, current_date + 1, 51000);
    ASSERT false, 'T2 un servicio en el futuro';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.vehicle_services SET odometer_km = 1 WHERE vehicle_id = v1;
    ASSERT false, 'T2 se editó un servicio';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  ASSERT (SELECT available AND policy_expiring_soon AND next_service_km = 60000 AND service_due_by_date
                 AND next_service_on = (current_date - 200 + interval '6 months')::date
            FROM public.vehicle_status WHERE vehicle_id = v1),
         'T2 V1: disponible, póliza por vencer, servicio vencido por fecha y siguiente a 60,000 km (RN-VEH-03, 04)';
  ASSERT (SELECT is_rented AND available FROM public.vehicle_status WHERE vehicle_id = v2), 'T2 V2 rentado sin pólizas no queda disponible';
  ASSERT (SELECT NOT available AND unavailable_reason = 'poliza_vencida' FROM public.vehicle_status WHERE vehicle_id = v3),
         'T2 V3 con póliza vencida queda disponible (RN-VEH-04)';
  UPDATE public.vehicles SET operational_status = 'en_taller' WHERE id = v2;
END $$;
RESET ROLE;

-- T3 el Gestor documental carga documentos del vehículo; solo tipos de vehículo ---------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE f uuid; g uuid; v1 uuid := current_setting('t.v1')::uuid;
BEGIN
  INSERT INTO public.stored_files (bucket, path, original_name, mime_type, size_bytes, sha256, uploaded_by)
  VALUES ('vehicle-files', v1 || '/tarjeta.pdf', 'tarjeta.pdf', 'application/pdf', 100, repeat('a', 64), (SELECT auth.uid())) RETURNING id INTO f;
  INSERT INTO public.stored_files (bucket, path, original_name, mime_type, size_bytes, sha256, uploaded_by)
  VALUES ('vehicle-files', v1 || '/ine.pdf', 'ine.pdf', 'application/pdf', 100, repeat('b', 64), (SELECT auth.uid())) RETURNING id INTO g;
  INSERT INTO storage.objects (bucket_id, name) VALUES ('vehicle-files', v1 || '/tarjeta.pdf');
  INSERT INTO public.vehicle_documents (vehicle_id, document_type_code, file_id, issued_on, expires_on)
  VALUES (v1, 'tarjeta_circulacion', f, current_date - 100, current_date + 265);
  BEGIN INSERT INTO public.vehicle_documents (vehicle_id, document_type_code, file_id) VALUES (v1, 'ine', g);
    ASSERT false, 'T3 un documento de persona en un vehículo';
  EXCEPTION WHEN check_violation THEN NULL; END;
  ASSERT (SELECT next_document_expires_on = current_date + 265 AND NOT document_expired FROM public.vehicle_status WHERE vehicle_id = v1),
         'T3 el vencimiento del documento no aparece en el estado del vehículo';
END $$;
RESET ROLE;

-- T4 asignación semanal a equipos (RN-VEH-01, 08) ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('t.prueba'), 'email', 'prueba.nuevo@example.com', 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE lunes date := current_setting('t.lunes')::date; t1 uuid := current_setting('t.t1')::uuid; t2 uuid := current_setting('t.t2')::uuid;
        v1 uuid := current_setting('t.v1')::uuid; v2 uuid := current_setting('t.v2')::uuid; v3 uuid := current_setting('t.v3')::uuid;
BEGIN
  -- quien asigna equipos no registra pólizas (no tiene «Vehículos · Crear y editar»)
  BEGIN INSERT INTO public.vehicle_insurance_policies (vehicle_id, insurer_company_id, policy_number, starts_on, expires_on)
        VALUES (v1, current_setting('t.aseguradora')::uuid, 'POL-S', current_date, current_date + 1);
    ASSERT false, 'T4 el supervisor registró una póliza';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  INSERT INTO public.vehicle_assignments (vehicle_id, team_id, week_start, assigned_by) VALUES (v1, t1, lunes, '02943747-e646-4f85-9513-79b789b53c7b');
  ASSERT (SELECT assigned_by = (SELECT auth.uid()) FROM public.vehicle_assignments WHERE vehicle_id = v1), 'T4 no quedó quién asignó';
  ASSERT (SELECT week_team_id = t1 AND week_zone_code IS NOT DISTINCT FROM current_setting('t.zona') FROM public.vehicle_status WHERE vehicle_id = v1),
         'T4 la semana no muestra el equipo y la zona del parque';
  BEGIN INSERT INTO public.vehicle_assignments (vehicle_id, team_id, week_start, assigned_by) VALUES (v1, t2, lunes, (SELECT auth.uid()));
    ASSERT false, 'T4 el mismo vehículo en dos equipos la misma semana';
  EXCEPTION WHEN unique_violation THEN NULL; END;
  BEGIN INSERT INTO public.vehicle_assignments (vehicle_id, team_id, week_start, assigned_by)
        VALUES ((SELECT id FROM public.vehicles WHERE license_plate = 'PRB-001'), t1, lunes + 7, (SELECT auth.uid()));
    INSERT INTO public.vehicle_assignments (vehicle_id, team_id, week_start, assigned_by)
        VALUES ((SELECT id FROM public.vehicles WHERE license_plate = 'PRB-004'), t1, lunes + 7, (SELECT auth.uid()));
    ASSERT false, 'T4 un equipo con dos vehículos la misma semana';
  EXCEPTION WHEN unique_violation THEN NULL; END;
  BEGIN INSERT INTO public.vehicle_assignments (vehicle_id, team_id, week_start, assigned_by) VALUES (v2, t2, lunes, (SELECT auth.uid()));
    ASSERT false, 'T4 se asignó un vehículo en taller (RN-VEH-08)';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.vehicle_assignments (vehicle_id, team_id, week_start, assigned_by) VALUES (v3, t2, lunes, (SELECT auth.uid()));
    ASSERT false, 'T4 se asignó un vehículo con póliza vencida (RN-VEH-04)';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.vehicle_assignments (vehicle_id, team_id, week_start, assigned_by) VALUES (v1, t2, lunes + 2, (SELECT auth.uid()));
    ASSERT false, 'T4 una semana que no empieza en lunes';
  EXCEPTION WHEN check_violation THEN NULL; END;
  -- uso de oficina: sin equipo
  INSERT INTO public.vehicle_assignments (vehicle_id, team_id, week_start, assigned_by) VALUES (v1, NULL, lunes + 14, (SELECT auth.uid()));
END $$;
RESET ROLE;
INSERT INTO public.vehicle_assignments (vehicle_id, team_id, week_start, assigned_by)
VALUES (current_setting('t.v1')::uuid, current_setting('t.t2')::uuid, current_setting('t.lunes')::date - 7, current_setting('t.prueba')::uuid);
SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('t.prueba'), 'email', 'prueba.nuevo@example.com', 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN DELETE FROM public.vehicle_assignments WHERE week_start = current_setting('t.lunes')::date - 7;
    ASSERT false, 'T4 se borró la asignación de una semana pasada';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T5 el técnico ve solo la camioneta de su equipo y no asigna; el cliente no ve nada (per_08) ----------------------------------
INSERT INTO public.vehicle_assignments (vehicle_id, team_id, week_start, assigned_by)
SELECT current_setting('t.v1')::uuid, pt.team_id, current_setting('t.lunes')::date + 28, current_setting('t.prueba')::uuid
  FROM public.project_technicians pt JOIN public.collaborators c ON c.id = pt.collaborator_id
 WHERE c.user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64' AND pt.is_active AND pt.team_id IS NOT NULL
 ORDER BY pt.team_id LIMIT 1;
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.vehicle_status WHERE license_plate LIKE 'PRB-%') = 1, 'T5 el técnico no ve solo la camioneta de su equipo';
  BEGIN INSERT INTO public.vehicle_assignments (vehicle_id, week_start, assigned_by)
        VALUES (current_setting('t.v1')::uuid, current_setting('t.lunes')::date + 21, (SELECT auth.uid()));
    ASSERT false, 'T5 un técnico asignó un vehículo';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","email":"demo@vindgroup.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.vehicle_status) + (SELECT count(*) FROM public.vehicle_insurance_policies)
       + (SELECT count(*) FROM public.vehicle_assignments) = 0, 'T5 el cliente ve vehículos';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de veh_01 (vehículos) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND (c.table_name IN ('vehicle_models', 'vehicle_insurance_policies', 'vehicle_services',
                    'vehicle_documents', 'vehicle_assignments')
                    OR (c.table_name = 'vehicles' AND c.column_name IN ('vehicle_model_id', 'rental_company_id', 'operational_status')))),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f')
              AND (con.conrelid IN ('public.vehicle_models'::regclass, 'public.vehicle_insurance_policies'::regclass,
                                    'public.vehicle_services'::regclass, 'public.vehicle_documents'::regclass,
                                    'public.vehicle_assignments'::regclass)
                   OR (con.conrelid = 'public.vehicles'::regclass AND con.confrelid IN ('public.vehicle_models'::regclass, 'public.companies'::regclass)))));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
