import React, { useEffect, useId } from 'react';
import { Link } from 'react-router-dom';
import { ChevronDown } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import BentoCard from '@/components/ui/BentoCard';
import EmptyState from '@/components/ui/EmptyState';
import Pagination from '@/components/ui/Pagination';
import Pill from '@/components/ui/Pill';
import StatusPill from '@/components/ui/StatusPill';
import ServiceLineBadge from '@/components/ui/ServiceLineBadge';
import AvatarStack from '@/components/ui/AvatarStack';
import Skeleton from '@/components/feedback/Skeleton';
import PageState from '@/components/feedback/PageState';
import { TH } from '@/pages/admin/adminStyles';
import { FOCUS_RING } from '@/lib/classes';
import { cn } from '@/lib/utils';
import { useProjectList } from './useProjectList';
import { noteFor } from './projectView';

const EMPTY_TEXT = Object.freeze({
  activos: 'No hay proyectos activos.',
  planeados: 'No hay proyectos planeados.',
  concluidos: 'No hay proyectos concluidos.',
});
const TITLE = Object.freeze({ activos: 'Activos', planeados: 'Planeados', concluidos: 'Concluidos' });

const ProjectRow = ({ row }) => {
  const note = noteFor(row);
  return (
    <tr className="border-b border-line-subtle last:border-0 hover:bg-surface-card/50">
      <td className="whitespace-nowrap px-4 py-3 text-xs">
        <span className="font-mono font-semibold text-ink">{row.code}</span>
        {row.isLegacy ? (
          <Pill bordered className="ml-2 border-line-medium text-ink-muted">
            {tx('LEGADO')}
          </Pill>
        ) : null}
      </td>
      <td className="min-w-[14rem] px-4 py-3">
        <Link to={`/operaciones/proyectos/${row.id}`} className={cn('text-sm font-medium text-ink hover:text-info', FOCUS_RING)}>
          {row.name}
        </Link>
        <p className="text-xs text-ink-muted">
          {row.parkName}
          {row.wtg != null ? ` · ${row.wtg} WTG` : ''}
        </p>
      </td>
      <td className="px-4 py-3 text-sm text-ink">{row.clientName}</td>
      <td className="px-4 py-3">
        <ServiceLineBadge line={row.line} short />
      </td>
      <td className="px-4 py-3">
        <StatusPill status={row.lifecycle.pill} label={tx(row.lifecycle.label)} />
        {note ? <p className="mt-1 text-xs text-ink-muted">{note}</p> : null}
      </td>
      <td className="px-4 py-3">
        <AvatarStack people={row.technicians} />
      </td>
      <td className="whitespace-nowrap px-4 py-3 text-sm text-ink-muted" title={tx('Sin datos todavía')}>
        —
      </td>
    </tr>
  );
};

/**
 * Grupo colapsable de la lista de Proyectos (Activos | Planeados | Concluidos) con sus 5 estados. Cada grupo
 * consulta por su cuenta; Concluidos se pagina.
 * @param {{
 *   group: 'activos'|'planeados'|'concluidos', line?: string, search?: string, ownerEmail?: string, enabled?: boolean,
 *   collapsed: boolean, onToggle: () => void, own?: boolean,
 *   page?: number, pageSize?: number, onPage?: (p: number) => void, onPageSize?: (n: number) => void
 * }} props
 */
const ProjectGroup = ({ group, line, search, ownerEmail, enabled = true, collapsed, onToggle, own = false, page = 1, pageSize = 100, onPage, onPageSize }) => {
  useTranslation();
  const headingId = useId();
  const paged = group === 'concluidos';
  const { status, rows, total, error, reload } = useProjectList(
    { group, line, search: search || undefined, ownerEmail, page: paged ? page : 1, pageSize },
    enabled,
  );
  const totalPages = Math.max(1, Math.ceil(total / pageSize));

  // Página fuera de rango (p. ej. tras filtrar): vuelve a la última que existe.
  useEffect(() => {
    if (paged && status === 'ready' && total > 0 && page > totalPages) onPage?.(totalPages);
  }, [paged, status, total, page, totalPages, onPage]);

  const from = total === 0 ? 0 : (page - 1) * pageSize + 1;
  const to = Math.min(page * pageSize, total);
  const state = status === 'loading' && rows.length === 0 ? 'loading' : status === 'error' ? 'error' : rows.length === 0 ? 'empty' : 'ready';
  const emptyText = own ? 'No tienes proyectos asignados en este grupo.' : search ? 'Ningún proyecto coincide con la búsqueda.' : EMPTY_TEXT[group];

  return (
    <section aria-labelledby={headingId}>
      <h2 id={headingId} className="mb-2">
        <button
          type="button"
          onClick={onToggle}
          aria-expanded={!collapsed}
          className={cn('flex items-center gap-2 rounded-md px-1 py-1 text-sm font-semibold uppercase tracking-wider text-ink', FOCUS_RING)}
        >
          <ChevronDown size={16} aria-hidden="true" className={cn('transition-transform', collapsed && '-rotate-90')} />
          {tx(TITLE[group])}
          <span className="rounded-full bg-line-subtle px-2 text-xs font-bold text-ink-muted">{status === 'ready' || rows.length ? total : '…'}</span>
        </button>
      </h2>
      {collapsed ? null : (
        <BentoCard flat className="overflow-hidden p-0">
          <PageState
            status={state}
            error={error}
            onRetry={reload}
            keepPrevious
            skeleton={<Skeleton lines={5} className="p-5" />}
            empty={<EmptyState>{tx(emptyText)}</EmptyState>}
          >
            <div className="overflow-x-auto">
              <table className="min-w-full">
                <thead>
                  <tr className="border-b border-line-subtle">
                    {['Código', 'Proyecto', 'Cliente', 'Línea', 'Estado', 'Técnicos', 'Horas ayer · semana'].map((h) => (
                      <th key={h} scope="col" className={TH}>
                        {tx(h)}
                      </th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {rows.map((row) => (
                    <ProjectRow key={row.id} row={row} />
                  ))}
                </tbody>
              </table>
            </div>
            {paged && total > 0 ? (
              <Pagination
                rangeText={tx('{{from}}–{{to}} de {{total}}', { from, to, total })}
                perPageLabel={tx('Por página')}
                pageSize={pageSize}
                pageSizes={[25, 50, 100]}
                onPageSizeChange={(n) => onPageSize?.(n)}
                page={page}
                totalPages={totalPages}
                onPageChange={(p) => onPage?.(Math.min(Math.max(1, p), totalPages))}
                pageText={tx('{{page}} / {{pages}}', { page, pages: totalPages })}
                prevLabel={tx('Página anterior')}
                nextLabel={tx('Página siguiente')}
              />
            ) : null}
          </PageState>
        </BentoCard>
      )}
    </section>
  );
};

export default ProjectGroup;
