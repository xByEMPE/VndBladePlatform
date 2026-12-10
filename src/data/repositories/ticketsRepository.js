import { supabase } from '@/lib/supabase';
import { escapeSearch } from './projectLifecycle';

// Repositorio de tickets de TI (tablas `tickets` y `ticket_comments` de la base local; la RLS decide quién ve y qué
// puede hacer: el personal reporta y ve lo suyo, TI ve y atiende todo). De `staff_members` solo se piden id, nombre
// y correo.

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const SELECT =
  'id, title, description, module, route, reporter_role, severity, status, reporter_email, assigned_to, created_at, updated_at, resolved_at';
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
  title: r.title,
  description: r.description ?? '',
  module: r.module ?? null,
  route: r.route ?? null,
  reporterRole: r.reporter_role ?? null,
  severity: r.severity,
  status: r.status,
  reporterEmail: r.reporter_email ?? null,
  assignedTo: r.assigned_to ?? null,
  createdAt: r.created_at,
  updatedAt: r.updated_at,
  resolvedAt: r.resolved_at ?? null,
});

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
  /** Crea un ticket con el mensaje del reportante, la ruta y el rol efectivo. Devuelve el id. */
  async createTicket({ message, route, role }) {
    const text = String(message ?? '').trim();
    if (text.length < MIN_MESSAGE) throw new Error('El mensaje es muy corto');
    const { data } = unwrap(
      await supabase
        .from('tickets')
        .insert({
          title: ticketTitleOf(text),
          description: text.slice(0, DESCRIPTION_MAX),
          route: route ?? null,
          module: moduleOf(route),
          reporter_role: role ?? null,
        })
        .select('id')
        .single(),
    );
    return data.id;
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

  /** Comentarios de un ticket con el nombre del autor (de staff_members; «—» si ya no existe). */
  async listComments(ticketId) {
    const { data } = unwrap(
      await supabase.from('ticket_comments').select('id, body, author_id, created_at').eq('ticket_id', ticketId).order('created_at', { ascending: true }),
    );
    const rows = data ?? [];
    const authorIds = [...new Set(rows.map((c) => c.author_id).filter(Boolean))];
    let names = {};
    if (authorIds.length > 0) {
      const { data: staff } = unwrap(await supabase.from('staff_members').select('user_id, full_name, email').in('user_id', authorIds));
      names = Object.fromEntries((staff ?? []).map((s) => [s.user_id, s.full_name || s.email || '—']));
    }
    return rows.map((c) => ({ id: c.id, body: c.body, authorName: names[c.author_id] ?? '—', createdAt: c.created_at }));
  },

  async addComment(ticketId, body) {
    const text = String(body ?? '').trim();
    if (!text) throw new Error('El comentario no puede estar vacío');
    unwrap(await supabase.from('ticket_comments').insert({ ticket_id: ticketId, body: text }));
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

  /** Conteos del panel de TI: abiertas, urgentes (abiertas) y resueltas este mes. */
  /** Quién puede atender un ticket: todo el personal con rol dev (activo), por nombre o, si no tiene, por correo. */
  async listAssignees() {
    const { data } = unwrap(
      await supabase.from('staff_members').select('user_id, full_name, email').eq('role', 'dev').eq('is_active', true).order('full_name'),
    );
    return (data ?? []).map((s) => ({ id: s.user_id, name: s.full_name || s.email || '—' }));
  },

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
        .in('status', ['abierto', 'en_proceso'])
        .order('created_at', { ascending: true })
        .limit(limit),
    );
    return (data ?? []).map(toTicket);
  },
};

/** Repositorio de tickets (fuente: la base de Docker vía el gateway local). */
export const getTicketsRepository = () => repository;
