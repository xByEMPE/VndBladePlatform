import { describe, it, expect, vi, beforeEach } from 'vitest';
import { getCollaboratorRolesRepository } from './collaboratorRolesRepository';

const mocks = vi.hoisted(() => ({ ops: [], result: { data: [], error: null } }));
vi.mock('@/lib/supabase', () => {
  const api = new Proxy({}, {
    get: (_, op) => {
      if (op === 'then') return (res) => res(mocks.result);
      return (...args) => { mocks.ops.push([op, ...args]); return api; };
    },
  });
  return { supabase: { from: (t) => { mocks.ops.push(['from', t]); return api; } } };
});

const row = (over = {}) => ({
  id: 'c1', full_name: 'ANA', work_email: ' Ana@Vindgroup.com ',
  job_positions: { name: 'TECNICO DE MANTENIMIENTO', company: 'VND GROUP', job_position_roles: { role_key: 'repairer' } }, ...over,
});

beforeEach(() => { mocks.ops.length = 0; mocks.result = { data: [], error: null }; });

describe('collaboratorRolesRepository', () => {
  it('pide solo activos, con id, nombre y correo (sin datos personales) y por nombre', async () => {
    await getCollaboratorRolesRepository().listMappedCollaborators();
    const select = mocks.ops.find(([o]) => o === 'select')[1];
    expect(select).toContain('job_position_roles!inner(role_key)');
    for (const sensible of ['*', 'curp', 'nss', 'rfc', 'birth', 'phone']) expect(select).not.toContain(sensible);
    expect(mocks.ops).toContainEqual(['eq', 'is_active', true]);
    expect(mocks.ops).toContainEqual(['order', 'full_name']);
  });

  it('normaliza el correo (recorte y minúsculas) y acepta la relación como objeto o lista', async () => {
    mocks.result = { error: null, data: [
      row(),
      row({ id: 'c2', work_email: null, job_positions: [{ name: 'X', company: null, job_position_roles: [{ role_key: 'hse' }] }] }),
    ] };
    const rows = await getCollaboratorRolesRepository().listMappedCollaborators();
    expect(rows[0]).toEqual({ id: 'c1', name: 'ANA', email: 'ana@vindgroup.com', position: 'TECNICO DE MANTENIMIENTO', company: 'VND GROUP', roleKey: 'repairer' });
    expect(rows[1]).toMatchObject({ email: null, roleKey: 'hse', company: null });
  });

  it('descarta a quien no tenga rol por puesto', async () => {
    mocks.result = { error: null, data: [row({ job_positions: { name: 'X', company: null, job_position_roles: null } })] };
    expect(await getCollaboratorRolesRepository().listMappedCollaborators()).toEqual([]);
  });

  it('un error de la base se lanza', async () => {
    mocks.result = { error: { message: 'permission denied' }, data: null };
    await expect(getCollaboratorRolesRepository().listMappedCollaborators()).rejects.toThrow('permission denied');
  });
});
