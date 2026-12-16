-- Pruebas de supabase/proposals/cal_01_informes.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/cal_01_informes.sql; sed '' docker/local-db/tests/29_cal_01_informes.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/29_cal_01_informes.sql
-- JOSE = técnico del equipo · FER fuera del equipo · KEVIN pasa a coordinador de palas · DANY = Calidad
-- ANNY = planner (registro «proyectos») · demo = cliente, ligado a un contacto de la empresa del proyecto · PRUEBA es supervisor (escribe clientes desde per_04)

BEGIN;

-- Escenario: un daño de un proyecto con equipo activo y con contactos de su cliente; JOSE entra al equipo, FER queda fuera;
-- la cuenta demo se liga a un contacto de esa empresa.
SELECT set_config('t.dano', (SELECT d.id::text FROM public.repair_damages d JOIN public.projects_backoffice p ON p.id = d.project_id
         WHERE EXISTS (SELECT 1 FROM public.project_teams t WHERE t.project_id = d.project_id AND t.is_active)
           AND EXISTS (SELECT 1 FROM public.company_contacts cc WHERE cc.company_id = p.client_id AND cc.is_active)
         ORDER BY d.id LIMIT 1), true);
SELECT set_config('t.proy', (SELECT project_id::text FROM public.repair_damages WHERE id = current_setting('t.dano')::uuid), true);
SELECT set_config('t.equipo', (SELECT id::text FROM public.project_teams WHERE project_id = current_setting('t.proy')::uuid AND is_active ORDER BY id LIMIT 1), true),
       set_config('t.jose', (SELECT id::text FROM public.collaborators WHERE user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64'), true),
       set_config('t.fer', (SELECT id::text FROM public.collaborators WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8'), true),
       set_config('t.demo', 'ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6', true),
       set_config('t.prueba', (SELECT user_id::text FROM public.staff_members WHERE email = 'prueba.nuevo@example.com'), true);
SELECT set_config('t.contacto', (SELECT cc.id::text FROM public.company_contacts cc JOIN public.projects_backoffice p ON p.client_id = cc.company_id
         WHERE p.id = current_setting('t.proy')::uuid AND cc.is_active ORDER BY cc.id LIMIT 1), true);
INSERT INTO public.project_technicians (project_id, collaborator_id, team_id, is_active)
VALUES (current_setting('t.proy')::uuid, current_setting('t.jose')::uuid, current_setting('t.equipo')::uuid, true)
ON CONFLICT (project_id, collaborator_id) DO UPDATE SET team_id = EXCLUDED.team_id, is_active = true;
UPDATE public.project_technicians SET is_active = false
 WHERE project_id = current_setting('t.proy')::uuid AND collaborator_id = current_setting('t.fer')::uuid;
UPDATE public.company_contacts SET user_id = NULL WHERE user_id = current_setting('t.demo')::uuid;
UPDATE public.company_contacts SET user_id = current_setting('t.demo')::uuid WHERE id = current_setting('t.contacto')::uuid;

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'coord_palas'),
       public.set_user_role_key(current_setting('t.prueba')::uuid, 'supervisor');
RESET ROLE;

-- T1 estructura y privilegios ------------------------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['service_reports', 'service_report_versions', 'service_report_observations', 'service_ratings'] LOOP
    ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = ('public.' || t)::regclass), format('T1 %s sin RLS', t);
    ASSERT NOT has_table_privilege('anon', 'public.' || t, 'select'), format('T1 anon lee %s', t);
    ASSERT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = ('public.' || t)::regclass AND tgname = 'audit_capture_row_changes'),
           format('T1 %s sin auditoría', t);
  END LOOP;
  FOREACH t IN ARRAY ARRAY['service_reports', 'service_report_versions', 'service_report_observations'] LOOP
    ASSERT NOT has_table_privilege('authenticated', 'public.' || t, 'delete'), format('T1 se puede borrar en %s', t);
  END LOOP;
  ASSERT NOT has_function_privilege('anon', 'public.service_report_index()', 'execute'), 'T1 anon consulta el índice';
  ASSERT NOT EXISTS (SELECT 1 FROM public.company_contacts cc
                      WHERE cc.user_id IS NOT NULL
                        AND NOT EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = cc.user_id AND ur.role_key = 'client')),
         'T1 hay un contacto ligado a una cuenta que no es de cliente';
  ASSERT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'service-reports' AND NOT public), 'T1 falta el bucket privado';
  ASSERT NOT has_function_privilege('anon', 'public.sign_service_report(uuid, smallint, text, text, bigint, text)', 'execute'),
         'T1 anon puede firmar';
END $$;

-- T1b solo TI liga cuentas con contactos, y solo cuentas de cliente --------------------------------------------------------
SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('t.prueba'), 'email', 'prueba.nuevo@example.com', 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN UPDATE public.company_contacts SET user_id = NULL WHERE id = current_setting('t.contacto')::uuid;
    ASSERT false, 'T1b el supervisor cambió la liga de un contacto';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  UPDATE public.company_contacts SET job_title = 'Gerente de parque' WHERE id = current_setting('t.contacto')::uuid;
  ASSERT (SELECT job_title FROM public.company_contacts WHERE id = current_setting('t.contacto')::uuid) = 'Gerente de parque',
         'T1b el supervisor ya no puede editar el contacto';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN UPDATE public.company_contacts SET user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64' WHERE id = current_setting('t.contacto')::uuid;
    ASSERT false, 'T1b se ligó un técnico como contacto del cliente';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
RESET ROLE;

-- T2 el técnico del equipo sube el informe; FER, fuera del equipo, no; el cliente aún no lo ve ------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE r uuid; dano uuid := current_setting('t.dano')::uuid; proy uuid := current_setting('t.proy')::uuid;
BEGIN
  INSERT INTO public.service_reports (repair_damage_id, report_type, folio) VALUES (dano, 'reparacion', 'PRUEBA-CAL-001') RETURNING id INTO r;
  PERFORM set_config('t.rep', r::text, false);
  BEGIN INSERT INTO public.service_reports (project_id, report_type, folio) VALUES (proy, 'reparacion', 'PRUEBA-CAL-002');
    ASSERT false, 'T2 un informe de reparación sin daño';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.service_reports (repair_damage_id, report_type, folio) VALUES (dano, 'reparacion', 'PRUEBA-CAL-003');
    ASSERT false, 'T2 dos informes del mismo daño';
  EXCEPTION WHEN unique_violation THEN NULL; END;

  INSERT INTO public.service_report_versions (report_id, version_no) VALUES (r, 1);
  ASSERT (SELECT created_by FROM public.service_report_versions WHERE report_id = r AND version_no = 1) = (SELECT auth.uid()),
         'T2 no quedó quién subió la versión';
  BEGIN INSERT INTO public.service_report_versions (report_id, version_no) VALUES (r, 2);
    ASSERT false, 'T2 versión nueva con la anterior abierta';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.service_report_versions SET status = 'REVISION_COORDINADOR' WHERE report_id = r;
    ASSERT false, 'T2 el técnico se revisó solo';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE public.service_report_versions SET created_by = '21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9' WHERE report_id = r;
    ASSERT false, 'T2 se cambió quién subió la versión';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  INSERT INTO storage.objects (bucket_id, name) VALUES ('service-reports', r || '/1/informe.pdf');
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN INSERT INTO public.service_reports (project_id, report_type, folio) VALUES (current_setting('t.proy')::uuid, 'inspeccion', 'PRUEBA-CAL-004');
    ASSERT false, 'T2 FER, fuera del equipo, creó un informe';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  ASSERT (SELECT count(*) FROM public.service_reports WHERE folio LIKE 'PRUEBA-CAL-%') = 0, 'T2 FER ve el informe';
  ASSERT (SELECT count(*) FROM storage.objects WHERE bucket_id = 'service-reports') = 0, 'T2 FER ve el PDF';
  BEGIN INSERT INTO storage.objects (bucket_id, name) VALUES ('service-reports', current_setting('t.rep') || '/1/otro.pdf');
    ASSERT false, 'T2 FER subió un archivo al informe';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","email":"demo@vindgroup.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.service_reports WHERE folio LIKE 'PRUEBA-CAL-%') = 0, 'T2 el cliente ve un informe sin liberar';
  ASSERT (SELECT count(*) FROM public.service_report_index() WHERE folio LIKE 'PRUEBA-CAL-%') = 0, 'T2 el cliente lo ve en el índice';
END $$;
RESET ROLE;

-- T3 el coordinador revisa, observa y rechaza la versión 1 -------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE r uuid := current_setting('t.rep')::uuid; o uuid;
BEGIN
  ASSERT (SELECT count(*) FROM public.service_reports WHERE id = r) = 1, 'T3 el coordinador no ve el informe';
  ASSERT (SELECT count(*) FROM storage.objects WHERE bucket_id = 'service-reports') = 1, 'T3 el coordinador no ve el PDF';
  UPDATE public.service_report_versions SET status = 'REVISION_COORDINADOR' WHERE report_id = r AND version_no = 1;
  BEGIN UPDATE public.service_report_versions SET status = 'ACEPTADO' WHERE report_id = r AND version_no = 1;
    ASSERT false, 'T3 el coordinador aceptó sin pasar por Calidad';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE public.service_report_versions SET file_id = NULL WHERE report_id = r AND version_no = 1;
    ASSERT false, 'T3 se cambió el archivo en revisión';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  INSERT INTO public.service_report_observations (report_id, version_no, comment) VALUES (r, 1, 'Faltan fotos del laminado') RETURNING id INTO o;
  ASSERT (SELECT raised_by FROM public.service_report_observations WHERE id = o) = (SELECT auth.uid()), 'T3 no quedó quién observó';
  UPDATE public.service_report_versions SET status = 'RECHAZADO' WHERE report_id = r AND version_no = 1;
  BEGIN UPDATE public.service_report_versions SET status = 'REVISION_COORDINADOR' WHERE report_id = r AND version_no = 1;
    ASSERT false, 'T3 se reabrió una versión rechazada';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE public.service_report_observations SET resolved_at = now() WHERE id = o;
    ASSERT false, 'T3 se cerró una observación de una versión ya decidida';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
RESET ROLE;

-- T4 el técnico corrige en la versión 2; no puede observar ---------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE r uuid := current_setting('t.rep')::uuid;
BEGIN
  ASSERT (SELECT count(*) FROM public.service_report_observations WHERE report_id = r) = 1, 'T4 el técnico no ve qué corregir';
  BEGIN INSERT INTO public.service_report_versions (report_id, version_no) VALUES (r, 3);
    ASSERT false, 'T4 se saltó un número de versión';
  EXCEPTION WHEN check_violation THEN NULL; END;
  INSERT INTO public.service_report_versions (report_id, version_no) VALUES (r, 2);
  INSERT INTO storage.objects (bucket_id, name) VALUES ('service-reports', r || '/2/informe.pdf');
  BEGIN INSERT INTO public.service_report_observations (report_id, version_no, comment) VALUES (r, 2, 'Me observo solo');
    ASSERT false, 'T4 el técnico levantó una observación';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE r uuid := current_setting('t.rep')::uuid;
BEGIN
  UPDATE public.service_report_versions SET status = 'REVISION_COORDINADOR' WHERE report_id = r AND version_no = 2;
  UPDATE public.service_report_versions SET status = 'ENVIADO_A_CALIDAD' WHERE report_id = r AND version_no = 2;
  BEGIN UPDATE public.service_report_versions SET status = 'REVISION_CALIDAD' WHERE report_id = r AND version_no = 2;
    ASSERT false, 'T4 el coordinador tomó la revisión de Calidad';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T5 Calidad: observación abierta impide aceptar; al cerrarla acepta y libera; ya no cambia; índice; calificación ------------
SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE r uuid := current_setting('t.rep')::uuid; o uuid; p uuid := current_setting('t.proy')::uuid;
BEGIN
  UPDATE public.service_report_versions SET status = 'REVISION_CALIDAD' WHERE report_id = r AND version_no = 2;
  INSERT INTO public.service_report_observations (report_id, version_no, comment) VALUES (r, 2, 'Aclarar la tabla de espesores') RETURNING id INTO o;
  BEGIN UPDATE public.service_report_versions SET status = 'ACEPTADO' WHERE report_id = r AND version_no = 2;
    ASSERT false, 'T5 se aceptó con observaciones abiertas (RN-CAL-02)';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.service_report_observations SET comment = 'Otra cosa' WHERE id = o;
    ASSERT false, 'T5 se reescribió una observación';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  UPDATE public.service_report_observations SET resolved_at = now() WHERE id = o;
  UPDATE public.service_report_versions SET status = 'ACEPTADO' WHERE report_id = r AND version_no = 2;
  ASSERT (SELECT released_by = (SELECT auth.uid()) AND released_at IS NOT NULL FROM public.service_report_versions
           WHERE report_id = r AND version_no = 2), 'T5 no quedó quién liberó ni cuándo';
  BEGIN UPDATE public.service_report_versions SET status = 'RECHAZADO' WHERE report_id = r AND version_no = 2;
    ASSERT false, 'T5 se cambió una versión liberada';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN INSERT INTO public.service_report_versions (report_id, version_no) VALUES (r, 3);
    ASSERT false, 'T5 versión nueva sobre una liberada';
  EXCEPTION WHEN check_violation THEN NULL; END;

  ASSERT (SELECT last_version = 2 AND last_status = 'ACEPTADO' AND released_at IS NOT NULL
            FROM public.service_report_index() WHERE report_id = r), 'T5 el índice no muestra la última versión liberada';
  ASSERT (SELECT i.service_year IS NOT DISTINCT FROM extract(year FROM coalesce(p2.actual_start_date, p2.start_date))::integer
             AND i.client_id IS NOT DISTINCT FROM p2.client_id
            FROM public.service_report_index() i JOIN public.projects_backoffice p2 ON p2.id = i.project_id WHERE i.report_id = r),
         'T5 el índice no organiza por cliente y año del servicio (RN-CAL-03)';

  INSERT INTO public.service_ratings (project_id, score, comment) VALUES (p, 5, 'Encuesta de satisfacción');
  BEGIN INSERT INTO public.service_ratings (project_id, score) VALUES (p, 6);
    ASSERT false, 'T5 calificación fuera de 1 a 5';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
RESET ROLE;

-- T6 el cliente ve solo lo liberado, sin observaciones; firma una vez ----------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","email":"demo@vindgroup.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE r uuid := current_setting('t.rep')::uuid; firma text := current_setting('t.rep') || '/2/firma-cliente.png';
BEGIN
  ASSERT (SELECT count(*) FROM public.service_reports WHERE id = r) = 1, 'T6 el cliente no ve el informe liberado';
  ASSERT (SELECT count(*) FROM public.service_report_versions WHERE report_id = r) = 1, 'T6 el cliente ve versiones no liberadas';
  ASSERT (SELECT count(*) FROM public.service_report_observations WHERE report_id = r) = 0, 'T6 el cliente ve observaciones internas';
  ASSERT (SELECT count(*) FROM public.service_ratings) = 0, 'T6 el cliente ve calificaciones';
  ASSERT (SELECT array_agg(name ORDER BY name) FROM storage.objects WHERE bucket_id = 'service-reports') = ARRAY[r || '/2/informe.pdf'],
         'T6 el cliente no ve solo el PDF liberado';
  UPDATE public.service_report_versions SET status = 'RECHAZADO' WHERE report_id = r AND version_no = 2;
  ASSERT (SELECT status FROM public.service_report_versions WHERE report_id = r AND version_no = 2) = 'ACEPTADO',
         'T6 el cliente cambió el estado';
  BEGIN PERFORM public.sign_service_report(r, 2::smallint, firma, 'image/png', 2048, repeat('a', 64));
    ASSERT false, 'T6 se firmó sin subir la firma';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN PERFORM public.sign_service_report(r, 1::smallint, r || '/1/firma.png', 'image/png', 2048, repeat('a', 64));
    ASSERT false, 'T6 el cliente firmó una versión rechazada';
  EXCEPTION WHEN check_violation THEN NULL; END;
  INSERT INTO storage.objects (bucket_id, name) VALUES ('service-reports', firma);
  PERFORM public.sign_service_report(r, 2::smallint, firma, 'image/png', 2048, repeat('a', 64));
  ASSERT (SELECT client_signed_by = (SELECT auth.uid()) AND client_signed_at IS NOT NULL AND client_signature_file_id IS NOT NULL
            FROM public.service_report_versions WHERE report_id = r AND version_no = 2), 'T6 no quedó la firma del cliente';
  ASSERT (SELECT count(*) FROM public.stored_files WHERE path = firma) = 1, 'T6 el cliente no ve el archivo de su firma';
  BEGIN PERFORM public.sign_service_report(r, 2::smallint, firma, 'image/png', 2048, repeat('a', 64));
    ASSERT false, 'T6 el cliente firmó dos veces';
  EXCEPTION WHEN check_violation THEN NULL; END;
  ASSERT (SELECT client_signed_at IS NOT NULL AND last_version = 2 AND project_name IS NOT NULL FROM public.service_report_index() WHERE report_id = r),
         'T6 el índice del cliente no muestra su versión firmada con el nombre del proyecto';
  ASSERT (SELECT count(*) FROM public.service_report_index()) = 1, 'T6 el cliente ve informes de otros';

  -- califica él mismo, a nombre de su contacto; ve solo las suyas
  INSERT INTO public.service_ratings (project_id, rated_by, score, comment)
  VALUES (current_setting('t.proy')::uuid, current_setting('t.contacto')::uuid, 4, 'Buen servicio');
  BEGIN INSERT INTO public.service_ratings (project_id, score) VALUES (current_setting('t.proy')::uuid, 5);
    ASSERT false, 'T6 el cliente calificó sin su contacto';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  ASSERT (SELECT count(*) FROM public.service_ratings) = 1, 'T6 el cliente no ve solo su calificación';
END $$;
RESET ROLE;

-- T7 el portal (registro «proyectos») abre un informe de inspección; Calidad ve el PDF del técnico; JOSE no firma -----------
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  INSERT INTO public.service_reports (project_id, report_type, folio, due_on)
  VALUES (current_setting('t.proy')::uuid, 'inspeccion', 'PRUEBA-CAL-005', current_date + 5);
  BEGIN INSERT INTO public.service_reports (repair_damage_id, report_type, folio) VALUES (current_setting('t.dano')::uuid, 'mantenimiento', 'PRUEBA-CAL-006');
    ASSERT false, 'T7 un informe de mantenimiento colgado de un daño';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN PERFORM public.sign_service_report(current_setting('t.rep')::uuid, 2::smallint, current_setting('t.rep') || '/2/x.png', 'image/png', 1, repeat('b', 64));
    ASSERT false, 'T7 un técnico firmó como cliente';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  ASSERT (SELECT count(*) FROM public.service_ratings) = 0, 'T7 el técnico ve calificaciones';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de cal_01 (informes) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND (c.table_name IN ('service_reports', 'service_report_versions',
                                                                  'service_report_observations', 'service_ratings')
                                                 OR (c.table_name, c.column_name) = ('company_contacts', 'user_id'))),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f')
              AND (con.conrelid IN ('public.service_reports'::regclass, 'public.service_report_versions'::regclass,
                                    'public.service_report_observations'::regclass, 'public.service_ratings'::regclass)
                   OR (con.conrelid = 'public.company_contacts'::regclass AND con.contype = 'f'
                       AND con.conkey = ARRAY[(SELECT attnum FROM pg_attribute WHERE attrelid = 'public.company_contacts'::regclass
                                                                                 AND attname = 'user_id')]))));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
