import { tx, dateLocale } from '@/i18n/tx';

/** Fecha corta («28 nov») de un `YYYY-MM-DD`; vacío o inválido → ''. Se fija a mediodía para evitar saltos de zona. */
export const shortDate = (value) => {
  if (!value) return '';
  const d = new Date(`${String(value).slice(0, 10)}T12:00:00`);
  return Number.isNaN(d.getTime()) ? '' : d.toLocaleDateString(dateLocale(), { day: 'numeric', month: 'short' });
};

/** Nota corta bajo el estado de un proyecto en la lista (motivo, fecha o aviso); '' si no hay. */
export const noteFor = (row) => {
  const { lifecycle, returnReason, startDate, endDate, actualEndDate } = row;
  if (lifecycle?.aside === 'pausado' || lifecycle?.aside === 'cancelado' || lifecycle?.aside === 'rechazado') {
    return returnReason ? tx('Motivo: {{motivo}}', { motivo: returnReason }) : '';
  }
  switch (lifecycle?.id) {
    case 'planeacion':
      return tx('Espera aprobación');
    case 'aprobado':
      return startDate ? tx('Inicia {{fecha}}', { fecha: shortDate(startDate) }) : '';
    case 'concluido': {
      const end = shortDate(actualEndDate ?? endDate);
      return end ? tx('Concluyó el {{fecha}}', { fecha: end }) : '';
    }
    case 'legado':
      return tx('Estado original de Salvacon');
    default:
      return '';
  }
};

// Línea fija por rol (planners y supervisor solo ven y editan su línea).
export const LINE_LOCK = Object.freeze({ planner_palas: 'Palas', planner_mtto: 'Mantenimiento', supervisor: 'Palas' });
/** Roles que solo ven los proyectos donde están asignados. */
export const OWN_ROLES = Object.freeze(['repairer', 'auxiliar']);

/** Aviso bajo el encabezado según el rol (texto en español; quien lo pinta lo pasa por tx). */
export const ROLE_BANNERS = Object.freeze({
  planner_palas: 'Vista de Planner palas: solo ves y editas proyectos de la línea Palas.',
  planner_mtto: 'Vista de Planner mantenimiento: solo ves y editas proyectos de la línea Mantenimiento.',
  supervisor: 'Vista de Supervisor: solo ves los proyectos de tu línea.',
  comercial: 'Vista de Gestor comercial: ves los proyectos planeados para aprobarlos o rechazarlos.',
  repairer: 'Ves solo los proyectos donde estás asignado.',
  auxiliar: 'Ves solo los proyectos donde estás asignado.',
  ti_dev: 'Como TI desarrollador, tus cambios quedan pendientes hasta que el líder de TI los apruebe.',
});
