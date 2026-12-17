import React, { useCallback, useEffect, useState } from 'react';
import { Link, useParams } from 'react-router-dom';
import { ArrowLeft, LifeBuoy } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx, dateLocale } from '@/i18n/tx';
import { supabase } from '@/lib/supabase';
import { getTicketsRepository, folioLabel } from '@/data/repositories/ticketsRepository';
import { readFileAsAttachment } from '@/lib/ticketFiles';
import PageHeader from '@/components/layout/PageHeader';
import BentoCard from '@/components/ui/BentoCard';
import EmptyState from '@/components/ui/EmptyState';
import StatusPill from '@/components/ui/StatusPill';
import PageState from '@/components/feedback/PageState';
import Skeleton from '@/components/feedback/Skeleton';
import OfflineBanner from '@/components/feedback/OfflineBanner';
import AttachmentList from '@/components/support/AttachmentList';
import AttachmentPicker from '@/components/support/AttachmentPicker';
import SupportProgress from '@/components/support/SupportProgress';
import TicketThread from '@/components/support/TicketThread';
import { BTN_PRIMARY, FOCUS_RING, INPUT } from '@/lib/classes';
import { cn } from '@/lib/utils';
import { STATUS_PILL, USER_STATUS_LABEL } from '@/pages/ti/ticketView';

const fmtDate = (iso) => (iso ? new Date(iso).toLocaleDateString(dateLocale(), { day: 'numeric', month: 'short', year: 'numeric' }) : '—');
const loadUrl = (id) => getTicketsRepository().getAttachmentUrl(id);

const Fact = ({ k, v }) => (
  <div>
    <dt className="text-xs font-semibold uppercase tracking-wider text-ink-muted">{tx(k)}</dt>
    <dd className="break-words text-sm text-ink">{v || '—'}</dd>
  </div>
);

/**
 * Detalle y seguimiento de un ticket para quien lo reportó (`/soporte/:id`): el reporte original, el progreso, el hilo de
 * comentarios públicos con las respuestas de TI y la caja para contestar o subir más evidencias.
 */
const SupportTicketPage = () => {
  useTranslation();
  const { id } = useParams();
  const [state, setState] = useState({ status: 'loading', ticket: null, error: '' });
  const [thread, setThread] = useState({ status: 'loading', comments: [], attachments: [] });
  const [meId, setMeId] = useState(null);
  const [draft, setDraft] = useState('');
  const [files, setFiles] = useState([]);
  const [replyError, setReplyError] = useState('');
  const [busy, setBusy] = useState(false);

  const loadThread = useCallback(() => {
    const repo = getTicketsRepository();
    Promise.all([repo.listComments(id), repo.listAttachments(id)])
      .then(([comments, attachments]) => setThread({ status: 'ready', comments, attachments }))
      .catch(() => setThread((t) => ({ ...t, status: 'error' })));
  }, [id]);

  const loadTicket = useCallback(() => {
    let cancelled = false;
    setState((s) => ({ ...s, status: 'loading', error: '' }));
    getTicketsRepository()
      .getTicket(id)
      .then((ticket) => {
        if (cancelled) return;
        setState({ status: ticket ? 'ready' : 'missing', ticket, error: '' });
        if (ticket) loadThread();
      })
      .catch((e) => !cancelled && setState((s) => ({ ...s, status: 'error', error: e?.message || '' })));
    return () => {
      cancelled = true;
    };
  }, [id, loadThread]);
  useEffect(() => loadTicket(), [loadTicket]);

  useEffect(() => {
    let cancelled = false;
    supabase.auth.getUser().then(({ data }) => !cancelled && setMeId(data?.user?.id ?? null)).catch(() => {});
    return () => {
      cancelled = true;
    };
  }, []);

  const { ticket } = state;
  const closed = ticket?.status === 'cerrado';
  const waiting = ticket?.status === 'esperando_usuario';

  const send = async (e) => {
    e.preventDefault();
    if (busy) return;
    if (!draft.trim()) return setReplyError(tx('Escribe tu respuesta antes de enviar.'));
    setReplyError('');
    setBusy(true);
    try {
      const attachments = await Promise.all(files.map(readFileAsAttachment));
      await getTicketsRepository().addComment(ticket.id, draft, { attachments });
      setDraft('');
      setFiles([]);
      // La base pasa el ticket a «En revisión» al responder: se vuelve a leer para ver el estado real
      loadTicket();
    } catch (err) {
      setReplyError(err?.message || tx('No se pudo enviar tu respuesta.'));
    } finally {
      setBusy(false);
    }
  };

  if (state.status === 'missing') {
    return (
      <div className="flex flex-col items-center gap-4 p-8">
        <EmptyState>{tx('No encontramos este ticket.')}</EmptyState>
        <Link to="/soporte" className={cn('text-sm text-info hover:underline', FOCUS_RING)}>
          {tx('Volver al Portal de soporte')}
        </Link>
      </div>
    );
  }

  const labelFor = (c) => (c.authorId === meId ? tx('Tú') : c.authorId === ticket?.reporterId ? tx('Reportante') : tx('Soporte de TI'));

  return (
    <PageState status={state.status === 'ready' ? 'ready' : state.status} error={state.error} onRetry={loadTicket} skeleton={<Skeleton lines={8} className="p-8" />}>
      {ticket ? (
        <div className="flex flex-col gap-5 p-4 sm:p-6 lg:p-8">
          <OfflineBanner />
          <Link to="/soporte" className={cn('inline-flex items-center gap-1.5 text-sm text-ink-muted hover:text-ink', FOCUS_RING)}>
            <ArrowLeft size={14} aria-hidden="true" />
            {tx('Volver al Portal de soporte')}
          </Link>
          <PageHeader
            overline={folioLabel(ticket.folio)}
            icon={<LifeBuoy />}
            title={ticket.title}
            subtitle={tx('Reportado el {{fecha}}', { fecha: fmtDate(ticket.createdAt) })}
            actions={<StatusPill status={STATUS_PILL[ticket.status] ?? 'pending'} label={tx(USER_STATUS_LABEL[ticket.status] ?? ticket.status)} />}
          />

          <BentoCard flat className="p-5">
            <SupportProgress status={ticket.status} />
          </BentoCard>

          {waiting ? (
            <p role="status" className="rounded-lg border border-status-alert/40 bg-status-alert/10 px-4 py-2.5 text-sm text-ink">
              {tx('TI necesita más información: responde abajo para que sigan con tu ticket.')}
            </p>
          ) : null}

          <div className="flex max-w-4xl flex-col gap-5">
            <BentoCard flat className="flex flex-col gap-4 p-5">
              <h2 className="text-sm font-semibold text-ink">{tx('Tu reporte')}</h2>
              <AttachmentList attachments={thread.attachments.filter((a) => !a.commentId)} loadUrl={loadUrl} />
              <p className="whitespace-pre-wrap text-sm text-ink">{ticket.description || '—'}</p>
              <dl className="grid gap-3 sm:grid-cols-2">
                <Fact k="Parte del sistema" v={ticket.module} />
                <Fact k="Folio" v={folioLabel(ticket.folio)} />
              </dl>
              {ticket.resolvedAt ? <p className="text-sm text-status-done">{tx('Resuelto el {{fecha}}', { fecha: fmtDate(ticket.resolvedAt) })}</p> : null}
            </BentoCard>

            <BentoCard flat className="flex flex-col gap-3 p-5">
              <h2 className="text-sm font-semibold text-ink">{tx('Seguimiento')}</h2>
              {thread.status === 'error' ? (
                <p role="alert" className="text-sm text-error-text">
                  {tx('No se pudieron cargar los comentarios.')}
                </p>
              ) : (
                <TicketThread
                  comments={thread.comments}
                  attachments={thread.attachments}
                  labelFor={labelFor}
                  isMine={(c) => c.authorId === meId}
                  loadUrl={loadUrl}
                  emptyText="Aún no hay respuestas. TI te escribirá aquí."
                />
              )}

              {closed ? (
                <p className="rounded-lg border border-line-subtle bg-surface-card px-4 py-3 text-sm text-ink-muted">
                  {tx('Este ticket está cerrado. Si el problema continúa, reporta uno nuevo.')}
                </p>
              ) : (
                <form onSubmit={send} className="mt-2 flex flex-col gap-3 border-t border-line-subtle pt-4">
                  <label htmlFor="support-reply" className="text-sm font-medium text-ink">
                    {waiting ? tx('Tu respuesta') : tx('Agregar un comentario o más evidencias')}
                  </label>
                  <textarea
                    id="support-reply"
                    rows={4}
                    value={draft}
                    onChange={(e) => {
                      setDraft(e.target.value);
                      if (replyError) setReplyError('');
                    }}
                    aria-invalid={replyError ? 'true' : undefined}
                    className={cn(INPUT, 'h-auto min-h-[6rem] py-2')}
                  />
                  <AttachmentPicker files={files} onChange={setFiles} disabled={busy} id="support-reply-files" />
                  {replyError ? (
                    <p role="alert" className="text-sm text-error-text">
                      {replyError}
                    </p>
                  ) : null}
                  <div>
                    <button type="submit" disabled={busy} className={BTN_PRIMARY}>
                      {busy ? tx('Enviando…') : tx('Enviar respuesta')}
                    </button>
                  </div>
                </form>
              )}
            </BentoCard>
          </div>
        </div>
      ) : null}
    </PageState>
  );
};

export default SupportTicketPage;
