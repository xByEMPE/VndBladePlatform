import React from 'react';
import { Link } from 'react-router-dom';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import BentoCard from '@/components/ui/BentoCard';
import KpiMetric from '@/components/ui/KpiMetric';
import AttentionQueue from '@/components/ui/AttentionQueue';
import InDevelopment from '@/components/feedback/InDevelopment';
import TreeBrowserTemplate from '@/components/templates/TreeBrowserTemplate';
import { BTN_INFO } from '@/lib/classes';

// Qué mostrará cada sección que aún no tiene datos en la base (título y descripción en español).
export const PLACEHOLDER_TEXTS = Object.freeze({
  planner_daily: ['Reportes diarios pendientes', 'Proyectos con reportes diarios por entregar y el equipo asignado a cada uno.'],
  planner_weekly_monday: ['Reportes semanales por revisar', 'Los lunes: reportes semanales pendientes de revisión para compartirlos con el equipo.'],
  team_performance: ['Rendimiento por equipo', 'Avance de cada equipo en cada proyecto: si va a tiempo o con retraso, y el motivo.'],
  repair_reviews: ['Reparaciones por revisar', 'Reportes de reparación pendientes de tu revisión, con el técnico que concluyó y envió cada uno.'],
  doc_evidence: ['Evidencia documental por confirmar', 'Proyectos que esperan la evidencia de la carga documental con el cliente.'],
  doc_reminders: ['Documentos por actualizar', 'Recordatorios de los documentos que debes actualizar para evitar paralizaciones.'],
  hse_month: ['Pendientes de recabar del mes', 'Lo que falta recabar de los proyectos activos del mes (RS, PT, JSA y SV), o crear el del mes siguiente.'],
  rh_expiring: ['Cursos y certificaciones por vencer', 'Certificaciones y cursos del personal próximos a vencer.'],
  rh_week: ['Esta semana', 'Quién tiene curso o examen médico, con fecha, lugar y enlace.'],
  quality_tree: ['Reportes de reparación', 'Árbol Cliente, Año, Mes y aerogenerador.'],
  repairer_wtg: ['Mis proyectos y aerogeneradores', 'Tus proyectos y los aerogeneradores asignados, con su progreso.'],
});

const Placeholder = ({ id }) => {
  useTranslation();
  const [title, description] = PLACEHOLDER_TEXTS[id];
  return (
    <section aria-label={tx(title)} className="flex flex-col gap-2">
      <h3 className="text-sm font-semibold text-ink">{tx(title)}</h3>
      <InDevelopment compact description={tx(description)} />
    </section>
  );
};

/** Calidad: el árbol Cliente → Año → Mes → WTG, vacío hasta que existan los reportes. */
export const QualityTreeSection = () => {
  useTranslation();
  const [title, description] = PLACEHOLDER_TEXTS.quality_tree;
  return (
    <section aria-label={tx(title)} className="flex flex-col gap-2">
      <h3 className="text-sm font-semibold text-ink">{tx(title)}</h3>
      <TreeBrowserTemplate tree={<InDevelopment compact description={tx(description)} />} />
    </section>
  );
};

/** TI: tickets urgentes e incidencias de la aplicación (sin tabla de tickets todavía). */
export const TiTicketsSection = () => {
  useTranslation();
  return (
    <div className="flex flex-col gap-4">
      <AttentionQueue
        title={tx('Tickets urgentes')}
        items={[]}
        empty={<InDevelopment compact description={tx('Aquí verás los tickets urgentes con su severidad, módulo y quién los reportó.')} />}
      />
      <BentoCard flat className="grid gap-4 p-5 sm:grid-cols-3">
        {['Incidencias abiertas', 'Urgentes', 'Resueltas este mes'].map((label) => (
          <KpiMetric key={label} label={tx(label)} value="—" caption={tx('En desarrollo')} />
        ))}
      </BentoCard>
    </div>
  );
};

/** Cliente: acceso a los reportes publicados (pantalla existente). */
export const ClientPublishedSection = () => {
  useTranslation();
  return (
    <BentoCard flat className="flex flex-col items-start gap-3 p-5">
      <h3 className="text-sm font-semibold text-ink">{tx('Reportes publicados')}</h3>
      <p className="text-sm text-ink-muted">{tx('Consulta y descarga los reportes de tus proyectos.')}</p>
      <Link to="/reports-portal" className={BTN_INFO}>
        {tx('Abrir el portal de reportes')}
      </Link>
    </BentoCard>
  );
};

export const PlaceholderSection = Placeholder;
