import React, { useCallback, useEffect, useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { ArrowLeft, FolderKanban } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { getProjectsRepository } from '@/data/repositories/projectsRepository';
import DetailTemplate from '@/components/templates/DetailTemplate';
import PageHeader from '@/components/layout/PageHeader';
import LifecycleStepper from '@/components/ui/LifecycleStepper';
import ServiceLineBadge from '@/components/ui/ServiceLineBadge';
import StatusPill from '@/components/ui/StatusPill';
import Pill from '@/components/ui/Pill';
import EmptyState from '@/components/ui/EmptyState';
import PageState from '@/components/feedback/PageState';
import Skeleton from '@/components/feedback/Skeleton';
import OfflineBanner from '@/components/feedback/OfflineBanner';
import { FOCUS_RING } from '@/lib/classes';
import { cn } from '@/lib/utils';
import { ProjectAside, ProjectInfoTab, ProjectPendingTab } from './ProjectDetailParts';
import { shortDate } from './projectView';

const TABS = Object.freeze([
  { id: 'info', label: 'Información' },
  { id: 'diarios', label: 'Reportes diarios' },
  { id: 'semanal', label: 'Reporte semanal' },
  { id: 'docs', label: 'Documentación' },
  { id: 'plan', label: 'Planeación' },
  { id: 'insp', label: 'Inspecciones', onlyPalas: true },
]);

const BackLink = () => (
  <Link to="/operaciones/proyectos" className={cn('inline-flex items-center gap-1.5 text-sm text-ink-muted hover:text-ink', FOCUS_RING)}>
    <ArrowLeft size={14} aria-hidden="true" />
    {tx('Volver a Proyectos')}
  </Link>
);

/**
 * Detalle de proyecto: encabezado con código, línea y estado · ciclo de vida · pestañas por URL · panel lateral con
 * avance y equipo. Información y equipo salen de la base; Diarios, Semanal, Documentación y Planeación quedan en
 * «En desarrollo» hasta que existan sus datos.
 */
const ProjectDetailPage = () => {
  useTranslation();
  const { id, tab } = useParams();
  const navigate = useNavigate();
  const [state, setState] = useState({ status: 'loading', project: null, error: '' });
  const [progress, setProgress] = useState(null);

  const load = useCallback(() => {
    let cancelled = false;
    setState((s) => ({ ...s, status: 'loading', error: '' }));
    const repo = getProjectsRepository();
    repo
      .getProject(id)
      .then((project) => {
        if (cancelled) return;
        setState({ status: project ? 'ready' : 'missing', project, error: '' });
        if (project) repo.getProjectProgress([project.id]).then((p) => !cancelled && setProgress(p[project.id] ?? null)).catch(() => {});
      })
      .catch((e) => !cancelled && setState((s) => ({ ...s, status: 'error', error: e?.message || '' })));
    return () => {
      cancelled = true;
    };
  }, [id]);
  useEffect(() => load(), [load]);

  const { status, project, error } = state;

  if (status === 'missing') {
    return (
      <div className="flex flex-col items-center gap-4 p-8">
        <EmptyState>{tx('No encontramos este proyecto.')}</EmptyState>
        <BackLink />
      </div>
    );
  }

  const tabs = project ? TABS.filter((t) => !t.onlyPalas || project.line === 'Palas') : [];
  const active = tabs.some((t) => t.id === tab) ? tab : 'info';
  const life = project?.lifecycle;

  return (
    <PageState
      status={status === 'ready' ? 'ready' : status}
      error={error}
      onRetry={load}
      skeleton={<Skeleton lines={8} className="p-8" />}
    >
      {project ? (
        <DetailTemplate
          header={
            <div className="flex flex-col gap-3">
              <OfflineBanner />
              <BackLink />
              <PageHeader
                overline={project.code}
                icon={<FolderKanban />}
                title={project.name}
                subtitle={`${project.clientName} · ${project.parkName}`}
                actions={
                  <>
                    <ServiceLineBadge line={project.line} />
                    <StatusPill status={life.pill} label={tx(life.label)} />
                    {project.isLegacy ? (
                      <Pill bordered className="border-line-medium text-ink-muted">
                        {tx('LEGADO')}
                      </Pill>
                    ) : null}
                  </>
                }
              />
            </div>
          }
          stepper={
            <LifecycleStepper
              current={life.id}
              aside={life.aside}
              dates={{
                planeacion: shortDate(project.planningApprovedAt),
                aprobado: shortDate(project.commercialApprovedAt),
                ejecucion: shortDate(project.actualStartDate),
                concluido: shortDate(project.actualEndDate),
              }}
            />
          }
          tabs={tabs.map((t) => ({ id: t.id, label: tx(t.label) }))}
          activeTab={active}
          onTab={(next) => navigate(`/operaciones/proyectos/${project.id}/${next}`)}
          aside={<ProjectAside project={project} progress={progress} />}
        >
          {active === 'info' ? <ProjectInfoTab project={project} /> : <ProjectPendingTab tab={active} />}
        </DetailTemplate>
      ) : null}
    </PageState>
  );
};

export default ProjectDetailPage;
