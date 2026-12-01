-- Pruebas del rol 'management' + sub-roles (requiere aplicadas rbac_01 y rbac_02 de supabase/proposals/). Todo se revierte.
-- Corre con RLS real: SET LOCAL ROLE authenticated + request.jwt.claims (nunca como postgres para lo que se prueba).
-- Uso (base prodlike, tras rehearsal.sh y aplicar las dos propuestas; ver docker/local-db/rbac_rehearsal.sh):
--   docker exec -i avances-local-db psql -U postgres -d prodlike -f - < docker/local-db/tests/04_rbac_management.sql
BEGIN;

-- ---------- Usuarios (como postgres, sin sesión: el guard no aplica) ----------
INSERT INTO auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
SELECT '00000000-0000-0000-0000-000000000000', v.id::uuid, 'authenticated', 'authenticated', v.email, '', now(), '{}', '{}', now(), now()
FROM (VALUES
  ('bb000000-0000-4000-8000-00000000000a', 'adm.rbac@example.com'),
  ('bb000000-0000-4000-8000-00000000000b', 'hr.rbac@example.com'),
  ('bb000000-0000-4000-8000-00000000000c', 'qa.rbac@example.com'),
  ('bb000000-0000-4000-8000-00000000000d', 'inactivo.rbac@example.com'),
  ('bb000000-0000-4000-8000-00000000000e', 'tec.rbac@example.com'),
  ('bb000000-0000-4000-8000-00000000000f', 'cli.rbac@example.com'),
  ('bb000000-0000-4000-8000-000000000010', 'dev2.rbac@example.com'),
  ('bb000000-0000-4000-8000-000000000011', 'enrique.hernandez@bo.vindgroup.com.mx'),
  ('bb000000-0000-4000-8000-000000000012', 'otro.rbac@example.com')
) AS v(id, email)
ON CONFLICT DO NOTHING;  -- si el Master ya existe (base de pruebas), no se duplica: más abajo se usa el real

INSERT INTO public.user_profiles (id, email, full_name, role, sub_role, is_active) VALUES
  ('bb000000-0000-4000-8000-00000000000a', 'adm.rbac@example.com',      'Adm',      'management', 'administrative', true),
  ('bb000000-0000-4000-8000-00000000000b', 'hr.rbac@example.com',       'HR',       'management', 'hr',             true),
  ('bb000000-0000-4000-8000-00000000000c', 'qa.rbac@example.com',       'QA',       'management', 'quality',        true),
  ('bb000000-0000-4000-8000-00000000000d', 'inactivo.rbac@example.com', 'Inactivo', 'management', 'hr',             false),
  ('bb000000-0000-4000-8000-00000000000e', 'tec.rbac@example.com',      'Tec',      'technician', NULL,             true),
  ('bb000000-0000-4000-8000-00000000000f', 'cli.rbac@example.com',      'Cli',      'client',     NULL,             true),
  ('bb000000-0000-4000-8000-000000000010', 'dev2.rbac@example.com',     'Dev2',     'dev',        NULL,             true),
  ('bb000000-0000-4000-8000-000000000012', 'otro.rbac@example.com',     'Otro',     'client',     NULL,             true)
ON CONFLICT (id) DO UPDATE
  SET role = EXCLUDED.role, sub_role = EXCLUDED.sub_role, is_active = EXCLUDED.is_active, email = EXCLUDED.email;

-- Master Dev: el real si existe; si no, el recién insertado (ambos con perfil dev activo)
INSERT INTO public.user_profiles (id, email, full_name, role, sub_role, is_active)
SELECT id, email, 'Master', 'dev', NULL, true FROM auth.users WHERE lower(email) = 'enrique.hernandez@bo.vindgroup.com.mx'
ON CONFLICT (id) DO UPDATE SET role = 'dev', sub_role = NULL, is_active = true;

-- ---------- Ayudantes ----------
-- Ejecuta p_sql con la sesión de un usuario (RLS real) y dice si salió bien o falló como se esperaba.
CREATE FUNCTION pg_temp.t(p_label text, p_sql text, p_sub uuid, p_email text, p_expect_ok boolean) RETURNS text
LANGUAGE plpgsql AS $f$
DECLARE v_msg text; v_ok boolean := true;
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub', p_sub, 'email', p_email, 'role', 'authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN v_ok := false; v_msg := SQLERRM;
  END;
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', '', true);
  RETURN format('%s %s%s', CASE WHEN v_ok = p_expect_ok THEN 'OK   ' ELSE 'FALLO' END, p_label,
                CASE WHEN v_ok THEN '' ELSE ' -> ' || v_msg END);
END $f$;

-- Ejecuta una consulta que devuelve un texto como un usuario y lo compara con lo esperado.
CREATE FUNCTION pg_temp.eq(p_label text, p_sql text, p_sub uuid, p_email text, p_expected text) RETURNS text
LANGUAGE plpgsql AS $f$
DECLARE v text; v_err text;
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub', p_sub, 'email', p_email, 'role', 'authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    EXECUTE p_sql INTO v;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', '', true);
  IF v_err IS NOT NULL THEN RETURN format('FALLO %s -> error: %s', p_label, v_err); END IF;
  RETURN format('%s %s%s', CASE WHEN v IS NOT DISTINCT FROM p_expected THEN 'OK   ' ELSE 'FALLO' END, p_label,
                CASE WHEN v IS NOT DISTINCT FROM p_expected THEN '' ELSE format(' -> obtuvo [%s], esperaba [%s]', v, p_expected) END);
END $f$;

-- Como postgres (sin RLS): comprobaciones de esquema y del CHECK.
CREATE FUNCTION pg_temp.ts(p_label text, p_sql text, p_expect_ok boolean) RETURNS text
LANGUAGE plpgsql AS $f$
DECLARE v_msg text; v_ok boolean := true;
BEGIN
  BEGIN
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN v_ok := false; v_msg := SQLERRM;
  END;
  RETURN format('%s %s%s', CASE WHEN v_ok = p_expect_ok THEN 'OK   ' ELSE 'FALLO' END, p_label,
                CASE WHEN v_ok THEN '' ELSE ' -> ' || v_msg END);
END $f$;

CREATE FUNCTION pg_temp.eqs(p_label text, p_sql text, p_expected text) RETURNS text
LANGUAGE plpgsql AS $f$
DECLARE v text;
BEGIN
  EXECUTE p_sql INTO v;
  RETURN format('%s %s%s', CASE WHEN v IS NOT DISTINCT FROM p_expected THEN 'OK   ' ELSE 'FALLO' END, p_label,
                CASE WHEN v IS NOT DISTINCT FROM p_expected THEN '' ELSE format(' -> obtuvo [%s], esperaba [%s]', v, p_expected) END);
END $f$;

DO $outer$
DECLARE
  A  uuid := 'bb000000-0000-4000-8000-00000000000a'; Ae  text := 'adm.rbac@example.com';
  H  uuid := 'bb000000-0000-4000-8000-00000000000b'; He  text := 'hr.rbac@example.com';
  Q  uuid := 'bb000000-0000-4000-8000-00000000000c'; Qe  text := 'qa.rbac@example.com';
  I  uuid := 'bb000000-0000-4000-8000-00000000000d'; Ie  text := 'inactivo.rbac@example.com';
  T  uuid := 'bb000000-0000-4000-8000-00000000000e'; Te  text := 'tec.rbac@example.com';
  C  uuid := 'bb000000-0000-4000-8000-00000000000f'; Ce  text := 'cli.rbac@example.com';
  D2 uuid := 'bb000000-0000-4000-8000-000000000010'; D2e text := 'dev2.rbac@example.com';
  Me text := 'enrique.hernandez@bo.vindgroup.com.mx';
  M  uuid := (SELECT id FROM auth.users WHERE lower(email) = 'enrique.hernandez@bo.vindgroup.com.mx');
  O  uuid := 'bb000000-0000-4000-8000-000000000012';
  ALL_REG constant text := 'cliente,componentes,fabricantes,indicadores,materiales,pe,procedimientos,proyectos,rh,servicios,vehiculos';
  qry text := 'SELECT array_to_string(public.my_registry_access(), '','')';
  r text := ''; n int; nfail int;
BEGIN
  r := r || E'--- 1) Matriz: registros visibles por perfil (my_registry_access) ---\n';
  r := r || pg_temp.eq('administrative: 7 registros', qry, A, Ae, 'componentes,fabricantes,materiales,pe,procedimientos,proyectos,servicios') || E'\n';
  r := r || pg_temp.eq('hr: 3 registros', qry, H, He, 'cliente,rh,vehiculos') || E'\n';
  r := r || pg_temp.eq('quality: 3 registros', qry, Q, Qe, 'indicadores,materiales,procedimientos') || E'\n';
  r := r || pg_temp.eq('dev: los 11 registros', qry, D2, D2e, ALL_REG) || E'\n';
  r := r || pg_temp.eq('Master: los 11 registros', qry, M, Me, ALL_REG) || E'\n';
  r := r || pg_temp.eq('technician: ninguno', qry, T, Te, '') || E'\n';
  r := r || pg_temp.eq('client: ninguno', qry, C, Ce, '') || E'\n';
  r := r || pg_temp.eq('management INACTIVO: ninguno', qry, I, Ie, '') || E'\n';
  r := r || pg_temp.eq('hr ve rh',                    'SELECT private.can_access_registry(''rh'')::text', H, He, 'true') || E'\n';
  r := r || pg_temp.eq('hr NO ve indicadores',        'SELECT private.can_access_registry(''indicadores'')::text', H, He, 'false') || E'\n';
  r := r || pg_temp.eq('administrative NO ve vehiculos', 'SELECT private.can_access_registry(''vehiculos'')::text', A, Ae, 'false') || E'\n';
  r := r || pg_temp.eq('quality ve materiales',       'SELECT private.can_access_registry(''materiales'')::text', Q, Qe, 'true') || E'\n';
  r := r || pg_temp.eq('registro inexistente (dev)',  'SELECT private.can_access_registry(''no_existe'')::text', D2, D2e, 'false') || E'\n';

  r := r || E'--- 2) Paridad con el admin de antes (cualquier sub-rol) ---\n';
  r := r || pg_temp.eq('is_admin: administrative', 'SELECT (SELECT private.is_admin())::text', A, Ae, 'true') || E'\n';
  r := r || pg_temp.eq('is_admin: hr',             'SELECT (SELECT private.is_admin())::text', H, He, 'true') || E'\n';
  r := r || pg_temp.eq('is_admin: quality',        'SELECT (SELECT private.is_admin())::text', Q, Qe, 'true') || E'\n';
  r := r || pg_temp.eq('is_admin: management inactivo', 'SELECT (SELECT private.is_admin())::text', I, Ie, 'false') || E'\n';
  r := r || pg_temp.eq('is_admin: technician',     'SELECT (SELECT private.is_admin())::text', T, Te, 'false') || E'\n';
  r := r || pg_temp.eq('is_staff: hr',             'SELECT (SELECT private.is_staff())::text', H, He, 'true') || E'\n';
  r := r || pg_temp.eq('is_staff: client',         'SELECT (SELECT private.is_staff())::text', C, Ce, 'false') || E'\n';
  r := r || pg_temp.eq('management lee todos los perfiles (RLS)', 'SELECT (count(*) > 5)::text FROM public.user_profiles', Q, Qe, 'true') || E'\n';
  r := r || pg_temp.eq('technician solo ve su perfil', 'SELECT count(*)::text FROM public.user_profiles', T, Te, '1') || E'\n';
  r := r || pg_temp.t('management desactiva a un technician (is_active directo)', format('UPDATE public.user_profiles SET is_active=false, updated_at=now() WHERE id=%L', T), A, Ae, true) || E'\n';
  r := r || pg_temp.t('management reactiva al technician', format('UPDATE public.user_profiles SET is_active=true, updated_at=now() WHERE id=%L', T), A, Ae, true) || E'\n';
  r := r || pg_temp.t('management desactiva su propia cuenta (bloqueado)', format('UPDATE public.user_profiles SET is_active=false WHERE id=%L', A), A, Ae, false) || E'\n';
  r := r || pg_temp.t('management cambia client -> technician', format('SELECT public.update_user_role(%L, ''technician'')', C), H, He, true) || E'\n';
  r := r || pg_temp.t('management cambia technician -> client', format('SELECT public.update_user_role(%L, ''client'')', C), H, He, true) || E'\n';
  r := r || pg_temp.t('management cambia su nombre', format('UPDATE public.user_profiles SET full_name=''HR 2'' WHERE id=%L', H), H, He, true) || E'\n';
  r := r || pg_temp.t('precheck de correo sobre client', format('SELECT public.admin_email_change_precheck(%L, ''nuevo.rbac@example.com'', ''cambio de buzon'')', O), Q, Qe, true) || E'\n';
  r := r || pg_temp.t('precheck de correo sobre technician (bloqueado)', format('SELECT public.admin_email_change_precheck(%L, ''x1@example.com'', ''cambio de buzon'')', T), Q, Qe, false) || E'\n';

  r := r || E'--- 3) management NO escala privilegios (decisión B: solo dev asigna management/sub-rol) ---\n';
  r := r || pg_temp.t('asigna management a un client (bloqueado)', format('SELECT public.update_user_role(%L, ''management'', ''administrative'')', C), A, Ae, false) || E'\n';
  r := r || pg_temp.t('cambia el sub_role de otro management (bloqueado)', format('SELECT public.update_user_role(%L, ''management'', ''quality'')', H), A, Ae, false) || E'\n';
  r := r || pg_temp.t('degrada a otro management a client (bloqueado)', format('SELECT public.update_user_role(%L, ''client'')', H), A, Ae, false) || E'\n';
  r := r || pg_temp.t('asigna dev (bloqueado)', format('SELECT public.update_user_role(%L, ''dev'')', T), A, Ae, false) || E'\n';
  r := r || pg_temp.t('cambia el rol de una cuenta dev (bloqueado)', format('SELECT public.update_user_role(%L, ''client'')', D2), A, Ae, false) || E'\n';
  r := r || pg_temp.t('cambia el rol del Master (bloqueado)', format('SELECT public.update_user_role(%L, ''client'')', M), A, Ae, false) || E'\n';
  r := r || pg_temp.t('cambia su propio rol (bloqueado)', format('SELECT public.update_user_role(%L, ''client'')', A), A, Ae, false) || E'\n';
  r := r || pg_temp.t('UPDATE directo de role (bloqueado)', format('UPDATE public.user_profiles SET role=''dev'' WHERE id=%L', A), A, Ae, false) || E'\n';
  r := r || pg_temp.t('UPDATE directo de sub_role propio (bloqueado)', format('UPDATE public.user_profiles SET sub_role=''quality'' WHERE id=%L', A), A, Ae, false) || E'\n';
  r := r || pg_temp.t('UPDATE directo de sub_role ajeno (bloqueado)', format('UPDATE public.user_profiles SET sub_role=''quality'' WHERE id=%L', H), A, Ae, false) || E'\n';
  r := r || pg_temp.t('technician llama update_user_role (bloqueado)', format('SELECT public.update_user_role(%L, ''client'')', O), T, Te, false) || E'\n';
  r := r || pg_temp.t('client llama update_user_role (bloqueado)', format('SELECT public.update_user_role(%L, ''client'')', O), C, Ce, false) || E'\n';
  r := r || pg_temp.t('management INACTIVO llama update_user_role (bloqueado)', format('SELECT public.update_user_role(%L, ''technician'')', O), I, Ie, false) || E'\n';
  r := r || pg_temp.t('technician llama my_registry_access sin error', 'SELECT public.my_registry_access()', T, Te, true) || E'\n';

  r := r || E'--- 4) dev asigna rol + sub-rol de forma atómica ---\n';
  r := r || pg_temp.t('dev: management sin sub_role (bloqueado)', format('SELECT public.update_user_role(%L, ''management'')', C), D2, D2e, false) || E'\n';
  r := r || pg_temp.t('dev: management con sub_role inválido (bloqueado)', format('SELECT public.update_user_role(%L, ''management'', ''ceo'')', C), D2, D2e, false) || E'\n';
  r := r || pg_temp.t('dev: technician CON sub_role (bloqueado)', format('SELECT public.update_user_role(%L, ''technician'', ''hr'')', C), D2, D2e, false) || E'\n';
  r := r || pg_temp.t('dev: rol inexistente (bloqueado)', format('SELECT public.update_user_role(%L, ''admin'')', C), D2, D2e, false) || E'\n';
  r := r || pg_temp.t('dev: client -> management + hr', format('SELECT public.update_user_role(%L, ''management'', ''hr'')', C), D2, D2e, true) || E'\n';
  r := r || pg_temp.eq('  queda management/hr', format('SELECT role::text || ''/'' || coalesce(sub_role::text, ''-'') FROM public.user_profiles WHERE id=%L', C), D2, D2e, 'management/hr') || E'\n';
  r := r || pg_temp.eq('  y ve los registros de hr', 'SELECT array_to_string(public.my_registry_access(), '','')', C, Ce, 'cliente,rh,vehiculos') || E'\n';
  r := r || pg_temp.t('dev: cambia hr -> quality', format('SELECT public.update_user_role(%L, ''management'', ''quality'')', C), D2, D2e, true) || E'\n';
  r := r || pg_temp.eq('  ahora ve los de quality', 'SELECT array_to_string(public.my_registry_access(), '','')', C, Ce, 'indicadores,materiales,procedimientos') || E'\n';
  r := r || pg_temp.t('dev: degrada management -> technician', format('SELECT public.update_user_role(%L, ''technician'')', C), D2, D2e, true) || E'\n';
  r := r || pg_temp.eq('  sub_role queda NULL y sin registros', format('SELECT coalesce(sub_role::text, ''NULL'') || ''|'' || (SELECT array_to_string(public.my_registry_access(), '','')) FROM public.user_profiles WHERE id=%L', C), C, Ce, 'NULL|') || E'\n';
  r := r || pg_temp.t('dev: llamada de 2 argumentos (compatibilidad)', format('SELECT public.update_user_role(%L, ''client'')', C), D2, D2e, true) || E'\n';
  r := r || pg_temp.t('dev asigna dev (bloqueado: solo el Master)', format('SELECT public.update_user_role(%L, ''dev'')', T), D2, D2e, false) || E'\n';
  r := r || pg_temp.t('dev cambia su propio rol (bloqueado)', format('SELECT public.update_user_role(%L, ''client'')', D2), D2, D2e, false) || E'\n';
  r := r || pg_temp.t('Master asigna dev', format('SELECT public.update_user_role(%L, ''dev'')', O), M, Me, true) || E'\n';
  r := r || pg_temp.t('Master asigna management + administrative', format('SELECT public.update_user_role(%L, ''management'', ''administrative'')', O), M, Me, true) || E'\n';

  r := r || E'--- 5) CHECK de coherencia (como postgres, sin RLS) ---\n';
  r := r || pg_temp.ts('management SIN sub_role (rechazado)', format('UPDATE public.user_profiles SET role=''management'', sub_role=NULL WHERE id=%L', T), false) || E'\n';
  r := r || pg_temp.ts('technician CON sub_role (rechazado)', format('UPDATE public.user_profiles SET sub_role=''hr'' WHERE id=%L', T), false) || E'\n';
  r := r || pg_temp.ts('management con sub_role (aceptado)', format('UPDATE public.user_profiles SET role=''management'', sub_role=''hr'' WHERE id=%L', T), true) || E'\n';
  r := r || pg_temp.ts('quitar sub_role a un management (rechazado)', format('UPDATE public.user_profiles SET sub_role=NULL WHERE id=%L', T), false) || E'\n';

  r := r || E'--- 6) Altas: nadie elige su rol con la metadata (handle_new_user) ---\n';
  INSERT INTO auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) VALUES
    ('00000000-0000-0000-0000-000000000000', 'bb000000-0000-4000-8000-0000000000a1', 'authenticated', 'authenticated', 'meta.dev@example.com', '', now(), '{}', '{"role":"dev","full_name":"Intruso Dev"}', now(), now()),
    ('00000000-0000-0000-0000-000000000000', 'bb000000-0000-4000-8000-0000000000a2', 'authenticated', 'authenticated', 'meta.mgmt@example.com', '', now(), '{}', '{"role":"management","sub_role":"hr","full_name":"Intruso Mgmt"}', now(), now()),
    ('00000000-0000-0000-0000-000000000000', 'bb000000-0000-4000-8000-0000000000a3', 'authenticated', 'authenticated', 'meta.admin@example.com', '', now(), '{}', '{"role":"admin"}', now(), now());
  r := r || pg_temp.eqs('metadata role=dev -> client', 'SELECT role::text || ''/'' || coalesce(sub_role::text, ''-'') FROM public.user_profiles WHERE id=''bb000000-0000-4000-8000-0000000000a1''', 'client/-') || E'\n';
  r := r || pg_temp.eqs('metadata role=management -> client sin sub_role', 'SELECT role::text || ''/'' || coalesce(sub_role::text, ''-'') FROM public.user_profiles WHERE id=''bb000000-0000-4000-8000-0000000000a2''', 'client/-') || E'\n';
  r := r || pg_temp.eqs('metadata role=admin -> client', 'SELECT role::text FROM public.user_profiles WHERE id=''bb000000-0000-4000-8000-0000000000a3''', 'client') || E'\n';
  r := r || pg_temp.eqs('el full_name de la invitación se conserva', 'SELECT full_name FROM public.user_profiles WHERE id=''bb000000-0000-4000-8000-0000000000a2''', 'Intruso Mgmt') || E'\n';

  r := r || E'--- 7) Sin referencias sueltas a admin + auditoría ---\n';
  r := r || pg_temp.eqs('políticas con el literal admin', 'SELECT count(*)::text FROM pg_policies WHERE schemaname IN (''public'',''private'',''storage'') AND (coalesce(qual,'''') || coalesce(with_check,'''')) LIKE ''%''''admin''''%''', '0') || E'\n';
  r := r || pg_temp.eqs('funciones con el literal admin', 'SELECT count(*)::text FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN (''public'',''private'') AND p.prokind=''f'' AND p.prosrc LIKE ''%''''admin''''%''', '0') || E'\n';
  r := r || pg_temp.eqs('update_user_role: una sola firma', 'SELECT count(*)::text FROM pg_proc WHERE proname=''update_user_role'' AND pronamespace=''public''::regnamespace', '1') || E'\n';
  r := r || pg_temp.eqs('wtgmFile admin all ahora usa management', 'SELECT count(*)::text FROM pg_policies WHERE tablename=''wtgmFile'' AND policyname=''wtgmFile admin all'' AND qual LIKE ''%management%''', '1') || E'\n';
  r := r || pg_temp.eqs('el cambio de sub_role queda auditado', 'SELECT (count(*) > 0)::text FROM public.audit_logs WHERE table_name = ''public.user_profiles'' AND new_data::text LIKE ''%sub_role%''', 'true') || E'\n';

  nfail := (length(r) - length(replace(r, 'FALLO', ''))) / 5;
  r := r || format(E'\n=== %s prueba(s) con FALLO ===\n', nfail);
  RAISE NOTICE E'\n%', r;
END
$outer$;
ROLLBACK;
