-- Pruebas de supabase/proposals/rol_03_cuentas_por_rol_fino.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/rol_03_cuentas_por_rol_fino.sql; sed '' docker/local-db/tests/56_rol_03_cuentas_por_rol_fino.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/56_rol_03_cuentas_por_rol_fino.sql
-- dev.local = TI (ti_dev) · KEVIN cambia de rol · JOSE = técnico · Master Dev = único que asigna roles de TI

BEGIN;

CREATE FUNCTION pg_temp.como(p_sub text, p_email text) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', json_build_object('sub', p_sub, 'email', p_email, 'role', 'authenticated')::text, true);
$$;
CREATE FUNCTION pg_temp.rol_de(p_user uuid) RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(role_key, ',' ORDER BY role_key) FROM public.user_roles WHERE user_id = p_user;
$$;
CREATE FUNCTION pg_temp.falla(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN EXECUTE 'RESET ROLE'; RETURN SQLSTATE; END;
  EXECUTE 'RESET ROLE';
  RETURN 'ok';
END $$;

-- T1 asignar rol por rol fino; el rol grueso ya no lo reescribe -----------------------------------------------------------
SELECT pg_temp.como('00000000-0000-4000-8000-00000000d001', 'dev.local@vindgroup.test');
DO $$ BEGIN
  ASSERT pg_temp.falla($q$SELECT public.set_user_role_key('c0738b61-0f7f-45a7-b57f-d643bfa2fd64', 'auxiliar')$q$) = 'ok', 'T1 TI no asignó auxiliar';
  ASSERT pg_temp.rol_de('c0738b61-0f7f-45a7-b57f-d643bfa2fd64') = 'auxiliar', 'T1 JOSE no quedó como auxiliar';
  ASSERT pg_temp.falla($q$SELECT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'planner_palas')$q$) = 'ok', 'T1 TI no asignó planner';
  ASSERT pg_temp.rol_de('02943747-e646-4f85-9513-79b789b53c7b') = 'planner_palas', 'T1 el rol grueso reescribió el rol fino de KEVIN';
  ASSERT pg_temp.falla($q$SELECT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'ti_dev')$q$) = '42501', 'T1 TI asignó un rol de TI';
  ASSERT pg_temp.falla($q$SELECT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'ti_lead')$q$) = '42501', 'T1 se asignó Master Dev';
  ASSERT pg_temp.falla($q$SELECT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'client')$q$) = '22023', 'T1 se asignó client a personal';
  ASSERT pg_temp.falla($q$SELECT public.set_user_role_key('00000000-0000-4000-8000-00000000d001', 'supervisor')$q$) = '42501', 'T1 TI cambió su propio rol';
  ASSERT pg_temp.falla($q$SELECT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'hr_admin')$q$) = 'ok', 'T1 TI no asignó RH';
END $$;

-- RH (KEVIN) no cambia una cuenta de TI; el Master Dev sí asigna roles de TI
SELECT pg_temp.como('02943747-e646-4f85-9513-79b789b53c7b', 'kevin.eduardo@bo.vindgroup.com.mx');
DO $$ BEGIN
  ASSERT pg_temp.falla($q$SELECT public.set_user_role_key('00000000-0000-4000-8000-00000000d001', 'supervisor')$q$) = '42501', 'T1 RH cambió una cuenta de TI';
  ASSERT pg_temp.falla($q$SELECT public.set_user_role_key('c0738b61-0f7f-45a7-b57f-d643bfa2fd64', 'repairer')$q$) = 'ok', 'T1 RH no cambió a un técnico';
END $$;
SELECT pg_temp.como('0c1c7b06-22c7-4140-bf16-24e2837ceca5', 'enrique.hernandez@bo.vindgroup.com.mx');
DO $$ BEGIN
  ASSERT pg_temp.falla($q$SELECT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'ti_dev')$q$) = 'ok', 'T1 el Master no asignó TI';
  ASSERT pg_temp.rol_de('02943747-e646-4f85-9513-79b789b53c7b') = 'ti_dev', 'T1 KEVIN no quedó como TI';
END $$;

-- T2 dar de alta por rol fino (y la API vieja traduce) ------------------------------------------------------------------------
SELECT pg_temp.como('00000000-0000-4000-8000-00000000d001', 'dev.local@vindgroup.test');
DO $$ BEGIN
  ASSERT pg_temp.falla($q$SELECT public.register_staff_with_key('nuevo.rol03@vindgroup.test', 'Nuevo Rol03', 'planner_mtto', 'Temp-Pass1!')$q$) = 'ok',
         'T2 TI no dio de alta un planner';
  ASSERT pg_temp.rol_de((SELECT id FROM auth.users WHERE email = 'nuevo.rol03@vindgroup.test')) = 'planner_mtto', 'T2 el alta no quedó como planner';
  ASSERT pg_temp.falla($q$SELECT public.register_staff_with_key('otro.rol03@vindgroup.test', 'Otro Rol03', 'ti_dev', 'Temp-Pass1!')$q$) = '42501',
         'T2 TI dio de alta un rol de TI';
  ASSERT pg_temp.falla($q$SELECT public.register_staff_with_key('otro.rol03@vindgroup.test', 'Otro Rol03', 'client', 'Temp-Pass1!')$q$) = '22023',
         'T2 se dio de alta personal como cliente';
  -- (API viejas register_staff_member y update_user_role: retiradas en rol_04)
END $$;

-- T3 invitación con rol fino ---------------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT pg_temp.falla($q$INSERT INTO public.staff_invitations (email, full_name, role_key) VALUES ('inv.rol03@vindgroup.test', 'Inv Rol03', 'coord_palas')$q$) = 'ok',
         'T3 TI no invitó con rol fino';
  ASSERT pg_temp.falla($q$INSERT INTO public.staff_invitations (email, full_name, role_key) VALUES ('inv2.rol03@vindgroup.test', 'Inv Dos', 'ti_dev')$q$) = '42501',
         'T3 TI invitó con un rol de TI';
END $$;
INSERT INTO auth.users (id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
VALUES ('5e0e0e0e-0000-4000-8000-000000000803', 'authenticated', 'authenticated', 'inv.rol03@vindgroup.test',
        '{"provider":"email"}', '{"full_name":"Inv Rol03"}', now(), now());
DO $$ BEGIN
  ASSERT pg_temp.rol_de('5e0e0e0e-0000-4000-8000-000000000803') = 'coord_palas', 'T3 la invitación no dejó el rol fino';
  ASSERT (SELECT accepted_user_id = '5e0e0e0e-0000-4000-8000-000000000803' FROM public.staff_invitations WHERE email = 'inv.rol03@vindgroup.test'),
         'T3 la invitación no quedó aceptada';
END $$;

-- T4 eliminar y «ser personal» sin rol grueso -----------------------------------------------------------------------------------
SELECT pg_temp.como('02943747-e646-4f85-9513-79b789b53c7b', 'kevin.eduardo@bo.vindgroup.com.mx');  -- KEVIN ahora es ti_dev
DO $$ BEGIN
  ASSERT pg_temp.falla($q$SELECT public.admin_delete_user_precheck('00000000-0000-4000-8000-00000000d001')$q$) = '42501',
         'T4 alguien que no es el Master pudo eliminar una cuenta de TI';
END $$;
SELECT pg_temp.como('5f4615a4-c138-49ba-9485-710f46b6fdc8', 'fernando.vallejo@vindgroup.com.mx');
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT private.is_staff(), 'T4 el técnico ya no cuenta como personal';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de rol_03 (cuentas por rol fino) pasaron' AS resultado;

ROLLBACK;
