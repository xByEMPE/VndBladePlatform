import { supabase } from '@/lib/supabase';

// Roles técnicos de los colaboradores (rh_06): catálogo `technician_roles` y roles por persona en
// `collaborator_technician_roles`. Solo aplican al puesto Técnico de mantenimiento: el puesto cuyo rol de plataforma es
// 'repairer' (tabla `job_position_roles`). La base impide un rol fuera de ese puesto y más de un rol por grupo
// (un solo nivel de verticales).

export const TECHNICIAN_POSITION_ROLE_KEY = 'repairer';

const fail = (error) => {
  throw new Error(error?.message || 'Error al consultar la base de datos');
};

/** Códigos marcados en el valor del formulario `{ [grupo]: código | '' }`. */
export const selectedRoleCodes = (value) => Object.values(value ?? {}).filter(Boolean);

/** Catálogo agrupado (en el orden del catálogo): `[{ group, roles: [{ code, name }] }]`. */
export const groupRoles = (catalog) => {
  const groups = new Map();
  for (const r of catalog) {
    if (!groups.has(r.role_group)) groups.set(r.role_group, []);
    groups.get(r.role_group).push({ code: r.code, name: r.name });
  }
  return [...groups].map(([group, roles]) => ({ group, roles }));
};

const repository = {
  /** Catálogo de roles técnicos en su orden. */
  async listCatalog() {
    const { data, error } = await supabase.from('technician_roles').select('code, name, role_group, sort_order').order('sort_order');
    if (error) fail(error);
    return data ?? [];
  },

  /** Ids de los puestos donde aplican los roles técnicos (Técnico de mantenimiento). */
  async listTechnicianPositionIds() {
    const { data, error } = await supabase.from('job_position_roles').select('job_position_id').eq('role_key', TECHNICIAN_POSITION_ROLE_KEY);
    if (error) fail(error);
    return new Set((data ?? []).map((r) => r.job_position_id));
  },

  /**
   * Deja al colaborador exactamente con esos roles: primero quita los desmarcados (así un cambio de nivel no choca con
   * «un nivel por grupo») y luego agrega los nuevos. Sin códigos, queda en N/A.
   */
  async replaceCollaboratorRoles(collaboratorId, codes) {
    const remove = supabase.from('collaborator_technician_roles').delete().eq('collaborator_id', collaboratorId);
    const { error: removeError } = await (codes.length ? remove.not('role_code', 'in', `(${codes.join(',')})`) : remove);
    if (removeError) fail(removeError);
    if (codes.length === 0) return;
    const { error } = await supabase
      .from('collaborator_technician_roles')
      .upsert(codes.map((role_code) => ({ collaborator_id: collaboratorId, role_code })), {
        onConflict: 'collaborator_id,role_code',
        ignoreDuplicates: true,
      });
    if (error) fail(error);
  },
};

export const getTechnicianRolesRepository = () => repository;
