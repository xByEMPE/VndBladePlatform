-- Pruebas de tickets (supabase/proposals/tickets_01_tickets_y_comentarios.sql). Todo se revierte (ROLLBACK).
-- Corre con RLS real: SET LOCAL ROLE authenticated + request.jwt.claims con usuarios REALES de la base (nunca como
-- postgres para lo que se prueba). Cualquier FALLA aborta el script con un error.
--
-- Uso (la propuesta ya debe estar aplicada):
--   docker exec -i avances-local-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/05_tickets.sql
-- Prueba en seco, SIN aplicar la propuesta (la aplica y la revierte junto con las pruebas):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/tickets_01_tickets_y_comentarios.sql; sed '' docker/local-db/tests/05_tickets.sql) \
--     | docker exec -i avances-local-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
--
-- Usuarios: DEV = dev.local · TEC_A = fernando.vallejo (technician) · TEC_B = jose.santiago (technician)
--           GER = kevin.eduardo (management/administrative) · CLI = demo@vindgroup.com (cliente, NO es personal)
BEGIN;

-- ============================== T1) Reportar (INSERT) ==============================
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","role":"authenticated"}', true); SET LOCAL ROLE authenticated;

INSERT INTO public.tickets (id, title, description, route, reporter_role)
VALUES ('a1000000-0000-4000-8000-000000000001', 'TEST A1 no abre el menú', 'al hacer clic no pasa nada', '/operaciones/proyectos', 'repairer');

DO $$
DECLARE r public.tickets;
BEGIN
  SELECT * INTO r FROM public.tickets WHERE id = 'a1000000-0000-4000-8000-000000000001';
  IF r.id IS NULL THEN RAISE EXCEPTION 'FALLA T1: el técnico no ve su propio ticket'; END IF;
  IF r.status <> 'abierto' OR r.severity <> 'media' THEN RAISE EXCEPTION 'FALLA T1: valores por defecto (% / %)', r.status, r.severity; END IF;
  IF r.reporter_id <> '5f4615a4-c138-49ba-9485-710f46b6fdc8' THEN RAISE EXCEPTION 'FALLA T1: reporter_id no es el de la sesión'; END IF;
  IF r.reporter_email IS DISTINCT FROM 'fernando.vallejo@vindgroup.com.mx' THEN RAISE EXCEPTION 'FALLA T1: reporter_email = %', r.reporter_email; END IF;
  IF r.resolved_at IS NOT NULL THEN RAISE EXCEPTION 'FALLA T1: resolved_at debe nacer nulo'; END IF;
  RAISE NOTICE 'OK T1: el técnico reporta; nace abierto/media, con su correo y sin resolved_at';
END $$;

-- T2) No puede reportar a nombre de otro
DO $$ BEGIN
  BEGIN
    INSERT INTO public.tickets (title, reporter_id) VALUES ('TEST suplantado', 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64');
    RAISE EXCEPTION 'FALLA T2: se permitió reportar a nombre de otra persona';
  EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK T2: no se puede reportar a nombre de otro';
  END;
END $$;

-- T3) No puede crear un ticket ya resuelto ni asignado
DO $$ BEGIN
  BEGIN
    INSERT INTO public.tickets (title, status) VALUES ('TEST ya resuelto', 'resuelto');
    RAISE EXCEPTION 'FALLA T3: se permitió crear un ticket resuelto';
  EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK T3a: un ticket nuevo no puede nacer resuelto';
  END;
  BEGIN
    INSERT INTO public.tickets (title, assigned_to) VALUES ('TEST asignado', '00000000-0000-4000-8000-00000000d001');
    RAISE EXCEPTION 'FALLA T3: se permitió crear un ticket asignado';
  EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK T3b: un ticket nuevo no puede nacer asignado';
  END;
END $$;

-- T9) Restricciones de datos
DO $$ BEGIN
  BEGIN
    INSERT INTO public.tickets (title, severity) VALUES ('TEST severidad rara', 'critica');
    RAISE EXCEPTION 'FALLA T9: severidad inválida aceptada';
  EXCEPTION WHEN check_violation THEN RAISE NOTICE 'OK T9a: severidad inválida rechazada';
  END;
  BEGIN
    INSERT INTO public.tickets (title) VALUES ('   ');
    RAISE EXCEPTION 'FALLA T9: título vacío aceptado';
  EXCEPTION WHEN check_violation THEN RAISE NOTICE 'OK T9b: título vacío rechazado';
  END;
END $$;

-- ============================== T4) Un cliente (no es personal) no reporta ni ve ==============================
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","role":"authenticated"}', true); SET LOCAL ROLE authenticated;

DO $$ BEGIN
  BEGIN
    INSERT INTO public.tickets (title) VALUES ('TEST desde cliente');
    RAISE EXCEPTION 'FALLA T4: un cliente pudo reportar';
  EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK T4a: un cliente no puede reportar';
  END;
  IF (SELECT count(*) FROM public.tickets) <> 0 THEN RAISE EXCEPTION 'FALLA T4: un cliente ve tickets'; END IF;
  RAISE NOTICE 'OK T4b: un cliente no ve ningún ticket';
END $$;

-- ============================== T5) Visibilidad: cada quien ve lo suyo, TI ve todo ==============================
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
INSERT INTO public.tickets (id, title, severity) VALUES ('b1000000-0000-4000-8000-000000000001', 'TEST B1 urgente de otro técnico', 'urgente');

DO $$ BEGIN
  IF (SELECT count(*) FROM public.tickets) <> 1 THEN RAISE EXCEPTION 'FALLA T5: el técnico B ve % tickets (debe ver 1)', (SELECT count(*) FROM public.tickets); END IF;
  IF EXISTS (SELECT 1 FROM public.tickets WHERE id = 'a1000000-0000-4000-8000-000000000001') THEN RAISE EXCEPTION 'FALLA T5: B ve el ticket de A'; END IF;
  RAISE NOTICE 'OK T5a: el técnico B solo ve el suyo';
END $$;

RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  IF (SELECT count(*) FROM public.tickets) <> 1 THEN RAISE EXCEPTION 'FALLA T5: el técnico A ve % tickets (debe ver 1)', (SELECT count(*) FROM public.tickets); END IF;
  RAISE NOTICE 'OK T5b: el técnico A solo ve el suyo';
END $$;

RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
INSERT INTO public.tickets (id, title) VALUES ('c1000000-0000-4000-8000-000000000001', 'TEST C1 de gerencia');
DO $$ BEGIN
  IF (SELECT count(*) FROM public.tickets) <> 1 THEN RAISE EXCEPTION 'FALLA T5: gerencia ve % tickets (debe ver 1: solo el suyo)', (SELECT count(*) FROM public.tickets); END IF;
  RAISE NOTICE 'OK T5c: gerencia reporta y solo ve el suyo (no es TI)';
END $$;

RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  IF (SELECT count(*) FROM public.tickets WHERE title LIKE 'TEST %') <> 3 THEN RAISE EXCEPTION 'FALLA T5: TI ve % de 3 tickets de prueba', (SELECT count(*) FROM public.tickets WHERE title LIKE 'TEST %'); END IF;
  RAISE NOTICE 'OK T5d: TI (dev) ve todos los tickets';
END $$;

-- ============================== T11) ticket_stats: cuenta lo que cada rol puede ver ==============================
DO $$
DECLARE s record;
BEGIN
  SELECT * INTO s FROM public.ticket_stats();
  IF s.open_count < 3 OR s.urgent_count < 1 THEN RAISE EXCEPTION 'FALLA T11: TI ve open=% urgent=%', s.open_count, s.urgent_count; END IF;
  RAISE NOTICE 'OK T11a: TI: abiertas=% urgentes=% resueltas del mes=%', s.open_count, s.urgent_count, s.resolved_month_count;
END $$;

RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$
DECLARE s record;
BEGIN
  SELECT * INTO s FROM public.ticket_stats();
  IF s.open_count <> 1 OR s.urgent_count <> 0 THEN RAISE EXCEPTION 'FALLA T11: el técnico A ve open=% urgent=% (debe ser 1 y 0)', s.open_count, s.urgent_count; END IF;
  RAISE NOTICE 'OK T11b: el técnico solo cuenta lo suyo (INVOKER)';
END $$;

-- ============================== T6) El reportante no atiende su ticket ==============================
DO $$
DECLARE n integer;
BEGIN
  UPDATE public.tickets SET status = 'cerrado', severity = 'baja' WHERE id = 'a1000000-0000-4000-8000-000000000001';
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> 0 THEN RAISE EXCEPTION 'FALLA T6: el reportante modificó su ticket (% filas)', n; END IF;
  RAISE NOTICE 'OK T6: el reportante no puede cerrar ni cambiar la severidad (0 filas)';
END $$;

-- ============================== T7) TI atiende: fechas y campos inmutables ==============================
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","role":"authenticated"}', true); SET LOCAL ROLE authenticated;

UPDATE public.tickets SET status = 'en_proceso', assigned_to = '00000000-0000-4000-8000-00000000d001' WHERE id = 'a1000000-0000-4000-8000-000000000001';
DO $$ BEGIN
  IF (SELECT resolved_at FROM public.tickets WHERE id = 'a1000000-0000-4000-8000-000000000001') IS NOT NULL THEN RAISE EXCEPTION 'FALLA T7: en_proceso no debe tener resolved_at'; END IF;
  RAISE NOTICE 'OK T7a: TI toma el ticket (en_proceso, asignado)';
END $$;

UPDATE public.tickets SET status = 'resuelto' WHERE id = 'a1000000-0000-4000-8000-000000000001';
DO $$
DECLARE r public.tickets;
BEGIN
  SELECT * INTO r FROM public.tickets WHERE id = 'a1000000-0000-4000-8000-000000000001';
  IF r.resolved_at IS NULL THEN RAISE EXCEPTION 'FALLA T7: resuelto debe fijar resolved_at'; END IF;
  RAISE NOTICE 'OK T7b: al resolver se fija resolved_at';
END $$;

-- cerrar conserva la fecha de resolución original
SELECT set_config('app.t7_resolved_at', (SELECT resolved_at::text FROM public.tickets WHERE id = 'a1000000-0000-4000-8000-000000000001'), true);
UPDATE public.tickets SET status = 'cerrado' WHERE id = 'a1000000-0000-4000-8000-000000000001';
DO $$ BEGIN
  IF (SELECT resolved_at::text FROM public.tickets WHERE id = 'a1000000-0000-4000-8000-000000000001') IS DISTINCT FROM current_setting('app.t7_resolved_at') THEN
    RAISE EXCEPTION 'FALLA T7: cerrar no debe mover resolved_at';
  END IF;
  RAISE NOTICE 'OK T7c: cerrar conserva la fecha de resolución';
END $$;

UPDATE public.tickets SET status = 'abierto' WHERE id = 'a1000000-0000-4000-8000-000000000001';
DO $$ BEGIN
  IF (SELECT resolved_at FROM public.tickets WHERE id = 'a1000000-0000-4000-8000-000000000001') IS NOT NULL THEN RAISE EXCEPTION 'FALLA T7: reabrir debe limpiar resolved_at'; END IF;
  RAISE NOTICE 'OK T7d: reabrir limpia resolved_at';
END $$;

-- nadie reescribe quién reportó ni cuándo
UPDATE public.tickets SET reporter_id = '00000000-0000-4000-8000-00000000d001', reporter_email = 'otro@x.com', created_at = '2000-01-01'
 WHERE id = 'a1000000-0000-4000-8000-000000000001';
DO $$
DECLARE r public.tickets;
BEGIN
  SELECT * INTO r FROM public.tickets WHERE id = 'a1000000-0000-4000-8000-000000000001';
  IF r.reporter_id <> '5f4615a4-c138-49ba-9485-710f46b6fdc8' OR r.reporter_email <> 'fernando.vallejo@vindgroup.com.mx' OR r.created_at < '2020-01-01' THEN
    RAISE EXCEPTION 'FALLA T7: TI pudo reescribir reporter/created_at';
  END IF;
  RAISE NOTICE 'OK T7e: reporter_id, reporter_email y created_at son inmutables';
END $$;

-- ============================== T8) Nadie borra ==============================
DO $$ BEGIN
  BEGIN
    DELETE FROM public.tickets WHERE id = 'a1000000-0000-4000-8000-000000000001';
    RAISE EXCEPTION 'FALLA T8: TI pudo borrar un ticket';
  EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK T8a: ni TI puede borrar tickets';
  END;
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN
    DELETE FROM public.tickets WHERE id = 'a1000000-0000-4000-8000-000000000001';
    RAISE EXCEPTION 'FALLA T8: el reportante pudo borrar su ticket';
  EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK T8b: el reportante tampoco puede borrar';
  END;
END $$;

-- ============================== T10) Comentarios ==============================
-- A comenta en su ticket: ok
INSERT INTO public.ticket_comments (id, ticket_id, body) VALUES ('d1000000-0000-4000-8000-000000000001', 'a1000000-0000-4000-8000-000000000001', 'Pasa al abrir el menú de Proyectos');
DO $$ BEGIN
  IF (SELECT author_id FROM public.ticket_comments WHERE id = 'd1000000-0000-4000-8000-000000000001') <> '5f4615a4-c138-49ba-9485-710f46b6fdc8' THEN
    RAISE EXCEPTION 'FALLA T10: author_id no es el de la sesión';
  END IF;
  RAISE NOTICE 'OK T10a: el reportante comenta en su ticket (autor = sesión)';
END $$;

-- A no comenta en el ticket de B, ni suplanta autor, ni comentario vacío
DO $$ BEGIN
  BEGIN
    INSERT INTO public.ticket_comments (ticket_id, body) VALUES ('b1000000-0000-4000-8000-000000000001', 'intruso');
    RAISE EXCEPTION 'FALLA T10: comentó en un ticket ajeno';
  EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK T10b: no se comenta en tickets ajenos';
  END;
  BEGIN
    INSERT INTO public.ticket_comments (ticket_id, author_id, body) VALUES ('a1000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-00000000d001', 'suplanto a TI');
    RAISE EXCEPTION 'FALLA T10: se suplantó al autor';
  EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK T10c: no se suplanta al autor';
  END;
  BEGIN
    INSERT INTO public.ticket_comments (ticket_id, body) VALUES ('a1000000-0000-4000-8000-000000000001', '   ');
    RAISE EXCEPTION 'FALLA T10: comentario vacío aceptado';
  EXCEPTION WHEN check_violation THEN RAISE NOTICE 'OK T10d: comentario vacío rechazado';
  END;
END $$;

-- TI responde; A lo ve; B no ve comentarios de A
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
INSERT INTO public.ticket_comments (id, ticket_id, body) VALUES ('d1000000-0000-4000-8000-000000000002', 'a1000000-0000-4000-8000-000000000001', 'Lo reviso hoy');
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  IF (SELECT count(*) FROM public.ticket_comments) <> 2 THEN RAISE EXCEPTION 'FALLA T10: A ve % comentarios (debe ver 2)', (SELECT count(*) FROM public.ticket_comments); END IF;
  RAISE NOTICE 'OK T10e: el reportante ve la respuesta de TI';
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ BEGIN
  IF (SELECT count(*) FROM public.ticket_comments) <> 0 THEN RAISE EXCEPTION 'FALLA T10: B ve comentarios de un ticket ajeno'; END IF;
  RAISE NOTICE 'OK T10f: otro técnico no ve comentarios de tickets ajenos';
END $$;
-- los comentarios tampoco se editan ni se borran
DO $$ BEGIN
  BEGIN
    UPDATE public.ticket_comments SET body = 'editado' WHERE id = 'd1000000-0000-4000-8000-000000000001';
    RAISE EXCEPTION 'FALLA T10: se pudo editar un comentario';
  EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK T10g: los comentarios no se editan';
  END;
  BEGIN
    DELETE FROM public.ticket_comments WHERE id = 'd1000000-0000-4000-8000-000000000001';
    RAISE EXCEPTION 'FALLA T10: se pudo borrar un comentario';
  EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK T10h: los comentarios no se borran';
  END;
END $$;

-- ============================== T12) Sin sesión (anon) no toca nada ==============================
RESET ROLE; SET LOCAL ROLE anon;
DO $$ BEGIN
  BEGIN
    PERFORM count(*) FROM public.tickets;
    RAISE EXCEPTION 'FALLA T12: anon pudo leer tickets';
  EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK T12a: anon no lee tickets';
  END;
  BEGIN
    PERFORM * FROM public.ticket_stats();
    RAISE EXCEPTION 'FALLA T12: anon pudo ejecutar ticket_stats';
  EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK T12b: anon no ejecuta ticket_stats';
  END;
END $$;

-- ============================== T13) Auditoría: los cambios de tickets quedan registrados ==============================
RESET ROLE;
DO $$ BEGIN
  IF (SELECT count(*) FROM public.audit_logs WHERE table_name = 'public.tickets') < 1 THEN
    RAISE EXCEPTION 'FALLA T13: tickets no deja rastro en audit_logs';
  END IF;
  IF (SELECT count(*) FROM public.audit_logs WHERE table_name = 'public.ticket_comments') <> 0 THEN
    RAISE EXCEPTION 'FALLA T13: los comentarios no deben auditarse';
  END IF;
  RAISE NOTICE 'OK T13: tickets deja rastro en audit_logs (% filas en esta transacción) y los comentarios no', (SELECT count(*) FROM public.audit_logs WHERE table_name = 'public.tickets');
END $$;

ROLLBACK;
