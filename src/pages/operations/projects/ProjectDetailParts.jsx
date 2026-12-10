import React from 'react';
import { Link } from 'react-router-dom';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import BentoCard from '@/components/ui/BentoCard';
import ProgressBar from '@/components/ui/ProgressBar';
import AvatarStack from '@/components/ui/AvatarStack';
import InDevelopment from '@/components/feedback/InDevelopment';
import { BTN_INFO } from '@/lib/classes';
import { shortDate } from './projectView';

const DASH = '—';

const Row = ({ k, v }) => (
  <div>
    <dt className="text-xs font-semibold uppercase tracking-wider text-ink-muted">{tx(k)}</dt>
    <dd className="text-sm text-ink">{v || DASH}</dd>
  </div>
);

/** Pestaña Información con los datos reales del proyecto. */
export const ProjectInfoTab = ({ project }) => {
  useTranslation();
  const dates = project.startDate || project.endDate ? `${shortDate(project.startDate) || DASH} → ${shortDate(project.endDate) || DASH}` : DASH;
  return (
    <BentoCard flat className="p-5">
      <dl className="grid gap-x-8 gap-y-4 sm:grid-cols-2 lg:grid-cols-3">
        <Row k="Cliente" v={project.clientName} />
        <Row k="Parque" v={project.parkName} />
        <Row k="Ubicación" v={project.parkLocation} />
        <Row k="Modelo" v={project.model} />
        <Row k="Encargado" v={null} />
        <Row k="Servicio" v={project.serviceName} />
        <Row k="Línea" v={tx(project.line)} />
        <Row k="Fechas" v={dates} />
        <Row k="WTG asignados" v={project.wtg != null ? String(project.wtg) : null} />
      </dl>
    </BentoCard>
  );
};

// Pestañas que aún no tienen datos: qué mostrarán.
const PENDING = Object.freeze({
  diarios: ['Reportes diarios', 'Lista por fecha y el reporte con horas por concepto y técnico, fotos y comentarios para el PDF.'],
  semanal: ['Reporte semanal', 'Horas por concepto y día, total por técnico y estado Pendiente, Revisado o Compartido.'],
  docs: ['Documentación', 'Checklist por requisito con evidencia y confirmación de entrega al cliente.'],
  plan: ['Planeación', 'Barras por actividad y aerogenerador, planeado contra real.'],
});

/** Contenido de las pestañas que no son Información: «En desarrollo», o el enlace a Inspecciones. */
export const ProjectPendingTab = ({ tab }) => {
  useTranslation();
  if (tab === 'insp') {
    return (
      <BentoCard flat className="flex flex-col items-start gap-3 p-5">
        <p className="text-sm text-ink-muted">{tx('Las inspecciones de palas de este proyecto se gestionan en el módulo de inspecciones.')}</p>
        <Link to="/projects" className={BTN_INFO}>
          {tx('Abrir inspecciones de palas')}
        </Link>
      </BentoCard>
    );
  }
  const [title, description] = PENDING[tab] ?? PENDING.diarios;
  return <InDevelopment title={tx(title)} description={tx(description)} />;
};

const Person = ({ role, person }) => (
  <div className="flex items-center justify-between gap-3 border-b border-line-subtle py-2 text-sm last:border-0">
    <span className="text-ink-muted">{tx(role)}</span>
    <span className="text-right font-medium text-ink">{person ? person.name : tx('Sin asignar')}</span>
  </div>
);

/** Panel lateral: avance (real solo para reparaciones) y equipo. */
export const ProjectAside = ({ project, progress }) => {
  useTranslation();
  return (
    <div className="flex flex-col gap-4">
      <BentoCard flat className="p-4">
        <h2 className="mb-2 text-xs font-bold uppercase tracking-wider text-ink-muted">{tx('Avance')}</h2>
        {progress ? (
          <>
            <p className="mb-2 text-sm text-ink">
              {tx('{{done}} de {{total}} reparaciones', { done: progress.done, total: progress.total })} · {progress.pct}%
            </p>
            <ProgressBar value={progress.pct} status="progress" label={tx('Avance')} />
          </>
        ) : (
          <p className="text-sm text-ink-muted">{tx('Avance: En desarrollo para este tipo de proyecto.')}</p>
        )}
      </BentoCard>
      <BentoCard flat className="p-4">
        <h2 className="mb-1 text-xs font-bold uppercase tracking-wider text-ink-muted">{tx('Equipo')}</h2>
        <Person role="Supervisor" person={project.team.supervisor} />
        <Person role="Planner" person={project.team.planner} />
        <Person role="Coordinador" person={project.team.coordinator} />
        <div className="pt-3">
          <p className="mb-2 text-sm text-ink-muted">{tx('Técnicos')}</p>
          <AvatarStack people={project.technicians} max={8} />
          <ul className="mt-2 flex flex-col gap-0.5 text-sm text-ink">
            {project.technicians.map((t) => (
              <li key={t.id}>{t.name}</li>
            ))}
          </ul>
        </div>
      </BentoCard>
    </div>
  );
};
