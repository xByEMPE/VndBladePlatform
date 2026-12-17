/**
 * Qué puede hacer la cuenta con los proyectos de inspección. Lo decide el permiso de la base (no el rol): `can` es el
 * de usePermissions(). Qué proyectos ve cada cuenta lo decide la RLS (fetchFilteredProjects).
 */

/**
 * Crear, editar y borrar proyectos de inspección: «Inspecciones · Crear y editar» (per_09, RN-INS-01), lo mismo que
 * decide la base.
 * @param {(permission: string) => boolean} can
 * @returns {boolean}
 */
export const canEditProject = (can) => can('inspections:write');

/** @param {(permission: string) => boolean} can @returns {boolean} */
export const canDeleteProject = (can) => can('inspections:write');

/** @param {(permission: string) => boolean} can @returns {boolean} */
export const canCreateProject = (can) => can('inspections:write');

export default {
  canEditProject,
  canDeleteProject,
  canCreateProject,
};
