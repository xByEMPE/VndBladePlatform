import {
  Activity, Award, BarChart3, BookOpen, Calendar, Camera, ClipboardCheck, Database, FileCheck2, FileText, Folder,
  FolderKanban, GanttChart, GitMerge, GraduationCap, HardHat, ListChecks, Shield, ShieldCheck, Sliders, Stamp,
  Ticket, Truck, Users, Wrench,
} from 'lucide-react';
import { getVisibleRegistries } from '@/config/adminRegistries';
import { SECTION_PERMISSIONS, can } from '@/lib/permissions/catalog';

// Menú por hubs (departamentos). Un ítem se muestra si:
//  - tiene `section` y el rol efectivo tiene el permiso de esa sección (SECTION_PERMISSIONS), o
//  - tiene `legacyRoles` (ítems que ya existían) y el rol heredado equivalente está en la lista.
// Los textos son claves en español: quien los pinta los pasa por tx().
const LEGACY_ALL = ['dev', 'management', 'technician', 'client'];
const LEGACY_ADMIN = ['dev', 'management'];

const OPS = [
  { id: 'proyectos', to: '/operaciones/proyectos', label: 'Proyectos', icon: FolderKanban, section: 'proyectos' },
  { id: 'gantt', to: '/operaciones/planeacion', label: 'Planeación (Gantt)', icon: GanttChart, section: 'gantt' },
  { id: 'reportes', to: '/operaciones/reportes', label: 'Reportes diarios y semanales', icon: FileText, section: 'reportes' },
  {
    id: 'revision', to: '/operaciones/revision', label: 'Revisión de reparaciones', icon: ClipboardCheck, section: 'revision',
    labelByRole: { client: 'Reparaciones publicadas' },
  },
  { id: 'insp', to: '/projects', label: 'Inspecciones de Palas', icon: Shield, legacyRoles: LEGACY_ADMIN },
  { id: 'progress', to: '/progress', label: 'Progreso General', icon: BarChart3, legacyRoles: LEGACY_ALL },
  { id: 'reports-portal', to: '/reports-portal', label: 'Portal de Reportes', icon: BookOpen, legacyRoles: LEGACY_ALL },
  { id: 'capture', to: '/capture', label: 'Inspecciones LPS', icon: ShieldCheck, legacyRoles: LEGACY_ADMIN },
  { id: 'wtg', to: '/wtg-generator', label: 'Generador WTG', icon: Sliders, legacyRoles: LEGACY_ADMIN },
  {
    id: 'campo', to: '/campo/reparaciones', label: 'Informes de reparación', icon: Camera, section: 'campo',
    labelByRole: { repairer: 'Mis informes de reparación', auxiliar: 'Mis informes de reparación' },
  },
];

export const HUBS = Object.freeze([
  { id: 'ops', label: 'Operaciones', icon: Activity, items: OPS },
  {
    id: 'com', label: 'Comercial', icon: Stamp,
    items: [{ id: 'aprob', to: '/comercial/aprobaciones', label: 'Aprobaciones', icon: Stamp, section: 'aprob' }],
  },
  {
    id: 'doc', label: 'Documentación', icon: FileCheck2,
    items: [
      { id: 'docpend', to: '/documentacion/pendientes', label: 'Pendientes de carga', icon: ClipboardCheck, section: 'docpend' },
      { id: 'docveh', to: '/documentacion/vehiculos', label: 'Vehículos', icon: Truck, section: 'docveh', labelByRole: { hse: 'Vehículos (lectura)' } },
      { id: 'doccol', to: '/documentacion/colaboradores', label: 'Colaboradores', icon: Users, section: 'doccol' },
      { id: 'drive', to: '/documentacion/drive', label: 'Drive', icon: Folder, section: 'drive' },
    ],
  },
  {
    id: 'cal', label: 'Calidad', icon: Award,
    items: [
      { id: 'calrep', to: '/calidad/reportes', label: 'Reportes de reparación', icon: FileText, section: 'calrep' },
      { id: 'calkpi', to: '/calidad/kpi', label: 'KPI', icon: Award, section: 'calkpi' },
      { id: 'calctrl', to: '/calidad/control-reparaciones', label: 'Control de reparaciones', icon: ClipboardCheck, section: 'calctrl' },
      { id: 'caldoc', to: '/calidad/documentos', label: 'Documentos controlados', icon: FileCheck2, section: 'caldoc' },
      { id: 'calenc', to: '/calidad/encuestas', label: 'Encuestas', icon: ListChecks, section: 'calenc' },
    ],
  },
  {
    id: 'hse', label: 'HSE', icon: HardHat,
    items: [
      { id: 'hsecum', to: '/hse/cumplimiento', label: 'Cumplimiento mensual', icon: Shield, section: 'hsecum' },
      { id: 'hsecal', to: '/hse/calendario', label: 'Calendario SST', icon: Calendar, section: 'hsecal' },
      { id: 'hseveh', to: '/hse/vehiculos', label: 'Vehículos e inspección', icon: Truck, section: 'hseveh' },
      { id: 'hseext', to: '/hse/extintores', label: 'Extintores', icon: Shield, section: 'hseext' },
      { id: 'hsekit', to: '/hse/kits', label: 'Kits de salud y botiquines', icon: Shield, section: 'hsekit' },
      { id: 'hsecan', to: '/hse/canastillas', label: 'Canastillas y accesorios', icon: Wrench, section: 'hsecan' },
      { id: 'hsedoc', to: '/hse/control-documental', label: 'Control documental HSE', icon: FileCheck2, section: 'hsedoc' },
    ],
  },
  {
    id: 'rh', label: 'Recursos Humanos', icon: Users,
    items: [
      // Colaboradores y Puestos son el registro «rh» del Centro Administrativo: viven aquí, no en Catálogos.
      { id: 'rhcol', to: '/centro-admin/rh', label: 'Colaboradores', icon: Users, section: 'rhcol', registry: 'rh' },
      {
        id: 'rhcap', to: '/rh/capacitaciones', label: 'Capacitaciones y exámenes', icon: GraduationCap, section: 'rhcap',
        labelByRole: { repairer: 'Mis cursos y exámenes', auxiliar: 'Mis cursos y exámenes' },
      },
      { id: 'rhveh', to: '/rh/vehiculos', label: 'Vehículos (lectura)', icon: Truck, section: 'rhveh' },
    ],
  },
  { id: 'cat', label: 'Catálogos', icon: Database, items: [] }, // se arma con los registros permitidos
  {
    id: 'ti', label: 'TI', icon: Wrench,
    items: [
      { id: 'tickets', to: '/ti/tickets', label: 'Tickets', icon: Ticket, section: 'tickets' },
      { id: 'aprobaciones', to: '/ti/aprobaciones', label: 'Aprobación de cambios', icon: GitMerge, section: 'aprobaciones' },
      { id: 'auditoria', to: '/dev/auditoria', label: 'Auditoría', icon: ListChecks, section: 'auditoria' },
    ],
  },
]);

// Registro del Centro Administrativo → permiso de catálogo del rol.
const REGISTRY_PERMISSION = Object.freeze({
  pe: 'catalogs:parques:read', // Parques Eólicos = el catálogo «Parques» del spec
  fabricantes: 'catalogs:fabricantes:read',
  componentes: 'catalogs:componentes:read',
  cliente: 'catalogs:clientes:read',
  materiales: 'catalogs:materiales:read',
  servicios: 'catalogs:servicios:read',
});

// Registros del Centro Administrativo que NO van en Catálogos porque tienen su propio apartado.
const OWN_HUB_REGISTRIES = Object.freeze(['rh']);

const itemVisible = (item, { permissions, legacyRole, registryIds }) => {
  // Un ítem que abre un registro solo aparece si la base le da acceso a ese registro (my_registry_access).
  if (item.registry && !registryIds.includes(item.registry)) return false;
  if (item.section) return can(permissions, SECTION_PERMISSIONS[item.section]);
  if (item.legacyRoles) return item.legacyRoles.includes(legacyRole);
  return false;
};

const catalogItems = ({ permissions, registryIds }) =>
  getVisibleRegistries(registryIds)
    .filter((r) => !OWN_HUB_REGISTRIES.includes(r.id))
    .filter((r) => can(permissions, REGISTRY_PERMISSION[r.id] ?? `catalogs:${r.id}:read`))
    .map((r) => ({ id: `cat-${r.id}`, to: `/centro-admin/${r.id}`, label: r.label, icon: r.icon }));

/**
 * Hubs visibles para un rol: oculta ítems sin permiso y hubs sin ítems.
 * @param {{ permissions: string[], legacyRole: string|null, roleKey: string|null, registryIds: string[] }} ctx
 * @returns {Array<{ id: string, label: string, icon: React.ElementType, items: Array<{ id, to, label, icon }> }>}
 */
export const getVisibleHubs = ({ permissions, legacyRole, roleKey, registryIds = [] }) =>
  HUBS.map((hub) => {
    const source = hub.id === 'cat' ? catalogItems({ permissions, registryIds }) : hub.items;
    const items = source
      .filter((item) => hub.id === 'cat' || itemVisible(item, { permissions, legacyRole, registryIds }))
      .map((item) => ({ ...item, label: item.labelByRole?.[roleKey] ?? item.label }));
    return { ...hub, items };
  }).filter((hub) => hub.items.length > 0);
