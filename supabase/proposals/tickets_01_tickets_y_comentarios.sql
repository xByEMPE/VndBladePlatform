-- =====================================================================================================================
-- BORRADOR (NO APLICAR SIN APROBACIÓN) · Destino: SOLO Docker local (avances-local-db). No es migración oficial.
-- Tickets de TI: incidencias que el personal reporta desde «Reportar problema» y que TI atiende en `/ti/tickets` y en
-- el panel de TI («Tickets urgentes» y los 3 conteos de incidencias).
--
-- QUÉ CREA
--   public.tickets            la incidencia (título, descripción, severidad, estado, quién y desde qué pantalla).
--   public.ticket_comments    conversación de cada ticket.
--   public.ticket_stats()     conteos para el panel de TI (abiertas, urgentes, resueltas este mes), SECURITY INVOKER.
--   private.tickets_before_write()  trigger: correo del reportante, fechas y campos inmutables.
--
-- DECISIONES DE DISEÑO (recomendadas)
--   * Severidad y estado son `text` con CHECK (no enum): agregar un valor es un ALTER simple y no bloquea nada.
--       severidad: baja | media | alta | urgente          estado: abierto | en_proceso | resuelto | cerrado
--   * Quién puede qué (la base lo impone con RLS; el front-end solo lo refleja):
--       - Reportar (INSERT): cualquier personal interno activo (dev, management, technician) y solo a su nombre.
--         Los clientes NO reportan (spec: «todos excepto cliente»). Un ticket nuevo siempre nace `abierto` y sin asignar.
--       - Ver (SELECT): TI (rol dev) ve todos; el reportante ve los suyos.
--       - Atender (UPDATE): solo TI (rol dev). El reportante no puede cerrar ni cambiar la severidad de su propio ticket.
--       - Comentar (INSERT en comentarios): personal interno, en los tickets que puede ver.
--       - NADIE borra (sin política DELETE y sin privilegio): un ticket se cierra, no se elimina.
--     En la base solo existe el rol `dev` (no distingue TI líder de TI desarrollador): ambos entran como dev.
--   * `reporter_id` es opcional con ON DELETE SET NULL (y `reporter_email` queda como copia): si se elimina la cuenta
--     de alguien (staff_04_delete_user_account) sus tickets se conservan para TI.
--   * Privilegios mínimos: se revoca todo a anon/authenticated y se concede solo lo necesario (por defecto este
--     proyecto concede ALL en `public`).
--   * Auditoría: `tickets` usa el mismo trigger `private.audit_row_change()` que las demás tablas. Los comentarios no
--     se auditan (son texto libre y ya llevan autor y fecha).
--   * NO incluye adjuntos: dependen de Storage, que Docker no tiene. Se agregan cuando exista (ver PENDIENTES_BACKEND §7).
--
-- LO QUE NO TOCA: ninguna tabla existente, ninguna política existente, ningún dato.
-- REVERSIÓN: el bloque comentado del final (DROP de lo creado). No hay datos que perder: son tablas nuevas.
-- PRUEBAS: docker/local-db/tests/05_tickets.sql (RLS real con usuarios reales, todo dentro de una transacción revertida).
-- =====================================================================================================================

BEGIN;

-- ============================== §1) Tabla de tickets ==============================
CREATE TABLE public.tickets (
  id             uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  title          text        NOT NULL CHECK (char_length(btrim(title)) BETWEEN 3 AND 200),
  description    text        CHECK (description IS NULL OR char_length(description) <= 5000),
  module         text        CHECK (module IS NULL OR char_length(module) <= 80),   -- p. ej. «operaciones» (lo deduce la UI de la ruta)
  route          text        CHECK (route IS NULL OR char_length(route) <= 300),    -- pantalla desde donde se reportó
  reporter_role  text        CHECK (reporter_role IS NULL OR char_length(reporter_role) <= 50), -- rol efectivo al reportar
  severity       text        NOT NULL DEFAULT 'media'   CHECK (severity IN ('baja', 'media', 'alta', 'urgente')),
  status         text        NOT NULL DEFAULT 'abierto' CHECK (status IN ('abierto', 'en_proceso', 'resuelto', 'cerrado')),
  reporter_id    uuid        DEFAULT auth.uid() REFERENCES auth.users (id) ON DELETE SET NULL,
  reporter_email text,
  assigned_to    uuid        REFERENCES auth.users (id) ON DELETE SET NULL,
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now(),
  resolved_at    timestamptz
);

COMMENT ON TABLE public.tickets IS 'Incidencias de la aplicación reportadas por el personal y atendidas por TI.';
COMMENT ON COLUMN public.tickets.route IS 'Ruta de la pantalla desde la que se reportó (capturada por «Reportar problema»).';
COMMENT ON COLUMN public.tickets.reporter_email IS 'Copia del correo del reportante al crear el ticket (se conserva si se elimina la cuenta).';

CREATE INDEX tickets_status_severity_idx ON public.tickets (status, severity);
CREATE INDEX tickets_reporter_idx        ON public.tickets (reporter_id);
CREATE INDEX tickets_assigned_idx        ON public.tickets (assigned_to);
CREATE INDEX tickets_created_idx         ON public.tickets (created_at DESC);

-- ============================== §2) Comentarios ==============================
CREATE TABLE public.ticket_comments (
  id         uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  ticket_id  uuid        NOT NULL REFERENCES public.tickets (id) ON DELETE CASCADE,
  author_id  uuid        DEFAULT auth.uid() REFERENCES auth.users (id) ON DELETE SET NULL,
  body       text        NOT NULL CHECK (char_length(btrim(body)) BETWEEN 1 AND 5000),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX ticket_comments_ticket_idx ON public.ticket_comments (ticket_id, created_at);
CREATE INDEX ticket_comments_author_idx ON public.ticket_comments (author_id);

-- ============================== §3) Trigger: correo, fechas y campos inmutables ==============================
-- SECURITY DEFINER solo para leer el correo del reportante en staff_members (que el propio reportante podría no poder
-- leer); search_path vacío y todo calificado.
CREATE FUNCTION private.tickets_before_write()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    NEW.reporter_email := (SELECT sm.email FROM public.staff_members AS sm WHERE sm.user_id = NEW.reporter_id);
    NEW.created_at     := now();
    NEW.updated_at     := now();
    NEW.resolved_at    := NULL;
  ELSE
    -- Nadie (ni TI) reescribe quién reportó ni cuándo.
    NEW.reporter_id    := OLD.reporter_id;
    NEW.reporter_email := OLD.reporter_email;
    NEW.created_at     := OLD.created_at;
    NEW.updated_at     := now();
    -- resolved_at: se fija al pasar a resuelto/cerrado, se conserva entre ambos y se limpia al reabrir.
    IF NEW.status IN ('resuelto', 'cerrado') THEN
      NEW.resolved_at := CASE WHEN OLD.status IN ('resuelto', 'cerrado') THEN OLD.resolved_at ELSE now() END;
    ELSE
      NEW.resolved_at := NULL;
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION private.tickets_before_write() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER tickets_before_write
  BEFORE INSERT OR UPDATE ON public.tickets
  FOR EACH ROW EXECUTE FUNCTION private.tickets_before_write();

CREATE TRIGGER audit_capture_row_changes
  AFTER INSERT OR UPDATE OR DELETE ON public.tickets
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

-- ============================== §4) Privilegios mínimos + RLS ==============================
REVOKE ALL ON public.tickets, public.ticket_comments FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.tickets          TO authenticated;
GRANT SELECT, INSERT         ON public.ticket_comments  TO authenticated;

ALTER TABLE public.tickets         ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ticket_comments ENABLE ROW LEVEL SECURITY;

-- Ver: TI ve todos; el reportante, los suyos.
CREATE POLICY tickets_select ON public.tickets FOR SELECT TO authenticated
  USING (private.is_dev() OR reporter_id = (SELECT auth.uid()));

-- Reportar: personal interno activo, a su nombre; el ticket nace abierto y sin asignar.
CREATE POLICY tickets_insert ON public.tickets FOR INSERT TO authenticated
  WITH CHECK (
    private.is_staff()
    AND reporter_id = (SELECT auth.uid())
    AND status = 'abierto'
    AND assigned_to IS NULL
  );

-- Atender: solo TI.
CREATE POLICY tickets_update ON public.tickets FOR UPDATE TO authenticated
  USING (private.is_dev())
  WITH CHECK (private.is_dev());

-- Comentarios: se ven los de los tickets que se pueden ver (la subconsulta respeta la RLS de tickets).
CREATE POLICY ticket_comments_select ON public.ticket_comments FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.tickets AS t WHERE t.id = ticket_id));

CREATE POLICY ticket_comments_insert ON public.ticket_comments FOR INSERT TO authenticated
  WITH CHECK (
    private.is_staff()
    AND author_id = (SELECT auth.uid())
    AND EXISTS (SELECT 1 FROM public.tickets AS t WHERE t.id = ticket_id)
  );

-- ============================== §5) Conteos para el panel de TI ==============================
-- SECURITY INVOKER: cada quien cuenta solo lo que su RLS le deja ver (TI: todo; el reportante: lo suyo).
CREATE FUNCTION public.ticket_stats()
RETURNS TABLE (open_count integer, urgent_count integer, resolved_month_count integer)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path TO ''
AS $$
  SELECT
    (count(*) FILTER (WHERE t.status IN ('abierto', 'en_proceso')))::integer,
    (count(*) FILTER (WHERE t.severity = 'urgente' AND t.status IN ('abierto', 'en_proceso')))::integer,
    (count(*) FILTER (WHERE t.status IN ('resuelto', 'cerrado') AND t.resolved_at >= date_trunc('month', now())))::integer
  FROM public.tickets AS t;
$$;

REVOKE ALL ON FUNCTION public.ticket_stats() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ticket_stats() TO authenticated;

-- PostgREST debe enterarse de las tablas y la función nuevas.
NOTIFY pgrst, 'reload schema';

COMMIT;

-- =====================================================================================================================
-- REVERSIÓN (solo Docker; son objetos nuevos, no hay datos ajenos que perder). Descomentar y correr si hiciera falta:
--   BEGIN;
--   DROP FUNCTION IF EXISTS public.ticket_stats();
--   DROP TABLE IF EXISTS public.ticket_comments;
--   DROP TABLE IF EXISTS public.tickets;
--   DROP FUNCTION IF EXISTS private.tickets_before_write();
--   NOTIFY pgrst, 'reload schema';
--   COMMIT;
-- =====================================================================================================================
