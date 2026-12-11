-- Pruebas de supabase/proposals/soporte_03_visibilidad_de_tickets.sql (requiere soporte_01 aplicada). Todo se revierte (ROLLBACK).
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/soporte_03_visibilidad_de_tickets.sql; sed '' docker/local-db/tests/16_visibilidad_tickets.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- MASTER = enrique · DEV = dev.local (desarrollador) · TEC = fernando (reportante) · OTRO = osmar (personal)

-- TEC reporta dos tickets (nacen sin asignar)
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
INSERT INTO public.tickets (id, title) VALUES ('e1000000-0000-4000-8000-000000000001', 'TEST V1 sin asignar');
INSERT INTO public.tickets (id, title) VALUES ('e1000000-0000-4000-8000-000000000002', 'TEST V2 para asignar');
RESET ROLE;
DO $$ BEGIN
  -- aviso de ticket nuevo: solo el Master Dev
  ASSERT (SELECT count(*) FROM public.notifications WHERE user_id = '0c1c7b06-22c7-4140-bf16-24e2837ceca5' AND title LIKE 'Nuevo ticket TCK-%TEST V%') = 2, 'T0 el Master recibe los 2 avisos';
  ASSERT (SELECT count(*) FROM public.notifications WHERE user_id = '00000000-0000-4000-8000-00000000d001' AND title LIKE 'Nuevo ticket TCK-%TEST V%') = 0, 'T0 otros devs no reciben el aviso del ticket nuevo';
END $$;

-- T1) el Master ve TODOS; un dev sin asignaciones no ve los de otros; el reportante ve los suyos; otro personal, ninguno
SELECT set_config('request.jwt.claims', '{"sub":"0c1c7b06-22c7-4140-bf16-24e2837ceca5","email":"enrique.hernandez@bo.vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN ASSERT (SELECT count(*) FROM public.tickets WHERE title LIKE 'TEST V%') = 2, 'T1 el Master ve los 2'; END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.tickets WHERE title LIKE 'TEST V%') = 0, 'T1 un dev sin asignaciones no ve tickets ajenos';
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN ASSERT (SELECT count(*) FROM public.tickets WHERE title LIKE 'TEST V%') = 2, 'T1 el reportante ve los suyos'; END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"68f11a7d-f66e-43b2-9db3-5e04f8f5ade6","email":"osmar.orozco@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN ASSERT (SELECT count(*) FROM public.tickets WHERE title LIKE 'TEST V%') = 0, 'T1 otro personal no ve ajenos'; END $$;

-- T2) el dev tampoco puede actualizar lo que no ve (ni por id)
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; BEGIN
  UPDATE public.tickets SET status = 'resuelto' WHERE id = 'e1000000-0000-4000-8000-000000000001'; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T2 un dev actualizó un ticket que no tiene asignado';
END $$;

-- T3) el Master asigna V2 al dev: aviso al dev, y desde ese momento lo ve y lo atiende
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"0c1c7b06-22c7-4140-bf16-24e2837ceca5","email":"enrique.hernandez@bo.vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
UPDATE public.tickets SET assigned_to = '00000000-0000-4000-8000-00000000d001' WHERE id = 'e1000000-0000-4000-8000-000000000002';
RESET ROLE;
DO $$ BEGIN ASSERT (SELECT count(*) FROM public.notifications WHERE user_id = '00000000-0000-4000-8000-00000000d001' AND title LIKE 'Se te asignó TCK-%') = 1, 'T3 el dev recibe el aviso de asignación'; END $$;
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
UPDATE public.tickets SET status = 'en_proceso', severity = 'alta' WHERE id = 'e1000000-0000-4000-8000-000000000002';
DO $$ DECLARE r record; BEGIN
  ASSERT (SELECT count(*) FROM public.tickets WHERE title LIKE 'TEST V%') = 1, 'T3 ahora ve solo el asignado';
  ASSERT (SELECT status || '/' || severity FROM public.tickets WHERE id = 'e1000000-0000-4000-8000-000000000002') = 'en_proceso/alta', 'T3 lo atiende (estado y severidad)';
  ASSERT (SELECT count(*) FROM public.tickets WHERE id = 'e1000000-0000-4000-8000-000000000001') = 0, 'T3 el otro sigue sin verlo';
  SELECT * INTO r FROM public.ticket_stats();
  -- las estadísticas cuentan solo lo que ve (asignados y reportados por él), nunca los demás tickets
  ASSERT r.open_count = (SELECT count(*) FROM public.tickets WHERE status IN ('abierto', 'en_proceso', 'esperando_usuario')), 'T3 sus conteos son los de lo que ve (' || r.open_count || ')';
  ASSERT r.open_count < (SELECT count(*) FROM public.tickets) + 1, 'T3 conteo coherente';
END $$;

-- T4) comentarios y adjuntos siguen la visibilidad del ticket
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
INSERT INTO public.ticket_comments (ticket_id, body) VALUES ('e1000000-0000-4000-8000-000000000001', 'comentario en el no asignado');
INSERT INTO public.ticket_comments (ticket_id, body) VALUES ('e1000000-0000-4000-8000-000000000002', 'comentario en el asignado');
INSERT INTO public.ticket_attachments (ticket_id, file_name, mime_type, size_bytes, content) VALUES ('e1000000-0000-4000-8000-000000000001', 'a.txt', 'text/plain', 4, 'aG9sYQ==');
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.ticket_comments WHERE body LIKE 'comentario en el%') = 1, 'T4 el dev solo ve los comentarios del asignado';
  ASSERT (SELECT count(*) FROM public.ticket_attachments WHERE file_name = 'a.txt') = 0, 'T4 ni los adjuntos del no asignado';
END $$;
RESET ROLE;
DO $$ BEGIN
  -- respuesta del reportante: al asignado; sin asignado, al Master (no a otros devs)
  ASSERT (SELECT count(*) FROM public.notifications WHERE user_id = '00000000-0000-4000-8000-00000000d001' AND title LIKE 'Respuesta en TCK-%') = 1, 'T4 el asignado recibe la respuesta';
  ASSERT (SELECT count(*) FROM public.notifications WHERE user_id = '0c1c7b06-22c7-4140-bf16-24e2837ceca5' AND title LIKE 'Respuesta en TCK-%') = 1, 'T4 el Master recibe la respuesta del no asignado';
END $$;

-- T5) lo que un dev reportó él mismo lo ve siempre
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
INSERT INTO public.tickets (id, title) VALUES ('e1000000-0000-4000-8000-000000000003', 'TEST V3 reportado por el dev');
DO $$ BEGIN ASSERT (SELECT count(*) FROM public.tickets WHERE title LIKE 'TEST V%') = 2, 'T5 el dev ve el asignado y el que reportó'; END $$;

RESET ROLE;
SELECT 'OK: todas las pruebas de visibilidad de tickets pasaron' AS resultado;
ROLLBACK;
