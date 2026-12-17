-- Pruebas de supabase/proposals/notifications_01_notificaciones.sql. Todo se revierte (ROLLBACK).
-- RLS real: SET LOCAL ROLE authenticated + request.jwt.claims con usuarios REALES de la base.
-- Ensayo en seco (la propuesta termina en COMMIT, se cambia por un comentario):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/notifications_01_notificaciones.sql; sed '' docker/local-db/tests/07_notificaciones.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Usuarios: DEV = dev.local (d001) · ENR = enrique (dev) · TEC = fernando.vallejo (technician) · CLI = demo@vindgroup.com (cliente)

-- T1) un técnico reporta: los DOS devs reciben aviso; el reportante no
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
INSERT INTO public.tickets (id, title, route, reporter_role) VALUES ('b1000000-0000-4000-8000-000000000001', 'TEST N1 no abre el menú', '/operaciones/proyectos', 'repairer');
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.notifications WHERE title = 'Nuevo ticket: TEST N1 no abre el menú') = 2, 'T1 deben avisarse los 2 devs';
  ASSERT (SELECT count(*) FROM public.notifications WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8') = 0, 'T1 el reportante no debe avisarse a sí mismo';
  ASSERT (SELECT link FROM public.notifications WHERE user_id = '00000000-0000-4000-8000-00000000d001') = '/ti/tickets/b1000000-0000-4000-8000-000000000001', 'T1 enlace al ticket';
END $$;

-- T2) cada quien ve SOLO lo suyo (dev, otro dev, técnico, cliente)
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.notifications) = 1, 'T2 DEV ve solo la suya';
  ASSERT (SELECT count(*) FROM public.notifications WHERE read_at IS NULL) = 1, 'T2 nace sin leer';
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN ASSERT (SELECT count(*) FROM public.notifications) = 0, 'T2 el técnico no ve avisos ajenos'; END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN ASSERT (SELECT count(*) FROM public.notifications) = 0, 'T2 el cliente también tiene campana (0 avisos, sin error)'; END $$;

-- T3) nadie crea, borra ni edita el contenido desde la API
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN INSERT INTO public.notifications (user_id, title) VALUES ('00000000-0000-4000-8000-00000000d001', 'a mano'); ASSERT false, 'T3 se permitió INSERT';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN DELETE FROM public.notifications; ASSERT false, 'T3 se permitió DELETE';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE public.notifications SET title = 'cambiado'; ASSERT false, 'T3 se permitió editar el título';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;

-- T4) marcar como leído lo propio sí; lo ajeno no
DO $$ DECLARE n int; BEGIN
  UPDATE public.notifications SET read_at = now(); GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, 'T4 debe marcar la propia';
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; BEGIN
  UPDATE public.notifications SET read_at = now(); GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T4 el técnico no debe poder marcar avisos ajenos';
END $$;

-- T5) TI cambia el estado: el reportante recibe aviso; si el propio reportante-dev cambia el suyo, no
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
UPDATE public.tickets SET status = 'en_proceso' WHERE id = 'b1000000-0000-4000-8000-000000000001';
INSERT INTO public.tickets (id, title, reporter_role) VALUES ('b1000000-0000-4000-8000-000000000002', 'TEST N2 dev reporta', 'ti_lead');
UPDATE public.tickets SET status = 'resuelto' WHERE id = 'b1000000-0000-4000-8000-000000000002';
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.notifications WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8' AND title = 'Tu ticket cambió de estado') = 1, 'T5 el reportante debe recibir el cambio';
  ASSERT (SELECT body FROM public.notifications WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8') = '«TEST N1 no abre el menú» ahora está en proceso.', 'T5 texto del aviso';
  ASSERT (SELECT count(*) FROM public.notifications WHERE user_id = '00000000-0000-4000-8000-00000000d001' AND title = 'Tu ticket cambió de estado') = 0, 'T5 nadie se avisa de su propio cambio';
  ASSERT (SELECT count(*) FROM public.notifications WHERE user_id = '0c1c7b06-22c7-4140-bf16-24e2837ceca5' AND title = 'Nuevo ticket: TEST N2 dev reporta') = 1, 'T5 el otro dev recibe el ticket nuevo';
END $$;

-- T6) marcar todo como leído: solo lo propio
SELECT set_config('request.jwt.claims', '{"sub":"0c1c7b06-22c7-4140-bf16-24e2837ceca5","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; BEGIN
  n := public.mark_all_notifications_read();
  ASSERT n = 2, 'T6 ENR tenía 2 sin leer (N1 y N2), marcó ' || n;
  ASSERT (SELECT count(*) FROM public.notifications WHERE read_at IS NULL) = 0, 'T6 quedan sin leer';
END $$;
RESET ROLE;
DO $$ BEGIN ASSERT (SELECT count(*) FROM public.notifications WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8' AND read_at IS NULL) = 1, 'T6 no debe tocar avisos ajenos'; END $$;

-- T7) el enlace debe ser una ruta interna; sin sesión no se lee nada
DO $$ BEGIN
  BEGIN INSERT INTO public.notifications (user_id, title, link) VALUES ('00000000-0000-4000-8000-00000000d001', 'x', 'https://malo.example'); ASSERT false, 'T7 enlace externo aceptado';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.notifications (user_id, title, link) VALUES ('00000000-0000-4000-8000-00000000d001', 'x', '//malo.example'); ASSERT false, 'T7 enlace protocolo-relativo aceptado';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
SET LOCAL ROLE anon;
DO $$ BEGIN
  BEGIN PERFORM 1 FROM public.notifications; ASSERT false, 'T8 anon pudo leer';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;

RESET ROLE;
SELECT 'OK: todas las pruebas de notificaciones pasaron' AS resultado;
ROLLBACK;
