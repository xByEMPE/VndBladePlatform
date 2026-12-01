// Comparaciones de rol compartidas por las páginas. Son funciones puras sobre el texto del rol
// que devuelve useRolePermissions ("management", "technician" o "client", más "dev").

// Puede editar quien es administrador o técnico.
export const canEditByRole = (role) => role === "management" || role === "dev" || role === "technician";

// Es cliente (solo lectura).
export const isClientRole = (role) => role === "client";
