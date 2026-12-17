import { supabase } from '@/lib/supabase';
import { TI_ROLE_KEYS } from '@/lib/permissions/catalog';
import { escapeSearch } from './projectLifecycle';

// Repositorio de tickets de TI (tablas `tickets` y `ticket_comments` de la base local; la RLS decide quién ve y qué
// puede hacer: el personal reporta y ve lo suyo, TI ve y atiende todo). De `staff_members` solo se piden id, nombre
// y correo; quién es de TI sale de `user_roles` (rol fino).

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const SELECT =
  'id, folio, title, description, module, route, reporter_role, severity, status, reporter_id, reporter_email, assigned_to, created_at, updated_at, resolved_at';
const EDITABLE = ['status', 'severity', 'assigned_to'];
const MIN_MESSAGE = 3;
const TITLE_MAX = 120;
const DESCRIPTION_MAX = 5000;

const unwrap = ({ data, error, count }) => {
  if (error) throw new Error(error.message || 'Error al consultar la base de datos');
  return { data, count };
};

const toTicket = (r) => ({
  id: r.id,
  folio: r.folio ?? null,
  title: r.title,
  description: r.description ?? '',
  module: r.module ?? null,
  route: r.route ?? null,
  reporterRole: r.reporter_role ?? null,
  severity: r.severity,
  status: r.status,
  reporterId: r.reporter_id ?? null,
  reporterEmail: r.reporter_email ?? null,
  assignedTo: r.assigned_to ?? null,
  createdAt: r.created_at,
  updatedAt: r.updated_at,
  resolvedAt: r.resolved_at ?? null,
});

/** Folio que ve el usuario: 4 → «TCK-0004». */
export const folioLabel = (folio) => (folio ? `TCK-${String(folio).padStart(4, '0')}` : '—');

/** Estados que agrupa cada pestaña de «Mis tickets». */
export const MY_GROUPS = Object.freeze({
  abiertos: ['abierto', 'en_proceso'],
  esperando: ['esperando_usuario'],
  resueltos: ['resuelto', 'cerrado'],
});

const ATTACHMENT_META = 'id, ticket_id, comment_id, file_name, mime_type, size_bytes, created_at';

/** Primer segmento de la ruta («/operaciones/proyectos» → «operaciones»); «/» → «panel»; vacío → null. */
export const moduleOf = (route) => {
  if (typeof route !== 'string' || !route) return null;
  const segment = route.split('/').filter(Boolean)[0];
  return (segment ?? 'panel').slice(0, 80);
};

/** Título del ticket: la primera línea con texto del mensaje, recortada a 120 caracteres. */
export const ticketTitleOf = (message) => {
  const first = String(message ?? '').split('\n').map((l) => l.trim()).find(Boolean) ?? '';
  return first.slice(0, TITLE_MAX);
};

const repository = {
  /**
   * Crea un ticket del Portal de soporte (título, descripción, parte del sistema y adjuntos ya leídos a base64).
   * Devuelve { id, folio, attachmentError }: si el ticket se creó pero los adjuntos fallaron, `attachmentError` trae el motivo
   * (el reporte no se pierde).
   */
  async createTicket({ title, description, module, route, role, attachments = [] }) {
    const name = String(title ?? '').trim();
    const text = String(description ?? '').trim();
    if (name.length < MIN_MESSAGE) throw new Error('El título es muy corto');
    if (text.length < MIN_MESSAGE) throw new Error('Cuéntanos qué pasó');
    const { data } = unwrap(
      await supabase
        .from('tickets')
        .insert({
          title: name.slice(0, 200),
          description: text.slice(0, DESCRIPTION_MAX),
          route: route ?? null,
          module: String(module ?? moduleOf(route) ?? '').slice(0, 80) || null,
          reporter_role: role ?? null,
        })
        .select('id, folio')
        .single(),
    );
    let attachmentError = '';
    if (attachments.length > 0) {
      try {
        await repository.addAttachments(data.id, null, attachments);
      } catch (e) {
        attachmentError = e?.message || 'No se pudieron guardar los archivos';
      }
    }
    return { id: data.id, folio: data.folio, attachmentError };
  },

  /** «Mis tickets»: solo los del usuario (aunque sea TI), por grupo de estado y del más reciente al más antiguo. */
  async listMyTickets({ userId, group = 'todos', page = 1, pageSize = 25 } = {}) {
    if (!UUID.test(String(userId ?? ''))) return { rows: [], total: 0 };
    let query = supabase.from('tickets').select(SELECT, { count: 'exact' }).eq('reporter_id', userId);
    if (MY_GROUPS[group]) query = query.in('status', MY_GROUPS[group]);
    const from = (Math.max(1, page) - 1) * pageSize;
    const { data, count } = unwrap(await query.order('created_at', { ascending: false }).range(from, from + pageSize - 1));
    return { rows: (data ?? []).map(toTicket), total: count ?? 0 };
  },

  /** Cuántos tickets del usuario esperan su respuesta (para avisarle). */
  async countAwaitingMine(userId) {
    if (!UUID.test(String(userId ?? ''))) return 0;
    const { count } = unwrap(
      await supabase.from('tickets').select('id', { count: 'exact', head: true }).eq('reporter_id', userId).eq('status', 'esperando_usuario'),
    );
    return count ?? 0;
  },

  /** Archivos de un envío (el ticket, o un comentario) ya leídos a base64. Lanza si la base rechaza alguno. */
  async addAttachments(ticketId, commentId, attachments) {
    if (!attachments?.length) return;
    unwrap(
      await supabase
        .from('ticket_attachments')
        .insert(attachments.map((a) => ({ ticket_id: ticketId, comment_id: commentId ?? null, ...a }))),
    );
  },

  /** Adjuntos de un ticket SIN su contenido (nombre, tipo y tamaño); el contenido se pide aparte al abrirlo. */
  async listAttachments(ticketId) {
    const { data } = unwrap(
      await supabase.from('ticket_attachments').select(ATTACHMENT_META).eq('ticket_id', ticketId).order('created_at', { ascending: true }),
    );
    return (data ?? []).map((a) => ({
      id: a.id, commentId: a.comment_id ?? null, fileName: a.file_name, mimeType: a.mime_type, sizeBytes: a.size_bytes, createdAt: a.created_at,
    }));
  },

  /** URL de datos de un adjunto (para verlo o descargarlo). */
  async getAttachmentUrl(id) {
    if (!UUID.test(String(id ?? ''))) throw new Error('Archivo inválido');
    const { data } = unwrap(await supabase.from('ticket_attachments').select('mime_type, content, storage_path').eq('id', id).maybeSingle());
    if (!data) throw new Error('No se encontró el archivo');
    if (!data.content) throw new Error('El archivo está en Storage y aún no se puede abrir desde aquí');
    return `data:${data.mime_type};base64,${data.content}`;
  },

  /** Bandeja de TI: filtra por estado y búsqueda (título o correo del reportante); los más recientes primero. */
  async listTickets({ status, search, page = 1, pageSize = 25 } = {}) {
    let query = supabase.from('tickets').select(SELECT, { count: 'exact' });
    if (status && status !== 'todos') query = query.eq('status', status);
    const term = escapeSearch(search);
    if (term) query = query.or(`title.ilike.*${term}*,reporter_email.ilike.*${term}*`);
    const from = (Math.max(1, page) - 1) * pageSize;
    const { data, count } = unwrap(await query.order('created_at', { ascending: false }).range(from, from + pageSize - 1));
    return { rows: (data ?? []).map(toTicket), total: count ?? 0 };
  },

  /** Un ticket; id que no es UUID o inexistente (o no visible por RLS) → null. */
  async getTicket(id) {
    if (!UUID.test(String(id ?? ''))) return null;
    const { data } = unwrap(await supabase.from('tickets').select(SELECT).eq('id', id).maybeSingle());
    return data ? toTicket(data) : null;
  },

  /**
   * Comentarios de un ticket con el nombre del autor (de staff_members; «—» si no se puede leer o ya no existe). La base
   * entrega las notas internas SOLO a TI, así que el reportante nunca las recibe.
   */
  async listComments(ticketId) {
    const { data } = unwrap(
      await supabase
        .from('ticket_comments')
        .select('id, body, author_id, is_internal, created_at')
        .eq('ticket_id', ticketId)
        .order('created_at', { ascending: true }),
    );
    const rows = data ?? [];
    const authorIds = [...new Set(rows.map((c) => c.author_id).filter(Boolean))];
    let names = {};
    if (authorIds.length > 0) {
      const { data: staff } = unwrap(await supabase.from('staff_members').select('user_id, full_name, email').in('user_id', authorIds));
      names = Object.fromEntries((staff ?? []).map((s) => [s.user_id, s.full_name || s.email || '—']));
    }
    return rows.map((c) => ({
      id: c.id, body: c.body, authorId: c.author_id ?? null, authorName: names[c.author_id] ?? '—', isInternal: Boolean(c.is_internal), createdAt: c.created_at,
    }));
  },

  /** Comenta (público por defecto; `internal` solo para TI) y adjunta los archivos al comentario. Devuelve el id del comentario. */
  async addComment(ticketId, body, { internal = false, attachments = [] } = {}) {
    const text = String(body ?? '').trim();
    if (!text) throw new Error('El comentario no puede estar vacío');
    const { data } = unwrap(
      await supabase.from('ticket_comments').insert({ ticket_id: ticketId, body: text, is_internal: Boolean(internal) }).select('id').single(),
    );
    if (attachments.length > 0) await repository.addAttachments(ticketId, data.id, attachments);
    return data.id;
  },

  /** TI cambia estado, severidad o asignado (solo esos campos). Si la RLS no deja (0 filas) lanza un error claro. */
  async updateTicket(id, patch) {
    if (!UUID.test(String(id ?? ''))) throw new Error('Ticket inválido');
    const changes = Object.fromEntries(Object.entries(patch ?? {}).filter(([k]) => EDITABLE.includes(k)));
    if (Object.keys(changes).length === 0) throw new Error('No hay nada que actualizar');
    const { data } = unwrap(await supabase.from('tickets').update(changes).eq('id', id).select(SELECT).maybeSingle());
    if (!data) throw new Error('No tienes permiso para actualizar este ticket');
    return toTicket(data);
  },

  /**
   * Quién puede atender un ticket: las cuentas de TI (rol fino ti_lead o ti_dev en user_roles) con ficha de personal
   * activa, por nombre o, si no tiene, por correo.
   */
  async listAssignees() {
    const { data: roles } = unwrap(await supabase.from('user_roles').select('user_id').in('role_key', TI_ROLE_KEYS));
    const ids = [...new Set((roles ?? []).map((r) => r.user_id).filter(Boolean))];
    if (ids.length === 0) return [];
    const { data } = unwrap(
      await supabase.from('staff_members').select('user_id, full_name, email').in('user_id', ids).eq('is_active', true).order('full_name'),
    );
    return (data ?? []).map((s) => ({ id: s.user_id, name: s.full_name || s.email || '—' }));
  },

  /** Conteos del panel de TI: abiertas, urgentes (abiertas) y resueltas este mes. */
  async ticketStats() {
    const { data } = unwrap(await supabase.rpc('ticket_stats'));
    const r = Array.isArray(data) ? data[0] : data;
    return { open: r?.open_count ?? 0, urgent: r?.urgent_count ?? 0, resolvedMonth: r?.resolved_month_count ?? 0 };
  },

  /** Tickets urgentes abiertos o en proceso, los más antiguos primero. */
  async listUrgentTickets(limit = 5) {
    const { data } = unwrap(
      await supabase
        .from('tickets')
        .select(SELECT)
        .eq('severity', 'urgente')
        .in('status', ['abierto', 'en_proceso', 'esperando_usuario'])
        .order('created_at', { ascending: true })
        .limit(limit),
    );
    return (data ?? []).map(toTicket);
  },
};

/** Repositorio de tickets (fuente: la base de Docker vía el gateway local). */
export const getTicketsRepository = () => repository;
