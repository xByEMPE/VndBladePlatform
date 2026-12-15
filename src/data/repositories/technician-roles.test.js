import { describe, it, expect, vi, beforeEach } from 'vitest';
import { getTechnicianRolesRepository, groupRoles, selectedRoleCodes } from './technicianRolesRepository';

// Cliente falso encadenable: registra cada llamada y responde según la tabla consultada.
const state = vi.hoisted(() => ({ calls: [], responses: {} }));
vi.mock('@/lib/supabase', () => {
  const builder = (table) => {
    const call = { table, ops: [] };
    state.calls.push(call);
    const chain = new Proxy({}, {
      get: (_, prop) => {
        if (prop === 'then') {
          return (resolve, reject) => {
            const r = state.responses[table];
            const out = typeof r === 'function' ? r(call) : r;
            return Promise.resolve(out ?? { data: [], error: null }).then(resolve, reject);
          };
        }
        return (...args) => {
          call.ops.push([prop, ...args]);
          return chain;
        };
      },
    });
    return chain;
  };
  return { supabase: { from: builder } };
});

const repo = getTechnicianRolesRepository();
const opsOf = (call, name) => call.ops.filter((o) => o[0] === name);

beforeEach(() => {
  state.calls.length = 0;
  state.responses = {};
});

describe('roles técnicos (rh_06)', () => {
  it('agrupa el catálogo en su orden: niveles de verticales juntos y reparación aparte', () => {
    const catalog = [
      { code: 'verticales_of_basic', name: 'Of Basic', role_group: 'verticales' },
      { code: 'verticales_nivel_ii', name: 'Nivel II', role_group: 'verticales' },
      { code: 'reparacion_palas', name: 'Reparación', role_group: 'palas' },
    ];
    expect(groupRoles(catalog)).toEqual([
      { group: 'verticales', roles: [{ code: 'verticales_of_basic', name: 'Of Basic' }, { code: 'verticales_nivel_ii', name: 'Nivel II' }] },
      { group: 'palas', roles: [{ code: 'reparacion_palas', name: 'Reparación' }] },
    ]);
  });

  it('los códigos marcados ignoran los grupos vacíos (N/A = ninguno)', () => {
    expect(selectedRoleCodes({ verticales: 'verticales_nivel_iii', palas: '' })).toEqual(['verticales_nivel_iii']);
    expect(selectedRoleCodes({})).toEqual([]);
    expect(selectedRoleCodes(undefined)).toEqual([]);
  });

  it('puestos técnicos: los que tienen el rol de plataforma repairer', async () => {
    state.responses.job_position_roles = { data: [{ job_position_id: 'p1' }, { job_position_id: 'p2' }], error: null };
    const ids = await repo.listTechnicianPositionIds();
    expect([...ids]).toEqual(['p1', 'p2']);
    expect(opsOf(state.calls[0], 'eq')[0]).toEqual(['eq', 'role_key', 'repairer']);
  });

  it('reemplazar: primero quita los desmarcados y luego agrega (un cambio de nivel no choca)', async () => {
    await repo.replaceCollaboratorRoles('c1', ['verticales_nivel_iii', 'reparacion_palas']);
    const [del, ins] = state.calls;
    expect(opsOf(del, 'delete')).toHaveLength(1);
    expect(opsOf(del, 'eq')[0]).toEqual(['eq', 'collaborator_id', 'c1']);
    expect(opsOf(del, 'not')[0]).toEqual(['not', 'role_code', 'in', '(verticales_nivel_iii,reparacion_palas)']);
    const [, rows, opts] = opsOf(ins, 'upsert')[0];
    expect(rows).toEqual([
      { collaborator_id: 'c1', role_code: 'verticales_nivel_iii' },
      { collaborator_id: 'c1', role_code: 'reparacion_palas' },
    ]);
    expect(opts).toEqual({ onConflict: 'collaborator_id,role_code', ignoreDuplicates: true });
  });

  it('sin roles (N/A): solo borra los que tenía', async () => {
    await repo.replaceCollaboratorRoles('c1', []);
    expect(state.calls).toHaveLength(1);
    expect(opsOf(state.calls[0], 'not')).toHaveLength(0);
    expect(opsOf(state.calls[0], 'delete')).toHaveLength(1);
  });

  it('si la base rechaza (p. ej. puesto no técnico), avisa con error', async () => {
    state.responses.collaborator_technician_roles = (call) =>
      opsOf(call, 'upsert').length ? { data: null, error: { message: 'Los roles técnicos solo aplican al puesto Técnico de mantenimiento' } } : { data: [], error: null };
    await expect(repo.replaceCollaboratorRoles('c1', ['reparacion_palas'])).rejects.toThrow('Técnico de mantenimiento');
  });
});
