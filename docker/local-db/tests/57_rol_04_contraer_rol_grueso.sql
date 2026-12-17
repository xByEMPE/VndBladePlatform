-- Pruebas de supabase/proposals/rol_04_contraer_rol_grueso.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/rol_04_contraer_rol_grueso.sql; sed '' docker/local-db/tests/57_rol_04_contraer_rol_grueso.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/57_rol_04_contraer_rol_grueso.sql
-- dev.local = TI (ti_dev) · KEVIN cambia de rol · JOSE = técnico

BEGIN;

CREATE FUNCTION pg_temp.como(p_sub text, p_email text) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', json_build_object('sub', p_sub, 'email', p_email, 'role', 'authenticated')::text, true);
$$;
CREATE FUNCTION pg_temp.rol_de(p_user uuid) RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(role_key, ',' ORDER BY role_key) FROM public.user_roles WHERE user_id = p_user;
$$;
CREATE FUNCTION pg_temp.como_auth(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE n bigint;
BEGIN
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN EXECUTE p_sql; GET DIAGNOSTICS n = ROW_COUNT;
  EXCEPTION WHEN OTHERS THEN EXECUTE 'RESET ROLE'; RETURN SQLSTATE; END;
  EXECUTE 'RESET ROLE';
  RETURN 'ok:' || n;
END $$;

-- T1 ya no existe el rol grueso ---------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public'
                      AND table_name IN ('staff_members', 'user_profiles', 'staff_invitations', 'project_access')
                      AND column_name IN ('role', 'sub_role')), 'T1 sigue una columna de rol grueso o sub-rol';
  ASSERT to_regtype('public.access_role_enum') IS NULL AND to_regtype('public.management_sub_role_enum') IS NULL, 'T1 siguen los tipos';
  ASSERT to_regclass('private.sub_role_registry_access') IS NULL, 'T1 sigue la matriz de sub-roles';
  ASSERT to_regprocedure('public.update_user_role(uuid,text,text)') IS NULL
     AND to_regprocedure('public.get_current_user_role()') IS NULL
     AND to_regprocedure('private.is_admin()') IS NULL AND to_regprocedure('private.is_dev()') IS NULL,
         'T1 siguen funciones del rol grueso';
END $$;

-- T2 las cuentas siguen funcionando solo con el rol fino ------------------------------------------------------------------------
SELECT pg_temp.como('00000000-0000-4000-8000-00000000d001', 'dev.local@vindgroup.test');
DO $$ BEGIN
  ASSERT pg_temp.como_auth($q$SELECT public.set_user_role_key('c0738b61-0f7f-45a7-b57f-d643bfa2fd64', 'auxiliar')$q$) LIKE 'ok%', 'T2 no se asignó rol';
  ASSERT pg_temp.rol_de('c0738b61-0f7f-45a7-b57f-d643bfa2fd64') = 'auxiliar', 'T2 JOSE no quedó como auxiliar';
  ASSERT pg_temp.como_auth($q$SELECT public.register_staff_with_key('nuevo.rol04@vindgroup.test', 'Nuevo Rol04', 'planner_mtto', 'Temp-Pass1!')$q$) LIKE 'ok%',
         'T2 no se dio de alta personal';
  ASSERT pg_temp.rol_de((SELECT id FROM auth.users WHERE email = 'nuevo.rol04@vindgroup.test')) = 'planner_mtto', 'T2 el alta no quedó como planner';
  ASSERT EXISTS (SELECT 1 FROM public.staff_members sm JOIN auth.users u ON u.id = sm.user_id WHERE u.email = 'nuevo.rol04@vindgroup.test'),
         'T2 el alta no creó la ficha de personal';
  ASSERT pg_temp.como_auth($q$INSERT INTO public.staff_invitations (email, full_name, role_key) VALUES ('inv.rol04@vindgroup.test', 'Inv Rol04', 'gestor_doc')$q$) LIKE 'ok%',
         'T2 no se invitó con rol fino';
END $$;
INSERT INTO auth.users (id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) VALUES
  ('5e0e0e0e-0000-4000-8000-000000000804', 'authenticated', 'authenticated', 'inv.rol04@vindgroup.test', '{"provider":"email"}', '{"full_name":"Inv Rol04"}', now(), now()),
  ('5e0e0e0e-0000-4000-8000-000000000805', 'authenticated', 'authenticated', 'cliente.rol04@example.com', '{"provider":"email"}', '{"full_name":"Cliente Rol04"}', now(), now());
DO $$ BEGIN
  ASSERT pg_temp.rol_de('5e0e0e0e-0000-4000-8000-000000000804') = 'gestor_doc', 'T2 la invitación no dejó el rol fino';
  ASSERT EXISTS (SELECT 1 FROM public.staff_members WHERE user_id = '5e0e0e0e-0000-4000-8000-000000000804'), 'T2 la invitación no creó la ficha';
  ASSERT pg_temp.rol_de('5e0e0e0e-0000-4000-8000-000000000805') = 'client', 'T2 un registro sin invitación no quedó como cliente';
  ASSERT EXISTS (SELECT 1 FROM public.user_profiles WHERE id = '5e0e0e0e-0000-4000-8000-000000000805'), 'T2 el cliente no tiene perfil';
END $$;
DELETE FROM public.staff_members WHERE user_id = '5e0e0e0e-0000-4000-8000-000000000804';
DO $$ BEGIN
  ASSERT pg_temp.rol_de('5e0e0e0e-0000-4000-8000-000000000804') IS NULL, 'T2 al borrar la ficha no se fue su rol';
END $$;

-- T3 la auditoría guarda el rol fino de quien actúa ----------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT role FROM private.actor_identity('00000000-0000-4000-8000-00000000d001')) = 'ti_dev', 'T3 actor_identity no da el rol fino';
  ASSERT (SELECT user_role FROM public.audit_logs WHERE user_id = '00000000-0000-4000-8000-00000000d001' AND table_name = 'public.user_roles'
           ORDER BY created_at DESC LIMIT 1) = 'ti_dev', 'T3 la auditoría no guardó el rol fino';
END $$;

-- T4 registros por permiso y Generador WTG por «Inspecciones · Crear y editar» ----------------------------------------------------
SELECT pg_temp.como('02943747-e646-4f85-9513-79b789b53c7b', 'kevin.eduardo@bo.vindgroup.com.mx');   -- KEVIN = supervisor
DO $$ BEGIN
  ASSERT pg_temp.como_auth($q$SELECT 1 WHERE private.can_access_registry('proyectos') AND NOT private.can_access_registry('rh')$q$) = 'ok:1',
         'T4 el supervisor no tiene el registro de proyectos o tiene el de RH';
  ASSERT pg_temp.como_auth($q$UPDATE public."wtgmFile" SET wind_farm = wind_farm$q$) = 'ok:5', 'T4 el supervisor no edita el Generador WTG';
END $$;
SELECT pg_temp.como('5f4615a4-c138-49ba-9485-710f46b6fdc8', 'fernando.vallejo@vindgroup.com.mx');   -- técnico
DO $$ BEGIN
  ASSERT pg_temp.como_auth($q$UPDATE public."wtgmFile" SET wind_farm = wind_farm$q$) = 'ok:0', 'T4 un técnico editó el Generador WTG';
  ASSERT pg_temp.como_auth($q$SELECT 1 WHERE private.is_staff()$q$) = 'ok:1', 'T4 el técnico ya no cuenta como personal';
END $$;

SELECT 'OK: todas las pruebas de rol_04 (contraer el rol grueso) pasaron' AS resultado;

ROLLBACK;
