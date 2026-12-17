import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { FolderKanban } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { getProjectsRepository } from '@/data/repositories/projectsRepository';
import { nextProjectCode } from '@/data/repositories/projectCode';
import { useAutosaveDraft } from '@/hooks/useAutosaveDraft';
import PageHeader from '@/components/layout/PageHeader';
import WizardTemplate from '@/components/templates/WizardTemplate';
import AutosaveIndicator from '@/components/ui/AutosaveIndicator';
import BentoCard from '@/components/ui/BentoCard';
import PageState from '@/components/feedback/PageState';
import Skeleton from '@/components/feedback/Skeleton';
import OfflineBanner from '@/components/feedback/OfflineBanner';
import { BTN_DANGER } from '@/lib/classes';
import { INITIAL_DRAFT, WIZARD_STEPS, WIZARD_VERSION, avanceUnit, stepErrors, validateStep } from './projectWizardLogic';
import { DatesStep, LocationStep, ServiceStep, TeamStep } from './ProjectWizardSteps';

const STEP_LABELS = Object.freeze({ service: 'Servicio y línea', location: 'Ubicación', dates: 'Fechas y alcance', team: 'Equipo' });

const SummaryRow = ({ k, v }) => (
  <div className="flex justify-between gap-3 border-b border-line-subtle py-2 text-sm last:border-0">
    <dt className="text-ink-muted">{tx(k)}</dt>
    <dd className="text-right font-medium text-ink">{v || '—'}</dd>
  </div>
);

/**
 * Nuevo proyecto: asistente de 4 pasos con autoguardado local. Los catálogos (servicios, parques, personal) salen de
 * la base; al enviar, el proyecto queda en Planeación. Recargar a mitad no pierde lo capturado.
 */
const ProjectWizardPage = () => {
  useTranslation();
  const navigate = useNavigate();
  const repo = getProjectsRepository();
  const { value: draft, setValue, savedAt, status: saveStatus, clear } = useAutosaveDraft('project-wizard', INITIAL_DRAFT, { version: WIZARD_VERSION });
  const [catalog, setCatalog] = useState({ status: 'loading', services: [], parks: [], people: [], codes: [], error: '' });
  const [submitError, setSubmitError] = useState('');
  const [submitting, setSubmitting] = useState(false);
  const busy = useRef(false);
  const year = new Date().getFullYear();

  const load = useCallback(() => {
    setCatalog((c) => ({ ...c, status: 'loading', error: '' }));
    Promise.all([repo.listServices(), repo.listParks(), repo.listCollaborators(), repo.listCodesForYear(year)])
      .then(([services, parks, people, codes]) => setCatalog({ status: 'ready', services, parks, people, codes, error: '' }))
      .catch((e) => setCatalog((c) => ({ ...c, status: 'error', error: e?.message || '' })));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [year]);
  useEffect(() => load(), [load]);

  const set = (patch) => setValue((prev) => ({ ...prev, ...patch }));
  const service = catalog.services.find((s) => s.id === draft.serviceId);
  const park = catalog.parks.find((p) => p.id === draft.parkId);
  const ctx = { service, park };
  const stepIndex = Math.max(0, WIZARD_STEPS.indexOf(draft.step));
  const step = WIZARD_STEPS[stepIndex];
  const errors = useMemo(() => stepErrors(step, draft, ctx), [step, draft, service, park]); // eslint-disable-line react-hooks/exhaustive-deps
  const blocked = errors.missing.length + errors.invalid.length > 0;
  const code = nextProjectCode(catalog.codes, year);

  const canGoTo = (id) => {
    const target = WIZARD_STEPS.indexOf(id);
    return target <= stepIndex || WIZARD_STEPS.slice(0, target).every((s) => validateStep(s, draft, ctx).length === 0);
  };

  const submit = async () => {
    if (busy.current) return;
    busy.current = true;
    setSubmitting(true);
    setSubmitError('');
    try {
      const freshCodes = await repo.listCodesForYear(year);
      const id = await repo.createProject({
        code: nextProjectCode(freshCodes, year),
        name: `${service.name} · ${park.name}`,
        clientId: park.clientId,
        windFarmId: park.id,
        serviceId: service.id,
        supervisorId: draft.supervisorId || null,
        plannerId: draft.plannerId || null,
        coordinatorId: draft.coordinatorId || null,
        startDate: draft.startDate,
        endDate: draft.endDate,
        turbines: Number(draft.turbines),
        technicianIds: draft.technicianIds,
      });
      clear();
      navigate(`/operaciones/proyectos/${id}`);
    } catch (e) {
      setSubmitError(e?.message || tx('No se pudo crear el proyecto.'));
    } finally {
      busy.current = false;
      setSubmitting(false);
    }
  };

  const onNext = () => (stepIndex === WIZARD_STEPS.length - 1 ? submit() : set({ step: WIZARD_STEPS[stepIndex + 1] }));
  const onBack = () => set({ step: WIZARD_STEPS[Math.max(0, stepIndex - 1)] });

  const summary = (
    <BentoCard flat className="p-4">
      <h2 className="mb-2 text-xs font-bold uppercase tracking-wider text-ink-muted">{tx('Resumen')}</h2>
      <dl>
        <SummaryRow k="Código" v={code} />
        <SummaryRow k="Servicio" v={service?.name} />
        <SummaryRow k="Línea" v={service ? tx(service.line) : ''} />
        <SummaryRow k="Parque" v={park?.name} />
        <SummaryRow k="Cliente" v={park?.clientName} />
        <SummaryRow k="Modelo" v={park?.model} />
        <SummaryRow k="Fechas" v={draft.startDate && draft.endDate ? `${draft.startDate} → ${draft.endDate}` : ''} />
        <SummaryRow k="Aerogeneradores" v={draft.turbines ? `${draft.turbines}${park?.turbineCount ? ` / ${park.turbineCount}` : ''}` : ''} />
        <SummaryRow k="Avance por" v={tx(avanceUnit(service))} />
        <SummaryRow k="Estado al enviar" v={tx('Planeación')} />
      </dl>
      <p className="mt-2 text-xs text-ink-muted">{tx('El código definitivo se asigna al enviar.')}</p>
    </BentoCard>
  );

  const body = {
    service: <ServiceStep draft={draft} set={set} services={catalog.services} service={service} />,
    location: <LocationStep draft={draft} set={set} parks={catalog.parks} park={park} />,
    dates: <DatesStep draft={draft} set={set} park={park} service={service} invalid={errors.invalid} />,
    team: <TeamStep draft={draft} set={set} people={catalog.people} line={service?.line} />,
  }[step];

  return (
    <div>
      <div className="p-4 pb-0 sm:p-6 sm:pb-0 lg:p-8 lg:pb-0">
        <PageHeader overline={tx('Operaciones')} icon={<FolderKanban />} title={tx('Nuevo proyecto')} subtitle={tx(STEP_LABELS[step])} />
        <div className="mt-4">
          <OfflineBanner />
        </div>
      </div>
      <PageState
        status={catalog.status === 'ready' ? 'ready' : catalog.status}
        error={catalog.error}
        onRetry={load}
        skeleton={<Skeleton lines={8} className="p-8" />}
      >
        <WizardTemplate
          steps={WIZARD_STEPS.map((id) => ({ id, label: tx(STEP_LABELS[id]) }))}
          current={step}
          onStep={(id) => canGoTo(id) && set({ step: id })}
          onBack={onBack}
          onNext={onNext}
          nextLabel={stepIndex === WIZARD_STEPS.length - 1 ? tx('Enviar a planeación') : undefined}
          nextDisabled={blocked || submitting}
          summary={summary}
          autosave={<AutosaveIndicator savedAt={savedAt} status={saveStatus} />}
        >
          {body}
          {submitError ? (
            <div role="alert" className="flex flex-wrap items-center gap-3 rounded-lg border border-error-border bg-error-bg px-4 py-3 text-sm text-error-text">
              <span className="min-w-0 flex-1">{submitError}</span>
              <button type="button" onClick={submit} className={`${BTN_DANGER} h-9 px-3 text-xs sm:h-9`}>
                {tx('Reintentar')}
              </button>
            </div>
          ) : null}
        </WizardTemplate>
      </PageState>
    </div>
  );
};

export default ProjectWizardPage;
