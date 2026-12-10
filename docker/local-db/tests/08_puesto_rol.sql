-- Pruebas de supabase/proposals/roles_01_puesto_rol.sql. Todo se revierte (ROLLBACK).
-- Ensayo en seco:
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/roles_01_puesto_rol.sql; sed '' docker/local-db/tests/08_puesto_rol.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Usuarios: DEV = dev.local · TEC = fernando.vallejo (technician) · CLI = demo@vindgroup.com (cliente)

DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.job_position_roles) = 35, 'T1 35 puestos con rol';
  ASSERT (SELECT count(*) FROM public.job_position_roles r JOIN public.job_positions j ON j.id = r.job_position_id
            WHERE j.name = 'TECNICO DE MANTENIMIENTO' AND r.role_key = 'repairer') = 1, 'T1b técnico de mantenimiento = reparador';
  -- Los técnicos activos con puesto TECNICO DE MANTENIMIENTO salen como Reparador (54)
  ASSERT (SELECT count(*) FROM public.collaborators c JOIN public.job_position_roles r ON r.job_position_id = c.job_position_id
            WHERE c.is_active AND r.role_key = 'repairer') = 54, 'T2 reparadores activos';
  -- Puestos sin rol no aparecen (compras, finanzas…)
  ASSERT (SELECT count(*) FROM public.job_position_roles r JOIN public.job_positions j ON j.id = r.job_position_id
            WHERE j.name IN ('ESPECIALISTA DE COMPRAS', 'RESPONSABLE DE FINANZAS', 'DIRECTOR OPERATIVO')) = 0, 'T3 puestos sin rol';
  -- TI no sale de un puesto
  ASSERT (SELECT count(*) FROM public.job_position_roles WHERE role_key IN ('ti_lead', 'ti_dev', 'client')) = 0, 'T4 ti/cliente no se mapean';
END $$;

-- T5) el CHECK rechaza roles ajenos al mapeo
DO $$ BEGIN
  BEGIN
    UPDATE public.job_position_roles SET role_key = 'ti_lead' WHERE job_position_id = (SELECT job_position_id FROM public.job_position_roles LIMIT 1);
    ASSERT false, 'T5 aceptó ti_lead';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;

-- T6) el personal lee; solo dev escribe; el cliente no lee
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; BEGIN
  ASSERT (SELECT count(*) FROM public.job_position_roles) = 35, 'T6 el técnico debe leer el mapeo';
  UPDATE public.job_position_roles SET role_key = 'auxiliar'; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T6 el técnico no debe poder editar el mapeo';
  BEGIN DELETE FROM public.job_position_roles; GET DIAGNOSTICS n = ROW_COUNT; ASSERT n = 0, 'T6 el técnico borró';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN ASSERT (SELECT count(*) FROM public.job_position_roles) = 0, 'T6 el cliente no debe leer el mapeo'; END $$;

RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; BEGIN
  UPDATE public.job_position_roles SET role_key = 'auxiliar' WHERE role_key = 'supervisor'; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, 'T7 dev debe poder reasignar el rol de un puesto';
  UPDATE public.job_position_roles SET role_key = 'supervisor' WHERE role_key = 'auxiliar' AND job_position_id IN (SELECT id FROM public.job_positions WHERE name = 'SUPERVISOR DE OPERACIONES');
END $$;

RESET ROLE;
SELECT 'OK: todas las pruebas de puesto→rol pasaron' AS resultado;
ROLLBACK;
