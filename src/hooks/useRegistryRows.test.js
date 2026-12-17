import { describe, it, expect, vi, beforeEach } from 'vitest';
import { renderHook, waitFor } from '@testing-library/react';
import { useRegistryRows } from './useRegistryRows';
import { useRowCount } from './useRegistryLookups';

const state = vi.hoisted(() => ({ calls: [], response: { data: [], count: 0, error: null } }));
vi.mock('@/lib/supabase', () => {
  const builder = (table) => {
    const call = { table, ops: [] };
    state.calls.push(call);
    const chain = new Proxy({}, {
      get: (_, prop) => {
        if (prop === 'then') return (resolve, reject) => Promise.resolve(state.response).then(resolve, reject);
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

const opsOf = (name) => state.calls[0].ops.filter((o) => o[0] === name);

beforeEach(() => {
  state.calls.length = 0;
  state.response = { data: [], count: 0, error: null };
});

describe('filtro `match` de la fuente (alm_03: solo materiales activos)', () => {
  it('useRegistryRows filtra con match y aplana con map', async () => {
    state.response = { data: [{ id: 'm1', name: 'Thinner', material_groups: { name: 'Solventes y limpiadores' } }], error: null };
    const source = {
      table: 'materials', select: 'id, name, material_groups(name)', order: 'name', match: { is_active: true },
      map: ({ material_groups, ...row }) => ({ ...row, group_name: material_groups?.name ?? null }),
    };
    const { result } = renderHook(() => useRegistryRows(source));
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(opsOf('match')).toEqual([['match', { is_active: true }]]);
    expect(result.current.rows).toEqual([{ id: 'm1', name: 'Thinner', group_name: 'Solventes y limpiadores' }]);
  });

  it('sin match no filtra', async () => {
    const source = { table: 'services', select: 'id, name', order: 'name' };
    const { result } = renderHook(() => useRegistryRows(source));
    await waitFor(() => expect(result.current.loading).toBe(false));
    expect(opsOf('match')).toEqual([]);
  });

  it('useRowCount cuenta con el mismo filtro', async () => {
    state.response = { count: 71, error: null };
    const source = { table: 'materials', select: 'id', order: 'name', match: { is_active: true } };
    const { result } = renderHook(() => useRowCount(source, true));
    await waitFor(() => expect(result.current[0]).toBe(71));
    expect(opsOf('match')).toEqual([['match', { is_active: true }]]);
  });
});
