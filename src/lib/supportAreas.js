// «¿En qué parte del sistema ocurrió?» del Portal de soporte: solo las partes que la persona puede ver en su menú
// (las mismas secciones que le muestran los hubs del menú lateral para su rol), más las comunes a todos.
// El valor guardado en `tickets.module` es el texto legible («Operaciones · Proyectos»).

export const AREA_PANEL = 'Panel principal';
export const AREA_USERS = 'Gestión de usuarios';
export const AREA_NOTIFICATIONS = 'Notificaciones';
export const AREA_OTHER = 'Otra';

/**
 * Opciones para el selector, agrupadas por hub.
 * @param {Array<{ label: string, items: Array<{ label: string, to: string }> }>} hubs lo que devuelve getVisibleHubs para el rol
 * @param {{ canManageUsers?: boolean, translate?: (s: string) => string }} [opts]
 * @returns {{ top: Array<{ value: string, label: string, to?: string }>, groups: Array<{ label: string, items: Array<{ value: string, label: string, to: string }> }>, bottom: Array<{ value: string, label: string }> }}
 */
export const buildAreaOptions = (hubs, { canManageUsers = false, translate = (s) => s } = {}) => ({
  top: [{ value: AREA_PANEL, label: translate(AREA_PANEL), to: '/' }],
  groups: hubs.map((hub) => ({
    label: translate(hub.label),
    items: hub.items.map((item) => ({ value: `${hub.label} · ${item.label}`, label: translate(item.label), to: item.to })),
  })),
  bottom: [
    ...(canManageUsers ? [{ value: AREA_USERS, label: translate(AREA_USERS), to: '/settings' }] : []),
    { value: AREA_NOTIFICATIONS, label: translate(AREA_NOTIFICATIONS) },
    { value: AREA_OTHER, label: translate(AREA_OTHER) },
  ],
});

/** Todos los valores que se pueden elegir. */
export const areaValues = (options) => [...options.top, ...options.groups.flatMap((g) => g.items), ...options.bottom].map((o) => o.value);

/**
 * Parte del sistema que se propone al reportar desde una pantalla: la sección permitida cuya ruta es el prefijo más largo de
 * la ruta actual. «/» → Panel principal. Si la pantalla no corresponde a ninguna opción del rol, no se propone nada ('').
 */
export const areaForRoute = (route, options) => {
  const path = String(route ?? '');
  if (!path) return '';
  if (path === '/') return AREA_PANEL;
  const candidates = [...options.top, ...options.groups.flatMap((g) => g.items), ...options.bottom].filter((o) => o.to && o.to !== '/');
  const match = candidates
    .filter((o) => path === o.to || path.startsWith(`${o.to}/`))
    .sort((a, b) => b.to.length - a.to.length)[0];
  return match?.value ?? '';
};
