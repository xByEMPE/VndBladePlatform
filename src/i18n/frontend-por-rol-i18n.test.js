import fs from 'node:fs';
import path from 'node:path';
import { describe, it, expect } from 'vitest';
import literalsEn from './literals.en.json';
import { ROLE_LABELS } from '../lib/permissions/catalog';
import { HUBS } from '../config/navigation';
import { APP_ROUTES } from '../config/appRoutes';
import { ROLE_BANNERS } from '../pages/operations/projects/projectView';
import { PLACEHOLDER_TEXTS } from '../pages/panel/sections/PlaceholderSections';
import { SEVERITY_LABEL, STATUS_LABEL } from '../pages/ti/ticketView';

// Front-end por rol: todo texto fijo que pasa por tx() (literal en el archivo o dato de una constante)
// debe tener su traducción al inglés en literals.en.json.
const FILES = [
  'src/components/auth/ForbiddenPage.jsx',
  'src/components/support/AttachmentPicker.jsx',
  'src/components/support/AttachmentList.jsx',
  'src/components/support/SupportProgress.jsx',
  'src/components/support/TicketThread.jsx',
  'src/pages/soporte/SupportPortalPage.jsx',
  'src/pages/soporte/SupportNewTicketPage.jsx',
  'src/pages/soporte/SupportTicketPage.jsx',
  'src/components/feedback/PageState.jsx',
  'src/components/feedback/OfflineBanner.jsx',
  'src/components/feedback/InDevelopment.jsx',
  'src/components/layout/SideNav.jsx',
  'src/components/templates/DashboardTemplate.jsx',
  'src/components/templates/WizardTemplate.jsx',
  'src/components/templates/TreeBrowserTemplate.jsx',
  'src/pages/SectionPlaceholderPage.jsx',
  'src/components/ui/ServiceLineBadge.jsx',
  'src/components/ui/AvatarStack.jsx',
  'src/components/ui/LifecycleStepper.jsx',
  'src/components/ui/AttentionQueue.jsx',
  'src/components/ui/ApprovalBar.jsx',
  'src/components/ui/RejectReasonDialog.jsx',
  'src/components/ui/AutosaveIndicator.jsx',
  'src/pages/operations/projects/ProjectsListPage.jsx',
  'src/pages/operations/projects/ProjectGroup.jsx',
  'src/pages/operations/projects/projectView.js',
  'src/pages/operations/projects/ProjectWizardPage.jsx',
  'src/pages/operations/projects/ProjectWizardSteps.jsx',
  'src/pages/operations/projects/projectWizardLogic.js',
  'src/pages/operations/projects/ProjectDetailPage.jsx',
  'src/pages/operations/projects/ProjectDetailParts.jsx',
  'src/pages/panel/MyPanelPage.jsx',
  'src/pages/panel/sections/ProjectsProgressSection.jsx',
  'src/pages/panel/sections/CommercialQueueSection.jsx',
  'src/pages/panel/sections/PlaceholderSections.jsx',
  'src/pages/panel/sections/TiTicketsSection.jsx',
  'src/pages/ti/TicketsPage.jsx',
  'src/pages/ti/TicketDetailPage.jsx',
  'src/lib/timeAgo.js',
  'src/components/NotificationBell.jsx',
  'src/components/admin/AccessOptions.jsx',
  'src/components/admin/TempPasswordDialog.jsx',
  'src/pages/admin/CollaboratorsByPositionSection.jsx',
];

// Textos que llegan a tx() desde constantes (no como literal directo en la llamada).
const FROM_CONSTANTS = [
  ...Object.values(ROLE_BANNERS),
  ...Object.values(PLACEHOLDER_TEXTS).flat(),
  ...Object.values(SEVERITY_LABEL), ...Object.values(STATUS_LABEL),
  'Severidad', 'Ticket', 'Módulo', 'Reportó', 'Estado', 'Creado', 'Pantalla', 'Rol al reportar', 'Todos',
  'Aún no hay tickets.', 'Ningún ticket coincide con los filtros.',
  'Incidencias abiertas', 'Urgentes', 'Resueltas este mes',
  'Proyectos activos · % de avance', 'Avance de proyectos de reparación e inspección',
  'Palas', 'Mantenimiento', 'Mtto', 'Todas', 'Inspección y reparación', 'Preventivo y correctivo',
  'Activos', 'Planeados', 'Concluidos',
  'No hay proyectos activos.', 'No hay proyectos planeados.', 'No hay proyectos concluidos.',
  'Código', 'Proyecto', 'Cliente', 'Línea', 'Estado', 'Técnicos', 'Horas ayer · semana',
  'Planeación', 'Aprobado comercial', 'Carga documental', 'Movilización ≤15 días', 'En ejecución', 'Concluido', 'Completado', 'Actual', 'Pendiente',
  'Pausado', 'Rechazado', 'Cancelado', 'Programado', 'Cerrado',
  'Servicio y línea', 'Ubicación', 'Fechas y alcance', 'Equipo',
  'Modelo de máquina', 'Encargado del parque', 'reparación', 'máquina (WTG)',
  'Resumen', 'Servicio', 'Parque', 'Modelo', 'Fechas', 'Aerogeneradores', 'Avance por', 'Estado al enviar',
  'Información', 'Reportes diarios', 'Reporte semanal', 'Documentación', 'Inspecciones',
  'Encargado', 'WTG asignados', 'Avance', 'Supervisor', 'Planner', 'Coordinador',
  'Lista por fecha y el reporte con horas por concepto y técnico, fotos y comentarios para el PDF.',
  'Horas por concepto y día, total por técnico y estado Pendiente, Revisado o Compartido.',
  'Checklist por requisito con evidencia y confirmación de entrega al cliente.',
  'Barras por actividad y aerogenerador, planeado contra real.',
];

const TX_CALL = /\btx\(\s*(?:"((?:[^"\\]|\\.)*)"|'((?:[^'\\]|\\.)*)')/g;

const hubTexts = HUBS.flatMap((hub) => [
  hub.label,
  ...hub.items.flatMap((item) => [item.label, ...Object.values(item.labelByRole ?? {})]),
]);
const routeTexts = APP_ROUTES.flatMap((r) => [r.title, r.description]);

const used = () => {
  const set = new Set([...Object.values(ROLE_LABELS), ...hubTexts, ...routeTexts, ...FROM_CONSTANTS]);
  for (const file of FILES) {
    const src = fs.readFileSync(path.resolve(process.cwd(), file), 'utf8');
    for (const m of src.matchAll(TX_CALL)) set.add(m[1] ?? m[2]);
  }
  return [...set].filter(Boolean);
};

describe('i18n del front-end por rol', () => {
  it('cada texto fijo tiene traducción al inglés', () => {
    expect(used().filter((k) => literalsEn[k] === undefined).sort()).toEqual([]);
  });
});
