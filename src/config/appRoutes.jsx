import React, { Suspense, lazy } from 'react';
import { Navigate } from 'react-router-dom';
import { SECTION_PERMISSIONS } from '@/lib/permissions/catalog';
import Skeleton from '@/components/feedback/Skeleton';

// Pantalla con carga diferida: no se evalúa (ni su cliente de datos) hasta que se visita la ruta.
const page = (factory) => {
  const Page = lazy(factory);
  return (
    <Suspense fallback={<Skeleton lines={6} className="p-8" />}>
      <Page />
    </Suspense>
  );
};

// Rutas nuevas del spec de front-end por rol. Cada una declara su permiso `modulo:accion` y, mientras su pantalla
// no exista, muestra «En desarrollo» con lo que mostrará. Una pantalla terminada se conecta con `element`.
// (Las rutas existentes —/progress, /projects, /reports-portal, /capture, /wtg-generator, /centro-admin/:id,
// /dev/auditoria— conservan su guard en App.jsx.)
const route = (path, permission, title, description, element) => ({ path, permission, title, description, element });

export const APP_ROUTES = Object.freeze([
  // Operaciones
  route('/operaciones/proyectos', 'projects:read', 'Proyectos', 'Lista de proyectos agrupada en Activos, Planeados y Concluidos.',
    page(() => import('@/pages/operations/projects/ProjectsListPage'))),
  route('/operaciones/proyectos/nuevo', 'projects:write', 'Nuevo proyecto', 'Asistente de 4 pasos con autoguardado.',
    page(() => import('@/pages/operations/projects/ProjectWizardPage'))),
  route('/operaciones/proyectos/:id', 'projects:read', 'Detalle de proyecto', 'Información, reportes, documentación y planeación del proyecto.',
    page(() => import('@/pages/operations/projects/ProjectDetailPage'))),
  route('/operaciones/proyectos/:id/:tab', 'projects:read', 'Detalle de proyecto', 'Información, reportes, documentación y planeación del proyecto.',
    page(() => import('@/pages/operations/projects/ProjectDetailPage'))),
  route('/operaciones/planeacion', 'planning:read', 'Planeación (Gantt)', 'Barras por actividad y aerogenerador, con exportación a PDF.'),
  route('/operaciones/reportes', 'field_reports:read', 'Reportes diarios y semanales', 'Tabla de reportes con filtros por proyecto, fecha y línea, y descarga individual o por lote.'),
  route('/operaciones/revision', SECTION_PERMISSIONS.revision, 'Revisión de reparaciones', 'Cola de revisión con vista previa, aprobación y rechazo con motivo.'),
  // Comercial
  route('/comercial/aprobaciones', 'projects:approve_commercial', 'Aprobaciones', 'Proyectos en planeación esperando aprobación comercial.'),
  // Documentación
  route('/documentacion/pendientes', 'documents:read', 'Pendientes de carga', 'Proyectos que esperan la evidencia de la carga documental.'),
  route('/documentacion/vehiculos', SECTION_PERMISSIONS.docveh, 'Vehículos', 'Documentos y vigencias de los vehículos.'),
  route('/documentacion/colaboradores', 'documents:read', 'Colaboradores', 'Documentos por persona.'),
  route('/documentacion/drive', 'documents:read', 'Drive', 'Carpetas compartidas de documentación.'),
  // Calidad
  route('/calidad/reportes', 'quality:read', 'Reportes de reparación', 'Árbol Cliente, Año, Mes y aerogenerador.'),
  route('/calidad/kpi', 'quality:read', 'KPI de calidad', 'Indicadores por cliente, parque y tipo de servicio.'),
  route('/calidad/control-reparaciones', 'quality:read', 'Control de reparaciones', 'Tabla de control de calidad por reparación.'),
  route('/calidad/documentos', 'quality:read', 'Documentos controlados', 'Versión vigente, historial y descarga.'),
  route('/calidad/encuestas', 'quality:read', 'Encuestas', 'Resultados de satisfacción por proyecto.'),
  // HSE
  route('/hse/cumplimiento', 'hse:read', 'Cumplimiento mensual', 'Cuadrícula mensual de RS, PT, JSA y SV por proyecto.'),
  route('/hse/calendario', 'hse:read', 'Calendario SST', 'Calendario de actividades de seguridad y salud.'),
  route('/hse/vehiculos', 'hse:read', 'Vehículos e inspección', 'Inspección vehicular por semana.'),
  route('/hse/extintores', 'hse:read', 'Extintores', 'Control y vigencia de extintores.'),
  route('/hse/kits', 'hse:read', 'Kits de salud y botiquines', 'Control y vigencia de kits y botiquines.'),
  route('/hse/canastillas', 'hse:read', 'Canastillas y accesorios', 'Control de canastillas y accesorios.'),
  route('/hse/control-documental', 'hse:read', 'Control documental HSE', 'Documentos de HSE.'),
  // Recursos Humanos
  // Colaboradores y Puestos ya existen como registro de Recursos Humanos: esta ruta del spec lleva a esa pantalla.
  route('/rh/colaboradores', 'hr:read', 'Colaboradores', 'Altas, bajas, datos y documentos del personal.',
    <Navigate to="/centro-admin/rh" replace />),
  route('/rh/capacitaciones', 'courses:read', 'Capacitaciones y exámenes', 'Calendario de cursos y exámenes médicos con asistentes.'),
  route('/rh/vehiculos', 'hr:read', 'Vehículos (lectura)', 'Consulta de vehículos.'),
  // Campo
  route('/campo/reparaciones', 'repairs:capture', 'Informes de reparación', 'Proyecto, aerogenerador, pala y daño con captura por proceso.'),
  route('/campo/reparaciones/:damageId', 'repairs:capture', 'Detalle de daño', 'Captura del daño por proceso, con fotos y materiales.'),
  // Portal de soporte (todo el personal): reportar, «Mis tickets» y seguimiento
  route('/soporte', 'tickets:report', 'Portal de soporte', 'Reporta un problema y da seguimiento a tus tickets.',
    page(() => import('@/pages/soporte/SupportPortalPage'))),
  route('/soporte/nuevo', 'tickets:report', 'Reportar un problema', 'Título, qué pasó, parte del sistema y archivos adjuntos.',
    page(() => import('@/pages/soporte/SupportNewTicketPage'))),
  route('/soporte/:id', 'tickets:report', 'Detalle de ticket', 'Reporte original, progreso y respuestas de TI.',
    page(() => import('@/pages/soporte/SupportTicketPage'))),
  // TI
  route('/ti/tickets','tickets:manage', 'Tickets', 'Bandeja de incidencias con severidad, módulo y reportante.',
    page(() => import('@/pages/ti/TicketsPage'))),
  route('/ti/tickets/:id', 'tickets:manage', 'Detalle de ticket', 'Contexto, conversación y atención de un ticket.',
    page(() => import('@/pages/ti/TicketDetailPage'))),
  route('/ti/aprobaciones', 'changes:approve', 'Aprobación de cambios', 'Cambios propuestos por desarrollo con comparación antes y después.'),
]);
