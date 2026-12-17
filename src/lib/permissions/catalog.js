// Roles, nombres y qué permiso abre cada sección del menú. Los PERMISOS de cada rol no salen de aquí: el portal los
// pide a la base con my_permissions() (role_permissions, la misma lista que usa la RLS; §1.4 paso 2) y, si no llegan,
// la cuenta queda sin permisos (falla cerrado). La lista validada de permisos por rol vive en
// docker/local-db/modelo/permisos_por_rol.mjs (semillas y pruebas de base), ya no en la app.
// Esto solo decide qué se MUESTRA; la seguridad real sigue siendo la RLS del usuario real.

export const ROLE_KEYS = Object.freeze([
  'ti_lead', 'ti_dev', 'direccion', 'planner_palas', 'planner_mtto', 'supervisor', 'coord_palas', 'comercial',
  'gestor_doc', 'quality', 'hse', 'hse_aux', 'almacen', 'hr_admin', 'repairer', 'auxiliar', 'client',
]);

// Textos en español; quien los muestre los pasa por tx().
export const ROLE_LABELS = Object.freeze({
  ti_lead: 'Master Dev',
  ti_dev: 'Desarrollador',
  direccion: 'Dirección general', // «Dirección» a secas ya es «Address» (domicilio) en literals.en.json
  planner_palas: 'Planner palas',
  planner_mtto: 'Planner mantenimiento',
  supervisor: 'Supervisor',
  coord_palas: 'Coordinador palas',
  comercial: 'Gestor comercial',
  gestor_doc: 'Gestor documental',
  quality: 'Calidad',
  hse: 'HSE',
  hse_aux: 'Auxiliar de seguridad',
  almacen: 'Almacén',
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
  capture: 'inspections:read', // Inspecciones LPS (además, solo personal: el cliente no la ve)
  wtg: 'inspections:write', // Generador WTG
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

// Gestión de usuarios (per_05, RN-PER-04): solo RH y TI; eliminar, solo RH y el Master Dev (RN-CTA-08).
// Cualquiera de estos abre la pantalla «Gestión de usuarios».
export const USERS_PERMISSIONS = Object.freeze(['users:create', 'users:assign_role', 'users:change_email', 'users:delete']);

// Claves de rol fino del equipo de TI (Master Dev y desarrolladores).
export const TI_ROLE_KEYS = Object.freeze(['ti_lead', 'ti_dev']);

// ¿Tiene el permiso (o alguno de la lista)? Sin permiso definido → false.
export const can = (permissions, permission) => {
  if (!permission || !permissions?.length) return false;
  const wanted = Array.isArray(permission) ? permission : [permission];
  return wanted.some((p) => permissions.includes(p));
};

// Categoría que se muestra junto al rol: «Administrativo» (planners, supervisor, coordinador, comercial, gestor documental,
// almacén) y «Gerencia» (RH y Dirección). HSE, Calidad, TI, técnicos y clientes no llevan categoría.
const ADMIN_CATEGORY_KEYS = Object.freeze(['planner_palas', 'planner_mtto', 'supervisor', 'coord_palas', 'comercial', 'gestor_doc', 'almacen']);
const MANAGEMENT_CATEGORY_KEYS = Object.freeze(['hr_admin', 'direccion']);
export const roleCategoryFor = (roleKey) =>
  ADMIN_CATEGORY_KEYS.includes(roleKey) ? 'Administrativo' : MANAGEMENT_CATEGORY_KEYS.includes(roleKey) ? 'Gerencia' : null;
