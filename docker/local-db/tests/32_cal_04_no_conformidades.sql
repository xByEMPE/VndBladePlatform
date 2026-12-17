-- Pruebas de supabase/proposals/cal_04_no_conformidades.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/cal_04_no_conformidades.sql; sed '' docker/local-db/tests/32_cal_04_no_conformidades.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/32_cal_04_no_conformidades.sql
-- DANY = Calidad · PRUEBA pasa a HSE (jefa de QHSE) · KEVIN pasa a hse_aux · ANNY pasa a coordinador de palas
-- JOSE = responsable de una acción · FER = personal sin relación · demo = cliente

BEGIN;

SELECT set_config('t.proy', (SELECT p.id::text FROM public.projects_backoffice p
         WHERE EXISTS (SELECT 1 FROM public.company_contacts cc WHERE cc.company_id = p.client_id AND cc.is_active)
         ORDER BY p.id LIMIT 1), true);
SELECT set_config('t.cliente', (SELECT client_id::text FROM public.projects_backoffice WHERE id = current_setting('t.proy')::uuid), true);
SELECT set_config('t.contacto', (SELECT id::text FROM public.company_contacts WHERE company_id = current_setting('t.cliente')::uuid AND is_active ORDER BY id LIMIT 1), true),
       set_config('t.otro_contacto', (SELECT id::text FROM public.company_contacts WHERE company_id <> current_setting('t.cliente')::uuid ORDER BY id LIMIT 1), true),
       set_config('t.otra_empresa', (SELECT id::text FROM public.companies WHERE id <> current_setting('t.cliente')::uuid ORDER BY id LIMIT 1), true),
       set_config('t.jose', (SELECT id::text FROM public.collaborators WHERE user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64'), true),
       set_config('t.prueba', (SELECT user_id::text FROM public.staff_members WHERE email = 'prueba.nuevo@example.com'), true);

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key(current_setting('t.prueba')::uuid, 'hse'),
       public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'hse_aux'),
       public.set_user_role_key('77443e72-4006-4a46-97b6-67c015761db9', 'coord_palas');
RESET ROLE;

-- T1 estructura, privilegios y orígenes ------------------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['nonconformity_origins', 'nonconformities', 'nonconformity_causes', 'corrective_actions',
                           'corrective_action_files', 'corrective_action_reschedules', 'customer_complaints'] LOOP
    ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = ('public.' || t)::regclass), format('T1 %s sin RLS', t);
    ASSERT NOT has_table_privilege('anon', 'public.' || t, 'select'), format('T1 anon lee %s', t);
    ASSERT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = ('public.' || t)::regclass AND tgname = 'audit_capture_row_changes'),
           format('T1 %s sin auditoría', t);
  END LOOP;
  FOREACH t IN ARRAY ARRAY['nonconformities', 'corrective_actions', 'corrective_action_files', 'corrective_action_reschedules',
                           'customer_complaints'] LOOP
    ASSERT NOT has_table_privilege('authenticated', 'public.' || t, 'delete'), format('T1 se puede borrar en %s', t);
  END LOOP;
  ASSERT NOT has_table_privilege('authenticated', 'public.corrective_action_reschedules', 'update'), 'T1 una reprogramación se puede editar';
  ASSERT (SELECT bool_and(reloptions::text LIKE '%security_invoker=true%') FROM pg_class
           WHERE oid IN ('public.nonconformity_status'::regclass, 'public.corrective_action_status'::regclass)),
         'T1 las vistas no respetan la RLS de quien consulta';
  ASSERT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'nc-evidence' AND NOT public), 'T1 falta el bucket privado';
  ASSERT (SELECT string_agg(code || ':' || area, ',' ORDER BY code) FROM public.nonconformity_origins)
       = 'auditoria:ambas,cliente:ambas,inspeccion_hse:hse,interna:ambas,retrabajo:calidad', 'T1 los orígenes no son los de arranque';
END $$;

-- T2 Calidad registra NC: folio, reportó, empresa del proyecto y validaciones -------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE n1 uuid; n2 uuid; p uuid := current_setting('t.proy')::uuid;
BEGIN
  INSERT INTO public.nonconformities (area, folio, origin_code, project_id, description, detected_on, reported_by)
  VALUES ('calidad', 'X', 'cliente', p, 'El cliente reporta laminado con burbujas en la pala B', current_date - 2,
          '77443e72-4006-4a46-97b6-67c015761db9') RETURNING id INTO n1;
  PERFORM set_config('t.nc1', n1::text, false);
  ASSERT (SELECT folio ~ ('^NC-CAL-' || to_char(current_date, 'YYYY') || '-[0-9]{3}$') AND reported_by = (SELECT auth.uid())
             AND company_id = current_setting('t.cliente')::uuid FROM public.nonconformities WHERE id = n1),
         'T2 no quedaron folio automático, quién reportó y la empresa del proyecto';
  INSERT INTO public.nonconformities (area, folio, origin_code, description, detected_on, reported_by, kpi_code)
  VALUES ('calidad', 'X', 'interna', 'CAL-07 en rojo en noviembre', current_date, (SELECT auth.uid()), 'CAL-07') RETURNING id INTO n2;
  ASSERT (SELECT substring(b.folio FROM 13)::int = substring(a.folio FROM 13)::int + 1
            FROM public.nonconformities a, public.nonconformities b WHERE a.id = n1 AND b.id = n2), 'T2 el folio no es consecutivo';

  BEGIN INSERT INTO public.nonconformities (area, folio, origin_code, description, detected_on, reported_by)
        VALUES ('calidad', 'X', 'inspeccion_hse', 'x', current_date, (SELECT auth.uid()));
    ASSERT false, 'T2 una NC de Calidad con origen de HSE';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.nonconformities (area, folio, origin_code, description, detected_on, reported_by, kpi_code)
        VALUES ('calidad', 'X', 'interna', 'x', current_date, (SELECT auth.uid()), 'SEG-01');
    ASSERT false, 'T2 una NC de Calidad ligada a un indicador de HSE';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.nonconformities (area, folio, origin_code, project_id, company_id, description, detected_on, reported_by)
        VALUES ('calidad', 'X', 'cliente', p, current_setting('t.otra_empresa')::uuid, 'x', current_date, (SELECT auth.uid()));
    ASSERT false, 'T2 una NC con una empresa que no es el cliente del proyecto';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.nonconformities (area, folio, origin_code, description, detected_on, reported_by)
        VALUES ('calidad', 'X', 'interna', 'x', current_date + 1, (SELECT auth.uid()));
    ASSERT false, 'T2 una NC detectada en el futuro';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.nonconformities (area, folio, origin_code, description, detected_on, reported_by, verified_on, closed_at)
        VALUES ('calidad', 'X', 'interna', 'x', current_date, (SELECT auth.uid()), current_date, now());
    ASSERT false, 'T2 una NC que nace cerrada';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.nonconformities SET folio = 'NC-CAL-1999-001' WHERE id = n1;
    ASSERT false, 'T2 se cambió un folio';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN INSERT INTO public.nonconformities (area, folio, origin_code, description, detected_on, reported_by)
        VALUES ('calidad', 'X', 'interna', 'x', current_date, '5f4615a4-c138-49ba-9485-710f46b6fdc8');
    ASSERT false, 'T2 un técnico sin permiso registró una NC';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  ASSERT (SELECT count(*) FROM public.nonconformities) = 0, 'T2 un técnico sin relación ve NC';
END $$;
RESET ROLE;

-- T3 el coordinador de palas registra un retrabajo (RN-KPI-12), pero nada más ------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE r uuid;
BEGIN
  INSERT INTO public.nonconformities (area, folio, origin_code, project_id, description, detected_on, reported_by)
  VALUES ('calidad', 'X', 'retrabajo', current_setting('t.proy')::uuid, 'Retrabajo: lijado fuera de tolerancia', current_date,
          (SELECT auth.uid())) RETURNING id INTO r;
  PERFORM set_config('t.retrabajo', r::text, false);
  ASSERT (SELECT count(*) FROM public.nonconformities) = 1, 'T3 el coordinador no ve solo la NC que reportó';
  BEGIN INSERT INTO public.nonconformities (area, folio, origin_code, description, detected_on, reported_by)
        VALUES ('calidad', 'X', 'interna', 'x', current_date, (SELECT auth.uid()));
    ASSERT false, 'T3 el coordinador registró una NC que no es retrabajo';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  UPDATE public.nonconformities SET containment = 'otra cosa' WHERE id = r;
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT containment IS NULL FROM public.nonconformities WHERE id = current_setting('t.retrabajo')::uuid),
         'T3 el coordinador siguió el ciclo de una NC (es de Calidad)';
END $$;

-- T4 ciclo de la NC del cliente: contención, Ishikawa, acción, reprogramación, evidencia, verificación, validación y cierre ----
SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE n uuid := current_setting('t.nc1')::uuid; a uuid;
BEGIN
  BEGIN UPDATE public.nonconformities SET verified_on = current_date WHERE id = n;
    ASSERT false, 'T4 se verificó sin contención ni causa raíz';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.nonconformity_causes (nonconformity_id, seq, cause_text) VALUES (n, 1, 'x');
    ASSERT false, 'T4 una causa sin método elegido';
  EXCEPTION WHEN check_violation THEN NULL; END;
  UPDATE public.nonconformities SET containment = 'Se detuvo el laminado en la pala B', root_cause_method = 'ishikawa',
         response_due_on = current_date + 5 WHERE id = n;
  BEGIN INSERT INTO public.nonconformity_causes (nonconformity_id, seq, cause_text) VALUES (n, 1, 'Resina vencida');
    ASSERT false, 'T4 una causa de Ishikawa sin su 6M';
  EXCEPTION WHEN check_violation THEN NULL; END;
  INSERT INTO public.nonconformity_causes (nonconformity_id, seq, category, cause_text) VALUES (n, 1, 'material', 'Resina vencida');
  BEGIN UPDATE public.nonconformities SET root_cause_method = 'cinco_porques' WHERE id = n;
    ASSERT false, 'T4 se cambió el método con causas capturadas';
  EXCEPTION WHEN check_violation THEN NULL; END;

  INSERT INTO public.corrective_actions (nonconformity_id, description, responsible_id, due_on)
  VALUES (n, 'Revisar caducidad de resinas en almacén', current_setting('t.jose')::uuid, current_date + 10) RETURNING id INTO a;
  PERFORM set_config('t.accion', a::text, false);
  BEGIN UPDATE public.corrective_actions SET due_on = current_date + 30 WHERE id = a;
    ASSERT false, 'T4 se movió la fecha compromiso sin reprogramación (RN-CAL-06)';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  INSERT INTO public.corrective_action_reschedules (action_id, previous_due_on, new_due_on, justification, authorized_by)
  VALUES (a, '2000-01-01', current_date + 20, 'El proveedor entrega la resina nueva en dos semanas', '77443e72-4006-4a46-97b6-67c015761db9');
  ASSERT (SELECT previous_due_on = current_date + 10 AND authorized_by = (SELECT auth.uid())
            FROM public.corrective_action_reschedules WHERE action_id = a), 'T4 la reprogramación no selló la fecha anterior ni quién autorizó';
  ASSERT (SELECT due_on = current_date + 20 AND original_due_on = current_date + 10 AND reschedules = 1 AND action_state = 'ABIERTA'
            FROM public.corrective_action_status WHERE action_id = a), 'T4 la acción no quedó con la fecha nueva y la original';
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN INSERT INTO public.corrective_action_reschedules (action_id, previous_due_on, new_due_on, justification, authorized_by)
        VALUES (current_setting('t.accion')::uuid, current_date, current_date + 40, 'x', (SELECT auth.uid()));
    ASSERT false, 'T4 hse_aux reprogramó una acción de Calidad';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- El responsable ve su NC, termina su acción y sube evidencia
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE n uuid := current_setting('t.nc1')::uuid; a uuid := current_setting('t.accion')::uuid; f uuid;
BEGIN
  ASSERT (SELECT count(*) FROM public.nonconformities) = 1, 'T4 el responsable no ve solo la NC de su acción';
  ASSERT (SELECT count(*) FROM public.nonconformity_causes WHERE nonconformity_id = n) = 1, 'T4 el responsable no ve la causa raíz';
  BEGIN UPDATE public.corrective_actions SET description = 'otra' WHERE id = a;
    ASSERT false, 'T4 el responsable cambió la acción';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  UPDATE public.corrective_actions SET completed_on = current_date WHERE id = a;
  INSERT INTO public.stored_files (bucket, path, original_name, mime_type, size_bytes, sha256, uploaded_by)
  VALUES ('nc-evidence', n || '/' || a || '/inventario.jpg', 'inventario.jpg', 'image/jpeg', 2048, repeat('e', 64), (SELECT auth.uid()))
  RETURNING id INTO f;
  INSERT INTO storage.objects (bucket_id, name) VALUES ('nc-evidence', n || '/' || a || '/inventario.jpg');
  INSERT INTO public.corrective_action_files (action_id, file_id) VALUES (a, f);
  ASSERT (SELECT action_state FROM public.corrective_action_status WHERE action_id = a) = 'CERRADA_EN_PLAZO',
         'T4 la acción terminada antes de la fecha nueva no quedó en plazo (RN-KPI-10)';
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT EXISTS (SELECT 1 FROM public.notifications WHERE user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64'
                    AND kind = 'sistema' AND title LIKE 'Acción correctiva asignada (NC-CAL-%'), 'T4 el responsable no recibió el aviso';
END $$;

SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE n uuid := current_setting('t.nc1')::uuid;
BEGIN
  UPDATE public.nonconformities SET verified_on = current_date WHERE id = n;
  ASSERT (SELECT verified_by = (SELECT auth.uid()) FROM public.nonconformities WHERE id = n), 'T4 no quedó quién verificó';
  BEGIN INSERT INTO public.nonconformity_causes (nonconformity_id, seq, category, cause_text) VALUES (n, 2, 'metodo', 'x');
    ASSERT false, 'T4 se agregó una causa a una NC verificada';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE public.nonconformities SET closed_at = now() WHERE id = n;
    ASSERT false, 'T4 se cerró una NC del cliente sin su validación';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.nonconformities SET evidence_sent_at = now(), client_validated_on = current_date,
               client_validated_by = current_setting('t.otro_contacto')::uuid WHERE id = n;
    ASSERT false, 'T4 validó un contacto de otro cliente';
  EXCEPTION WHEN check_violation THEN NULL; END;
  UPDATE public.nonconformities SET evidence_sent_at = now(), client_validated_on = current_date,
         client_validated_by = current_setting('t.contacto')::uuid WHERE id = n;
  UPDATE public.nonconformities SET closed_at = '2000-01-01' WHERE id = n;
  ASSERT (SELECT stage = 'CERRADA' AND closed_at > now() - interval '1 minute' AND responded_on_time AND client_validation_days = 0
            FROM public.nonconformity_status WHERE nonconformity_id = n), 'T4 la NC no quedó cerrada, en plazo y con días del cliente';
  BEGIN UPDATE public.nonconformities SET description = 'otra' WHERE id = n;
    ASSERT false, 'T4 se cambió una NC cerrada';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  ASSERT (SELECT stage FROM public.nonconformity_status WHERE nonconformity_id = current_setting('t.retrabajo')::uuid) = 'CONTENCION',
         'T4 la etapa de una NC nueva no es contención';
END $$;
RESET ROLE;

-- T5 HSE: hse_aux registra y captura, no verifica ni mueve la fecha compromiso; la jefa de QHSE sí; aviso; Calidad no la ve ----
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE h uuid;
BEGIN
  INSERT INTO public.nonconformities (area, folio, origin_code, description, detected_on, reported_by, response_due_on)
  VALUES ('hse', 'X', 'inspeccion_hse', 'Extintor vencido en el proyecto', current_date, (SELECT auth.uid()), current_date + 3) RETURNING id INTO h;
  PERFORM set_config('t.nc_hse', h::text, false);
  ASSERT (SELECT folio LIKE 'NC-HSE-%' FROM public.nonconformities WHERE id = h), 'T5 el folio de HSE no es NC-HSE-…';
  BEGIN UPDATE public.nonconformities SET response_due_on = current_date + 10 WHERE id = h;
    ASSERT false, 'T5 hse_aux movió la fecha compromiso';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE public.nonconformities SET verified_on = current_date WHERE id = h;
    ASSERT false, 'T5 hse_aux verificó una NC';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN INSERT INTO public.customer_complaints (company_id, received_on, description) VALUES (current_setting('t.cliente')::uuid, current_date, 'x');
    ASSERT false, 'T5 hse_aux registró una queja';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT EXISTS (SELECT 1 FROM public.notifications WHERE user_id = current_setting('t.prueba')::uuid
                    AND title LIKE 'Nueva no conformidad NC-HSE-%'), 'T5 la jefa de QHSE no recibió el aviso de la NC';
END $$;

SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('t.prueba'), 'email', 'prueba.nuevo@example.com', 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
UPDATE public.nonconformities SET response_due_on = current_date + 10 WHERE id = current_setting('t.nc_hse')::uuid;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT response_due_on FROM public.nonconformities WHERE id = current_setting('t.nc_hse')::uuid) = current_date + 10,
         'T5 la jefa de QHSE no pudo mover la fecha compromiso';
END $$;

SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.nonconformities WHERE area = 'hse') = 0, 'T5 Calidad ve las NC de HSE';

  -- T6 quejas: solo se ligan a una NC de origen cliente del mismo cliente; la empresa es la del proyecto
  INSERT INTO public.customer_complaints (company_id, project_id, received_on, description, nonconformity_id)
  VALUES (current_setting('t.cliente')::uuid, current_setting('t.proy')::uuid, current_date - 3, 'Burbujas en la pala B',
          current_setting('t.nc1')::uuid);
  INSERT INTO public.customer_complaints (company_id, received_on, description)
  VALUES (current_setting('t.cliente')::uuid, current_date, 'Llegaron tarde a la reunión de arranque');
  BEGIN INSERT INTO public.customer_complaints (company_id, received_on, description, nonconformity_id)
        VALUES (current_setting('t.cliente')::uuid, current_date, 'x', current_setting('t.retrabajo')::uuid);
    ASSERT false, 'T6 una queja ligada a una NC que no es de origen cliente';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.customer_complaints (company_id, project_id, received_on, description)
        VALUES (current_setting('t.otra_empresa')::uuid, current_setting('t.proy')::uuid, current_date, 'x');
    ASSERT false, 'T6 una queja con una empresa que no es el cliente del proyecto';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
RESET ROLE;

-- T7 el cliente y el personal sin relación no ven nada ------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","email":"demo@vindgroup.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.nonconformities) + (SELECT count(*) FROM public.customer_complaints)
       + (SELECT count(*) FROM public.corrective_actions) + (SELECT count(*) FROM storage.objects WHERE bucket_id = 'nc-evidence') = 0,
         'T7 el cliente ve NC, quejas, acciones o evidencias';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.nonconformity_status) + (SELECT count(*) FROM storage.objects WHERE bucket_id = 'nc-evidence') = 0,
         'T7 un técnico sin relación ve NC o evidencias';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de cal_04 (no conformidades) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND c.table_name IN ('nonconformity_origins', 'nonconformities', 'nonconformity_causes',
                    'corrective_actions', 'corrective_action_files', 'corrective_action_reschedules', 'customer_complaints')),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f')
              AND con.conrelid IN ('public.nonconformity_origins'::regclass, 'public.nonconformities'::regclass,
                                   'public.nonconformity_causes'::regclass, 'public.corrective_actions'::regclass,
                                   'public.corrective_action_files'::regclass, 'public.corrective_action_reschedules'::regclass,
                                   'public.customer_complaints'::regclass)));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
