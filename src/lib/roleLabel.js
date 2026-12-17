import { tx } from '@/i18n/tx';
import { ROLE_LABELS as FINE_ROLE_LABELS } from '@/lib/permissions/catalog';

export const DEFAULT_ROLE_LABEL = 'ADMINISTRADOR';

// Roles de antes del rol fino (dev/management/technician/client) → etiqueta visible. Ya no los usa la app para decidir
// nada: se conservan para mostrar registros históricos (p. ej. la bitácora de auditoría guarda el rol del momento).
const LEGACY_ROLE_LABELS = Object.freeze({
  dev: "DESARROLLADOR",
  management: 'GERENCIA',
  technician: 'TÉCNICO',
  client: 'CLIENTE',
});

// Colores de la píldora de cada tipo (texto, fondo tenue y borde del mismo color), solo con tokens. Strings estáticos
// completos para Tailwind (JIT). Las claves son tipos de color, no roles: cada rol fino elige el suyo en CHIP_BY_ROLE_KEY.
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

// Borde y anillo de foco del color de cada tipo (para controles editables, p. ej. el selector de rol).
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

/** Clases de foco del color de un tipo de píldora; uno desconocido usa el foco dorado estándar. */
export const getRoleFocus = (role) =>
  ROLE_FOCUS[String(role ?? '').toLowerCase()] ?? 'focus:border-brand/60 focus:ring-brand/30';

// Color de cada rol según el área del organigrama. Calidad (sin área propia en el organigrama) toma el verde de Finanzas.
// Dirección, Almacén y Auxiliar de seguridad conservan el dorado que ya mostraban en «Gestión de usuarios».
const CHIP_BY_ROLE_KEY = Object.freeze({
  ti_lead: 'dev', ti_dev: 'dev',
  hr_admin: 'rh',
  comercial: 'comercial',
  quality: 'finanzas',
  hse: 'qhse', gestor_doc: 'qhse',
  planner_palas: 'ops', planner_mtto: 'ops', supervisor: 'ops', coord_palas: 'ops',
  repairer: 'technician', auxiliar: 'technician',
  direccion: 'management', almacen: 'management', hse_aux: 'management',
  client: 'client',
});

/** Tipo de píldora de un rol fino (color por área); una clave desconocida o vacía usa `fallback` (por defecto, neutro). */
export const chipKindFor = (roleKey, fallback = '') => CHIP_BY_ROLE_KEY[roleKey] ?? fallback;

/** Clases de color de la píldora de un tipo; uno desconocido usa el estilo neutro. */
export const getRoleChip = (role) => ROLE_CHIPS[String(role ?? '').toLowerCase()] ?? DEFAULT_ROLE_CHIP;

/**
 * Etiqueta del rol en mayúsculas, en el idioma activo. Entiende el rol fino ('hse' → 'HSE', 'repairer' → 'TÉCNICO') y,
 * para registros históricos, los roles de antes ('management' → 'GERENCIA'); otro valor se devuelve en mayúsculas y sin
 * rol, 'ADMINISTRADOR'. Es solo presentación: no concede ni revoca permisos.
 */
export const getRoleLabel = (role) => {
  const value = String(role || DEFAULT_ROLE_LABEL);
  const fine = FINE_ROLE_LABELS[value];
  if (fine) return String(tx(fine)).toUpperCase();
  const legacy = LEGACY_ROLE_LABELS[value.toLowerCase()];
  return legacy ? tx(legacy) : value.toUpperCase(); // se traduce al idioma activo
};

// Nombres de los roles de antes del rol fino, para registros históricos (la bitácora guarda el rol del momento).
const LEGACY_ROLE_NAMES = Object.freeze({
  dev: 'Desarrollador',
  management: 'Gerencia',
  technician: 'Técnico',
  client: 'Cliente',
});

/**
 * Nombre del rol con mayúscula inicial en el idioma activo: el rol fino ('ti_dev' → 'Desarrollador', 'hse' → 'HSE') o,
 * para registros históricos, un rol de antes ('management' → 'Gerencia'). Un valor desconocido se devuelve tal cual.
 */
export const getRoleName = (role) => {
  const value = String(role ?? '');
  const known = FINE_ROLE_LABELS[value] ?? LEGACY_ROLE_NAMES[value.toLowerCase()];
  return known ? tx(known) : value; // se traduce al idioma activo
};
