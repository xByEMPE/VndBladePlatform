-- Pruebas de supabase/proposals/rol_01_quitar_role_key_y_modulos.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/rol_01_quitar_role_key_y_modulos.sql; sed '' docker/local-db/tests/43_rol_01_quitar_role_key_y_modulos.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/43_rol_01_quitar_role_key_y_modulos.sql
-- DEV = dev.local (ti_dev) · MASTER = Master Dev (ti_lead) · KEVIN = supervisor · FER = técnico · CLI = cliente

BEGIN;

SELECT set_config('t.dev', '00000000-0000-4000-8000-00000000d001', true),
       set_config('t.master', '0c1c7b06-22c7-4140-bf16-24e2837ceca5', true),
       set_config('t.kevin', '02943747-e646-4f85-9513-79b789b53c7b', true),
       set_config('t.fer', '5f4615a4-c138-49ba-9485-710f46b6fdc8', true),
       set_config('t.cli', 'ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6', true);

-- T1 las columnas, la sincronización vieja y el trigger de módulos del personal ya no están --------------------------------
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'staff_members'
                        AND column_name IN ('role_key', 'allowed_modules')), 'T1 siguen las columnas';
  ASSERT to_regprocedure('private.staff_role_key_sync()') IS NULL, 'T1 sigue staff_role_key_sync';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = 'public.staff_members'::regclass
                        AND tgname IN ('staff_members_role_key_sync', 'norm_00_sync_modules')), 'T1 siguen triggers viejos en staff_members';
  ASSERT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = 'public.user_roles'::regclass AND tgname = 'user_roles_guard'), 'T1 falta la guarda';
  ASSERT NOT EXISTS (SELECT 1 FROM public.staff_members s WHERE (SELECT count(*) FROM public.user_roles ur WHERE ur.user_id = s.user_id) <> 1),
         'T1 hay personal sin rol o con más de uno';
  ASSERT NOT EXISTS (SELECT 1 FROM public.staff_members s WHERE NOT EXISTS (SELECT 1 FROM public.user_modules m WHERE m.user_id = s.user_id)),
         'T1 el personal perdió sus módulos en user_modules';
END $$;

-- T2 el rol de quien está conectado sale de user_roles ---------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT public.get_current_role_key() = 'ti_dev', 'T2 DEV no es ti_dev';
  ASSERT NOT private.is_master_dev(), 'T2 DEV pasa por Master Dev';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"0c1c7b06-22c7-4140-bf16-24e2837ceca5","email":"enrique.hernandez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT public.get_current_role_key() = 'ti_lead', 'T2 el Master no es ti_lead';
  ASSERT private.is_master_dev(), 'T2 el Master no pasa por Master Dev';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN ASSERT public.get_current_role_key() = 'repairer', 'T2 FER no es técnico'; END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN ASSERT public.get_current_role_key() = 'client', 'T2 el cliente no es client'; END $$;
RESET ROLE;

-- T3 TI asigna un rol: reemplaza el anterior (un rol por cuenta, RN-PER-02) y queda quién lo asignó -----------------------
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE k uuid := current_setting('t.kevin')::uuid;
BEGIN
  ASSERT public.set_user_role_key(k, 'hse'), 'T3 set_user_role_key no devolvió true';
  PERFORM public.set_user_role_key(k, 'quality');
  BEGIN PERFORM public.set_user_role_key(k, 'ti_lead'); ASSERT false, 'T3 asignó DEV master';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.set_user_role_key(k, 'inventado'); ASSERT false, 'T3 aceptó un rol inventado';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT array_agg(role_key) FROM public.user_roles WHERE user_id = current_setting('t.kevin')::uuid) = ARRAY['quality'],
         'T3 la cuenta no quedó solo con su rol nuevo';
  ASSERT (SELECT assigned_by FROM public.user_roles WHERE user_id = current_setting('t.kevin')::uuid) = current_setting('t.dev')::uuid,
         'T3 no quedó quién asignó el rol';
  ASSERT (SELECT role::text || '/' || sub_role::text FROM public.staff_members WHERE user_id = current_setting('t.kevin')::uuid)
       = 'management/quality', 'T3 el rol grueso y sub-rol no siguieron al rol fino (RN-CTA-04)';
END $$;

-- T4 el camino viejo (update_user_role) deja el rol por defecto del rol grueso -------------------------------------------
SET LOCAL ROLE authenticated;
DO $$ BEGIN PERFORM public.update_user_role(current_setting('t.kevin')::uuid, 'technician', NULL); END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT array_agg(role_key) FROM public.user_roles WHERE user_id = current_setting('t.kevin')::uuid) = ARRAY['repairer'],
         'T4 el camino viejo no dejó el rol por defecto';
END $$;

-- T5 alta con rol fino: solo RH y TI (RN-CTA-03) ---------------------------------------------------------------------------
SET LOCAL ROLE authenticated;
DO $$
DECLARE v uuid;
BEGIN
  v := public.register_staff_with_key('prueba.rol01@vindgroup.test', 'Prueba Rol Uno', 'almacen', 'Prueba#2026x');
  PERFORM set_config('t.nuevo', v::text, true);
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT array_agg(role_key) FROM public.user_roles WHERE user_id = current_setting('t.nuevo')::uuid) = ARRAY['almacen'],
         'T5 el alta no quedó con su rol';
  ASSERT (SELECT assigned_by FROM public.user_roles WHERE user_id = current_setting('t.nuevo')::uuid) = current_setting('t.dev')::uuid,
         'T5 no quedó quién dio el alta';
  ASSERT (SELECT role::text || '/' || sub_role::text FROM public.staff_members WHERE user_id = current_setting('t.nuevo')::uuid)
       = 'management/administrative', 'T5 rol grueso del alta';
END $$;
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN PERFORM public.register_staff_with_key('otra.prueba@vindgroup.test', 'Otra Prueba', 'repairer', 'Prueba#2026x');
    ASSERT false, 'T5 un técnico dio de alta un acceso';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T6 la guarda de user_roles: RN-CTA-04 (rol coherente) y RN-CTA-06 (ti_lead solo el Master), por cualquier camino ---------
DO $$ BEGIN
  BEGIN UPDATE public.user_roles SET role_key = 'hse' WHERE user_id = current_setting('t.fer')::uuid;
    ASSERT false, 'T6 un técnico quedó con rol de gerencia';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.user_roles SET role_key = 'ti_lead' WHERE user_id = current_setting('t.dev')::uuid;
    ASSERT false, 'T6 otro dev quedó como DEV master';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE public.user_roles SET role_key = 'ti_dev' WHERE user_id = current_setting('t.master')::uuid;
    ASSERT false, 'T6 el Master dejó de ser ti_lead';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.user_roles SET role_key = 'repairer' WHERE user_id = current_setting('t.cli')::uuid;
    ASSERT false, 'T6 un cliente quedó con rol de personal';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;

-- T7 tickets: el aviso llega al Master por user_roles y solo él asigna -------------------------------------------------------
SELECT set_config('t.avisos', (SELECT count(*)::text FROM public.notifications WHERE user_id = current_setting('t.master')::uuid), true);
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE v uuid;
BEGIN
  INSERT INTO public.tickets (title, reporter_id, reporter_email, status)
  VALUES ('Prueba rol_01', current_setting('t.fer')::uuid, 'fernando.vallejo@vindgroup.com.mx', 'abierto') RETURNING id INTO v;
  PERFORM set_config('t.ticket', v::text, true);
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.notifications WHERE user_id = current_setting('t.master')::uuid)
       = current_setting('t.avisos')::int + 1, 'T7 el Master no recibió el aviso del ticket';
END $$;
SELECT set_config('request.jwt.claims', '{"sub":"0c1c7b06-22c7-4140-bf16-24e2837ceca5","email":"enrique.hernandez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  UPDATE public.tickets SET assigned_to = current_setting('t.dev')::uuid WHERE id = current_setting('t.ticket')::uuid;
  ASSERT FOUND, 'T7 el Master no pudo asignar el ticket';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN UPDATE public.tickets SET assigned_to = current_setting('t.master')::uuid WHERE id = current_setting('t.ticket')::uuid;
    ASSERT false, 'T7 un dev que no es el Master reasignó el ticket';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T8 módulos: el cliente sigue copiando de user_profiles; el personal ya no se toca -------------------------------------------
SELECT set_config('t.mod_personal', (SELECT count(*)::text FROM public.user_modules m JOIN public.staff_members s ON s.user_id = m.user_id), true);
UPDATE public.user_profiles SET allowed_modules = '["progress"]' WHERE id = current_setting('t.cli')::uuid;
UPDATE public.staff_members SET full_name = full_name WHERE user_id = current_setting('t.fer')::uuid;
DO $$ BEGIN
  ASSERT (SELECT array_agg(module_code) FROM public.user_modules WHERE user_id = current_setting('t.cli')::uuid) = ARRAY['progress'],
         'T8 user_modules no siguió al cliente';
  ASSERT (SELECT count(*) FROM public.user_modules m JOIN public.staff_members s ON s.user_id = m.user_id) = current_setting('t.mod_personal')::int,
         'T8 cambiaron los módulos del personal';
END $$;

-- T9 baja del personal: se le quitan sus roles --------------------------------------------------------------------------------
DELETE FROM public.staff_members WHERE user_id = current_setting('t.nuevo')::uuid;
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = current_setting('t.nuevo')::uuid), 'T9 la baja dejó su rol';
END $$;

SELECT 'OK: todas las pruebas de rol_01 (quitar role_key y allowed_modules) pasaron' AS resultado;

ROLLBACK;
