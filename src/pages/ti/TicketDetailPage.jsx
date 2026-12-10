import React, { useCallback, useEffect, useState } from 'react';
import { Link, useParams } from 'react-router-dom';
import { ArrowLeft, Ticket } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx, dateLocale } from '@/i18n/tx';
import { supabase } from '@/lib/supabase';
import { getTicketsRepository } from '@/data/repositories/ticketsRepository';
import { ROLE_LABELS } from '@/lib/permissions/catalog';
import PageHeader from '@/components/layout/PageHeader';
import BentoCard from '@/components/ui/BentoCard';
import EmptyState from '@/components/ui/EmptyState';
import StatusPill from '@/components/ui/StatusPill';
import PageState from '@/components/feedback/PageState';
import Skeleton from '@/components/feedback/Skeleton';
import OfflineBanner from '@/components/feedback/OfflineBanner';
import { BTN_INFO, BTN_PRIMARY, FOCUS_RING, INPUT } from '@/lib/classes';
import { cn } from '@/lib/utils';
import { SEVERITIES, SEVERITY_LABEL, SEVERITY_PILL, STATUSES, STATUS_LABEL, STATUS_PILL } from './ticketView';

const fmtDate = (iso) => (iso ? new Date(iso).toLocaleDateString(dateLocale(), { day: 'numeric', month: 'short', year: 'numeric' }) : '—');

const BackLink = () => (
  <Link to="/ti/tickets" className={cn('inline-flex items-center gap-1.5 text-sm text-ink-muted hover:text-ink', FOCUS_RING)}>
    <ArrowLeft size={14} aria-hidden="true" />
    {tx('Volver a Tickets')}
  </Link>
);

const Fact = ({ k, v }) => (
  <div>
    <dt className="text-xs font-semibold uppercase tracking-wider text-ink-muted">{tx(k)}</dt>
    <dd className="break-words text-sm text-ink">{v || '—'}</dd>
  </div>
);

/** Detalle de un ticket (`/ti/tickets/:id`): contexto, conversación y controles de TI (estado, severidad, asignación). */
const TicketDetailPage = () => {
  useTranslation();
  const { id } = useParams();
  const [state, setState] = useState({ status: 'loading', ticket: null, error: '' });
  const [comments, setComments] = useState({ status: 'loading', rows: [] });
  const [meId, setMeId] = useState(null);
  const [assignees, setAssignees] = useState([]);
  const [draft, setDraft] = useState('');
  const [draftError, setDraftError] = useState('');
  const [actionError, setActionError] = useState('');
  const [busy, setBusy] = useState(false);

  const loadComments = useCallback(() => {
    getTicketsRepository()
      .listComments(id)
      .then((rows) => setComments({ status: 'ready', rows }))
      .catch(() => setComments((c) => ({ ...c, status: 'error' })));
  }, [id]);

  const load = useCallback(() => {
    let cancelled = false;
    setState((s) => ({ ...s, status: 'loading', error: '' }));
    getTicketsRepository()
      .getTicket(id)
      .then((ticket) => {
        if (cancelled) return;
        setState({ status: ticket ? 'ready' : 'missing', ticket, error: '' });
        if (ticket) loadComments();
      })
      .catch((e) => !cancelled && setState((s) => ({ ...s, status: 'error', error: e?.message || '' })));
    return () => {
      cancelled = true;
    };
  }, [id, loadComments]);
  useEffect(() => load(), [load]);

  useEffect(() => {
    let cancelled = false;
    supabase.auth.getUser().then(({ data }) => !cancelled && setMeId(data?.user?.id ?? null)).catch(() => {});
    return () => {
      cancelled = true;
    };
  }, []);

  // Todos los devs activos aparecen para poder asignarles el ticket (si la lista no carga, queda solo «Asignármelo»)
  useEffect(() => {
    let cancelled = false;
    getTicketsRepository()
      .listAssignees()
      .then((rows) => !cancelled && setAssignees(rows))
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, []);

  const { ticket } = state;

  const update = async (patch) => {
    setBusy(true);
    setActionError('');
    try {
      const updated = await getTicketsRepository().updateTicket(ticket.id, patch);
      setState((s) => ({ ...s, ticket: updated }));
    } catch (e) {
      setActionError(e?.message || tx('No se pudo actualizar el ticket.'));
    } finally {
      setBusy(false);
    }
  };

  const sendComment = async () => {
    const text = draft.trim();
    if (!text) {
      setDraftError(tx('Escribe un comentario antes de enviar.'));
      return;
    }
    setBusy(true);
    try {
      await getTicketsRepository().addComment(ticket.id, text);
      setDraft('');
      setDraftError('');
      loadComments();
    } catch (e) {
      setDraftError(e?.message || tx('No se pudo enviar el comentario.'));
    } finally {
      setBusy(false);
    }
  };

  if (state.status === 'missing') {
    return (
      <div className="flex flex-col items-center gap-4 p-8">
        <EmptyState>{tx('No encontramos este ticket.')}</EmptyState>
        <BackLink />
      </div>
    );
  }

  const mine = ticket && meId && ticket.assignedTo === meId;
  const roleText = ticket?.reporterRole ? tx(ROLE_LABELS[ticket.reporterRole] ?? ticket.reporterRole) : null;

  return (
    <PageState
      status={state.status === 'ready' ? 'ready' : state.status}
      error={state.error}
      onRetry={load}
      skeleton={<Skeleton lines={8} className="p-8" />}
    >
      {ticket ? (
        <div className="flex flex-col gap-5 p-4 sm:p-6 lg:p-8">
          <OfflineBanner />
          <BackLink />
          <PageHeader
            overline={tx('Ticket')}
            icon={<Ticket />}
            title={ticket.title}
            subtitle={tx('Creado el {{fecha}}', { fecha: fmtDate(ticket.createdAt) })}
            actions={
              <>
                <StatusPill status={SEVERITY_PILL[ticket.severity] ?? 'pending'} label={tx(SEVERITY_LABEL[ticket.severity] ?? ticket.severity)} />
                <StatusPill status={STATUS_PILL[ticket.status] ?? 'pending'} label={tx(STATUS_LABEL[ticket.status] ?? ticket.status)} />
              </>
            }
          />
          <div className="grid gap-6 lg:grid-cols-[minmax(0,1fr)_320px]">
            <div className="flex min-w-0 flex-col gap-5">
              <BentoCard flat className="flex flex-col gap-4 p-5">
                <p className="whitespace-pre-wrap text-sm text-ink">{ticket.description || '—'}</p>
                <dl className="grid gap-3 sm:grid-cols-2">
                  <Fact k="Pantalla" v={ticket.route} />
                  <Fact k="Módulo" v={ticket.module} />
                  <Fact k="Reportó" v={ticket.reporterEmail} />
                  <Fact k="Rol al reportar" v={roleText} />
                </dl>
                {ticket.resolvedAt ? (
                  <p className="text-sm text-status-done">{tx('Resuelto el {{fecha}}', { fecha: fmtDate(ticket.resolvedAt) })}</p>
                ) : null}
              </BentoCard>

              <BentoCard flat className="flex flex-col gap-3 p-5">
                <h2 className="text-sm font-semibold text-ink">{tx('Conversación')}</h2>
                {comments.status === 'error' ? (
                  <p className="text-sm text-error-text">{tx('No se pudieron cargar los comentarios.')}</p>
                ) : comments.rows.length === 0 && comments.status === 'ready' ? (
                  <p className="text-sm text-ink-muted">{tx('Aún no hay comentarios.')}</p>
                ) : (
                  <ul aria-label={tx('Comentarios')} className="flex flex-col gap-3">
                    {comments.rows.map((c) => (
                      <li key={c.id} className="rounded-lg border border-line-subtle bg-surface-card p-3">
                        <p className="text-xs text-ink-muted">
                          <span className="font-semibold text-ink">{c.authorName}</span> · {fmtDate(c.createdAt)}
                        </p>
                        <p className="mt-1 whitespace-pre-wrap text-sm text-ink">{c.body}</p>
                      </li>
                    ))}
                  </ul>
                )}
                <label htmlFor="ticket-comment" className="sr-only">
                  {tx('Escribe un comentario')}
                </label>
                <textarea
                  id="ticket-comment"
                  rows={3}
                  value={draft}
                  onChange={(e) => {
                    setDraft(e.target.value);
                    if (draftError) setDraftError('');
                  }}
                  aria-invalid={draftError ? 'true' : undefined}
                  placeholder={tx('Escribe un comentario')}
                  className={cn('w-full rounded-md border border-line-subtle bg-surface-card px-3 py-2 text-sm text-ink', FOCUS_RING)}
                />
                {draftError ? (
                  <p role="alert" className="text-sm text-error-text">
                    {draftError}
                  </p>
                ) : null}
                <div>
                  <button type="button" onClick={sendComment} disabled={busy} className={BTN_PRIMARY}>
                    {tx('Comentar')}
                  </button>
                </div>
              </BentoCard>
            </div>

            <aside className="flex min-w-0 flex-col gap-4">
              <BentoCard flat className="flex flex-col gap-4 p-4">
                <h2 className="text-xs font-bold uppercase tracking-wider text-ink-muted">{tx('Atención')}</h2>
                <div className="flex flex-col gap-1.5">
                  <label htmlFor="ticket-status" className="text-sm font-medium text-ink">
                    {tx('Estado')}
                  </label>
                  <select id="ticket-status" value={ticket.status} disabled={busy} onChange={(e) => update({ status: e.target.value })} className={INPUT}>
                    {STATUSES.map((s) => (
                      <option key={s} value={s}>
                        {tx(STATUS_LABEL[s])}
                      </option>
                    ))}
                  </select>
                </div>
                <div className="flex flex-col gap-1.5">
                  <label htmlFor="ticket-severity" className="text-sm font-medium text-ink">
                    {tx('Severidad')}
                  </label>
                  <select id="ticket-severity" value={ticket.severity} disabled={busy} onChange={(e) => update({ severity: e.target.value })} className={INPUT}>
                    {SEVERITIES.map((s) => (
                      <option key={s} value={s}>
                        {tx(SEVERITY_LABEL[s])}
                      </option>
                    ))}
                  </select>
                </div>
                <div className="flex flex-col gap-1.5">
                  <label htmlFor="ticket-assignee" className="text-sm font-medium text-ink">
                    {tx('Asignado a')}
                  </label>
                  <select
                    id="ticket-assignee"
                    value={ticket.assignedTo ?? ''}
                    disabled={busy}
                    onChange={(e) => update({ assigned_to: e.target.value || null })}
                    className={INPUT}
                  >
                    <option value="">{tx('Sin asignar')}</option>
                    {assignees.map((a) => (
                      <option key={a.id} value={a.id}>
                        {a.id === meId ? `${a.name} (${tx('tú')})` : a.name}
                      </option>
                    ))}
                    {/* quien lo atiende ya no es dev activo (o no se pudo leer la lista): se conserva visible */}
                    {ticket.assignedTo && !assignees.some((a) => a.id === ticket.assignedTo) ? (
                      <option value={ticket.assignedTo}>{mine ? tx('Asignado a ti') : tx('Asignado a otra persona')}</option>
                    ) : null}
                  </select>
                  {!mine ? (
                    <button type="button" disabled={busy || !meId} onClick={() => update({ assigned_to: meId })} className={BTN_INFO}>
                      {tx('Asignármelo')}
                    </button>
                  ) : null}
                </div>
                {actionError ? (
                  <p role="alert" className="rounded-lg border border-error-border bg-error-bg px-3 py-2 text-sm text-error-text">
                    {actionError}
                  </p>
                ) : null}
              </BentoCard>
            </aside>
          </div>
        </div>
      ) : null}
    </PageState>
  );
};

export default TicketDetailPage;
