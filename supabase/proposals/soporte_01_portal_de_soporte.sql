-- soporte_01_portal_de_soporte.sql
-- «Portal de soporte» (antes «Reportar problema»): folio, estado «Esperando tu respuesta», comentarios internos de TI,
-- adjuntos (capturas y archivos) y avisos del hilo. SOLO Docker (ensayo en avances-norm-db). Nunca en Supabase nube.
-- ADITIVO sobre tickets_01 y notifications_01 (ya aplicadas).
--
--   tickets.folio                      número consecutivo para el usuario (TCK-0001…); los tickets existentes lo reciben
--   tickets.status += 'esperando_usuario'   Recibido (abierto) · En revisión (en_proceso) · Esperando tu respuesta · Resuelto · Cerrado
--   ticket_comments.is_internal        nota solo de TI: el reportante NUNCA la ve (RLS)
--   public.ticket_attachments          capturas y archivos del ticket o de un comentario (en la base, ≤ 2 MB y ≤ 5 por envío;
--                                      en producción se moverán a Storage — la tabla guarda la ruta futura en `storage_path`)
--   triggers                           el reportante responde → el ticket vuelve a «En revisión»; TI responde → avisa al reportante;
--                                      el reportante responde → avisa a TI; los enlaces de los avisos van a la pantalla que cada quien puede abrir
--   ticket_stats()                     «abiertas» incluye «Esperando tu respuesta»

-- ╔═══════════════════════════════════════════════════════════════════════════════════════════════════════════════════╗
-- ║ PENDIENTE (PRODUCCIÓN): crear un bucket PRIVADO en Storage (p. ej. `ticket-attachments`) con políticas por ticket y   ║
-- ║ mover ahí los archivos: guardar la ruta en `ticket_attachments.storage_path` y dejar `content` en NULL. En Docker     ║
-- ║ (pruebas con imágenes) los archivos viven en la propia base como base64 (`content`), ≤ 2 MB y ≤ 5 por envío.         ║
-- ║ Las pantallas ya leen `storage_path` o `content`, así que el cambio no las toca.                                      ║
-- ╚═══════════════════════════════════════════════════════════════════════════════════════════════════════════════════╝

BEGIN;

-- 1) Folio ------------------------------------------------------------------------------------------------------------
ALTER TABLE public.tickets ADD COLUMN folio bigint GENERATED ALWAYS AS IDENTITY;
CREATE UNIQUE INDEX tickets_folio_key ON public.tickets (folio);

-- 2) Estado nuevo -----------------------------------------------------------------------------------------------------
ALTER TABLE public.tickets DROP CONSTRAINT tickets_status_check;
ALTER TABLE public.tickets ADD CONSTRAINT tickets_status_check
  CHECK (status IN ('abierto', 'en_proceso', 'esperando_usuario', 'resuelto', 'cerrado'));

-- 3) Comentarios internos ----------------------------------------------------------------------------------------------
ALTER TABLE public.ticket_comments ADD COLUMN is_internal boolean NOT NULL DEFAULT false;

DROP POLICY ticket_comments_select ON public.ticket_comments;
DROP POLICY ticket_comments_insert ON public.ticket_comments;

-- Ver: los de los tickets visibles; las notas internas, solo TI.
CREATE POLICY ticket_comments_select ON public.ticket_comments FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.tickets AS t WHERE t.id = ticket_id)
    AND (NOT is_internal OR private.is_dev())
  );

-- Comentar: personal interno, a su nombre, en un ticket que ve. Notas internas solo TI. El reportante no comenta en un
-- ticket cerrado (TI sí).
CREATE POLICY ticket_comments_insert ON public.ticket_comments FOR INSERT TO authenticated
  WITH CHECK (
    private.is_staff()
    AND author_id = (SELECT auth.uid())
    AND (NOT is_internal OR private.is_dev())
    AND EXISTS (
      SELECT 1 FROM public.tickets AS t
      WHERE t.id = ticket_id AND (private.is_dev() OR t.status <> 'cerrado')
    )
  );

-- 4) Adjuntos ---------------------------------------------------------------------------------------------------------
CREATE TABLE public.ticket_attachments (
  id           uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  ticket_id    uuid        NOT NULL REFERENCES public.tickets (id) ON DELETE CASCADE,
  comment_id   uuid        REFERENCES public.ticket_comments (id) ON DELETE CASCADE,
  file_name    text        NOT NULL CHECK (char_length(btrim(file_name)) BETWEEN 1 AND 200
                                       AND file_name !~* '\.(exe|bat|cmd|com|msi|scr|js|vbs|ps1|sh|jar|dll)$'),
  mime_type    text        NOT NULL CHECK (mime_type IN ('image/png', 'image/jpeg', 'image/webp', 'image/gif', 'application/pdf',
                                                         'text/plain', 'text/csv',
                                                         'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
                                                         'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')),
  size_bytes   integer     NOT NULL CHECK (size_bytes BETWEEN 1 AND 2097152),
  content      text        CHECK (content IS NULL OR (content ~ '^[A-Za-z0-9+/]+={0,2}$' AND char_length(content) <= 2800000)),
  storage_path text,       -- ruta en Storage cuando se muden los archivos (producción); en Docker se usa `content` (base64)
  created_by   uuid        DEFAULT auth.uid() REFERENCES auth.users (id) ON DELETE SET NULL,
  created_at   timestamptz NOT NULL DEFAULT now(),
  CHECK (content IS NOT NULL OR storage_path IS NOT NULL)
);
CREATE INDEX ticket_attachments_ticket_idx  ON public.ticket_attachments (ticket_id);
CREATE INDEX ticket_attachments_comment_idx ON public.ticket_attachments (comment_id);

-- Tope por envío: 5 archivos por ticket (sin comentario) o por comentario
CREATE FUNCTION private.ticket_attachments_guard() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NEW.comment_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.ticket_comments c WHERE c.id = NEW.comment_id AND c.ticket_id = NEW.ticket_id) THEN
    RAISE EXCEPTION 'El comentario no pertenece a ese ticket' USING ERRCODE = '22023';
  END IF;
  IF (SELECT count(*) FROM public.ticket_attachments a
       WHERE a.ticket_id = NEW.ticket_id AND a.comment_id IS NOT DISTINCT FROM NEW.comment_id) >= 5 THEN
    RAISE EXCEPTION 'Máximo 5 archivos por envío' USING ERRCODE = '54000';
  END IF;
  NEW.created_at := now();
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION private.ticket_attachments_guard() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER ticket_attachments_guard BEFORE INSERT ON public.ticket_attachments
  FOR EACH ROW EXECUTE FUNCTION private.ticket_attachments_guard();

REVOKE ALL ON public.ticket_attachments FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT ON public.ticket_attachments TO authenticated;
ALTER TABLE public.ticket_attachments ENABLE ROW LEVEL SECURITY;

-- Ver: los del ticket visible y, si son de un comentario, solo si ese comentario se puede ver (notas internas no).
CREATE POLICY ticket_attachments_select ON public.ticket_attachments FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.tickets AS t WHERE t.id = ticket_id)
    AND (comment_id IS NULL OR EXISTS (SELECT 1 FROM public.ticket_comments AS c WHERE c.id = comment_id))
  );
-- Adjuntar: personal interno, a su nombre, a un ticket que ve (no cerrado, salvo TI); a un comentario solo si lo ve.
CREATE POLICY ticket_attachments_insert ON public.ticket_attachments FOR INSERT TO authenticated
  WITH CHECK (
    private.is_staff()
    AND created_by = (SELECT auth.uid())
    AND EXISTS (SELECT 1 FROM public.tickets AS t WHERE t.id = ticket_id AND (private.is_dev() OR t.status <> 'cerrado'))
    AND (comment_id IS NULL OR EXISTS (SELECT 1 FROM public.ticket_comments AS c WHERE c.id = comment_id))
  );

-- 5) Avisos del hilo (reemplazan los de notifications_01 para que el enlace sea el de cada quien) ---------------------
CREATE OR REPLACE FUNCTION private.notify_ticket_created() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE s record;
BEGIN
  FOR s IN SELECT user_id FROM public.staff_members WHERE role = 'dev' AND is_active AND user_id IS DISTINCT FROM NEW.reporter_id LOOP
    PERFORM private.notify_user(s.user_id, 'ticket', 'Nuevo ticket TCK-' || lpad(NEW.folio::text, 4, '0') || ': ' || NEW.title,
      coalesce(NEW.reporter_email, 'Alguien') || ' reportó un problema' || coalesce(' en ' || NEW.module, '') || '.', '/ti/tickets/' || NEW.id);
  END LOOP;
  RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION private.notify_ticket_status() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NEW.status IS DISTINCT FROM OLD.status AND NEW.reporter_id IS NOT NULL AND NEW.reporter_id IS DISTINCT FROM (SELECT auth.uid()) THEN
    PERFORM private.notify_user(NEW.reporter_id, 'ticket',
      CASE NEW.status WHEN 'esperando_usuario' THEN 'TI espera tu respuesta' ELSE 'Tu ticket cambió de estado' END,
      'TCK-' || lpad(NEW.folio::text, 4, '0') || ' «' || NEW.title || '» ahora está '
        || CASE NEW.status WHEN 'abierto' THEN 'recibido' WHEN 'en_proceso' THEN 'en revisión' WHEN 'esperando_usuario' THEN 'esperando tu respuesta'
                           WHEN 'resuelto' THEN 'resuelto' ELSE 'cerrado' END || '.',
      '/soporte/' || NEW.id);
  END IF;
  RETURN NULL;
END $$;

-- Un comentario nuevo: si lo escribe el reportante, el ticket vuelve a «En revisión» (si esperaba su respuesta o estaba
-- resuelto) y se avisa a TI; si lo escribe TI (público), se avisa al reportante.
CREATE FUNCTION private.ticket_comment_after_insert() RETURNS trigger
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
      FOR s IN SELECT user_id FROM public.staff_members WHERE role = 'dev' AND is_active AND user_id IS DISTINCT FROM NEW.author_id LOOP
        PERFORM private.notify_user(s.user_id, 'ticket', 'Respuesta en ' || v_folio, '«' || t.title || '»: ' || left(NEW.body, 120), '/ti/tickets/' || t.id);
      END LOOP;
    END IF;
  ELSIF NOT NEW.is_internal AND t.reporter_id IS NOT NULL THEN
    PERFORM private.notify_user(t.reporter_id, 'ticket', 'Nueva respuesta en ' || v_folio, '«' || t.title || '»: ' || left(NEW.body, 120), '/soporte/' || t.id);
  END IF;
  RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION private.ticket_comment_after_insert() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER ticket_comment_after_insert AFTER INSERT ON public.ticket_comments
  FOR EACH ROW EXECUTE FUNCTION private.ticket_comment_after_insert();

-- 6) Conteos: «abiertas» incluye «Esperando tu respuesta» -------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.ticket_stats()
RETURNS TABLE (open_count integer, urgent_count integer, resolved_month_count integer)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path TO '' AS $$
  SELECT
    (count(*) FILTER (WHERE t.status IN ('abierto', 'en_proceso', 'esperando_usuario')))::integer,
    (count(*) FILTER (WHERE t.severity = 'urgente' AND t.status IN ('abierto', 'en_proceso', 'esperando_usuario')))::integer,
    (count(*) FILTER (WHERE t.status IN ('resuelto', 'cerrado') AND t.resolved_at >= date_trunc('month', now())))::integer
  FROM public.tickets AS t;
$$;

NOTIFY pgrst, 'reload schema';
COMMIT;

-- REVERSIÓN (manual, solo Docker):
--   DROP TRIGGER ticket_comment_after_insert ON public.ticket_comments; DROP FUNCTION private.ticket_comment_after_insert();
--   DROP TABLE public.ticket_attachments; DROP FUNCTION private.ticket_attachments_guard();
--   (restaurar las políticas de ticket_comments y las funciones de aviso de tickets_01 / notifications_01)
--   ALTER TABLE public.ticket_comments DROP COLUMN is_internal;
--   UPDATE public.tickets SET status = 'en_proceso' WHERE status = 'esperando_usuario';
--   ALTER TABLE public.tickets DROP CONSTRAINT tickets_status_check;
--   ALTER TABLE public.tickets ADD CONSTRAINT tickets_status_check CHECK (status IN ('abierto','en_proceso','resuelto','cerrado'));
--   DROP INDEX public.tickets_folio_key; ALTER TABLE public.tickets DROP COLUMN folio;
