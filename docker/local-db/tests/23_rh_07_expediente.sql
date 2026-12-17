-- Pruebas de supabase/proposals/rh_07_expediente.sql. Todo se revierte (ROLLBACK). No imprime datos personales.
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/rh_07_expediente.sql; sed '' docker/local-db/tests/23_rh_07_expediente.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/23_rh_07_expediente.sql
-- DEV = dev.local (TI) · KEVIN pasa a RH dentro de la prueba · FER = técnico

BEGIN;

-- Colaboradores de prueba: X con identidad migrada; Y y Z sin consentimiento ni sangre
SELECT set_config('t.x', (SELECT collaborator_id::text FROM public.collaborator_identity ORDER BY collaborator_id LIMIT 1), true),
       set_config('t.y', (SELECT c.id::text FROM public.collaborators c WHERE c.is_active
                            AND NOT EXISTS (SELECT 1 FROM public.collaborator_health h WHERE h.collaborator_id = c.id) ORDER BY c.id LIMIT 1), true),
       set_config('t.z', (SELECT c.id::text FROM public.collaborators c WHERE c.is_active
                            AND NOT EXISTS (SELECT 1 FROM public.collaborator_health h WHERE h.collaborator_id = c.id) ORDER BY c.id DESC LIMIT 1), true),
       set_config('t.n_ident', (SELECT count(*) FROM public.collaborator_identity)::text, true);  -- todas las que hay (RH debe verlas)

-- T1 estructura y privilegios ------------------------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['document_types', 'collaborator_identity', 'collaborator_health', 'collaborator_consents', 'collaborator_documents'] LOOP
    ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = ('public.' || t)::regclass), format('T1 %s sin RLS', t);
    ASSERT NOT has_table_privilege('anon', 'public.' || t, 'select'), format('T1 anon lee %s', t);
  END LOOP;
  ASSERT (SELECT array_agg(DISTINCT role_key) FROM public.role_permissions WHERE module_code = 'personal_data' AND action = 'write')
       = ARRAY['hr_admin'], 'T1 datos personales: solo RH los escribe';
  ASSERT (SELECT bool_and(role_key IN ('hr_admin', 'direccion')) FROM public.role_permissions WHERE module_code = 'personal_data'),
         'T1 datos personales: solo RH y Dirección los leen (RN-PER-05)';
  ASSERT (SELECT NOT public FROM storage.buckets WHERE id = 'hr-documents'), 'T1 el bucket del expediente no es privado';
  ASSERT NOT has_function_privilege('anon', 'public.get_collaborator_personal_record(uuid)', 'execute'), 'T1 anon abre expedientes';
END $$;

-- T2 migración del respaldo (solo conteos) -----------------------------------------------------------------------------
DO $$
BEGIN
  -- conteos después de per_02 (más lo que rh_13 respaldó al borrar a los activos sin puesto) (16-dic: se borraron los 144 inactivos); al migrar eran 191 CURP, 188 RFC, 183 NSS y 178 tipos de sangre
  ASSERT (SELECT count(*) FROM public.collaborator_identity) + (SELECT count(*) FROM legacy_archive.collaborator_identity_pre_rh13) = 83, 'T2 deben quedar las 83 CURP válidas de los activos';
  ASSERT (SELECT count(rfc) FROM public.collaborator_identity) + (SELECT count(rfc) FROM legacy_archive.collaborator_identity_pre_rh13) = 81, 'T2 RFC válidos y sin repetir';
  ASSERT (SELECT count(nss) FROM public.collaborator_identity) + (SELECT count(nss) FROM legacy_archive.collaborator_identity_pre_rh13) = 82, 'T2 NSS válidos y sin repetir';
  ASSERT (SELECT count(*) FROM public.collaborator_health) + (SELECT count(*) FROM legacy_archive.collaborator_health_pre_rh13) = 71, 'T2 tipos de sangre normalizados';
END $$;
SELECT count(*) AS identidades, count(rfc) AS con_rfc, count(nss) AS con_nss FROM public.collaborator_identity;

-- T3 TI ya no ve datos personales (RN-PER-05) --------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.collaborator_identity) = 0, 'T3 TI ve CURP, RFC o NSS';
  ASSERT (SELECT count(*) FROM public.collaborator_health) = 0, 'T3 TI ve datos de salud';
  BEGIN PERFORM public.get_collaborator_personal_record(current_setting('t.x')::uuid); ASSERT false, 'T3 TI abrió un expediente';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  -- TI sigue pudiendo cambiar roles: pasa a KEVIN a RH para el resto de la prueba
  PERFORM public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'hr_admin');
END $$;
RESET ROLE;

-- T4 RH abre el expediente (queda registrado) y captura -----------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE r jsonb; y uuid := current_setting('t.y')::uuid; z uuid := current_setting('t.z')::uuid; f uuid; f2 uuid;
BEGIN
  r := public.get_collaborator_personal_record(current_setting('t.x')::uuid);
  ASSERT r -> 'identity' ->> 'curp' IS NOT NULL, 'T4 RH no ve la CURP';
  ASSERT (SELECT count(*) FROM public.collaborator_identity) = current_setting('t.n_ident')::int, 'T4 RH no ve las identidades';

  BEGIN INSERT INTO public.collaborator_health VALUES (y, 'O+'); ASSERT false, 'T4 se capturó sangre sin consentimiento';
  EXCEPTION WHEN check_violation THEN NULL; END;
  INSERT INTO public.collaborator_consents (collaborator_id, consent_type, granted_on) VALUES (y, 'datos_salud', current_date);
  INSERT INTO public.collaborator_health VALUES (y, 'O+');

  INSERT INTO public.stored_files (bucket, path, original_name, mime_type, size_bytes, sha256, uploaded_by)
  VALUES ('hr-documents', y || '/estudios.pdf', 'estudios.pdf', 'application/pdf', 1000, repeat('1', 64), (SELECT auth.uid()))
  RETURNING id INTO f;
  INSERT INTO storage.objects (bucket_id, name) VALUES ('hr-documents', y || '/estudios.pdf');
  INSERT INTO public.collaborator_documents (collaborator_id, document_type_code, file_id, issued_on) VALUES (y, 'estudios_medicos', f, current_date);

  INSERT INTO public.stored_files (bucket, path, original_name, mime_type, size_bytes, sha256, uploaded_by)
  VALUES ('hr-documents', z || '/estudios.pdf', 'estudios.pdf', 'application/pdf', 1000, repeat('2', 64), (SELECT auth.uid()))
  RETURNING id INTO f2;
  BEGIN INSERT INTO public.collaborator_documents (collaborator_id, document_type_code, file_id) VALUES (z, 'estudios_medicos', f2);
    ASSERT false, 'T4 se subió un estudio médico sin consentimiento (RN-RH-08)';
  EXCEPTION WHEN check_violation THEN NULL; END;

  INSERT INTO public.document_types (code, name, applies_to) VALUES ('tarjeta_circulacion', 'Tarjeta de circulación', 'vehicle')
  ON CONFLICT (code) DO NOTHING;  -- veh_01 ya la siembra
  BEGIN INSERT INTO public.collaborator_documents (collaborator_id, document_type_code, file_id) VALUES (z, 'tarjeta_circulacion', f2);
    ASSERT false, 'T4 entró un documento de vehículo al expediente';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.collaborator_identity (collaborator_id, curp) VALUES (z, 'no-es-curp'); ASSERT false, 'T4 aceptó una CURP inválida';
  EXCEPTION WHEN check_violation OR unique_violation THEN NULL; END;

  ASSERT (SELECT missing_count FROM public.collaborator_document_pending() WHERE collaborator_id = y) = 6,
         'T4 al subir el estudio médico debían faltar 6 documentos';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{}', true);
DO $$ BEGIN
  ASSERT EXISTS (SELECT 1 FROM public.audit_logs WHERE action = 'READ' AND table_name = 'public.collaborator_identity'
                  AND record_id = current_setting('t.x') AND user_id = '02943747-e646-4f85-9513-79b789b53c7b'),
         'T4 abrir el expediente no quedó en la auditoría';
END $$;

-- T5 el técnico ve los tipos y los pendientes, pero ningún dato personal ------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.document_types) >= 7, 'T5 el técnico no ve los tipos de documento';
  ASSERT (SELECT count(*) FROM public.collaborator_identity) = 0, 'T5 el técnico ve datos personales';
  ASSERT (SELECT count(*) FROM public.collaborator_documents) = 0, 'T5 el técnico ve documentos del expediente';
  ASSERT (SELECT count(*) FROM storage.objects WHERE bucket_id = 'hr-documents') = 0, 'T5 el técnico ve archivos del expediente';
  ASSERT (SELECT count(*) FROM public.collaborator_document_pending()) > 0, 'T5 el técnico no ve quién tiene pendientes';
  BEGIN INSERT INTO storage.objects (bucket_id, name) VALUES ('hr-documents', 'x/y.pdf'); ASSERT false, 'T5 el técnico subió al expediente';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de rh_07 (expediente) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND c.table_name IN ('document_types', 'collaborator_identity', 'collaborator_health',
                                                                 'collaborator_consents', 'collaborator_documents')),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f')
              AND con.conrelid IN ('public.document_types'::regclass, 'public.collaborator_identity'::regclass,
                                   'public.collaborator_health'::regclass, 'public.collaborator_consents'::regclass,
                                   'public.collaborator_documents'::regclass)));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
