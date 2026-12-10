-- Pruebas de supabase/proposals/roles_03_alta_rh_y_dev.sql (requiere roles_02 aplicada). Todo se revierte (ROLLBACK).
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/roles_03_alta_rh_y_dev.sql; sed '' docker/local-db/tests/10_alta_rh_y_dev.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- RH = prueba.nuevo (management/hr) · DEV = dev.local · MASTER = enrique · SUP = kevin (supervisor) · QUA = danyblasgomez (quality) · TEC = fernando

-- T1) RH da de alta cualquier rol por puesto, pero no DEV
SELECT set_config('request.jwt.claims', '{"sub":"20b49c06-89d3-41ce-b028-42b16fc960e3","email":"prueba.nuevo@example.com","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE v uuid; BEGIN
  v := public.register_staff_with_key('rh.hse@vindgroup.test', 'Alta Por RH', 'hse', 'Temp-Pass1!');
  ASSERT (SELECT role_key FROM public.staff_members WHERE user_id = v) = 'hse', 'T1 RH da de alta HSE';
  v := public.register_staff_with_key('rh.tec@vindgroup.test', 'Tecnico Por RH', 'repairer', 'Temp-Pass1!');
  ASSERT (SELECT role_key FROM public.staff_members WHERE user_id = v) = 'repairer', 'T1 RH da de alta técnico';
  BEGIN PERFORM public.register_staff_with_key('rh.dev@vindgroup.test', 'Dev Por RH', 'ti_dev', 'Temp-Pass1!'); ASSERT false, 'T1 RH registró un DEV';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.register_staff_with_key('rh.lead@vindgroup.test', 'Lead Por RH', 'ti_lead', 'Temp-Pass1!'); ASSERT false, 'T1 RH registró DEV master';
  EXCEPTION WHEN insufficient_privilege OR invalid_parameter_value THEN NULL; END;
END $$;

-- T2) un DEV da de alta (no dev); el MASTER también dev
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE v uuid; BEGIN
  v := public.register_staff_with_key('dev.hse@vindgroup.test', 'Alta Por Dev', 'hse', 'Temp-Pass1!');
  ASSERT (SELECT role_key FROM public.staff_members WHERE user_id = v) = 'hse', 'T2 el DEV da de alta';
  BEGIN PERFORM public.register_staff_with_key('dev.dev@vindgroup.test', 'Dev Por Dev', 'ti_dev', 'Temp-Pass1!'); ASSERT false, 'T2 un DEV registró otro DEV';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"0c1c7b06-22c7-4140-bf16-24e2837ceca5","email":"enrique.hernandez@bo.vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE v uuid; BEGIN
  v := public.register_staff_with_key('master.dev@vindgroup.test', 'Dev Por Master', 'ti_dev', 'Temp-Pass1!');
  ASSERT (SELECT role_key FROM public.staff_members WHERE user_id = v) = 'ti_dev', 'T2 el Master registra DEV';
END $$;

-- T3) el resto NO da de alta, aunque sea gerencia: supervisor, calidad, técnico
DO $$ BEGIN NULL; END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN PERFORM public.register_staff_with_key('sup.x@vindgroup.test', 'Sup X', 'hse', 'Temp-Pass1!'); ASSERT false, 'T3 un supervisor dio de alta';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN PERFORM public.register_staff_with_key('qua.x@vindgroup.test', 'Qua X', 'hse', 'Temp-Pass1!'); ASSERT false, 'T3 calidad dio de alta';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN PERFORM public.register_staff_with_key('tec.x@vindgroup.test', 'Tec X', 'repairer', 'Temp-Pass1!'); ASSERT false, 'T3 un técnico dio de alta';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;

-- T4) sin sesión (anon) no ejecuta
RESET ROLE; SET LOCAL ROLE anon;
DO $$ BEGIN
  BEGIN PERFORM public.register_staff_with_key('anon.x@vindgroup.test', 'Anon X', 'hse', 'Temp-Pass1!'); ASSERT false, 'T4 anon dio de alta';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;

RESET ROLE;
SELECT 'OK: todas las pruebas de alta RH y DEV pasaron' AS resultado;
ROLLBACK;
