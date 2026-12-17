-- Pruebas de supabase/proposals/cal_02_sgi.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/cal_02_sgi.sql; sed '' docker/local-db/tests/30_cal_02_sgi.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/30_cal_02_sgi.sql
-- DANY = Calidad (cabeza del área) · ANNY = aprobadora por puesto del proceso OPS · JOSE = personal en general
-- PRUEBA pasa a HSE (jefa de QHSE) · KEVIN pasa a hse_aux · demo = cliente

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

-- Desde per_02 ANNY se quedó sin puesto (el suyo ya no existe): dentro de la prueba le toca uno vigente
UPDATE public.collaborators SET job_position_id = (SELECT id FROM public.job_positions WHERE name = 'PLANNER DE PALAS Y VERTICALES')
 WHERE user_id = '77443e72-4006-4a46-97b6-67c015761db9' AND job_position_id IS NULL;

SELECT set_config('t.prueba', (SELECT user_id::text FROM public.staff_members WHERE email = 'prueba.nuevo@example.com'), true),
       set_config('t.puesto_anny', (SELECT job_position_id::text FROM public.collaborators WHERE user_id = '77443e72-4006-4a46-97b6-67c015761db9'), true),
       set_config('t.doc', 'bbbbbbbb-0000-5000-8000-000000000001', true),
       set_config('t.doc_hse', 'bbbbbbbb-0000-5000-8000-000000000002', true);

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key(current_setting('t.prueba')::uuid, 'hse'),
       public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'hse_aux');
RESET ROLE;

-- T1 estructura y privilegios ------------------------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['sgi_processes', 'controlled_documents', 'controlled_document_versions'] LOOP
    ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = ('public.' || t)::regclass), format('T1 %s sin RLS', t);
    ASSERT NOT has_table_privilege('anon', 'public.' || t, 'select'), format('T1 anon lee %s', t);
    ASSERT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = ('public.' || t)::regclass AND tgname = 'audit_capture_row_changes'),
           format('T1 %s sin auditoría', t);
  END LOOP;
  ASSERT NOT has_table_privilege('authenticated', 'public.controlled_documents', 'delete'), 'T1 se pueden borrar documentos';
  ASSERT NOT has_table_privilege('authenticated', 'public.controlled_document_versions', 'delete'), 'T1 se pueden borrar revisiones';
  ASSERT (SELECT reloptions::text FROM pg_class WHERE oid = 'public.controlled_document_revisions'::regclass) LIKE '%security_invoker=true%',
         'T1 la vista no respeta la RLS de quien consulta';
  ASSERT NOT has_table_privilege('anon', 'public.controlled_document_revisions', 'select'), 'T1 anon lee la vista';
  ASSERT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'sgi-documents' AND NOT public), 'T1 falta el bucket privado';
END $$;

-- T2 Calidad configura procesos y da de alta un documento; borrador y envío -----------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE d uuid := current_setting('t.doc')::uuid; f uuid;
BEGIN
  INSERT INTO public.sgi_processes (code, name, area, code_prefix, approver_job_position_id)
  VALUES ('OPS', 'Operaciones', 'calidad', 'P-OPS', current_setting('t.puesto_anny')::uuid),
         ('CAL', 'Calidad', 'calidad', 'P-CAL', NULL);
  BEGIN INSERT INTO public.sgi_processes (code, name, area, code_prefix) VALUES ('SST2', 'Seguridad', 'hse', 'P-SST2');
    ASSERT false, 'T2 Calidad configuró un proceso de HSE';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN INSERT INTO public.sgi_processes (code, name, area, code_prefix) VALUES ('OPS2', 'Otro', 'calidad', 'P-OPS');
    ASSERT false, 'T2 se repitió un prefijo';
  EXCEPTION WHEN unique_violation THEN NULL; END;

  INSERT INTO public.controlled_documents (id, area, process_code, code, title, kind)
  VALUES (d, 'calidad', 'OPS', 'P-OPS-01', 'Reparación de palas', 'procedimiento');
  BEGIN INSERT INTO public.controlled_documents (area, process_code, code, title, kind) VALUES ('calidad', 'CAL', 'P-OPS-01', 'Otro', 'formato');
    ASSERT false, 'T2 se repitió un código (RN-CAL-04)';
  EXCEPTION WHEN unique_violation THEN NULL; END;
  BEGIN INSERT INTO public.controlled_documents (area, process_code, code, title, kind) VALUES ('hse', 'OPS', 'P-OPS-02', 'Otro', 'formato');
    ASSERT false, 'T2 un documento con un área distinta a la de su proceso';
  EXCEPTION WHEN foreign_key_violation OR insufficient_privilege THEN NULL; END;
  BEGIN INSERT INTO public.controlled_documents (area, process_code, code, title, kind) VALUES ('calidad', 'CAL', 'P-CAL-09', 'Otro', 'memo');
    ASSERT false, 'T2 un tipo de documento fuera de la lista';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.controlled_documents SET code = 'P-OPS-99' WHERE id = d;
    ASSERT false, 'T2 se cambió el código de un documento (RN-CAL-04)';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  INSERT INTO public.stored_files (bucket, path, original_name, mime_type, size_bytes, sha256, uploaded_by)
  VALUES ('sgi-documents', d || '/0/P-OPS-01.pdf', 'P-OPS-01.pdf', 'application/pdf', 1000, repeat('a', 64), (SELECT auth.uid()))
  RETURNING id INTO f;
  INSERT INTO storage.objects (bucket_id, name) VALUES ('sgi-documents', d || '/0/P-OPS-01.pdf');
  INSERT INTO public.controlled_document_versions (document_id, revision_no, file_id) VALUES (d, 0, f);
  BEGIN UPDATE public.controlled_document_versions SET rejection_comment = 'x' WHERE document_id = d;
    ASSERT false, 'T2 se cambió algo distinto del archivo en el borrador';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  UPDATE public.controlled_document_versions SET status = 'EN_REVISION' WHERE document_id = d AND revision_no = 0;
  ASSERT (SELECT submitted_at IS NOT NULL FROM public.controlled_document_versions WHERE document_id = d AND revision_no = 0),
         'T2 no quedó cuándo se envió';
  BEGIN UPDATE public.controlled_document_versions SET status = 'APROBADO' WHERE document_id = d AND revision_no = 0;
    ASSERT false, 'T2 Calidad aprobó un documento cuyo aprobador es otro puesto';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T3 el personal ve el documento en el listado, pero no la revisión en curso -------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.controlled_documents WHERE id = current_setting('t.doc')::uuid) = 1, 'T3 el personal no ve el documento';
  ASSERT (SELECT count(*) FROM public.controlled_document_versions WHERE document_id = current_setting('t.doc')::uuid) = 0,
         'T3 el personal ve una revisión en curso';
  ASSERT (SELECT count(*) FROM storage.objects WHERE bucket_id = 'sgi-documents') = 0, 'T3 el personal ve el archivo en curso';
  BEGIN INSERT INTO public.controlled_documents (area, process_code, code, title, kind) VALUES ('calidad', 'CAL', 'P-CAL-01', 'X', 'formato');
    ASSERT false, 'T3 un técnico dio de alta un documento del SGI';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T4 la aprobadora por puesto ve la revisión y la aprueba; queda vigente ----------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE d uuid := current_setting('t.doc')::uuid;
BEGIN
  ASSERT (SELECT count(*) FROM public.controlled_document_versions WHERE document_id = d) = 1, 'T4 la aprobadora no ve la revisión';
  ASSERT (SELECT count(*) FROM storage.objects WHERE bucket_id = 'sgi-documents') = 1, 'T4 la aprobadora no ve el archivo';
  UPDATE public.controlled_document_versions SET status = 'APROBADO' WHERE document_id = d AND revision_no = 0;
  ASSERT (SELECT approved_by = (SELECT auth.uid()) AND approved_at IS NOT NULL FROM public.controlled_document_versions
           WHERE document_id = d AND revision_no = 0), 'T4 no quedó quién aprobó ni cuándo';
  BEGIN UPDATE public.controlled_document_versions SET status = 'RECHAZADO', rejection_comment = 'x' WHERE document_id = d AND revision_no = 0;
    ASSERT false, 'T4 se cambió una revisión aprobada';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT revision_state FROM public.controlled_document_revisions WHERE document_id = current_setting('t.doc')::uuid) = 'VIGENTE',
         'T4 el personal no ve la revisión vigente';
  ASSERT (SELECT count(*) FROM storage.objects WHERE bucket_id = 'sgi-documents') = 1, 'T4 el personal no ve el archivo vigente';
  ASSERT (SELECT count(*) FROM public.stored_files WHERE bucket = 'sgi-documents') = 1, 'T4 el personal no ve el registro del archivo';
END $$;
RESET ROLE;

-- T5 nueva revisión: rechazada con comentario, luego otra aprobada; la anterior queda obsoleta ---------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE d uuid := current_setting('t.doc')::uuid; f1 uuid; f2 uuid;
BEGIN
  INSERT INTO public.stored_files (bucket, path, original_name, mime_type, size_bytes, sha256, uploaded_by)
  VALUES ('sgi-documents', d || '/1/P-OPS-01.pdf', 'P-OPS-01.pdf', 'application/pdf', 1000, repeat('b', 64), (SELECT auth.uid())) RETURNING id INTO f1;
  INSERT INTO public.stored_files (bucket, path, original_name, mime_type, size_bytes, sha256, uploaded_by)
  VALUES ('sgi-documents', d || '/2/P-OPS-01.pdf', 'P-OPS-01.pdf', 'application/pdf', 1000, repeat('c', 64), (SELECT auth.uid())) RETURNING id INTO f2;
  PERFORM set_config('t.f2', f2::text, false);
  BEGIN INSERT INTO public.controlled_document_versions (document_id, revision_no, file_id) VALUES (d, 3, f1);
    ASSERT false, 'T5 se saltó un número de revisión';
  EXCEPTION WHEN check_violation THEN NULL; END;
  INSERT INTO public.controlled_document_versions (document_id, revision_no, file_id) VALUES (d, 1, f1);
  BEGIN INSERT INTO public.controlled_document_versions (document_id, revision_no, file_id) VALUES (d, 2, f2);
    ASSERT false, 'T5 dos revisiones abiertas a la vez';
  EXCEPTION WHEN check_violation THEN NULL; END;
  UPDATE public.controlled_document_versions SET status = 'EN_REVISION' WHERE document_id = d AND revision_no = 1;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE d uuid := current_setting('t.doc')::uuid;
BEGIN
  BEGIN UPDATE public.controlled_document_versions SET status = 'RECHAZADO' WHERE document_id = d AND revision_no = 1;
    ASSERT false, 'T5 se rechazó sin comentario';
  EXCEPTION WHEN check_violation THEN NULL; END;
  UPDATE public.controlled_document_versions SET status = 'RECHAZADO', rejection_comment = 'Falta el paso de curado'
   WHERE document_id = d AND revision_no = 1;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE d uuid := current_setting('t.doc')::uuid;
BEGIN
  BEGIN UPDATE public.controlled_document_versions SET status = 'EN_REVISION' WHERE document_id = d AND revision_no = 1;
    ASSERT false, 'T5 se reabrió una revisión rechazada';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  INSERT INTO public.controlled_document_versions (document_id, revision_no, file_id) VALUES (d, 2, current_setting('t.f2')::uuid);
  UPDATE public.controlled_document_versions SET status = 'EN_REVISION' WHERE document_id = d AND revision_no = 2;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
UPDATE public.controlled_document_versions SET status = 'APROBADO' WHERE document_id = current_setting('t.doc')::uuid AND revision_no = 2;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT string_agg(revision_no || ':' || revision_state, ',' ORDER BY revision_no) FROM public.controlled_document_revisions
           WHERE document_id = current_setting('t.doc')::uuid) = '0:OBSOLETA,1:RECHAZADO,2:VIGENTE',
         'T5 Calidad no ve la historia con vigente, obsoleta y rechazada';
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT string_agg(revision_no || ':' || revision_state, ',') FROM public.controlled_document_revisions
           WHERE document_id = current_setting('t.doc')::uuid) = '2:VIGENTE', 'T5 el personal ve algo distinto de la vigente';
END $$;
RESET ROLE;

-- T6 HSE: la jefa de QHSE configura y aprueba; hse_aux captura pero no aprueba; Calidad no escribe en HSE -------------------
SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('t.prueba'), 'email', 'prueba.nuevo@example.com', 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
INSERT INTO public.sgi_processes (code, name, area, code_prefix) VALUES ('SST', 'Seguridad y salud', 'hse', 'HSE-SST');
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE d uuid := current_setting('t.doc_hse')::uuid; f uuid;
BEGIN
  BEGIN INSERT INTO public.sgi_processes (code, name, area, code_prefix) VALUES ('AMB', 'Ambiental', 'hse', 'HSE-AMB');
    ASSERT false, 'T6 hse_aux configuró un proceso';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN INSERT INTO public.controlled_documents (area, process_code, code, title, kind) VALUES ('calidad', 'CAL', 'P-CAL-02', 'X', 'formato');
    ASSERT false, 'T6 hse_aux dio de alta un documento de Calidad (RN-CAL-08)';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  INSERT INTO public.controlled_documents (id, area, process_code, code, title, kind)
  VALUES (d, 'hse', 'SST', 'HSE-SST-04', 'Trabajo en alturas', 'instructivo');
  INSERT INTO public.stored_files (bucket, path, original_name, mime_type, size_bytes, sha256, uploaded_by)
  VALUES ('sgi-documents', d || '/3/HSE-SST-04.pdf', 'HSE-SST-04.pdf', 'application/pdf', 900, repeat('d', 64), (SELECT auth.uid())) RETURNING id INTO f;
  INSERT INTO storage.objects (bucket_id, name) VALUES ('sgi-documents', d || '/3/HSE-SST-04.pdf');
  -- se carga en su revisión actual (3): la primera revisión puede llevar cualquier número
  INSERT INTO public.controlled_document_versions (document_id, revision_no, file_id) VALUES (d, 3, f);
  UPDATE public.controlled_document_versions SET status = 'EN_REVISION' WHERE document_id = d;
  BEGIN UPDATE public.controlled_document_versions SET status = 'APROBADO' WHERE document_id = d;
    ASSERT false, 'T6 hse_aux aprobó un documento (RN-HSE-09)';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('t.prueba'), 'email', 'prueba.nuevo@example.com', 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
UPDATE public.controlled_document_versions SET status = 'APROBADO' WHERE document_id = current_setting('t.doc_hse')::uuid;
DO $$ BEGIN
  ASSERT (SELECT approved_by = (SELECT auth.uid()) FROM public.controlled_document_versions
           WHERE document_id = current_setting('t.doc_hse')::uuid), 'T6 la jefa de QHSE no aprobó';
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  UPDATE public.controlled_documents SET title = 'Cambiado por Calidad' WHERE id = current_setting('t.doc_hse')::uuid;
  ASSERT (SELECT title FROM public.controlled_documents WHERE id = current_setting('t.doc_hse')::uuid) = 'Trabajo en alturas',
         'T6 Calidad modificó un documento de HSE';
  ASSERT (SELECT count(*) FROM public.controlled_document_revisions WHERE document_id = current_setting('t.doc_hse')::uuid AND revision_state = 'VIGENTE') = 1,
         'T6 Calidad no ve la vigente de HSE en el listado maestro';
END $$;
RESET ROLE;

-- T7 el cliente no ve nada --------------------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","email":"demo@vindgroup.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.controlled_documents) = 0, 'T7 el cliente ve documentos';
  ASSERT (SELECT count(*) FROM public.controlled_document_revisions) = 0, 'T7 el cliente ve el listado maestro';
  ASSERT (SELECT count(*) FROM storage.objects WHERE bucket_id = 'sgi-documents') = 0, 'T7 el cliente ve archivos del SGI';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de cal_02 (SGI) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND c.table_name IN ('sgi_processes', 'controlled_documents', 'controlled_document_versions')),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f')
              AND con.conrelid IN ('public.sgi_processes'::regclass, 'public.controlled_documents'::regclass,
                                   'public.controlled_document_versions'::regclass)));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
