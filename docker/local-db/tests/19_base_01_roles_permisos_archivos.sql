-- Pruebas de supabase/proposals/base_01_roles_permisos_archivos.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/base_01_roles_permisos_archivos.sql; sed '' docker/local-db/tests/19_base_01_roles_permisos_archivos.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/19_base_01_roles_permisos_archivos.sql
-- Los conteos (20 roles) son los de la base al aplicar; si se agregan cuentas, se ajustan. La liga cuenta ↔ colaborador
-- pasó a collaborators.user_id en base_02 y se prueba en 20_base_02_liga_colaborador_y_buckets.sql.
-- DEV = dev.local · TEC = fernando · TEC2 = jose (técnicos) · GER = kevin (gerencia / administrative) · CLI = demo (cliente)
-- Los permisos esperados (T2) se generan de src/lib/permissions/catalog.js; si catalog.js cambia, se regeneran.
-- Los roles y módulos que agregan bloques posteriores (base_03, rh_07, rh_08) no se cuentan aquí.

BEGIN;

-- T1 estructura, RLS y privilegios -------------------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['stored_files', 'role_keys', 'user_roles', 'app_modules', 'module_actions', 'role_permissions',
                           'client_platforms', 'business_parameters'] LOOP
    ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = ('public.' || t)::regclass), format('T1 %s sin RLS', t);
    ASSERT NOT has_table_privilege('anon', 'public.' || t, 'select'), format('T1 anon lee %s', t);
    ASSERT NOT has_table_privilege('authenticated', 'public.' || t, 'truncate'), format('T1 authenticated puede truncar %s', t);
  END LOOP;
  ASSERT NOT has_table_privilege('authenticated', 'public.user_roles', 'insert'), 'T1 user_roles admite escritura directa';
  ASSERT NOT has_table_privilege('authenticated', 'public.stored_files', 'update'), 'T1 un archivo registrado se puede editar';
  ASSERT NOT has_function_privilege('authenticated', 'private.set_account_role(uuid, text)', 'execute'), 'T1 set_account_role expuesta';
  -- Nadie se liga solo a otro colaborador: staff_members solo deja editar nombre, foto y fecha
  ASSERT NOT has_column_privilege('authenticated', 'public.staff_members', 'email', 'UPDATE'), 'T1 una cuenta puede cambiar su correo';
END $$;

-- T2 role_permissions = respaldo de catalog.js, rol por rol (los 17; desde per_03 el portal lee la base) ------------------------------------------------------------------------
DO $$
DECLARE r record; got text[];
BEGIN
  ASSERT (SELECT count(*) FROM public.role_keys WHERE key <> ALL (ARRAY['direccion', 'almacen', 'hse_aux'])) = 14, 'T2 deben ser 14 roles';
  -- catalog.js con los permisos validados (per_01, 16-dic-2026): se regenera con docker/local-db/modelo/gen_base_seed.mjs … test
  FOR r IN SELECT * FROM (VALUES
    ('ti_lead', ARRAY['audit:read', 'catalogs:clientes:read', 'catalogs:clientes:write', 'catalogs:componentes:read', 'catalogs:componentes:write', 'catalogs:fabricantes:read', 'catalogs:fabricantes:write', 'catalogs:materiales:read', 'catalogs:materiales:write', 'catalogs:parques:read', 'catalogs:parques:write', 'catalogs:servicios:read', 'catalogs:servicios:write', 'changes:approve', 'courses:read', 'courses:write', 'documents:read', 'documents:write', 'field_reports:read', 'field_reports:write', 'hr:read', 'hr:write', 'hse:read', 'hse:write', 'inspections:read', 'inspections:write', 'planning:read', 'planning:write', 'projects:approve_commercial', 'projects:read', 'projects:write', 'quality:read', 'quality:write', 'repair_reviews:approve', 'repair_reviews:read_published', 'repair_reviews:reopen', 'repairs:capture', 'repairs:configure', 'system:configure', 'tickets:manage', 'tickets:report', 'users:assign_role', 'users:change_email', 'users:create', 'users:delete', 'vehicles:read', 'vehicles:write']::text[]),
    ('ti_dev', ARRAY['audit:read', 'catalogs:clientes:read', 'catalogs:clientes:write', 'catalogs:componentes:read', 'catalogs:componentes:write', 'catalogs:fabricantes:read', 'catalogs:fabricantes:write', 'catalogs:materiales:read', 'catalogs:materiales:write', 'catalogs:parques:read', 'catalogs:parques:write', 'catalogs:servicios:read', 'catalogs:servicios:write', 'courses:read', 'courses:write', 'documents:read', 'documents:write', 'field_reports:read', 'field_reports:write', 'hr:read', 'hr:write', 'hse:read', 'hse:write', 'inspections:read', 'inspections:write', 'planning:read', 'planning:write', 'projects:approve_commercial', 'projects:read', 'projects:write', 'quality:read', 'quality:write', 'repair_reviews:reopen', 'repairs:capture', 'repairs:configure', 'system:configure', 'tickets:manage', 'tickets:report', 'users:assign_role', 'users:change_email', 'users:create', 'vehicles:read', 'vehicles:write']::text[]),
    ('direccion', ARRAY['courses:approve', 'courses:read', 'documents:read', 'field_reports:read', 'hr:read', 'hse:read', 'inspections:read', 'planning:read', 'projects:read', 'quality:read', 'tickets:report', 'vehicles:read']::text[]),
    ('planner_palas', ARRAY['catalogs:clientes:read', 'catalogs:clientes:write', 'catalogs:componentes:read', 'catalogs:componentes:write', 'catalogs:fabricantes:read', 'catalogs:fabricantes:write', 'catalogs:materiales:read', 'catalogs:materiales:write', 'catalogs:parques:read', 'catalogs:parques:write', 'catalogs:servicios:read', 'catalogs:servicios:write', 'field_reports:read', 'field_reports:write', 'inspections:read', 'inspections:write', 'planning:read', 'planning:write', 'projects:read', 'projects:write', 'repair_reviews:approve', 'tickets:report']::text[]),
    ('planner_mtto', ARRAY['catalogs:clientes:read', 'catalogs:clientes:write', 'catalogs:componentes:read', 'catalogs:componentes:write', 'catalogs:fabricantes:read', 'catalogs:fabricantes:write', 'catalogs:materiales:read', 'catalogs:materiales:write', 'catalogs:parques:read', 'catalogs:parques:write', 'catalogs:servicios:read', 'catalogs:servicios:write', 'field_reports:read', 'field_reports:write', 'planning:read', 'planning:write', 'projects:read', 'projects:write', 'tickets:report']::text[]),
    ('supervisor', ARRAY['catalogs:clientes:read', 'catalogs:clientes:write', 'catalogs:componentes:read', 'catalogs:componentes:write', 'catalogs:fabricantes:read', 'catalogs:fabricantes:write', 'catalogs:parques:read', 'catalogs:parques:write', 'catalogs:servicios:read', 'catalogs:servicios:write', 'inspections:read', 'inspections:write', 'planning:read', 'projects:read', 'projects:write', 'tickets:report']::text[]),
    ('coord_palas', ARRAY['catalogs:componentes:read', 'catalogs:componentes:write', 'catalogs:fabricantes:read', 'catalogs:fabricantes:write', 'catalogs:materiales:read', 'catalogs:materiales:write', 'catalogs:parques:read', 'catalogs:parques:write', 'catalogs:servicios:read', 'catalogs:servicios:write', 'inspections:read', 'inspections:write', 'planning:read', 'projects:read', 'repair_reviews:approve', 'repair_reviews:read_published', 'repair_reviews:reopen', 'repairs:capture', 'repairs:configure', 'tickets:report']::text[]),
    ('comercial', ARRAY['planning:read', 'projects:approve_commercial', 'projects:read', 'projects:write', 'tickets:report']::text[]),
    ('gestor_doc', ARRAY['courses:read', 'documents:read', 'documents:write', 'projects:read', 'tickets:report', 'vehicles:read', 'vehicles:write']::text[]),
    ('quality', ARRAY['catalogs:materiales:read', 'projects:read', 'quality:read', 'quality:write', 'repair_reviews:approve', 'repairs:capture', 'tickets:report']::text[]),
    ('hse', ARRAY['hse:read', 'hse:read_health', 'hse:write', 'projects:read', 'repair_reviews:read_published', 'tickets:report', 'vehicles:read']::text[]),
    ('hse_aux', ARRAY['hse:read', 'hse:read_health', 'hse:write', 'projects:read', 'repair_reviews:read_published', 'tickets:report', 'vehicles:read']::text[]),
    ('almacen', ARRAY['catalogs:materiales:read', 'catalogs:materiales:write', 'projects:read', 'tickets:report']::text[]),
    ('hr_admin', ARRAY['courses:approve', 'courses:read', 'courses:write', 'documents:read', 'hr:read', 'hr:write', 'projects:read', 'system:configure', 'tickets:report', 'users:assign_role', 'users:change_email', 'users:create', 'users:delete', 'vehicles:read']::text[]),
    ('repairer', ARRAY['projects:read', 'repair_reviews:read_published', 'repairs:capture', 'tickets:report']::text[]),
    ('auxiliar', ARRAY['projects:read', 'repairs:capture', 'tickets:report']::text[]),
    ('client', ARRAY['inspections:read', 'repair_reviews:read_published']::text[])
  ) AS e(role_key, perms) LOOP
    SELECT coalesce(array_agg(p ORDER BY p COLLATE "C"), '{}') INTO got
      FROM (SELECT module_code || ':' || action AS p FROM public.role_permissions
             WHERE role_key = r.role_key AND module_code <> ALL (ARRAY['personal_data', 'staffing', 'leave', 'equipment', 'warehouse'])) x;  -- módulos de bloques posteriores (rh_07, rh_08, rh_10, rh_11, alm_01)
    ASSERT got = r.perms, format('T2 %s no coincide con catalog.js', r.role_key);
  END LOOP;
END $$;

-- T3 user_roles es espejo exacto (un rol por cuenta de personal, «client» por cliente) ------------------------------------
DO $$
BEGIN
  ASSERT (SELECT count(*) FROM public.user_roles) = 20, 'T3 deben ser 11 cuentas de personal + 9 clientes';
  ASSERT (SELECT array_agg(role_key) FROM public.user_roles WHERE user_id = 'ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6') = ARRAY['client'],
         'T3 el cliente demo no tiene el rol client';
  ASSERT (SELECT array_agg(role_key) FROM public.user_roles WHERE user_id = '02943747-e646-4f85-9513-79b789b53c7b') = ARRAY['supervisor'],
         'T3 kevin no conserva supervisor';
END $$;

-- T4 técnico: lee catálogos, ve solo su rol, no se da permisos, archivos propios -----------------------------------------
SELECT set_config('t.permisos', (SELECT count(*)::text FROM public.role_permissions
                                  WHERE module_code <> ALL (ARRAY['personal_data', 'staffing', 'leave', 'equipment', 'warehouse'])
                                    AND role_key <> ALL (ARRAY['direccion', 'almacen', 'hse_aux'])), true);
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE n int;
BEGIN
  ASSERT (SELECT count(*) FROM public.role_keys WHERE key <> ALL (ARRAY['direccion', 'almacen', 'hse_aux'])) = 14, 'T4 el técnico no lee los roles';
  ASSERT (SELECT count(*) FROM public.role_permissions WHERE module_code <> ALL (ARRAY['personal_data', 'staffing', 'leave', 'equipment', 'warehouse'])
                                                      AND role_key <> ALL (ARRAY['direccion', 'almacen', 'hse_aux'])) = current_setting('t.permisos')::int,
         'T4 el técnico no lee los permisos';
  ASSERT (SELECT array_agg(role_key) FROM public.user_roles) = ARRAY['repairer'], 'T4 el técnico ve roles ajenos o no ve el suyo';
  ASSERT (SELECT count(*) FROM public.business_parameters WHERE code <> ALL (ARRAY['inventory_overdraw_blocked', 'insurance_notice_repeat_days', 'document_expiry_notice_days', 'access_docs_same_day_on_time'])) = 13,
         'T4 el técnico no lee los parámetros';  -- parámetros de bloques posteriores (alm_02, avi_01)
  ASSERT (SELECT count(*) FROM public.client_platforms) = 3, 'T4 el técnico no lee las plataformas';
  BEGIN INSERT INTO public.role_permissions VALUES ('repairer', 'hr', 'write'); ASSERT false, 'T4 el técnico se dio un permiso';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN INSERT INTO public.user_roles (user_id, role_key) VALUES ((SELECT auth.uid()), 'ti_dev'); ASSERT false, 'T4 el técnico se dio un rol';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  UPDATE public.business_parameters SET value = 1 WHERE code = 'trir_base_hours'; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T4 el técnico cambió un parámetro';
  UPDATE public.client_platforms SET url = 'https://x' WHERE code = 'kpmg'; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T4 el técnico cambió una plataforma';

  INSERT INTO public.stored_files (bucket, path, original_name, mime_type, size_bytes, sha256, uploaded_by)
  VALUES ('wtgmFile', 'pruebas/t4.pdf', 't4.pdf', 'application/pdf', 10, repeat('a', 64), (SELECT auth.uid()));
  ASSERT (SELECT count(*) FROM public.stored_files) = 1, 'T4 el técnico no ve lo que subió';
  BEGIN
    INSERT INTO public.stored_files (bucket, path, original_name, mime_type, size_bytes, sha256, uploaded_by)
    VALUES ('wtgmFile', 'pruebas/t4b.pdf', 't4b.pdf', 'application/pdf', 10, repeat('b', 64), 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64');
    ASSERT false, 'T4 subió un archivo a nombre de otro';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    INSERT INTO public.stored_files (bucket, path, original_name, mime_type, size_bytes, sha256, uploaded_by)
    VALUES ('wtgmFile', 'pruebas/copia.pdf', 'copia.pdf', 'application/pdf', 10, repeat('a', 64), (SELECT auth.uid()));
    ASSERT false, 'T4 aceptó el mismo archivo dos veces en el bucket';
  EXCEPTION WHEN unique_violation THEN NULL; END;
  BEGIN
    INSERT INTO public.stored_files (bucket, path, original_name, mime_type, size_bytes, sha256, uploaded_by)
    VALUES ('wtgmFile', 'pruebas/mal.pdf', 'mal.pdf', 'application/pdf', 10, 'no-es-un-hash', (SELECT auth.uid()));
    ASSERT false, 'T4 aceptó una huella que no es SHA-256';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.stored_files SET original_name = 'otro.pdf'; ASSERT false, 'T4 editó un archivo registrado';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  DELETE FROM public.stored_files; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T4 el técnico borró un archivo';
END $$;
RESET ROLE;

-- T5 otro técnico no ve archivos ajenos ----------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.stored_files) = 0, 'T5 un técnico ve archivos de otro';
END $$;
RESET ROLE;

-- T6 cliente: lee roles y sus propios roles; no ve parámetros ni plataformas; no sube archivos ---------------------------
SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","email":"demo@vindgroup.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.role_keys WHERE key <> ALL (ARRAY['direccion', 'almacen', 'hse_aux'])) = 14, 'T6 el cliente no lee los roles';
  ASSERT (SELECT array_agg(role_key) FROM public.user_roles) = ARRAY['client'], 'T6 el cliente ve roles ajenos o no ve el suyo';
  ASSERT (SELECT count(*) FROM public.business_parameters) = 0, 'T6 el cliente ve los parámetros';
  ASSERT (SELECT count(*) FROM public.client_platforms) = 0, 'T6 el cliente ve las plataformas';
  BEGIN
    INSERT INTO public.stored_files (bucket, path, original_name, mime_type, size_bytes, sha256, uploaded_by)
    VALUES ('wtgmFile', 'pruebas/cli.pdf', 'cli.pdf', 'application/pdf', 10, repeat('c', 64), (SELECT auth.uid()));
    ASSERT false, 'T6 el cliente subió un archivo';
  EXCEPTION WHEN insufficient_privilege OR foreign_key_violation THEN NULL; END;
END $$;
RESET ROLE;

-- T7 gerencia (kevin, administrative): ve todos los roles, no escribe permisos ni parámetros -----------------------------
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; BEGIN
  ASSERT (SELECT count(*) FROM public.user_roles) = 20, 'T7 gerencia no ve los roles de todos';
  ASSERT (SELECT count(*) FROM public.stored_files) = 0, 'T7 gerencia ve archivos que no subió';
  DELETE FROM public.role_permissions WHERE role_key = 'repairer'; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T7 gerencia borró permisos';
  UPDATE public.business_parameters SET value = 10 WHERE code = 'access_lead_business_days'; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T7 gerencia cambió un parámetro';
END $$;
RESET ROLE;

-- T8 dev: ve todo, escribe catálogo y parámetros; al cambiar un rol, user_roles lo sigue (con actor y auditoría) ----------
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; BEGIN
  ASSERT (SELECT count(*) FROM public.stored_files) = 1, 'T8 dev no ve los archivos';
  INSERT INTO public.module_actions (module_code, action, description) VALUES ('hr', 'approve', 'Prueba');
  INSERT INTO public.role_permissions VALUES ('hr_admin', 'hr', 'approve');
  DELETE FROM public.role_permissions WHERE role_key = 'hr_admin' AND module_code = 'hr' AND action = 'approve'; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, 'T8 dev no pudo quitar un permiso';
  UPDATE public.business_parameters SET value = 8 WHERE code = 'access_lead_business_days'; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, 'T8 dev no pudo cambiar un parámetro';

  PERFORM public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'hr_admin');
  ASSERT (SELECT array_agg(role_key) FROM public.user_roles WHERE user_id = '02943747-e646-4f85-9513-79b789b53c7b') = ARRAY['hr_admin'],
         'T8 al cambiar el rol, user_roles no lo siguió';
  ASSERT (SELECT assigned_by FROM public.user_roles WHERE user_id = '02943747-e646-4f85-9513-79b789b53c7b')
       = '00000000-0000-4000-8000-00000000d001', 'T8 user_roles no guardó quién asignó';
  BEGIN DELETE FROM public.user_roles WHERE user_id = '02943747-e646-4f85-9513-79b789b53c7b'; ASSERT false, 'T8 dev escribió directo en user_roles';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{}', true);
DO $$ BEGIN
  ASSERT EXISTS (SELECT 1 FROM public.audit_logs WHERE table_name = 'public.user_roles' AND action = 'INSERT'
                  AND user_id = '00000000-0000-4000-8000-00000000d001'), 'T8 el cambio de rol no quedó en auditoría';
END $$;

-- T9 espejo al borrar la cuenta, liga cuenta ↔ colaborador y FK nuevas ---------------------------------------------------
DO $$ DECLARE v uuid; BEGIN
  SELECT user_id INTO v FROM public.staff_members WHERE email = 'prueba.nuevo@example.com';
  DELETE FROM public.staff_members WHERE user_id = v;
  ASSERT NOT EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = v), 'T9 quedó rol de una cuenta borrada';

  -- La liga cuenta ↔ colaborador pasó a collaborators.user_id en base_02: se prueba en 20_base_02_….
  BEGIN INSERT INTO public.user_modules (user_id, module_code) VALUES (v, 'no-existe'); ASSERT false, 'T9 aceptó un módulo fuera del catálogo';
  EXCEPTION WHEN foreign_key_violation THEN NULL; END;
  BEGIN UPDATE public.job_position_roles SET role_key = 'no_existe' WHERE role_key = 'hse'; ASSERT false, 'T9 aceptó un rol de puesto fuera del catálogo';
  EXCEPTION WHEN foreign_key_violation OR check_violation THEN NULL; END;
  UPDATE public.companies SET client_platform_code = 'kpmg' WHERE id = (SELECT id FROM public.companies ORDER BY id LIMIT 1);
  BEGIN UPDATE public.companies SET client_platform_code = 'no_existe' WHERE id = (SELECT id FROM public.companies ORDER BY id LIMIT 1);
    ASSERT false, 'T9 aceptó una plataforma fuera del catálogo';
  EXCEPTION WHEN foreign_key_violation THEN NULL; END;
END $$;

SELECT 'OK: todas las pruebas de base_01 (roles, permisos y archivos) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs): columnas, PK y FK de lo que agrega este bloque
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public'
              AND (c.table_name IN ('stored_files', 'role_keys', 'user_roles', 'app_modules', 'module_actions', 'role_permissions',
                                    'client_platforms', 'business_parameters')
                   OR (c.table_name = 'companies' AND c.column_name = 'client_platform_code'))),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f')
              AND con.conrelid IN ('public.stored_files'::regclass, 'public.role_keys'::regclass, 'public.user_roles'::regclass,
                                   'public.app_modules'::regclass, 'public.module_actions'::regclass, 'public.role_permissions'::regclass,
                                   'public.client_platforms'::regclass, 'public.business_parameters'::regclass,
                                   'public.staff_members'::regclass, 'public.companies'::regclass,
                                   'public.job_position_roles'::regclass, 'public.user_modules'::regclass)));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
