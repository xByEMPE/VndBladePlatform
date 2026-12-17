-- Pruebas de supabase/proposals/roles_02_role_key.sql. Todo se revierte (ROLLBACK).
-- RLS real con usuarios REALES. Ensayo en seco:
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/roles_02_role_key.sql; sed '' docker/local-db/tests/09_role_key.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- MASTER = enrique (dev master) · DEV = dev.local (dev) · GER = kevin (management/administrative) · TEC = fernando (technician)

-- T1) backfill: cada cuenta tiene el rol fino que le toca y es coherente
DO $$ BEGIN
  ASSERT (SELECT role_key FROM public.staff_members WHERE email = 'enrique.hernandez@bo.vindgroup.com.mx') = 'ti_lead', 'T1 el Master es DEV master';
  ASSERT (SELECT role_key FROM public.staff_members WHERE email = 'dev.local@vindgroup.test') = 'ti_dev', 'T1 el otro dev es DEV';
  ASSERT (SELECT count(*) FROM public.staff_members WHERE role = 'technician' AND role_key = 'repairer') = 3, 'T1 técnicos = reparador';
  ASSERT (SELECT role_key FROM public.staff_members WHERE sub_role = 'hr') = 'hr_admin', 'T1 hr';
  ASSERT (SELECT role_key FROM public.staff_members WHERE sub_role = 'quality') = 'quality', 'T1 quality';
  ASSERT (SELECT count(*) FROM public.staff_members WHERE sub_role = 'administrative' AND role_key = 'supervisor') = 2, 'T1 administrative = supervisor';
  ASSERT (SELECT count(*) FROM public.staff_members WHERE role_key IS NULL) = 0, 'T1 sin nulos';
END $$;

-- T2) el CHECK rechaza un rol fino incoherente con role/sub_role
DO $$ BEGIN
  BEGIN UPDATE public.staff_members SET role_key = 'hse' WHERE email = 'fernando.vallejo@vindgroup.com.mx'; ASSERT false, 'T2 aceptó hse para un técnico';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.staff_members SET role_key = 'quality' WHERE email = 'kevin.eduardo@bo.vindgroup.com.mx'; ASSERT false, 'T2 aceptó quality con sub_role administrative';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.staff_members SET role_key = 'inventado' WHERE email = 'fernando.vallejo@vindgroup.com.mx'; ASSERT false, 'T2 aceptó una clave inventada';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.staff_members SET role_key = 'ti_lead' WHERE email = 'dev.local@vindgroup.test'; ASSERT false, 'T2 ti_lead para otro dev';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;

-- T3) set_user_role_key como Master: gerencia -> planner_palas (mismo role/sub_role, cambia solo la clave)
SELECT set_config('request.jwt.claims', '{"sub":"0c1c7b06-22c7-4140-bf16-24e2837ceca5","email":"enrique.hernandez@bo.vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'planner_palas') IS TRUE, 'T3 debe aplicar';
  ASSERT (SELECT role_key FROM public.staff_members WHERE user_id = '02943747-e646-4f85-9513-79b789b53c7b') = 'planner_palas', 'T3 clave nueva';
  -- cambiar a un rol de otra familia ajusta role/sub_role y la clave
  PERFORM public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'repairer');
  ASSERT (SELECT role::text || '/' || coalesce(sub_role::text, '-') || '/' || role_key FROM public.staff_members WHERE user_id = '02943747-e646-4f85-9513-79b789b53c7b') = 'technician/-/repairer', 'T3 cambio de familia';
  PERFORM public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'hse');
  ASSERT (SELECT role::text || '/' || sub_role::text || '/' || role_key FROM public.staff_members WHERE user_id = '02943747-e646-4f85-9513-79b789b53c7b') = 'management/administrative/hse', 'T3 vuelta a gerencia';
  -- el Master puede asignar DEV, pero nunca DEV master
  PERFORM public.set_user_role_key('5f4615a4-c138-49ba-9485-710f46b6fdc8', 'ti_dev');
  ASSERT (SELECT role_key FROM public.staff_members WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8') = 'ti_dev', 'T3 el Master asigna DEV';
  BEGIN PERFORM public.set_user_role_key('5f4615a4-c138-49ba-9485-710f46b6fdc8', 'ti_lead'); ASSERT false, 'T3 asignó DEV master';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.set_user_role_key('5f4615a4-c138-49ba-9485-710f46b6fdc8', 'inventado'); ASSERT false, 'T3 aceptó clave inválida';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END $$;

-- T4) update_user_role (el camino viejo) ajusta la clave por defecto
DO $$ BEGIN
  PERFORM public.update_user_role('5f4615a4-c138-49ba-9485-710f46b6fdc8', 'technician', NULL);
  ASSERT (SELECT role_key FROM public.staff_members WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8') = 'repairer', 'T4 el camino viejo recalcula la clave';
END $$;

-- T5) un DEV que no es Master NO puede asignar dev ni tocar al Master; un técnico no puede nada
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN PERFORM public.set_user_role_key('5f4615a4-c138-49ba-9485-710f46b6fdc8', 'ti_dev'); ASSERT false, 'T5 un dev no Master asignó dev';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.set_user_role_key('0c1c7b06-22c7-4140-bf16-24e2837ceca5', 'ti_dev'); ASSERT false, 'T5 tocó al Master';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  PERFORM public.set_user_role_key('5f4615a4-c138-49ba-9485-710f46b6fdc8', 'auxiliar');
  ASSERT (SELECT role_key FROM public.staff_members WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8') = 'auxiliar', 'T5 un dev sí cambia técnicos entre sí';
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN PERFORM public.set_user_role_key('68f11a7d-f66e-43b2-9db3-5e04f8f5ade6', 'hse'); ASSERT false, 'T5 un técnico cambió roles';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  -- y no puede editar su propia clave directamente (solo full_name, avatar_url, updated_at)
  BEGIN UPDATE public.staff_members SET role_key = 'repairer' WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8'; ASSERT false, 'T5 editó role_key directo';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  ASSERT public.get_current_role_key() = 'auxiliar', 'T5 get_current_role_key del técnico (ahora auxiliar)';
END $$;

-- T6) clientes: 'client'; sin sesión: null
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","email":"demo@vindgroup.com","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN ASSERT public.get_current_role_key() = 'client', 'T6 el cliente es client'; END $$;

-- T7) alta con rol fino: solo el Master registra dev; gerencia/dev registran el resto; todo en una transacción
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"0c1c7b06-22c7-4140-bf16-24e2837ceca5","email":"enrique.hernandez@bo.vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE v uuid; BEGIN
  v := public.register_staff_with_key('nuevo.hse@vindgroup.test', 'Nuevo HSE', 'hse', 'Temp-Pass1!');
  ASSERT (SELECT role::text || '/' || sub_role::text || '/' || role_key FROM public.staff_members WHERE user_id = v) = 'management/administrative/hse', 'T7 alta hse';
  v := public.register_staff_with_key('nuevo.coord@vindgroup.test', 'Nuevo Coord', 'coord_palas', 'Temp-Pass1!');
  ASSERT (SELECT role_key FROM public.staff_members WHERE user_id = v) = 'coord_palas', 'T7 alta coord_palas';
  v := public.register_staff_with_key('nuevo.dev@vindgroup.test', 'Nuevo Dev', 'ti_dev', 'Temp-Pass1!');
  ASSERT (SELECT role_key FROM public.staff_members WHERE user_id = v) = 'ti_dev', 'T7 el Master registra un DEV';
  BEGIN PERFORM public.register_staff_with_key('x@vindgroup.test', 'X Persona', 'ti_lead', 'Temp-Pass1!'); ASSERT false, 'T7 registró un DEV master';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  BEGIN PERFORM public.register_staff_with_key('y@vindgroup.test', 'Y Persona', 'inventado', 'Temp-Pass1!'); ASSERT false, 'T7 clave inválida';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  PERFORM public.register_staff_with_key('otro.hse@vindgroup.test', 'Otro HSE', 'hse', 'Temp-Pass1!');
  BEGIN PERFORM public.register_staff_with_key('otro.dev@vindgroup.test', 'Otro Dev', 'ti_dev', 'Temp-Pass1!'); ASSERT false, 'T7 un dev no Master registró dev';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  ASSERT (SELECT count(*) FROM public.staff_members WHERE email = 'otro.dev@vindgroup.test') = 0, 'T7 no debe quedar rastro del alta fallida';
END $$;

RESET ROLE;
SELECT 'OK: todas las pruebas de role_key pasaron' AS resultado;
ROLLBACK;
