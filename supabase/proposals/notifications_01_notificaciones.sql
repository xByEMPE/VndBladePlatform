-- notifications_01_notificaciones.sql
-- Notificaciones in-app para TODOS los usuarios (personal y clientes): la campana del encabezado.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Tablas/objetos:
--   public.notifications               una fila por persona y aviso (user_id = a quién le llega)
--   private.notify_user(...)           ÚNICA vía para crear avisos desde triggers (SECURITY DEFINER)
--   public.mark_all_notifications_read()  marca como leídos todos los avisos propios (SECURITY INVOKER)
--   triggers sobre tickets             nuevo ticket -> avisa a TI; cambio de estado -> avisa al reportante
-- Reglas: cada quien ve y marca como leído SOLO lo suyo; nadie borra; nadie crea avisos a mano
-- (los crean los triggers); el enlace debe ser una ruta interna de la app.

BEGIN;

CREATE TABLE public.notifications (
  id         uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    uuid        NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  kind       text        NOT NULL DEFAULT 'sistema' CHECK (kind IN ('ticket', 'sistema')),
  title      text        NOT NULL CHECK (char_length(btrim(title)) BETWEEN 1 AND 200),
  body       text        CHECK (body IS NULL OR char_length(body) <= 1000),
  link       text        CHECK (link IS NULL OR (link ~ '^/[A-Za-z0-9]' AND char_length(link) <= 300)),
  created_at timestamptz NOT NULL DEFAULT now(),
  read_at    timestamptz
);
CREATE INDEX notifications_user_created_idx ON public.notifications (user_id, created_at DESC);
CREATE INDEX notifications_user_unread_idx  ON public.notifications (user_id) WHERE read_at IS NULL;

-- Permisos: leer lo propio y marcar leído (solo la columna read_at). Sin INSERT/DELETE para la API.
REVOKE ALL ON public.notifications FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.notifications TO authenticated;
GRANT UPDATE (read_at) ON public.notifications TO authenticated;

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
CREATE POLICY notifications_select ON public.notifications FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));
CREATE POLICY notifications_update ON public.notifications FOR UPDATE TO authenticated
  USING (user_id = (SELECT auth.uid())) WITH CHECK (user_id = (SELECT auth.uid()));

-- Crear un aviso (solo desde triggers y funciones de la base) -------------------------------------------------------------
CREATE FUNCTION private.notify_user(p_user uuid, p_kind text, p_title text, p_body text, p_link text) RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path TO '' AS $$
  INSERT INTO public.notifications (user_id, kind, title, body, link)
  SELECT p_user, p_kind, left(p_title, 200), left(p_body, 1000), p_link WHERE p_user IS NOT NULL;
$$;
REVOKE ALL ON FUNCTION private.notify_user(uuid, text, text, text, text) FROM PUBLIC, anon, authenticated;

-- Marcar todo como leído -----------------------------------------------------------------------------------------------
CREATE FUNCTION public.mark_all_notifications_read() RETURNS integer
LANGUAGE sql SECURITY INVOKER SET search_path TO '' AS $$
  WITH u AS (UPDATE public.notifications SET read_at = now() WHERE user_id = (SELECT auth.uid()) AND read_at IS NULL RETURNING 1)
  SELECT count(*)::int FROM u;
$$;
REVOKE ALL ON FUNCTION public.mark_all_notifications_read() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_all_notifications_read() TO authenticated;

-- Tickets: nuevo ticket -> avisa al personal de TI (sin el propio reportante) -------------------------------------------
CREATE FUNCTION private.notify_ticket_created() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE s record;
BEGIN
  FOR s IN SELECT user_id FROM public.staff_members WHERE role = 'dev' AND is_active AND user_id IS DISTINCT FROM NEW.reporter_id LOOP
    PERFORM private.notify_user(s.user_id, 'ticket', 'Nuevo ticket: ' || NEW.title,
      coalesce(NEW.reporter_email, 'Alguien') || ' reportó un problema' || coalesce(' en ' || NEW.module, '') || '.', '/ti/tickets/' || NEW.id);
  END LOOP;
  RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION private.notify_ticket_created() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER tickets_notify_created AFTER INSERT ON public.tickets FOR EACH ROW EXECUTE FUNCTION private.notify_ticket_created();

-- Tickets: cambia el estado -> avisa a quien lo reportó (si no fue esa misma persona quien lo cambió) ---------------------
CREATE FUNCTION private.notify_ticket_status() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NEW.status IS DISTINCT FROM OLD.status AND NEW.reporter_id IS NOT NULL AND NEW.reporter_id IS DISTINCT FROM (SELECT auth.uid()) THEN
    PERFORM private.notify_user(NEW.reporter_id, 'ticket', 'Tu ticket cambió de estado',
      '«' || NEW.title || '» ahora está ' || replace(NEW.status, '_', ' ') || '.', '/ti/tickets/' || NEW.id);
  END IF;
  RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION private.notify_ticket_status() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER tickets_notify_status AFTER UPDATE OF status ON public.tickets FOR EACH ROW EXECUTE FUNCTION private.notify_ticket_status();

NOTIFY pgrst, 'reload schema';
COMMIT;

-- ROLLBACK (manual):
--   DROP TRIGGER tickets_notify_status ON public.tickets;  DROP TRIGGER tickets_notify_created ON public.tickets;
--   DROP FUNCTION private.notify_ticket_status(); DROP FUNCTION private.notify_ticket_created();
--   DROP FUNCTION public.mark_all_notifications_read(); DROP FUNCTION private.notify_user(uuid,text,text,text,text);
--   DROP TABLE public.notifications;
