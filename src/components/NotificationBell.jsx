import React, { useCallback, useEffect, useRef, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { Bell } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { Popover, PopoverContent, PopoverTrigger } from '@/components/ui/popover';
import { ageLabel } from '@/lib/timeAgo';
import { FOCUS_RING } from '@/lib/classes';
import { cn } from '@/lib/utils';

const POLL_MS = 60_000;
const repo = () => import('@/data/repositories/notificationsRepository').then((m) => m.getNotificationsRepository());

/**
 * Campana de notificaciones del encabezado (todos los usuarios). Contador de no leídas, lista de las últimas, «marcar
 * todo como leído» y enlace al abrir cada una. Se actualiza cada minuto y al volver a la pestaña.
 */
const NotificationBell = () => {
  useTranslation(); // re-renderiza al cambiar de idioma
  const navigate = useNavigate();
  const [open, setOpen] = useState(false);
  const [rows, setRows] = useState([]);
  const [unread, setUnread] = useState(0);
  const [status, setStatus] = useState('loading'); // loading | ready | error
  const alive = useRef(true);

  const load = useCallback(async () => {
    try {
      const r = await repo();
      const [list, count] = await Promise.all([r.list({ limit: 20 }), r.unreadCount()]);
      if (!alive.current) return;
      setRows(list);
      setUnread(count);
      setStatus('ready');
    } catch {
      if (alive.current) setStatus('error');
    }
  }, []);

  useEffect(() => {
    alive.current = true;
    load();
    const id = setInterval(load, POLL_MS);
    const onFocus = () => load();
    window.addEventListener('focus', onFocus);
    return () => {
      alive.current = false;
      clearInterval(id);
      window.removeEventListener('focus', onFocus);
    };
  }, [load]);

  const openItem = async (n) => {
    setOpen(false);
    if (!n.readAt) {
      setRows((rs) => rs.map((x) => (x.id === n.id ? { ...x, readAt: new Date().toISOString() } : x)));
      setUnread((u) => Math.max(0, u - 1));
      try {
        await (await repo()).markRead(n.id);
      } catch {
        load(); // si no se pudo marcar, vuelve a leer el estado real
      }
    }
    if (n.link) navigate(n.link);
  };

  const markAll = async () => {
    setRows((rs) => rs.map((x) => (x.readAt ? x : { ...x, readAt: new Date().toISOString() })));
    setUnread(0);
    try {
      await (await repo()).markAllRead();
    } catch {
      load();
    }
  };

  const label = unread > 0 ? tx('Notificaciones: {{n}} sin leer', { n: unread }) : tx('Notificaciones');

  return (
    <Popover open={open} onOpenChange={setOpen}>
      <PopoverTrigger asChild>
        <button
          type="button"
          aria-label={label}
          title={label}
          className={cn(
            'relative inline-flex h-8 w-8 shrink-0 cursor-pointer items-center justify-center rounded-lg border border-line-subtle bg-surface-card/50 text-ink transition-colors duration-150',
            'hover:border-brand/40 hover:bg-brand/10 hover:text-brand',
            FOCUS_RING,
          )}
        >
          <Bell className="h-4 w-4" aria-hidden="true" />
          {unread > 0 ? (
            <span
              aria-hidden="true"
              className="absolute -right-1.5 -top-1.5 flex h-4 min-w-[1rem] items-center justify-center rounded-full bg-brand px-1 text-[10px] font-bold leading-none text-surface-base"
            >
              {unread > 9 ? '9+' : unread}
            </span>
          ) : null}
        </button>
      </PopoverTrigger>
      <PopoverContent align="end" className="w-80 border-line-subtle bg-surface-panel p-0 text-ink">
        <div className="flex items-center justify-between border-b border-line-subtle px-4 py-3">
          <h2 className="text-sm font-semibold">{tx('Notificaciones')}</h2>
          <button
            type="button"
            onClick={markAll}
            disabled={unread === 0}
            className={cn('rounded text-xs font-medium text-info hover:underline disabled:cursor-not-allowed disabled:text-ink-muted disabled:no-underline', FOCUS_RING)}
          >
            {tx('Marcar todo como leído')}
          </button>
        </div>
        <div className="max-h-96 overflow-y-auto">
          {status === 'error' ? (
            <div role="alert" className="space-y-2 px-4 py-6 text-center text-sm text-ink-muted">
              <p>{tx('No se pudieron cargar las notificaciones.')}</p>
              <button type="button" onClick={load} className={cn('rounded text-xs font-medium text-info hover:underline', FOCUS_RING)}>
                {tx('Reintentar')}
              </button>
            </div>
          ) : status === 'loading' ? (
            <p role="status" className="px-4 py-6 text-center text-sm text-ink-muted">{tx('Cargando')}</p>
          ) : rows.length === 0 ? (
            <p className="px-4 py-6 text-center text-sm text-ink-muted">{tx('No tienes notificaciones.')}</p>
          ) : (
            <ul aria-label={tx('Notificaciones')}>
              {rows.map((n) => (
                <li key={n.id} className="border-b border-line-subtle last:border-0">
                  <button
                    type="button"
                    onClick={() => openItem(n)}
                    className={cn('flex w-full items-start gap-3 px-4 py-3 text-left hover:bg-surface-card/60', FOCUS_RING)}
                  >
                    <span
                      aria-hidden="true"
                      className={cn('mt-1.5 h-2 w-2 shrink-0 rounded-full', n.readAt ? 'bg-transparent' : 'bg-brand')}
                    />
                    <span className="min-w-0 flex-1">
                      <span className={cn('block truncate text-sm', n.readAt ? 'text-ink-muted' : 'font-semibold text-ink')}>{n.title}</span>
                      {n.body ? <span className="mt-0.5 line-clamp-2 block text-xs text-ink-muted">{n.body}</span> : null}
                      <span className="mt-1 block text-[11px] text-ink-muted">
                        {n.readAt ? '' : <span className="sr-only">{tx('Sin leer')} · </span>}
                        {ageLabel(n.createdAt)}
                      </span>
                    </span>
                  </button>
                </li>
              ))}
            </ul>
          )}
        </div>
      </PopoverContent>
    </Popover>
  );
};

export default NotificationBell;
