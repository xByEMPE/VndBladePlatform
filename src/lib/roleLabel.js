import { tx } from '@/i18n/tx';

export const DEFAULT_ROLE_LABEL = 'ADMINISTRADOR';

// Roles de userManagement.js (USER_ROLES) → etiqueta visible.
const ROLE_LABELS = Object.freeze({
  dev: "DESARROLLADOR",
  management: 'GERENCIA',
  technician: 'TÉCNICO',
  client: 'CLIENTE',
});

// Colores de la píldora de cada rol (texto, fondo tenue y borde del mismo color): tres roles con
// diferenciación cromática clara, solo con tokens. Strings estáticos completos para Tailwind (JIT).
const ROLE_CHIPS = Object.freeze({
  dev: 'text-role-dev bg-role-dev/10 border-role-dev/30',
  management: 'text-brand bg-brand/10 border-brand/30',
  technician: 'text-info bg-info/10 border-info/30',
  client: 'text-ink bg-ink/10 border-ink/25', // neutro: el verde pasó a Calidad (área Finanzas del organigrama)
  // Color por área del organigrama
  rh: 'text-area-rh bg-area-rh/10 border-area-rh/30',
  comercial: 'text-area-comercial bg-area-comercial/10 border-area-comercial/30',
  finanzas: 'text-area-finanzas bg-area-finanzas/10 border-area-finanzas/30',
  qhse: 'text-area-qhse bg-area-qhse/10 border-area-qhse/30',
  ops: 'text-area-ops bg-area-ops/10 border-area-ops/30',
});
const DEFAULT_ROLE_CHIP = 'text-ink-muted bg-surface-card border-line-subtle';

// Borde y anillo de foco del color de cada rol (para controles editables, p. ej. el selector de rol).
const ROLE_FOCUS = Object.freeze({
  dev: 'focus:border-role-dev/60 focus:ring-role-dev/30',
  management: 'focus:border-brand/60 focus:ring-brand/30',
  technician: 'focus:border-info/60 focus:ring-info/30',
  client: 'focus:border-ink/50 focus:ring-ink/25',
  rh: 'focus:border-area-rh/60 focus:ring-area-rh/30',
  comercial: 'focus:border-area-comercial/60 focus:ring-area-comercial/30',
  finanzas: 'focus:border-area-finanzas/60 focus:ring-area-finanzas/30',
  qhse: 'focus:border-area-qhse/60 focus:ring-area-qhse/30',
  ops: 'focus:border-area-ops/60 focus:ring-area-ops/30',
});

/** Clases de foco del color de un rol; un rol desconocido usa el foco dorado estándar. */
export const getRoleFocus = (role) =>
  ROLE_FOCUS[String(role ?? '').toLowerCase()] ?? 'focus:border-brand/60 focus:ring-brand/30';

// Color de cada rol según el área del organigrama. Calidad (sin área propia en el organigrama) toma el verde de Finanzas.
const CHIP_BY_ROLE_KEY = Object.freeze({
  ti_lead: 'dev', ti_dev: 'dev',
  hr_admin: 'rh',
  comercial: 'comercial',
  quality: 'finanzas',
  hse: 'qhse', gestor_doc: 'qhse',
  planner_palas: 'ops', planner_mtto: 'ops', supervisor: 'ops', coord_palas: 'ops',
  repairer: 'technician', auxiliar: 'technician',
  client: 'client',
});

/** Tipo de píldora de un rol fino (color por área); una clave desconocida cae al rol heredado. */
export const chipKindFor = (roleKey, legacyRole) => CHIP_BY_ROLE_KEY[roleKey] ?? legacyRole ?? '';

/** Clases de color de la píldora de un rol; un rol desconocido usa el estilo neutro. */
export const getRoleChip = (role) => ROLE_CHIPS[String(role ?? '').toLowerCase()] ?? DEFAULT_ROLE_CHIP;

/**
 * Etiqueta del rol en mayúsculas. Equivale a
 * `(role || 'ADMINISTRADOR').toUpperCase()`, pero traduce los roles conocidos
 * (p. ej. 'management' → 'GERENCIA' en vez de 'MANAGEMENT').
 * Es solo presentación: no concede ni revoca permisos.
 */
export const getRoleLabel = (role) => {
  const value = String(role || DEFAULT_ROLE_LABEL);
  const known = ROLE_LABELS[value.toLowerCase()];
  return known ? tx(known) : value.toUpperCase(); // se traduce al idioma activo
};

const ROLE_NAMES = Object.freeze({
  dev: 'Desarrollador',
  management: 'Gerencia',
  technician: 'Técnico',
  client: 'Cliente',
});

const SUB_ROLE_NAMES = Object.freeze({
  administrative: 'Administrativo',
  hr: 'RH',
  quality: 'Calidad',
});

/** Nombre del sub-rol de management en el idioma activo; un valor desconocido se devuelve tal cual. */
export const getSubRoleName = (subRole) => {
  const known = SUB_ROLE_NAMES[String(subRole ?? '').toLowerCase()];
  return known ? tx(known) : String(subRole ?? '');
};

/** Sub-roles asignables, en el orden en que se ofrecen en los selectores. */
export const SUB_ROLE_VALUES = Object.freeze(Object.keys(SUB_ROLE_NAMES));

/** Cabecera del usuario: «GERENCIA · RH» para management con sub-rol; el resto, solo la etiqueta del rol. */
export const getRoleLabelWithSubRole = (role, subRole) =>
  subRole ? `${getRoleLabel(role)} · ${getSubRoleName(subRole).toUpperCase()}` : getRoleLabel(role);

/** Nombre del rol con mayúscula inicial en el idioma activo (p. ej. 'dev' → 'Desarrollador' / 'Developer'). */
export const getRoleName = (role) => {
  const known = ROLE_NAMES[String(role ?? '').toLowerCase()];
  return known ? tx(known) : String(role ?? ''); // se traduce al idioma activo
};
