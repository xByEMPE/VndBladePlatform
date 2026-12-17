import React, { useCallback, useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { getProjectsRepository } from '@/data/repositories/projectsRepository';
import { toast } from '@/components/ui/use-toast';
import ReviewQueueTemplate from '@/components/templates/ReviewQueueTemplate';
import AttentionQueue from '@/components/ui/AttentionQueue';
import ApprovalBar from '@/components/ui/ApprovalBar';
import RejectReasonDialog from '@/components/ui/RejectReasonDialog';
import ServiceLineBadge from '@/components/ui/ServiceLineBadge';
import BentoCard from '@/components/ui/BentoCard';
import EmptyState from '@/components/ui/EmptyState';
import PageState from '@/components/feedback/PageState';
import Skeleton from '@/components/feedback/Skeleton';
import { shortDate } from '@/pages/operations/projects/projectView';

const Fact = ({ k, v }) => (
  <div>
    <dt className="text-xs font-semibold uppercase tracking-wider text-ink-muted">{tx(k)}</dt>
    <dd className="text-sm text-ink">{v || '—'}</dd>
  </div>
);

// Aprobar y rechazar todavía no escriben en la base: se avisa y no se altera ninguna aprobación real.
const notDeveloped = () =>
  toast({ title: tx('Esta acción se está desarrollando.'), description: tx('Todavía no se guarda en la base de datos.') });

/**
 * Cola de aprobación comercial: proyectos reales en Planeación, con vista previa y Aprobar / Rechazar con motivo.
 */
const CommercialQueueSection = () => {
  useTranslation();
  const [list, setList] = useState({ status: 'loading', rows: [], error: '' });
  const [selected, setSelected] = useState(null);
  const [detail, setDetail] = useState({ status: 'idle', project: null });
  const [rejecting, setRejecting] = useState(false);

  const load = useCallback(() => {
    let cancelled = false;
    setList((l) => ({ ...l, status: 'loading', error: '' }));
    getProjectsRepository()
      .listProjects({ group: 'planeados', awaitingCommercial: true, pageSize: 100 })
      .then(({ rows }) => !cancelled && setList({ status: 'ready', rows, error: '' }))
      .catch((e) => !cancelled && setList((l) => ({ ...l, status: 'error', error: e?.message || '' })));
    return () => {
      cancelled = true;
    };
  }, []);
  useEffect(() => load(), [load]);

  useEffect(() => {
    if (!selected) return undefined;
    let cancelled = false;
    setDetail({ status: 'loading', project: null });
    getProjectsRepository()
      .getProject(selected)
      .then((project) => !cancelled && setDetail({ status: 'ready', project }))
      .catch(() => !cancelled && setDetail({ status: 'ready', project: null }));
    return () => {
      cancelled = true;
    };
  }, [selected]);

  const view = list.status === 'loading' && list.rows.length === 0 ? 'loading' : list.status === 'error' ? 'error' : list.rows.length === 0 ? 'empty' : 'ready';
  const items = list.rows.map((r) => ({
    id: r.id,
    title: r.name,
    subtitle: `${r.clientName} · ${r.parkName}`,
    age: r.startDate ? tx('Inicia {{fecha}}', { fecha: shortDate(r.startDate) }) : undefined,
    action: { label: tx('Revisar'), onClick: () => setSelected(r.id) },
  }));
  const p = detail.project;

  const preview =
    selected && detail.status === 'loading' ? (
      <Skeleton lines={5} className="p-4" />
    ) : selected && p ? (
      <BentoCard as="section" aria-label={tx('Vista previa')} flat className="flex flex-col gap-4 p-5">
        <div className="flex flex-wrap items-start justify-between gap-2">
          <div className="min-w-0">
            <p className="font-mono text-xs text-ink-muted">{p.code}</p>
            <h4 className="text-lg font-semibold text-ink">{p.name}</h4>
          </div>
          <ServiceLineBadge line={p.line} />
        </div>
        <dl className="grid gap-3 sm:grid-cols-2">
          <Fact k="Cliente" v={p.clientName} />
          <Fact k="Parque" v={`${p.parkName}${p.parkLocation && p.parkLocation !== '—' ? ` · ${p.parkLocation}` : ''}`} />
          <Fact k="Servicio" v={p.serviceName} />
          <Fact k="Fechas" v={p.startDate || p.endDate ? `${shortDate(p.startDate) || '—'} → ${shortDate(p.endDate) || '—'}` : ''} />
          <Fact k="Aerogeneradores" v={p.wtg != null ? String(p.wtg) : ''} />
        </dl>
        <div>
          <h5 className="mb-1 text-xs font-bold uppercase tracking-wider text-ink-muted">{tx('Equipo propuesto')}</h5>
          <ul className="text-sm text-ink">
            <li>
              {tx('Supervisor')}: {p.team.supervisor?.name ?? tx('Sin asignar')}
            </li>
            <li>
              {tx('Planner')}: {p.team.planner?.name ?? tx('Sin asignar')}
            </li>
            <li>
              {tx('Coordinador')}: {p.team.coordinator?.name ?? tx('Sin asignar')}
            </li>
            {p.technicians.map((t) => (
              <li key={t.id}>{t.name}</li>
            ))}
          </ul>
        </div>
      </BentoCard>
    ) : null;

  return (
    <div className="flex flex-col gap-3">
      <h3 className="sr-only">{tx('Aprobaciones comerciales')}</h3>
      <PageState
        status={view}
        error={list.error}
        onRetry={load}
        keepPrevious
        skeleton={<Skeleton lines={5} />}
        empty={<EmptyState>{tx('No hay proyectos en planeación esperando aprobación.')}</EmptyState>}
      >
        <ReviewQueueTemplate
          queue={<AttentionQueue title={tx('Esperando aprobación')} items={items} />}
          preview={preview}
          actions={<ApprovalBar onApprove={notDeveloped} onReject={() => setRejecting(true)} />}
          empty={tx('Elige un proyecto para revisarlo.')}
        />
      </PageState>
      <RejectReasonDialog open={rejecting} onOpenChange={setRejecting} onConfirm={notDeveloped} />
    </div>
  );
};

export default CommercialQueueSection;
