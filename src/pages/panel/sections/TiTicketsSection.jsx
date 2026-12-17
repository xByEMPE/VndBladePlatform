import React, { useCallback, useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { getTicketsRepository } from '@/data/repositories/ticketsRepository';
import AttentionQueue from '@/components/ui/AttentionQueue';
import BentoCard from '@/components/ui/BentoCard';
import KpiMetric from '@/components/ui/KpiMetric';
import PageState from '@/components/feedback/PageState';
import Skeleton from '@/components/feedback/Skeleton';
import { FOCUS_RING } from '@/lib/classes';
import { ageLabel } from '@/lib/timeAgo';
import { cn } from '@/lib/utils';

/**
 * Panel de TI: tickets urgentes (abiertos o en proceso, los más antiguos primero) y los conteos de incidencias
 * (abiertas, urgentes y resueltas este mes), con datos reales. Si fallan solo los conteos, se muestra «—».
 */
const TiTicketsSection = () => {
  useTranslation();
  const [state, setState] = useState({ status: 'loading', items: [], stats: null, error: '' });

  const load = useCallback(() => {
    let cancelled = false;
    setState((s) => ({ ...s, status: 'loading', error: '' }));
    const repo = getTicketsRepository();
    Promise.all([repo.listUrgentTickets(5), repo.ticketStats().catch(() => null)])
      .then(([items, stats]) => !cancelled && setState({ status: 'ready', items, stats, error: '' }))
      .catch((e) => !cancelled && setState((s) => ({ ...s, status: 'error', error: e?.message || '' })));
    return () => {
      cancelled = true;
    };
  }, []);
  useEffect(() => load(), [load]);

  const { status, items, stats, error } = state;
  const view = status === 'loading' && items.length === 0 ? 'loading' : status === 'error' ? 'error' : 'ready';
  const value = (n) => (stats ? String(n) : '—');

  return (
    <div className="flex flex-col gap-4">
      <PageState status={view} error={error} onRetry={load} keepPrevious skeleton={<Skeleton lines={4} />}>
        <AttentionQueue
          title={tx('Tickets urgentes')}
          items={items.map((t) => ({
            id: t.id,
            title: t.title,
            subtitle: `${t.module ?? '—'} · ${t.reporterEmail ?? '—'}`,
            age: ageLabel(t.createdAt),
            priority: 'high',
            action: { label: tx('Abrir'), to: `/ti/tickets/${t.id}` },
          }))}
          empty={tx('No hay tickets urgentes.')}
        />
        <Link to="/ti/tickets" className={cn('text-sm text-info hover:underline', FOCUS_RING)}>
          {tx('Ver todos los tickets')}
        </Link>
      </PageState>
      <BentoCard flat className="grid gap-4 p-5 sm:grid-cols-3">
        <KpiMetric label={tx('Incidencias abiertas')} value={value(stats?.open)} />
        <KpiMetric label={tx('Urgentes')} value={value(stats?.urgent)} />
        <KpiMetric label={tx('Resueltas este mes')} value={value(stats?.resolvedMonth)} />
      </BentoCard>
    </div>
  );
};

export default TiTicketsSection;
