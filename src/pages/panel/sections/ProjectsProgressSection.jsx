import React, { useCallback, useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { getProjectsRepository } from '@/data/repositories/projectsRepository';
import BentoCard from '@/components/ui/BentoCard';
import EmptyState from '@/components/ui/EmptyState';
import ProgressBar from '@/components/ui/ProgressBar';
import PageState from '@/components/feedback/PageState';
import Skeleton from '@/components/feedback/Skeleton';
import { FOCUS_RING } from '@/lib/classes';
import { cn } from '@/lib/utils';

const TITLES = Object.freeze({
  supervisor: 'Proyectos activos · % de avance',
  coord_palas: 'Avance de proyectos de reparación e inspección',
});
const MAX_ROWS = 8;

/**
 * Proyectos activos de la línea del rol con su avance. El avance es real solo para proyectos de reparación
 * (reparaciones concluidas ÷ asignadas); el resto dice «En desarrollo».
 * @param {{ roleKey: string, line?: 'Palas'|'Mantenimiento' }} props
 */
const ProjectsProgressSection = ({ roleKey, line }) => {
  useTranslation();
  const [state, setState] = useState({ status: 'loading', rows: [], total: 0, progress: {}, error: '' });

  const load = useCallback(() => {
    let cancelled = false;
    setState((s) => ({ ...s, status: 'loading', error: '' }));
    const repo = getProjectsRepository();
    repo
      .listProjects({ group: 'activos', line, pageSize: 50 })
      .then(async ({ rows, total }) => {
        const shown = rows.slice(0, MAX_ROWS);
        // Sin datos de avance no es un error: esa fila dice «En desarrollo».
        const progress = await repo.getProjectProgress(shown.map((r) => r.id)).catch(() => ({}));
        if (!cancelled) setState({ status: 'ready', rows: shown, total, progress, error: '' });
      })
      .catch((e) => !cancelled && setState((s) => ({ ...s, status: 'error', error: e?.message || '' })));
    return () => {
      cancelled = true;
    };
  }, [line]);
  useEffect(() => load(), [load]);

  const { status, rows, total, progress, error } = state;
  const view = status === 'loading' && rows.length === 0 ? 'loading' : status === 'error' ? 'error' : rows.length === 0 ? 'empty' : 'ready';

  return (
    <BentoCard flat className="p-0">
      <h3 className="border-b border-line-subtle px-4 py-3 text-sm font-semibold text-ink">{tx(TITLES[roleKey] ?? 'Avance de proyectos')}</h3>
      <div className="p-4">
        <PageState
          status={view}
          error={error}
          onRetry={load}
          keepPrevious
          skeleton={<Skeleton lines={4} />}
          empty={<EmptyState>{tx('No hay proyectos activos en tu línea.')}</EmptyState>}
        >
          <ul className="flex flex-col divide-y divide-line-subtle">
            {rows.map((r) => {
              const p = progress[r.id];
              return (
                <li key={r.id} className="flex flex-col gap-2 py-3 first:pt-0 last:pb-0 sm:flex-row sm:items-center sm:gap-4">
                  <div className="min-w-0 sm:w-1/2">
                    <Link to={`/operaciones/proyectos/${r.id}`} className={cn('block truncate text-sm font-medium text-ink hover:text-info', FOCUS_RING)}>
                      {r.name}
                    </Link>
                    <p className="truncate font-mono text-xs text-ink-muted">
                      {r.code} · {r.parkName}
                    </p>
                  </div>
                  <div className="min-w-0 flex-1">
                    {p ? (
                      <>
                        <p className="mb-1 text-xs text-ink-muted">
                          {tx('{{done}} de {{total}} reparaciones', { done: p.done, total: p.total })} · {p.pct}%
                        </p>
                        <ProgressBar value={p.pct} status="progress" label={r.name} />
                      </>
                    ) : (
                      <p className="text-xs text-ink-muted">{tx('Avance: En desarrollo')}</p>
                    )}
                  </div>
                </li>
              );
            })}
          </ul>
          {total > rows.length ? (
            <Link to="/operaciones/proyectos" className={cn('mt-3 inline-block text-sm text-info hover:underline', FOCUS_RING)}>
              {tx('Ver los {{n}} proyectos activos', { n: total })}
            </Link>
          ) : null}
        </PageState>
      </div>
    </BentoCard>
  );
};

export default ProjectsProgressSection;
