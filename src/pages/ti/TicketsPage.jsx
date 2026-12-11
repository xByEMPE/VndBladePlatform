import React, { useCallback, useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { Ticket } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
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
import { FOCUS_RING } from '@/lib/classes';
import { ageLabel } from '@/lib/timeAgo';
import { cn } from '@/lib/utils';
import { LinkRow, LinkRowHead } from '@/components/ui/LinkRow';
import { SEVERITY_LABEL, SEVERITY_PILL, STATUSES, STATUS_LABEL, STATUS_PILL } from './ticketView';

const DEBOUNCE_MS = 300;
const COLUMNS = ['Folio', 'Severidad', 'Asunto', 'Parte del sistema', 'Reportó', 'Estado', 'Creado'];

/** Bandeja de tickets de TI (`/ti/tickets`): filtro por estado, búsqueda y paginación, con datos reales. */
const TicketsPage = () => {
  useTranslation();
  const [state, setState] = useState({ status: 'loading', rows: [], total: 0, error: '' });
  const [nonce, setNonce] = useState(0);
  const [status, setStatus] = useState('todos');
  const [searchInput, setSearchInput] = useState('');
  const [search, setSearch] = useState('');
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(25);

  useEffect(() => {
    const id = setTimeout(() => {
      setSearch(searchInput.trim());
      setPage(1);
    }, DEBOUNCE_MS);
    return () => clearTimeout(id);
  }, [searchInput]);

  useEffect(() => {
    let cancelled = false;
    setState((s) => ({ ...s, status: 'loading', error: '' }));
    getTicketsRepository()
      .listTickets({ status, search: search || undefined, page, pageSize })
      .then(({ rows, total }) => !cancelled && setState({ status: 'ready', rows, total, error: '' }))
      .catch((e) => !cancelled && setState((s) => ({ ...s, status: 'error', error: e?.message || '' })));
    return () => {
      cancelled = true;
    };
  }, [status, search, page, pageSize, nonce]);

  const reload = useCallback(() => setNonce((n) => n + 1), []);
  const { rows, total, error } = state;
  const totalPages = Math.max(1, Math.ceil(total / pageSize));
  const view = state.status === 'loading' && rows.length === 0 ? 'loading' : state.status === 'error' ? 'error' : rows.length === 0 ? 'empty' : 'ready';
  const filtered = status !== 'todos' || Boolean(search);
  const from = total === 0 ? 0 : (page - 1) * pageSize + 1;
  const to = Math.min(page * pageSize, total);

  return (
    <ListTemplate
      header={{ overline: tx('TI'), icon: <Ticket />, title: tx('Tickets'), subtitle: total === 1 ? tx('1 ticket') : total ? tx('{{n}} tickets', { n: total }) : undefined }}
      banner={<OfflineBanner />}
      filters={
        <FilterBar
          search={{ value: searchInput, onChange: setSearchInput, label: tx('Buscar ticket'), placeholder: tx('Buscar por título o correo') }}
          segments={[
            {
              label: tx('Estado'),
              value: status,
              onChange: (v) => {
                setStatus(v);
                setPage(1);
              },
              options: [{ value: 'todos', label: tx('Todos') }, ...STATUSES.map((s) => ({ value: s, label: tx(STATUS_LABEL[s]) }))],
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
          skeleton={<Skeleton lines={6} className="p-5" />}
          empty={<EmptyState>{tx(filtered ? 'Ningún ticket coincide con los filtros.' : 'Aún no hay tickets.')}</EmptyState>}
        >
          <div className="overflow-x-auto">
            <table className="min-w-full">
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
                  <LinkRow key={t.id} to={`/ti/tickets/${t.id}`}>
                    <td className="whitespace-nowrap px-4 py-3 font-mono text-xs text-ink-muted">{folioLabel(t.folio)}</td>
                    <td className="px-4 py-3">
                      <StatusPill status={SEVERITY_PILL[t.severity] ?? 'pending'} label={tx(SEVERITY_LABEL[t.severity] ?? t.severity)} />
                    </td>
                    <td className="min-w-[16rem] px-4 py-3">
                      <Link to={`/ti/tickets/${t.id}`} className={cn('text-sm font-medium text-ink group-hover:text-info', FOCUS_RING)}>
                        {t.title}
                      </Link>
                    </td>
                    <td className="px-4 py-3 text-sm text-ink">{t.module ?? '—'}</td>
                    <td className="px-4 py-3 text-sm text-ink">{t.reporterEmail ?? '—'}</td>
                    <td className="px-4 py-3">
                      <StatusPill status={STATUS_PILL[t.status] ?? 'pending'} label={tx(STATUS_LABEL[t.status] ?? t.status)} />
                    </td>
                    <td className="whitespace-nowrap px-4 py-3 text-sm text-ink-muted" title={t.createdAt}>
                      {ageLabel(t.createdAt)}
                    </td>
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
              pageSizes={[25, 50, 100]}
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

export default TicketsPage;
