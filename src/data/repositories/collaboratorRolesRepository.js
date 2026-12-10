import { supabase } from '@/lib/supabase';

// Colaboradores activos con el rol de la plataforma que les toca por su PUESTO (tabla `job_position_roles`).
// Solo salen los de puestos con rol; los demás puestos (compras, finanzas…) no se jalan. De `collaborators` solo se piden
// id, nombre y correo de trabajo (nunca datos personales).

const SELECT =
  'id, full_name, work_email, job_positions!inner(name, company, job_position_roles!inner(role_key))';

const first = (v) => (Array.isArray(v) ? v[0] : v) ?? null;

const toRow = (c) => {
  const position = first(c.job_positions);
  return {
    id: c.id,
    name: c.full_name ?? '—',
    email: c.work_email ? String(c.work_email).trim().toLowerCase() : null,
    position: position?.name ?? null,
    company: position?.company ?? null,
    roleKey: first(position?.job_position_roles)?.role_key ?? null,
  };
};

const repository = {
  /** Colaboradores activos con rol por puesto, por nombre. */
  async listMappedCollaborators() {
    const { data, error } = await supabase.from('collaborators').select(SELECT).eq('is_active', true).order('full_name');
    if (error) throw new Error(error.message || 'Error al consultar la base de datos');
    return (data ?? []).map(toRow).filter((r) => r.roleKey);
  },

  /** Rol por puesto como { [job_position_id]: role_key } (para proponer el rol al dar acceso a un colaborador). */
  async listPositionRoleMap() {
    const { data, error } = await supabase.from('job_position_roles').select('job_position_id, role_key');
    if (error) throw new Error(error.message || 'Error al consultar la base de datos');
    return Object.fromEntries((data ?? []).map((r) => [r.job_position_id, r.role_key]));
  },
};

export const getCollaboratorRolesRepository = () => repository;
