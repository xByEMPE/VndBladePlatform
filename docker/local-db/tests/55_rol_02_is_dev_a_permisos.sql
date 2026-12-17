-- Pruebas de supabase/proposals/rol_02_is_dev_a_permisos.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/rol_02_is_dev_a_permisos.sql; sed '' docker/local-db/tests/55_rol_02_is_dev_a_permisos.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/55_rol_02_is_dev_a_permisos.sql
-- KEVIN cambia de rol (lo asigna el Master Dev, que puede dar roles de TI) · JOSE = técnico

BEGIN;

CREATE FUNCTION pg_temp.como_kevin(p_rol text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', '{"sub":"0c1c7b06-22c7-4140-bf16-24e2837ceca5","email":"enrique.hernandez@bo.vindgroup.com.mx","role":"authenticated"}', true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', p_rol);
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
END $$;

-- Datos de prueba: un ticket asignado a KEVIN con una nota interna de TI
INSERT INTO public.tickets (id, title, reporter_id, assigned_to)
VALUES ('5e0e0e0e-0000-4000-8000-000000000802', 'PRUEBA rol_02', '00000000-0000-4000-8000-00000000d001', '02943747-e646-4f85-9513-79b789b53c7b');
INSERT INTO public.ticket_comments (ticket_id, author_id, body, is_internal)
VALUES ('5e0e0e0e-0000-4000-8000-000000000802', '0c1c7b06-22c7-4140-bf16-24e2837ceca5', 'nota interna', true);

-- T1 qué puede cada rol con lo que antes era «dev» -------------------------------------------------------------------------
DO $$
DECLARE r record; zonas int; param_hse int; param_cal int; auditoria bigint; nota boolean; planea boolean; requisicion boolean;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    -- rol,         configura el sistema, parámetro HSE, parámetro Calidad, auditoría, ticket asignado, planea, requisición
    ('ti_dev',      true,  true,  true,  true,  true,  true,  true),
    ('hr_admin',    true,  false, false, false, false, false, false),
    ('hse',         false, true,  false, false, false, false, false),
    ('quality',     false, false, true,  false, false, false, false),
    ('supervisor',  false, false, false, false, false, false, false),
    ('planner_palas', false, false, false, false, false, true, true)
  ) AS x(rol, configura, p_hse, p_cal, audita, ve_ticket, planea_ok, req_ok) LOOP
    PERFORM pg_temp.como_kevin(r.rol);
    EXECUTE 'SET LOCAL ROLE authenticated';
    UPDATE public.operating_zones SET name = name WHERE code = 'sur';
    GET DIAGNOSTICS zonas = ROW_COUNT;
    UPDATE public.business_parameters SET value = value WHERE code = 'daily_evidence_cutoff_hour';
    GET DIAGNOSTICS param_hse = ROW_COUNT;
    UPDATE public.business_parameters SET value = value WHERE code = 'rating_scale_max';
    GET DIAGNOSTICS param_cal = ROW_COUNT;
    SELECT count(*) INTO auditoria FROM public.audit_logs;
    nota := EXISTS (SELECT 1 FROM public.ticket_comments WHERE ticket_id = '5e0e0e0e-0000-4000-8000-000000000802' AND is_internal);
    planea := private.can_plan();
    requisicion := private.can_register_requisition();
    EXECUTE 'RESET ROLE';
    ASSERT (zonas = 1) = r.configura, format('T1 %s y configurar el sistema (zonas)', r.rol);
    ASSERT (param_hse = 1) = r.p_hse, format('T1 %s y el parámetro de HSE', r.rol);
    ASSERT (param_cal = 1) = r.p_cal, format('T1 %s y el parámetro de Calidad', r.rol);
    ASSERT (auditoria > 0) = r.audita, format('T1 %s y la auditoría (%s)', r.rol, auditoria);
    ASSERT nota = r.ve_ticket, format('T1 %s y la nota interna del ticket que tiene asignado', r.rol);
    ASSERT planea = r.planea_ok AND requisicion = r.req_ok, format('T1 %s y planear o registrar requisiciones', r.rol);
  END LOOP;
END $$;

-- T2 RH configura permisos, pero no los de su propio rol ni los de TI ---------------------------------------------------------
DO $$
DECLARE propio boolean := true; de_ti boolean := true; n int;
BEGIN
  PERFORM pg_temp.como_kevin('hr_admin');
  EXECUTE 'SET LOCAL ROLE authenticated';
  INSERT INTO public.role_permissions (role_key, module_code, action) VALUES ('almacen', 'hse', 'read');
  GET DIAGNOSTICS n = ROW_COUNT;
  BEGIN INSERT INTO public.role_permissions (role_key, module_code, action) VALUES ('hr_admin', 'hse', 'read');
  EXCEPTION WHEN insufficient_privilege THEN propio := false; END;
  BEGIN DELETE FROM public.role_permissions WHERE role_key = 'ti_dev' AND module_code = 'audit';
  EXCEPTION WHEN insufficient_privilege THEN de_ti := false; END;
  EXECUTE 'RESET ROLE';
  ASSERT n = 1, 'T2 RH no pudo dar un permiso a otro rol';
  ASSERT NOT propio, 'T2 RH se dio un permiso a su propio rol';
  ASSERT NOT de_ti, 'T2 RH cambió los permisos de TI';
  ASSERT EXISTS (SELECT 1 FROM public.role_permissions WHERE role_key = 'ti_dev' AND module_code = 'audit'), 'T2 se borró un permiso de TI';
END $$;

-- T3 RH liga la cuenta de un colaborador (antes solo TI) ---------------------------------------------------------------------
DO $$
DECLARE n int;
BEGIN
  PERFORM pg_temp.como_kevin('hr_admin');
  EXECUTE 'SET LOCAL ROLE authenticated';
  UPDATE public.collaborators SET user_id = NULL WHERE id = '2db846e5-9b47-4b67-9db7-6fdd2ad13715';
  GET DIAGNOSTICS n = ROW_COUNT;
  EXECUTE 'RESET ROLE';
  ASSERT n = 1, 'T3 RH no pudo cambiar la liga cuenta-colaborador';
END $$;

SELECT 'OK: todas las pruebas de rol_02 (is_dev a permisos) pasaron' AS resultado;

ROLLBACK;
