// Comparaciones de rol compartidas por las páginas. Son funciones puras sobre el rol fino de la cuenta
// (`effectiveRoleKey` de usePermissions: 'ti_lead', 'hse', 'repairer'… o 'client').

// Puede editar el personal: cualquier cuenta con rol fino que no sea de cliente (sin rol, no).
export const canEditByRole = (roleKey) => Boolean(roleKey) && roleKey !== "client";

// Es cliente (solo lectura).
export const isClientRole = (roleKey) => roleKey === "client";
