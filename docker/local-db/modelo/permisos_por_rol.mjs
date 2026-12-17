// Permisos «módulo:acción» de cada rol fino, validados por Operaciones y Enrique (per_01, 16-dic-2026).
// La base tiene la misma lista en role_permissions (my_permissions() la entrega al portal, la misma que usa la RLS).
// Esta lista ya NO la usa la app: sirve para generar las semillas y las pruebas de base (gen_base_seed.mjs) y para las
// pruebas del front que necesitan los permisos de un rol. La prueba docker/local-db/tests/19_… la compara con
// role_permissions para que no se separen.

const rw = (module) => [`${module}:read`, `${module}:write`];
const catalogs = (ids, write = true) =>
  ids.flatMap((id) => (write ? rw(`catalogs:${id}`) : [`catalogs:${id}:read`]));

const CATALOGS_OPS = ['parques', 'fabricantes', 'componentes', 'clientes', 'servicios'];

// Gestión de usuarios (per_05, RN-PER-04): solo RH y TI; eliminar, solo RH y el Master Dev (RN-CTA-08).
const USERS_MANAGE = ['users:create', 'users:assign_role', 'users:change_email'];

const TI_DEV = [
  ...rw('projects'), 'projects:approve_commercial', ...rw('planning'), 'field_reports:read',
  ...rw('inspections'), 'repairs:capture', ...rw('documents'), ...rw('vehicles'),
  ...rw('quality'), ...rw('hse'), ...rw('hr'), ...rw('courses'),
  ...catalogs([...CATALOGS_OPS, 'materiales']), 'tickets:manage', 'audit:read', ...USERS_MANAGE,
  'repairs:configure', 'field_reports:write', // per_06
  'repair_reviews:reopen', // per_07
  'system:configure', // rol_02: roles, permisos y catálogos del sistema (TI y RH)
];

// Todo el personal puede reportar un problema (spec: «todos excepto cliente»; la base también lo exige).
const REPORT = 'tickets:report';

export const BASE_PERMISSIONS = Object.freeze({
  ti_dev: TI_DEV,
  ti_lead: [...TI_DEV, 'repair_reviews:approve', 'repair_reviews:read_published', 'changes:approve', 'users:delete'],
  planner_palas: [
    ...rw('projects'), ...rw('planning'), 'field_reports:read', 'field_reports:write', 'repair_reviews:approve', ...rw('inspections'),
    ...catalogs([...CATALOGS_OPS, 'materiales']),
  ],
  planner_mtto: [...rw('projects'), ...rw('planning'), 'field_reports:read', 'field_reports:write', ...catalogs([...CATALOGS_OPS, 'materiales'])],
  supervisor: [...rw('projects'), 'planning:read', ...rw('inspections'), ...catalogs(CATALOGS_OPS)],
  coord_palas: [
    'projects:read', 'planning:read', 'repair_reviews:approve', 'repair_reviews:read_published', ...rw('inspections'),
    'repairs:capture', 'repairs:configure', 'repair_reviews:reopen', ...catalogs(['parques', 'fabricantes', 'componentes', 'materiales', 'servicios']),
  ],
  comercial: [...rw('projects'), 'planning:read', 'projects:approve_commercial'],
  gestor_doc: ['projects:read', ...rw('documents'), ...rw('vehicles'), 'courses:read'],
  quality: ['projects:read', 'repair_reviews:approve', 'repairs:capture', ...rw('quality'), ...catalogs(['materiales'], false)],
  hse: ['projects:read', ...rw('hse'), 'hse:read_health', 'vehicles:read', 'repair_reviews:read_published'], // RN-PER-03: lo liberado; hse_06: signos vitales
  // Roles de base_03: van sin los módulos que solo existen en el modelo nuevo (almacén, requisición, etc.)
  direccion: [
    'projects:read', 'planning:read', 'field_reports:read', 'inspections:read', 'documents:read', 'vehicles:read',
    'quality:read', 'hse:read', 'hr:read', 'courses:read', 'courses:approve',
  ],
  hse_aux: ['projects:read', ...rw('hse'), 'hse:read_health', 'vehicles:read', 'repair_reviews:read_published'],
  almacen: ['projects:read', ...catalogs(['materiales'])],
  hr_admin: [
    'projects:read', ...rw('hr'), ...rw('courses'), 'courses:approve', 'vehicles:read', 'documents:read',
    ...USERS_MANAGE, 'users:delete', 'system:configure', // rol_02
  ],
  repairer: ['projects:read', 'repairs:capture', 'repair_reviews:read_published'],
  auxiliar: ['projects:read', 'repairs:capture'],
  client: ['inspections:read', 'repair_reviews:read_published'],
});

export const ROLE_PERMISSIONS = Object.freeze(
  Object.fromEntries(
    Object.entries(BASE_PERMISSIONS).map(([role, perms]) => [role, role === 'client' ? perms : [...perms, REPORT]]),
  ),
);

/** Permisos de un rol fino (copia); un rol desconocido o vacío → []. */
export const permissionsFor = (roleKey) => [...(ROLE_PERMISSIONS[roleKey] ?? [])];
