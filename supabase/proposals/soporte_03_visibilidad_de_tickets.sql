-- soporte_03_visibilidad_de_tickets.sql
-- Quién ve qué ticket en TI:
--   · Master Dev (role_key = 'ti_lead'): TODOS los tickets.
--   · Los demás desarrolladores: solo los tickets que tienen ASIGNADOS (y los que ellos mismos reportaron).
--   · Quien reporta: los suyos (igual que antes).
-- Los comentarios y adjuntos siguen la visibilidad del ticket (sus políticas consultan tickets con la RLS). Las estadísticas
-- (ticket_stats, SECURITY INVOKER) y el contador del menú también cuentan solo lo que cada quien ve.
-- Avisos: un ticket nuevo o una respuesta sin asignado avisa solo al Master Dev; al asignar, se avisa a quien recibe el ticket.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.

BEGIN;

CREATE FUNCTION private.is_master_dev() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.staff_members sm
    WHERE sm.user_id = (SELECT auth.uid()) AND sm.is_active AND sm.role_key = 'ti_lead'
  );
$$;
REVOKE ALL ON FUNCTION private.is_master_dev() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.is_master_dev() TO authenticated;

-- Ver
DROP POLICY tickets_select ON public.tickets;
CREATE POLICY tickets_select ON public.tickets FOR SELECT TO authenticated
  USING (
    private.is_master_dev()
    OR reporter_id = (SELECT auth.uid())
    OR (private.is_dev() AND assigned_to = (SELECT auth.uid()))
  );

-- Atender (estado y severidad): el Master Dev cualquiera; los demás desarrolladores, solo los asignados a ellos.
-- (La asignación en sí la limita el trigger de soporte_02.)
DROP POLICY tickets_update ON public.tickets;
CREATE POLICY tickets_update ON public.tickets FOR UPDATE TO authenticated
  USING (private.is_master_dev() OR (private.is_dev() AND assigned_to = (SELECT auth.uid())))
  WITH CHECK (private.is_master_dev() OR (private.is_dev() AND assigned_to = (SELECT auth.uid())));

-- Avisos ---------------------------------------------------------------------------------------------------------------
-- Ticket nuevo: solo el Master Dev (quien lo reparte)
CREATE OR REPLACE FUNCTION private.notify_ticket_created() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE s record;
BEGIN
  FOR s IN SELECT user_id FROM public.staff_members WHERE role_key = 'ti_lead' AND is_active AND user_id IS DISTINCT FROM NEW.reporter_id LOOP
    PERFORM private.notify_user(s.user_id, 'ticket', 'Nuevo ticket TCK-' || lpad(NEW.folio::text, 4, '0') || ': ' || NEW.title,
      coalesce(NEW.reporter_email, 'Alguien') || ' reportó un problema' || coalesce(' en ' || NEW.module, '') || '.', '/ti/tickets/' || NEW.id);
  END LOOP;
  RETURN NULL;
END $$;

-- Respuesta del reportante: a quien lo tiene asignado; si no hay asignado, al Master Dev
CREATE OR REPLACE FUNCTION private.ticket_comment_after_insert() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE t public.tickets; s record; v_folio text;
BEGIN
  SELECT * INTO t FROM public.tickets WHERE id = NEW.ticket_id;
  v_folio := 'TCK-' || lpad(t.folio::text, 4, '0');
  IF NEW.author_id IS NOT DISTINCT FROM t.reporter_id THEN
    IF t.status IN ('esperando_usuario', 'resuelto') THEN
      UPDATE public.tickets SET status = 'en_proceso' WHERE id = t.id;
    END IF;
    IF t.assigned_to IS NOT NULL THEN
      PERFORM private.notify_user(t.assigned_to, 'ticket', 'Respuesta en ' || v_folio, '«' || t.title || '»: ' || left(NEW.body, 120), '/ti/tickets/' || t.id);
    ELSE
      FOR s IN SELECT user_id FROM public.staff_members WHERE role_key = 'ti_lead' AND is_active AND user_id IS DISTINCT FROM NEW.author_id LOOP
        PERFORM private.notify_user(s.user_id, 'ticket', 'Respuesta en ' || v_folio, '«' || t.title || '»: ' || left(NEW.body, 120), '/ti/tickets/' || t.id);
      END LOOP;
    END IF;
  ELSIF NOT NEW.is_internal AND t.reporter_id IS NOT NULL THEN
    PERFORM private.notify_user(t.reporter_id, 'ticket', 'Nueva respuesta en ' || v_folio, '«' || t.title || '»: ' || left(NEW.body, 120), '/soporte/' || t.id);
  END IF;
  RETURN NULL;
END $$;

-- Asignación: avisa a quien recibe el ticket (si no se lo asignó a sí mismo)
CREATE FUNCTION private.notify_ticket_assigned() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NEW.assigned_to IS NOT NULL AND NEW.assigned_to IS DISTINCT FROM OLD.assigned_to AND NEW.assigned_to IS DISTINCT FROM (SELECT auth.uid()) THEN
    PERFORM private.notify_user(NEW.assigned_to, 'ticket', 'Se te asignó TCK-' || lpad(NEW.folio::text, 4, '0'), '«' || NEW.title || '»', '/ti/tickets/' || NEW.id);
  END IF;
  RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION private.notify_ticket_assigned() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER tickets_notify_assigned AFTER UPDATE OF assigned_to ON public.tickets
  FOR EACH ROW EXECUTE FUNCTION private.notify_ticket_assigned();

NOTIFY pgrst, 'reload schema';
COMMIT;

-- ROLLBACK (manual): restaurar tickets_select y tickets_update de tickets_01 (is_dev() ve y atiende todo), las funciones de aviso de
-- soporte_01, y DROP TRIGGER tickets_notify_assigned / DROP FUNCTION private.notify_ticket_assigned() / private.is_master_dev().
