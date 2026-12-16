// Catálogo TEMPORAL de permisos `modulo:accion` por rol (espejo de plan-de-trabajo.md §4 y de la futura tabla
// private.role_permissions). Misma forma (string[]) que devolverá my_permissions(): al migrar no cambia la UI.
// La lista solo decide qué se MUESTRA; la seguridad real sigue siendo la RLS del usuario real.

export const ROLE_KEYS = Object.freeze([
  'ti_lead', 'ti_dev', 'planner_palas', 'planner_mtto', 'supervisor', 'coord_palas', 'comercial',
  'gestor_doc', 'quality', 'hse', 'hr_admin', 'repairer', 'auxiliar', 'client',
]);

// Textos en español; quien los muestre los pasa por tx().
export const ROLE_LABELS = Object.freeze({
  ti_lead: 'Master Dev',
  ti_dev: 'Desarrollador',
  planner_palas: 'Planner palas',
  planner_mtto: 'Planner mantenimiento',
  supervisor: 'Supervisor',
  coord_palas: 'Coordinador palas',
  comercial: 'Gestor comercial',
  gestor_doc: 'Gestor documental',
  quality: 'Calidad',
  hse: 'HSE',
  hr_admin: 'Recursos Humanos',
  repairer: 'Técnico',
  auxiliar: 'Auxiliar de reparación de palas',
  client: 'Cliente',
});

// Permiso (o lista: cualquiera) que exige cada sección del menú. Los ids son los de SideNav.dc.html.
export const SECTION_PERMISSIONS = Object.freeze({
  proyectos: 'projects:read',
  gantt: 'planning:read',
  reportes: 'field_reports:read',
  revision: ['repair_reviews:approve', 'repair_reviews:read_published'],
  insp: 'inspections:read',
  campo: 'repairs:capture',
  aprob: 'projects:approve_commercial',
  docpend: 'documents:read',
  docveh: ['documents:read', 'vehicles:read'],
  doccol: 'documents:read',
  drive: 'documents:read',
  calrep: 'quality:read',
  calkpi: 'quality:read',
  calctrl: 'quality:read',
  caldoc: 'quality:read',
  calenc: 'quality:read',
  hsecum: 'hse:read',
  hsecal: 'hse:read',
  hseveh: 'hse:read',
  hseext: 'hse:read',
  hsekit: 'hse:read',
  hsecan: 'hse:read',
  hsedoc: 'hse:read',
  rhcol: 'hr:read',
  rhcap: 'courses:read',
  rhveh: 'hr:read',
  parques: 'catalogs:parques:read',
  fabricantes: 'catalogs:fabricantes:read',
  componentes: 'catalogs:componentes:read',
  clientes: 'catalogs:clientes:read',
  materiales: 'catalogs:materiales:read',
  servicios: 'catalogs:servicios:read',
  tickets: 'tickets:manage',
  aprobaciones: 'changes:approve',
  auditoria: 'audit:read',
});

const rw = (module) => [`${module}:read`, `${module}:write`];
const catalogs = (ids, write = true) =>
  ids.flatMap((id) => (write ? rw(`catalogs:${id}`) : [`catalogs:${id}:read`]));

const CATALOGS_OPS = ['parques', 'fabricantes', 'componentes', 'clientes', 'servicios'];

// Permisos validados por Operaciones y Enrique (per_01, 16-dic-2026); la base tiene la misma lista en role_permissions.
const TI_DEV = [
  ...rw('projects'), 'projects:approve_commercial', ...rw('planning'), 'field_reports:read',
  ...rw('inspections'), 'repairs:capture', ...rw('documents'), ...rw('vehicles'),
  ...rw('quality'), ...rw('hse'), ...rw('hr'), ...rw('courses'),
  ...catalogs([...CATALOGS_OPS, 'materiales']), 'tickets:manage', 'audit:read',
];

// Todo el personal puede reportar un problema (spec: «todos excepto cliente»; la base también lo exige).
const REPORT = 'tickets:report';

const BASE_PERMISSIONS = Object.freeze({
  ti_dev: TI_DEV,
  ti_lead: [...TI_DEV, 'repair_reviews:approve', 'repair_reviews:read_published', 'changes:approve'],
  planner_palas: [
    ...rw('projects'), ...rw('planning'), 'field_reports:read', 'repair_reviews:approve', ...rw('inspections'),
    ...catalogs([...CATALOGS_OPS, 'materiales']),
  ],
  planner_mtto: [...rw('projects'), ...rw('planning'), 'field_reports:read', ...catalogs([...CATALOGS_OPS, 'materiales'])],
  supervisor: [...rw('projects'), 'planning:read', ...rw('inspections'), ...catalogs(CATALOGS_OPS)],
  coord_palas: [
    'projects:read', 'planning:read', 'repair_reviews:approve', 'repair_reviews:read_published', ...rw('inspections'),
    'repairs:capture', ...catalogs(['parques', 'fabricantes', 'componentes', 'materiales', 'servicios']),
  ],
  comercial: [...rw('projects'), 'planning:read', 'projects:approve_commercial'],
  gestor_doc: ['projects:read', ...rw('documents'), ...rw('vehicles'), 'courses:read'],
  quality: ['projects:read', 'repair_reviews:approve', 'repairs:capture', ...rw('quality'), ...catalogs(['materiales'], false)],
  hse: ['projects:read', ...rw('hse'), 'vehicles:read'],
  hr_admin: ['projects:read', ...rw('hr'), ...rw('courses'), 'courses:approve', 'vehicles:read', 'documents:read'],
  repairer: ['projects:read', 'repairs:capture', 'repair_reviews:read_published'],
  auxiliar: ['projects:read', 'repairs:capture'],
  client: ['inspections:read', 'repair_reviews:read_published'],
});

const ROLE_PERMISSIONS = Object.freeze(
  Object.fromEntries(
    Object.entries(BASE_PERMISSIONS).map(([role, perms]) => [role, role === 'client' ? perms : [...perms, REPORT]]),
  ),
);

// Mapeo temporal de los roles actuales (user_profiles/staff_members) a las claves del spec.
// `management` sin sub-rol conocido NO recibe un rol (fallo cerrado: sin permisos).
const MANAGEMENT_BY_SUBROLE = Object.freeze({ administrative: 'supervisor', hr: 'hr_admin', quality: 'quality' });
const BY_ROLE = Object.freeze({ dev: 'ti_lead', technician: 'repairer', client: 'client' });

export const roleKeyFor = (role, subRole) => {
  if (role === 'management') return MANAGEMENT_BY_SUBROLE[subRole] ?? null;
  return BY_ROLE[role] ?? null;
};

export const permissionsFor = (roleKey) => [...(ROLE_PERMISSIONS[roleKey] ?? [])];

// ¿Tiene el permiso (o alguno de la lista)? Sin permiso definido → false.
export const can = (permissions, permission) => {
  if (!permission || !permissions?.length) return false;
  const wanted = Array.isArray(permission) ? permission : [permission];
  return wanted.some((p) => permissions.includes(p));
};

// Rol heredado (dev/management/technician/client) equivalente a una clave: conserva la visibilidad que ya
// tenían los ítems del menú que dependen del rol heredado y se ve bien con «Ver como».
const LEGACY_BY_KEY = Object.freeze({
  ti_lead: 'dev', ti_dev: 'dev', planner_palas: 'management', planner_mtto: 'management', supervisor: 'management',
  coord_palas: 'management', comercial: 'management', gestor_doc: 'management', quality: 'technician',
  hse: 'technician', hr_admin: 'management', repairer: 'technician', auxiliar: 'technician', client: 'client',
});

// Categoría que se muestra junto al rol: «Administrativo» (planners, supervisor, coordinador, comercial, gestor documental)
// y «Gerencia» (RH). HSE, Calidad, TI, técnicos y clientes no llevan categoría.
const ADMIN_CATEGORY_KEYS = Object.freeze(['planner_palas', 'planner_mtto', 'supervisor', 'coord_palas', 'comercial', 'gestor_doc']);
export const roleCategoryFor = (roleKey) =>
  ADMIN_CATEGORY_KEYS.includes(roleKey) ? 'Administrativo' : roleKey === 'hr_admin' ? 'Gerencia' : null;

export const legacyRoleFor =(roleKey) => LEGACY_BY_KEY[roleKey] ?? null;
