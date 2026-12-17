import { supabase } from '@/lib/supabase';

// Repositorio de notificaciones in-app (tabla `notifications`, para todos los usuarios). La RLS deja ver y marcar como
// leído solo lo propio; los avisos los crean triggers de la base, nunca la app.

const SELECT = 'id, kind, title, body, link, created_at, read_at';

const unwrap = ({ data, error, count }) => {
  if (error) throw new Error(error.message || 'Error al consultar la base de datos');
  return { data, count };
};

const toNotification = (r) => ({
  id: r.id,
  kind: r.kind,
  title: r.title,
  body: r.body ?? '',
  link: safeLink(r.link),
  createdAt: r.created_at,
  readAt: r.read_at ?? null,
});

/** Solo rutas internas de la app («/ti/tickets/…»); cualquier otra cosa (https:, //, javascript:) se descarta. */
export const safeLink = (link) => (typeof link === 'string' && /^\/[A-Za-z0-9]/.test(link) ? link : null);

const repository = {
  /** Las más recientes primero (sin leer y leídas). */
  async list({ limit = 20 } = {}) {
    const { data } = unwrap(await supabase.from('notifications').select(SELECT).order('created_at', { ascending: false }).limit(limit));
    return (data ?? []).map(toNotification);
  },

  /** Cuántas tiene sin leer (para el contador de la campana). */
  async unreadCount() {
    const { count } = unwrap(await supabase.from('notifications').select('id', { count: 'exact', head: true }).is('read_at', null));
    return count ?? 0;
  },

  /** Marca una como leída (si ya lo estaba, no cambia nada). */
  async markRead(id) {
    unwrap(await supabase.from('notifications').update({ read_at: new Date().toISOString() }).eq('id', id).is('read_at', null));
  },

  /** Marca todas las propias como leídas; devuelve cuántas cambió. */
  async markAllRead() {
    const { data } = unwrap(await supabase.rpc('mark_all_notifications_read'));
    return Number(data) || 0;
  },
};

export const getNotificationsRepository = () => repository;
