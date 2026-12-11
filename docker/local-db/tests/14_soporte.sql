-- Pruebas de supabase/proposals/soporte_01_portal_de_soporte.sql (requiere tickets_01 y notifications_01 aplicadas).
-- Todo se revierte (ROLLBACK). RLS real con usuarios REALES. Ensayo en seco:
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/soporte_01_portal_de_soporte.sql; sed '' docker/local-db/tests/14_soporte.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- DEV = dev.local (d001) · ENR = enrique (dev) · TEC = fernando (reportante) · TEC2 = osmar (otro personal) · CLI = demo (cliente)

-- T1) folio: los tickets que ya existían lo reciben, único y consecutivo
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.tickets WHERE folio IS NULL) = 0, 'T1 todos tienen folio';
  ASSERT (SELECT count(DISTINCT folio) FROM public.tickets) = (SELECT count(*) FROM public.tickets), 'T1 folios únicos';
END $$;

-- T2) TEC reporta; solo él (y TI) ve su ticket
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
INSERT INTO public.tickets (id, title, description, route) VALUES ('c1000000-0000-4000-8000-000000000001', 'TEST S1 no carga el mapa', 'se queda en blanco', '/panel');
DO $$ BEGIN
  ASSERT (SELECT folio FROM public.tickets WHERE id = 'c1000000-0000-4000-8000-000000000001') > 0, 'T2 el ticket nuevo tiene folio';
  ASSERT (SELECT count(*) FROM public.tickets WHERE id = 'c1000000-0000-4000-8000-000000000001') = 1, 'T2 el reportante ve su ticket';
  BEGIN INSERT INTO public.tickets (title, folio) VALUES ('X folio manual', 999); ASSERT false, 'T2 aceptó un folio manual';
  EXCEPTION WHEN generated_always THEN NULL; END;
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"68f11a7d-f66e-43b2-9db3-5e04f8f5ade6","email":"osmar.orozco@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN ASSERT (SELECT count(*) FROM public.tickets WHERE id = 'c1000000-0000-4000-8000-000000000001') = 0, 'T2 otro personal no ve el ticket'; END $$;

-- T3) comentarios y notas internas
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
INSERT INTO public.ticket_comments (id, ticket_id, body) VALUES ('c2000000-0000-4000-8000-000000000001', 'c1000000-0000-4000-8000-000000000001', 'Me pasa en Chrome y Edge');
DO $$ BEGIN
  BEGIN INSERT INTO public.ticket_comments (ticket_id, body, is_internal) VALUES ('c1000000-0000-4000-8000-000000000001', 'nota interna mía', true); ASSERT false, 'T3 el reportante creó una nota interna';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
INSERT INTO public.ticket_comments (id, ticket_id, body, is_internal) VALUES ('c2000000-0000-4000-8000-000000000002', 'c1000000-0000-4000-8000-000000000001', 'Parece del mapa de MapLibre; revisar clave', true);
INSERT INTO public.ticket_comments (id, ticket_id, body) VALUES ('c2000000-0000-4000-8000-000000000003', 'c1000000-0000-4000-8000-000000000001', '¿Qué navegador usas y qué versión?');
DO $$ BEGIN ASSERT (SELECT count(*) FROM public.ticket_comments WHERE ticket_id = 'c1000000-0000-4000-8000-000000000001') = 3, 'T3 TI ve los 3 (incluida la nota interna)'; END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.ticket_comments WHERE ticket_id = 'c1000000-0000-4000-8000-000000000001') = 2, 'T3 el reportante ve solo los públicos (2)';
  ASSERT (SELECT count(*) FROM public.ticket_comments WHERE is_internal) = 0, 'T3 el reportante nunca ve notas internas';
END $$;
RESET ROLE;
DO $$ BEGIN
  -- aviso al reportante por la respuesta pública de TI (y NO por la nota interna)
  ASSERT (SELECT count(*) FROM public.notifications WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8' AND title LIKE 'Nueva respuesta en TCK-%') = 1, 'T3 un aviso por la respuesta pública, ninguno por la nota';
  ASSERT (SELECT link FROM public.notifications WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8' AND title LIKE 'Nueva respuesta en TCK-%') = '/soporte/c1000000-0000-4000-8000-000000000001', 'T3 el reportante recibe el enlace de SU pantalla';
  -- aviso a TI por el ticket nuevo y por la respuesta del reportante (enlace de TI)
  ASSERT (SELECT count(*) FROM public.notifications WHERE user_id IN ('00000000-0000-4000-8000-00000000d001', '0c1c7b06-22c7-4140-bf16-24e2837ceca5') AND title LIKE 'Nuevo ticket TCK-%TEST S1%') = 2, 'T3 los 2 devs reciben el ticket nuevo con folio';
  ASSERT (SELECT count(*) FROM public.notifications WHERE title LIKE 'Respuesta en TCK-%' AND link = '/ti/tickets/c1000000-0000-4000-8000-000000000001') >= 1, 'T3 TI recibe la respuesta del reportante con su enlace';
END $$;

-- T4) «Esperando tu respuesta»: TI lo marca, avisa; el reportante responde y vuelve a «En revisión»
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
UPDATE public.tickets SET status = 'esperando_usuario' WHERE id = 'c1000000-0000-4000-8000-000000000001';
DO $$ BEGIN
  BEGIN UPDATE public.tickets SET status = 'inventado' WHERE id = 'c1000000-0000-4000-8000-000000000001'; ASSERT false, 'T4 aceptó un estado inventado';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT body FROM public.notifications WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8' AND title = 'TI espera tu respuesta') LIKE '%esperando tu respuesta.', 'T4 aviso «TI espera tu respuesta»';
END $$;
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
INSERT INTO public.ticket_comments (ticket_id, body) VALUES ('c1000000-0000-4000-8000-000000000001', 'Chrome 131 en Windows 11');
DO $$ BEGIN ASSERT (SELECT status FROM public.tickets WHERE id = 'c1000000-0000-4000-8000-000000000001') = 'en_proceso', 'T4 al responder, vuelve a En revisión'; END $$;

-- T5) el reportante NO cambia estados ni asigna (solo TI)
DO $$ DECLARE n int; BEGIN
  UPDATE public.tickets SET status = 'cerrado' WHERE id = 'c1000000-0000-4000-8000-000000000001'; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T5 el reportante cerró su ticket';
END $$;

-- T6) ticket resuelto: si el reportante responde, se reabre; cerrado: el reportante ya no comenta
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
UPDATE public.tickets SET status = 'resuelto' WHERE id = 'c1000000-0000-4000-8000-000000000001';
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
INSERT INTO public.ticket_comments (ticket_id, body) VALUES ('c1000000-0000-4000-8000-000000000001', 'Sigue fallando');
DO $$ BEGIN ASSERT (SELECT status FROM public.tickets WHERE id = 'c1000000-0000-4000-8000-000000000001') = 'en_proceso', 'T6 un ticket resuelto se reabre al responder'; END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
UPDATE public.tickets SET status = 'cerrado' WHERE id = 'c1000000-0000-4000-8000-000000000001';
INSERT INTO public.ticket_comments (ticket_id, body) VALUES ('c1000000-0000-4000-8000-000000000001', 'Cierro por inactividad'); -- TI sí puede
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN INSERT INTO public.ticket_comments (ticket_id, body) VALUES ('c1000000-0000-4000-8000-000000000001', 'x'); ASSERT false, 'T6 el reportante comentó en un ticket cerrado';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
UPDATE public.tickets SET status = 'en_proceso' WHERE id = 'c1000000-0000-4000-8000-000000000001';

-- T7) adjuntos: el reportante adjunta al ticket y a su comentario; nadie ajeno los ve; los de una nota interna, tampoco el reportante
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
INSERT INTO public.ticket_attachments (id, ticket_id, file_name, mime_type, size_bytes, content)
  VALUES ('c3000000-0000-4000-8000-000000000001', 'c1000000-0000-4000-8000-000000000001', 'captura.png', 'image/png', 68, 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');
INSERT INTO public.ticket_attachments (ticket_id, comment_id, file_name, mime_type, size_bytes, content)
  VALUES ('c1000000-0000-4000-8000-000000000001', 'c2000000-0000-4000-8000-000000000001', 'log.txt', 'text/plain', 5, 'aG9sYQ==');
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.ticket_attachments WHERE ticket_id = 'c1000000-0000-4000-8000-000000000001') = 2, 'T7 el reportante ve sus 2 adjuntos';
  -- validaciones
  BEGIN INSERT INTO public.ticket_attachments (ticket_id, file_name, mime_type, size_bytes, content) VALUES ('c1000000-0000-4000-8000-000000000001', 'virus.exe', 'application/pdf', 5, 'aG9sYQ=='); ASSERT false, 'T7 aceptó un .exe';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.ticket_attachments (ticket_id, file_name, mime_type, size_bytes, content) VALUES ('c1000000-0000-4000-8000-000000000001', 'x.zip', 'application/zip', 5, 'aG9sYQ=='); ASSERT false, 'T7 aceptó un tipo no permitido';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.ticket_attachments (ticket_id, file_name, mime_type, size_bytes, content) VALUES ('c1000000-0000-4000-8000-000000000001', 'grande.png', 'image/png', 2097153, 'aG9sYQ=='); ASSERT false, 'T7 aceptó más de 2 MB';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.ticket_attachments (ticket_id, file_name, mime_type, size_bytes, content) VALUES ('c1000000-0000-4000-8000-000000000001', 'raro.png', 'image/png', 5, 'esto no es base64!'); ASSERT false, 'T7 aceptó contenido que no es base64';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.ticket_attachments (ticket_id, file_name, mime_type, size_bytes) VALUES ('c1000000-0000-4000-8000-000000000001', 'vacio.png', 'image/png', 5); ASSERT false, 'T7 aceptó un adjunto sin contenido ni ruta';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.ticket_attachments (ticket_id, file_name, mime_type, size_bytes, content) VALUES ('c1000000-0000-4000-8000-000000000001', 'otro.png', 'image/png', 5, 'aG9sYQ=='); INSERT INTO public.ticket_attachments (ticket_id, file_name, mime_type, size_bytes, content) VALUES ('c1000000-0000-4000-8000-000000000001', 'otro2.png', 'image/png', 5, 'aG9sYQ=='); INSERT INTO public.ticket_attachments (ticket_id, file_name, mime_type, size_bytes, content) VALUES ('c1000000-0000-4000-8000-000000000001', 'otro3.png', 'image/png', 5, 'aG9sYQ=='); INSERT INTO public.ticket_attachments (ticket_id, file_name, mime_type, size_bytes, content) VALUES ('c1000000-0000-4000-8000-000000000001', 'otro4.png', 'image/png', 5, 'aG9sYQ=='); INSERT INTO public.ticket_attachments (ticket_id, file_name, mime_type, size_bytes, content) VALUES ('c1000000-0000-4000-8000-000000000001', 'sexto.png', 'image/png', 5, 'aG9sYQ=='); ASSERT false, 'T7 aceptó más de 5 adjuntos por envío';
  EXCEPTION WHEN program_limit_exceeded THEN NULL; END;
  BEGIN INSERT INTO public.ticket_attachments (ticket_id, comment_id, file_name, mime_type, size_bytes, content) VALUES ('c1000000-0000-4000-8000-000000000001', 'c2000000-0000-4000-8000-000000000002', 'nota.png', 'image/png', 5, 'aG9sYQ=='); ASSERT false, 'T7 adjuntó a una nota interna que no ve';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE public.ticket_attachments SET file_name = 'cambiado.png'; ASSERT false, 'T7 se permitió editar adjuntos';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN DELETE FROM public.ticket_attachments; ASSERT false, 'T7 se permitió borrar adjuntos';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"68f11a7d-f66e-43b2-9db3-5e04f8f5ade6","email":"osmar.orozco@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.ticket_attachments) = 0, 'T7 otro personal no ve adjuntos ajenos';
  BEGIN INSERT INTO public.ticket_attachments (ticket_id, file_name, mime_type, size_bytes, content) VALUES ('c1000000-0000-4000-8000-000000000001', 'intruso.png', 'image/png', 5, 'aG9sYQ=='); ASSERT false, 'T7 adjuntó a un ticket ajeno';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
-- TI adjunta a su nota interna: el reportante no lo ve; TI sí
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
INSERT INTO public.ticket_attachments (ticket_id, comment_id, file_name, mime_type, size_bytes, content)
  VALUES ('c1000000-0000-4000-8000-000000000001', 'c2000000-0000-4000-8000-000000000002', 'log-interno.txt', 'text/plain', 5, 'aG9sYQ==');
DO $$ BEGIN ASSERT (SELECT count(*) FROM public.ticket_attachments WHERE ticket_id = 'c1000000-0000-4000-8000-000000000001') >= 3, 'T7 TI ve todos'; END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN ASSERT (SELECT count(*) FROM public.ticket_attachments WHERE file_name = 'log-interno.txt') = 0, 'T7 el reportante no ve el adjunto de una nota interna'; END $$;

-- T8) conteos y clientes
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
UPDATE public.tickets SET status = 'esperando_usuario' WHERE id = 'c1000000-0000-4000-8000-000000000001';
DO $$ DECLARE r record; BEGIN
  SELECT * INTO r FROM public.ticket_stats();
  ASSERT r.open_count >= 1, 'T8 «abiertas» cuenta Esperando tu respuesta';
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","email":"demo@vindgroup.com","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.tickets) = 0, 'T8 el cliente no ve tickets';
  ASSERT (SELECT count(*) FROM public.ticket_attachments) = 0, 'T8 el cliente no ve adjuntos';
  BEGIN INSERT INTO public.tickets (title) VALUES ('cliente no reporta'); ASSERT false, 'T8 el cliente reportó';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;

RESET ROLE;
SELECT 'OK: todas las pruebas del portal de soporte pasaron' AS resultado;
ROLLBACK;
