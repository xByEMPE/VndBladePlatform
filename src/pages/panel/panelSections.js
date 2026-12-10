// Mi panel: qué secciones ve cada rol. Es EXACTAMENTE el contenido definido por el usuario (spec §Secciones por rol);
// las «Propuestas opcionales» del spec no existen aquí. `attention` va primero («Requiere tu atención») y `follow`
// es el seguimiento. `line` es la línea de servicio del rol (filtra los proyectos que ve).

export const SECTION_IDS = Object.freeze([
  'planner_daily',
  'planner_weekly_monday',
  'projects_progress',
  'team_performance',
  'repair_reviews',
  'commercial_queue',
  'doc_evidence',
  'doc_reminders',
  'hse_month',
  'rh_expiring',
  'rh_week',
  'quality_tree',
  'repairer_wtg',
  'client_published',
  'ti_tickets',
]);

const planner = (line) => ({ line, attention: ['planner_daily', 'planner_weekly_monday'], follow: ['projects_progress'] });

export const PANEL_BY_ROLE = Object.freeze({
  planner_palas: planner('Palas'),
  planner_mtto: planner('Mantenimiento'),
  supervisor: { line: 'Palas', attention: [], follow: ['projects_progress', 'team_performance'] },
  coord_palas: { line: 'Palas', attention: ['repair_reviews'], follow: ['projects_progress', 'team_performance'] },
  comercial: { attention: ['commercial_queue'], follow: [] },
  gestor_doc: { attention: ['doc_evidence', 'doc_reminders'], follow: [] },
  hse: { attention: ['hse_month'], follow: [] },
  hr_admin: { attention: ['rh_expiring'], follow: ['rh_week'] },
  quality: { attention: [], follow: ['quality_tree'] },
  repairer: { attention: [], follow: ['repairer_wtg'] },
  auxiliar: { attention: [], follow: ['repairer_wtg'] },
  // El cliente conserva el mapa de sus proyectos (el panel de siempre ya filtra por los proyectos asignados).
  client: { attention: [], follow: ['client_published'], map: true },
  ti_lead: { attention: ['ti_tickets'], follow: [] },
  ti_dev: { attention: ['ti_tickets'], follow: [] },
});

/** Los reportes semanales de los planners se revisan los lunes. */
export const isMonday = (date) => date.getDay() === 1;
