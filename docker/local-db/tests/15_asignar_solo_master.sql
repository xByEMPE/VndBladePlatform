-- Pruebas de supabase/proposals/soporte_02_asignar_solo_master.sql. Todo se revierte (ROLLBACK).
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/soporte_02_asignar_solo_master.sql; sed '' docker/local-db/tests/15_asignar_solo_master.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- MASTER = enrique (Master Dev) · DEV = dev.local (desarrollador) · TEC = fernando (reportante, personal)

-- Un ticket de prueba de TEC
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
INSERT INTO public.tickets (id, title) VALUES ('d1000000-0000-4000-8000-000000000001', 'TEST A1 asignación');

-- T1) un desarrollador (no Master) cambia estado y severidad, pero NO asigna ni quita la asignación
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
UPDATE public.tickets SET status = 'en_proceso', severity = 'alta' WHERE id = 'd1000000-0000-4000-8000-000000000001';
DO $$ BEGIN
  ASSERT (SELECT status || '/' || severity FROM public.tickets WHERE id = 'd1000000-0000-4000-8000-000000000001') = 'en_proceso/alta', 'T1 el dev cambia estado y severidad';
  BEGIN UPDATE public.tickets SET assigned_to = '00000000-0000-4000-8000-00000000d001' WHERE id = 'd1000000-0000-4000-8000-000000000001'; ASSERT false, 'T1 un dev no Master asignó';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE public.tickets SET assigned_to = '0c1c7b06-22c7-4140-bf16-24e2837ceca5', status = 'resuelto' WHERE id = 'd1000000-0000-4000-8000-000000000001'; ASSERT false, 'T1 asignó junto con otro cambio';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  -- la transacción no cambió nada de lo rechazado
  ASSERT (SELECT assigned_to IS NULL AND status = 'en_proceso' FROM public.tickets WHERE id = 'd1000000-0000-4000-8000-000000000001'), 'T1 sin cambios parciales';
END $$;

-- T2) el Master Dev sí asigna (a otro dev, a sí mismo) y libera
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"0c1c7b06-22c7-4140-bf16-24e2837ceca5","email":"enrique.hernandez@bo.vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
UPDATE public.tickets SET assigned_to = '00000000-0000-4000-8000-00000000d001' WHERE id = 'd1000000-0000-4000-8000-000000000001';
DO $$ BEGIN ASSERT (SELECT assigned_to FROM public.tickets WHERE id = 'd1000000-0000-4000-8000-000000000001') = '00000000-0000-4000-8000-00000000d001', 'T2 el Master asigna a otro dev'; END $$;
UPDATE public.tickets SET assigned_to = '0c1c7b06-22c7-4140-bf16-24e2837ceca5' WHERE id = 'd1000000-0000-4000-8000-000000000001';
UPDATE public.tickets SET assigned_to = NULL WHERE id = 'd1000000-0000-4000-8000-000000000001';
DO $$ BEGIN ASSERT (SELECT assigned_to FROM public.tickets WHERE id = 'd1000000-0000-4000-8000-000000000001') IS NULL, 'T2 el Master libera'; END $$;

-- T3) con el ticket ya asignado, el dev no Master sigue cambiando estado y severidad (no toca la asignación)
UPDATE public.tickets SET assigned_to = '00000000-0000-4000-8000-00000000d001' WHERE id = 'd1000000-0000-4000-8000-000000000001';
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
UPDATE public.tickets SET status = 'esperando_usuario', severity = 'urgente' WHERE id = 'd1000000-0000-4000-8000-000000000001';
DO $$ BEGIN
  ASSERT (SELECT status || '/' || severity FROM public.tickets WHERE id = 'd1000000-0000-4000-8000-000000000001') = 'esperando_usuario/urgente', 'T3 el dev asignado cambia estado y severidad';
  BEGIN UPDATE public.tickets SET assigned_to = NULL WHERE id = 'd1000000-0000-4000-8000-000000000001'; ASSERT false, 'T3 un dev no Master se quitó la asignación';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;

-- T4) el reportante y otro personal siguen sin poder actualizar tickets (RLS)
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; BEGIN
  UPDATE public.tickets SET severity = 'baja' WHERE id = 'd1000000-0000-4000-8000-000000000001'; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T4 el reportante actualizó su ticket';
END $$;

-- T5) tareas internas de la base (sin sesión): no se bloquean
RESET ROLE; SELECT set_config('request.jwt.claims', '{}', true);
UPDATE public.tickets SET assigned_to = NULL WHERE id = 'd1000000-0000-4000-8000-000000000001';
DO $$ BEGIN ASSERT (SELECT assigned_to FROM public.tickets WHERE id = 'd1000000-0000-4000-8000-000000000001') IS NULL, 'T5 sin sesión (mantenimiento) sí puede'; END $$;

SELECT 'OK: todas las pruebas de asignar solo el Master pasaron' AS resultado;
ROLLBACK;
