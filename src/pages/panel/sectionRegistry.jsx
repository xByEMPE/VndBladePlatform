import React from 'react';
import ProjectsProgressSection from './sections/ProjectsProgressSection';
import CommercialQueueSection from './sections/CommercialQueueSection';
import TiTicketsSection from './sections/TiTicketsSection';
import { ClientPublishedSection, PlaceholderSection, QualityTreeSection } from './sections/PlaceholderSections';

// id de sección → componente. Todos reciben { roleKey, line }.
const placeholder = (id) => () => <PlaceholderSection id={id} />;

export const SECTIONS = Object.freeze({
  planner_daily: placeholder('planner_daily'),
  planner_weekly_monday: placeholder('planner_weekly_monday'),
  projects_progress: ProjectsProgressSection,
  team_performance: placeholder('team_performance'),
  repair_reviews: placeholder('repair_reviews'),
  commercial_queue: CommercialQueueSection,
  doc_evidence: placeholder('doc_evidence'),
  doc_reminders: placeholder('doc_reminders'),
  hse_month: placeholder('hse_month'),
  rh_expiring: placeholder('rh_expiring'),
  rh_week: placeholder('rh_week'),
  quality_tree: QualityTreeSection,
  repairer_wtg: placeholder('repairer_wtg'),
  client_published: ClientPublishedSection,
  ti_tickets: TiTicketsSection,
});
