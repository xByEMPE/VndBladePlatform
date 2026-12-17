import React, { useCallback, useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { LifeBuoy, Plus } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx, dateLocale } from '@/i18n/tx';
import { supabase } from '@/lib/supabase';
import { getTicketsRepository, folioLabel } from '@/data/repositories/ticketsRepository';
import ListTemplate from '@/components/templates/ListTemplate';
import FilterBar from '@/components/ui/FilterBar';
import BentoCard from '@/components/ui/BentoCard';
import EmptyState from '@/components/ui/EmptyState';
import Pagination from '@/components/ui/Pagination';
import StatusPill from '@/components/ui/StatusPill';
import PageState from '@/components/feedback/PageState';
import Skeleton from '@/components/feedback/Skeleton';
import OfflineBanner from '@/components/feedback/OfflineBanner';
import { TH } from '@/pages/admin/adminStyles';
import { BTN_PRIMARY, FOCUS_RING } from '@/lib/classes';
import { cn } from '@/lib/utils';
import { LinkRow, LinkRowHead } from '@/components/ui/LinkRow';
import { STATUS_PILL, USER_STATUS_LABEL } from '@/pages/ti/ticketView';

const GROUPS = [
  ['todos', 'Todos'],
  ['abiertos', 'En curso'],
  ['esperando', 'Esperando tu respuesta'],
  ['resueltos', 'Resueltos'],
];
const COLUMNS = ['Folio', 'Asunto', 'Parte del sistema', 'Estado', 'Fecha'];

const fmtDate = (iso) => (iso ? new Date(iso).toLocaleDateString(dateLocale(), { day: 'numeric', month: 'short', year: 'numeric' }) : '—');

/**
 * Portal de soporte (`/soporte`): «Mis tickets» con folio, fecha y estado, y el botón para reportar un problema. Muestra los
 * reportes del usuario (abiertos y cerrados); quien reporta no ve los de otras personas.
 */
const SupportPortalPage = () => {
  useTranslation();
  const [userId, setUserId] = useState(undefined); // undefined = consultando
  const [group, setGroup] = useState('todos');
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(10);
  const [awaiting, setAwaiting] = useState(0);
  const [nonce, setNonce] = useState(0);
  const [state, setState] = useState({ status: 'loading', rows: [], total: 0, error: '' });

  useEffect(() => {
    let cancelled = false;
    supabase.auth
      .getUser()
      .then(({ data }) => !cancelled && setUserId(data?.user?.id ?? null))
      .catch(() => !cancelled && setUserId(null));
    return () => {
      cancelled = true;
    };
  }, []);

  useEffect(() => {
    if (!userId) return undefined;
    let cancelled = false;
    setState((s) => ({ ...s, status: 'loading', error: '' }));
    const repo = getTicketsRepository();
    repo
      .listMyTickets({ userId, group, page, pageSize })
      .then(({ rows, total }) => !cancelled && setState({ status: 'ready', rows, total, error: '' }))
      .catch((e) => !cancelled && setState((s) => ({ ...s, status: 'error', error: e?.message || '' })));
    repo
      .countAwaitingMine(userId)
      .then((n) => !cancelled && setAwaiting(n))
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [userId, group, page, pageSize, nonce]);

  const reload = useCallback(() => setNonce((n) => n + 1), []);
  const { rows, total, error } = state;
  const totalPages = Math.max(1, Math.ceil(total / pageSize));
  const loading = userId === undefined || (state.status === 'loading' && rows.length === 0);
  const view = loading ? 'loading' : state.status === 'error' ? 'error' : rows.length === 0 ? 'empty' : 'ready';
  const from = total === 0 ? 0 : (page - 1) * pageSize + 1;
  const to = Math.min(page * pageSize, total);

  return (
    <ListTemplate
      header={{
        overline: tx('Soporte'),
        icon: <LifeBuoy />,
        title: tx('Portal de soporte'),
        subtitle: tx('Reporta un problema y da seguimiento a tus tickets.'),
        actions: (
          <Link to="/soporte/nuevo" className={BTN_PRIMARY}>
            <Plus size={16} aria-hidden="true" />
            {tx('Reportar un problema')}
          </Link>
        ),
      }}
      banner={
        <>
          <OfflineBanner />
          {awaiting > 0 ? (
            <p role="status" className="rounded-lg border border-status-alert/40 bg-status-alert/10 px-4 py-2.5 text-sm text-ink">
              {awaiting === 1 ? tx('Tienes 1 ticket esperando tu respuesta.') : tx('Tienes {{n}} tickets esperando tu respuesta.', { n: awaiting })}{' '}
              <button
                type="button"
                onClick={() => {
                  setGroup('esperando');
                  setPage(1);
                }}
                className={cn('font-semibold text-info underline-offset-2 hover:underline', FOCUS_RING)}
              >
                {tx('Verlos')}
              </button>
            </p>
          ) : null}
        </>
      }
      filters={
        <FilterBar
          segments={[
            {
              label: tx('Mis tickets'),
              value: group,
              onChange: (v) => {
                setGroup(v);
                setPage(1);
              },
              options: GROUPS.map(([value, label]) => ({ value, label: tx(label) })),
            },
          ]}
        />
      }
    >
      <BentoCard flat className="overflow-hidden p-0">
        <PageState
          status={view}
          error={error}
          onRetry={reload}
          keepPrevious
          skeleton={<Skeleton lines={5} className="p-5" />}
          empty={
            <div className="flex flex-col items-center gap-3 px-4 py-10 text-center">
              <EmptyState>{tx(group === 'todos' ? 'Aún no has reportado ningún problema.' : 'Ningún ticket en este grupo.')}</EmptyState>
              {group === 'todos' ? (
                <Link to="/soporte/nuevo" className={BTN_PRIMARY}>
                  {tx('Reportar un problema')}
                </Link>
              ) : null}
            </div>
          }
        >
          <div className="overflow-x-auto">
            <table className="min-w-full">
              <caption className="sr-only">{tx('Mis tickets')}</caption>
              <thead>
                <tr className="border-b border-line-subtle">
                  {COLUMNS.map((c) => (
                    <th key={c} scope="col" className={TH}>
                      {tx(c)}
                    </th>
                  ))}
                  <LinkRowHead />
                </tr>
              </thead>
              <tbody>
                {rows.map((t) => (
                  <LinkRow key={t.id} to={`/soporte/${t.id}`}>
                    <td className="whitespace-nowrap px-4 py-3 font-mono text-xs text-ink-muted">{folioLabel(t.folio)}</td>
                    <td className="min-w-[16rem] px-4 py-3">
                      <Link to={`/soporte/${t.id}`} className={cn('text-sm font-medium text-ink group-hover:text-info', FOCUS_RING)}>
                        {t.title}
                      </Link>
                    </td>
                    <td className="px-4 py-3 text-sm text-ink">{t.module ?? '—'}</td>
                    <td className="px-4 py-3">
                      <StatusPill status={STATUS_PILL[t.status] ?? 'pending'} label={tx(USER_STATUS_LABEL[t.status] ?? t.status)} />
                    </td>
                    <td className="whitespace-nowrap px-4 py-3 text-sm text-ink-muted">{fmtDate(t.createdAt)}</td>
                  </LinkRow>
                ))}
              </tbody>
            </table>
          </div>
          {total > 0 ? (
            <Pagination
              rangeText={tx('{{from}}–{{to}} de {{total}}', { from, to, total })}
              perPageLabel={tx('Por página')}
              pageSize={pageSize}
              pageSizes={[10, 25, 50]}
              onPageSizeChange={(n) => {
                setPageSize(n);
                setPage(1);
              }}
              page={page}
              totalPages={totalPages}
              onPageChange={(p) => setPage(Math.min(Math.max(1, p), totalPages))}
              pageText={tx('{{page}} / {{pages}}', { page, pages: totalPages })}
              prevLabel={tx('Página anterior')}
              nextLabel={tx('Página siguiente')}
            />
          ) : null}
        </PageState>
      </BentoCard>
    </ListTemplate>
  );
};

export default SupportPortalPage;
