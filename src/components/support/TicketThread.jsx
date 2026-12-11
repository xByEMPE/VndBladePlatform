import React from 'react';
import { useTranslation } from 'react-i18next';
import { tx, dateLocale } from '@/i18n/tx';
import { cn } from '@/lib/utils';
import AttachmentList from './AttachmentList';

const fmt = (iso) =>
  iso ? new Date(iso).toLocaleString(dateLocale(), { day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' }) : '—';

/**
 * Hilo de comentarios de un ticket con los archivos de cada uno. Lo usan el reportante (solo ve los públicos: la base no le
 * entrega las notas internas) y TI (las notas internas salen marcadas).
 * @param {{
 *   comments: Array<{ id: string, body: string, isInternal?: boolean, createdAt: string }>,
 *   attachments: Array<{ id: string, commentId: string|null }>,
 *   labelFor: (comment: object) => string,
 *   isMine?: (comment: object) => boolean,
 *   loadUrl: (id: string) => Promise<string>,
 *   emptyText?: string
 * }} props
 */
const TicketThread = ({ comments, attachments, labelFor, isMine = () => false, loadUrl, emptyText = 'Aún no hay comentarios.' }) => {
  useTranslation(); // re-renderiza al cambiar de idioma
  if (comments.length === 0) return <p className="text-sm text-ink-muted">{tx(emptyText)}</p>;
  return (
    <ul aria-label={tx('Comentarios')} className="flex flex-col gap-3">
      {comments.map((c) => (
        <li
          key={c.id}
          className={cn(
            'rounded-lg border p-3',
            c.isInternal ? 'border-status-alert/40 bg-status-alert/5' : isMine(c) ? 'border-info/30 bg-info/5' : 'border-line-subtle bg-surface-card',
          )}
        >
          <p className="flex flex-wrap items-center gap-2 text-xs text-ink-muted">
            <span className="font-semibold text-ink">{labelFor(c)}</span>
            <span>· {fmt(c.createdAt)}</span>
            {c.isInternal ? (
              <span className="rounded-full border border-status-alert/40 px-2 py-0.5 text-[10px] font-bold uppercase tracking-wider text-status-alert">
                {tx('Nota interna')}
              </span>
            ) : null}
          </p>
          <p className="mt-1 whitespace-pre-wrap text-sm text-ink">{c.body}</p>
          <div className="mt-2 empty:hidden">
            <AttachmentList attachments={attachments.filter((a) => a.commentId === c.id)} loadUrl={loadUrl} />
          </div>
        </li>
      ))}
    </ul>
  );
};

export default TicketThread;
