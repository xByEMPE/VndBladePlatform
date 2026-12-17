// Datos del bloque Base: roles y nombres de src/lib/permissions/catalog.js (los que muestra el front) y permisos de cada
// rol de permisos_por_rol.mjs (la lista validada por Operaciones; la app ya no la usa, la pide a la base).
// Uso: node gen_base_seed.mjs <ruta a catalog.js> <seed|test>
//   seed → INSERT de role_keys, app_modules, module_actions y role_permissions
//   test → arreglos esperados por rol para la prueba (mismo orden que array_agg(... ORDER BY 1))
import { pathToFileURL } from 'node:url';
import { permissionsFor } from './permisos_por_rol.mjs';

const [, , CATALOG, MODE] = process.argv;
const { ROLE_KEYS, ROLE_LABELS } = await import(pathToFileURL(CATALOG).href);

const ROLE_AREA = {
  ti_lead: 'TI', ti_dev: 'TI', planner_palas: 'Operaciones', planner_mtto: 'Operaciones', supervisor: 'Operaciones',
  coord_palas: 'Operaciones', comercial: 'Comercial', gestor_doc: 'Documentación', quality: 'Calidad', hse: 'HSE',
  hr_admin: 'Recursos Humanos', repairer: 'Operaciones', auxiliar: 'Operaciones', client: null,
  // roles de base_03 (mismas áreas que role_keys)
  direccion: 'Dirección', almacen: 'Finanzas', hse_aux: 'HSE',
};
// Hubs = los del menú (navigation.js): ops, com, doc, cal, hse, rh, cat; sis = sistema (tickets, cambios, auditoría).
const MODULES = {
  projects: ['Proyectos', 'ops'], planning: ['Planeación', 'ops'], field_reports: ['Reportes diarios y semanales', 'ops'],
  repair_reviews: ['Revisión de reparaciones', 'ops'], inspections: ['Inspecciones de palas', 'ops'],
  repairs: ['Informes de reparación', 'ops'], documents: ['Documentación', 'doc'], vehicles: ['Vehículos', 'doc'],
  quality: ['Calidad', 'cal'], hse: ['HSE', 'hse'], hr: ['Recursos Humanos', 'rh'], courses: ['Capacitación', 'rh'],
  'catalogs:parques': ['Parques eólicos', 'cat'], 'catalogs:fabricantes': ['Fabricantes', 'cat'],
  'catalogs:componentes': ['Componentes', 'cat'], 'catalogs:clientes': ['Clientes', 'cat'],
  'catalogs:materiales': ['Materiales', 'cat'], 'catalogs:servicios': ['Servicios', 'cat'],
  tickets: ['Tickets de soporte', 'sis'], changes: ['Aprobación de cambios', 'sis'], audit: ['Auditoría', 'sis'],
  users: ['Usuarios', 'sis'], // per_05
  system: ['Sistema', 'sis'], // rol_02

  // Rutas que hoy se habilitan por cuenta (user_modules / allowed_modules)
  progress: ['Progreso general', 'ops'], capture: ['Inspecciones LPS', 'ops'],
  'reports-portal': ['Portal de reportes', 'ops'], 'wtg-generator': ['Generador WTG', 'ops'],
};
const ACTIONS = {
  read: 'Consultar', write: 'Crear y editar', approve: 'Aprobar', approve_commercial: 'Dar el aprobado comercial',
  read_published: 'Consultar lo publicado', capture: 'Capturar en campo', manage: 'Atender', report: 'Reportar un problema',
  // per_05 (usuarios)
  create: 'Dar de alta accesos de personal', assign_role: 'Asignar roles', change_email: 'Cambiar el correo de un cliente',
  delete: 'Eliminar usuarios',
  configure: 'Configurar la app de campo', // per_06
  reopen: 'Reabrir un daño finalizado', // per_07
};

const split = (p) => { const i = p.lastIndexOf(':'); return [p.slice(0, i), p.slice(i + 1)]; };
const lit = (v) => (v == null ? 'NULL' : `'${String(v).replace(/'/g, "''")}'`);
const perms = Object.fromEntries(ROLE_KEYS.map((r) => [r, [...new Set(permissionsFor(r))].sort()]));
const pairs = [...new Set(Object.values(perms).flat())].sort().map(split);

for (const [m, a] of pairs) {
  if (!MODULES[m]) throw new Error(`Módulo sin nombre: ${m}`);
  if (!ACTIONS[a]) throw new Error(`Acción sin descripción: ${a}`);
}
for (const r of ROLE_KEYS) if (!(r in ROLE_AREA)) throw new Error(`Rol sin área: ${r}`);

if (MODE === 'seed') {
  const rows = (arr) => arr.map((x) => `  (${x.map(lit).join(', ')})`).join(',\n');
  console.log(`INSERT INTO public.role_keys (key, name, area) VALUES\n${rows(ROLE_KEYS.map((r) => [r, ROLE_LABELS[r], ROLE_AREA[r]]))};\n`);
  console.log(`INSERT INTO public.app_modules (code, name, hub) VALUES\n${rows(Object.entries(MODULES).map(([c, [n, h]]) => [c, n, h]))};\n`);
  console.log(`INSERT INTO public.module_actions (module_code, action, description) VALUES\n${rows(pairs.map(([m, a]) => [m, a, ACTIONS[a]]))};\n`);
  const rp = ROLE_KEYS.flatMap((r) => perms[r].map((p) => [r, ...split(p)]));
  console.log(`INSERT INTO public.role_permissions (role_key, module_code, action) VALUES\n${rows(rp)};`);
  console.error(`roles ${ROLE_KEYS.length} · módulos ${Object.keys(MODULES).length} · acciones ${pairs.length} · permisos ${rp.length}`);
} else {
  for (const r of ROLE_KEYS) console.log(`    (${lit(r)}, ARRAY[${perms[r].map(lit).join(', ')}]::text[]),`);
}
