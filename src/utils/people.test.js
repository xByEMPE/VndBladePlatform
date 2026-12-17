import { describe, it, expect, vi, beforeEach } from 'vitest';

import { fetchAllPeople, fetchPeopleByIds } from './people';

const mocks = vi.hoisted(() => ({ calls: [], rows: {}, errors: {}, selects: {} }));

// select() sirve a los dos usos: se espera directo (fetchAllPeople) o se filtra con .in() (fetchPeopleByIds)
vi.mock('@/lib/supabase', () => ({
  supabase: {
    from: (table) => ({
      select: (cols) => {
        mocks.selects[table] = cols;
        const all = Promise.resolve({ data: mocks.rows[table] ?? [], error: mocks.errors[table] ?? null });
        return {
          then: all.then.bind(all),
          in: (col, ids) => {
            mocks.calls.push({ table, cols, col, ids });
            return Promise.resolve({ data: mocks.rows[table] ?? [], error: null });
          },
        };
      },
    }),
  },
}));

describe('fetchPeopleByIds: el rol es el rol fino (user_roles), no el de project_access ni el de las fichas', () => {
  beforeEach(() => {
    mocks.calls = [];
    mocks.errors = {};
    mocks.rows = {
      staff_members: [{ user_id: 's1', full_name: 'Tec', email: 't@x' }, { user_id: 's2', full_name: 'Sin', email: 's@x' }],
      user_profiles: [{ id: 'c1', full_name: 'Cli', email: 'c@x' }],
      user_roles: [{ user_id: 's1', role_key: 'repairer' }],
    };
  });

  it('une personal (staff_members) y clientes (user_profiles); el personal lleva su role_key y el cliente, client', async () => {
    const people = await fetchPeopleByIds(['s1', 'c1', 's1', 's2', null]);
    expect(people.get('s1')).toMatchObject({ id: 's1', role_key: 'repairer', kind: 'staff' });
    expect(people.get('s2')).toMatchObject({ id: 's2', role_key: null, kind: 'staff' });
    expect(people.get('c1')).toMatchObject({ id: 'c1', role_key: 'client', kind: 'client' });
    // ids sin repetir ni vacíos; el rol se pide a user_roles, nunca a project_access
    expect(mocks.calls.map((c) => c.ids)).toEqual([['s1', 'c1', 's2'], ['s1', 'c1', 's2'], ['s1', 'c1', 's2']]);
    expect(mocks.calls.map((c) => c.table)).toEqual(['staff_members', 'user_profiles', 'user_roles']);
    expect(mocks.calls.find((c) => c.table === 'user_roles').cols).toBe('user_id, role_key');
  });

  it('ya no pide role ni sub_role a staff_members ni a user_profiles (esas columnas se borran)', async () => {
    await fetchPeopleByIds(['s1', 'c1']);
    for (const c of mocks.calls.filter((x) => x.table !== 'user_roles')) expect(c.cols).not.toMatch(/\brole\b|sub_role/);
  });

  it('sin ids no consulta nada', async () => {
    const people = await fetchPeopleByIds([]);
    expect(people.size).toBe(0);
    expect(mocks.calls).toHaveLength(0);
  });
});

describe('fetchAllPeople: el rol fino sale de user_roles', () => {
  beforeEach(() => {
    mocks.calls = [];
    mocks.errors = {};
    mocks.selects = {};
    mocks.rows = {
      staff_members: [
        { user_id: 's1', email: 'ana@x.com', created_at: '2026-05-02T00:00:00Z' },
        { user_id: 's2', email: 'sin@x.com', created_at: '2026-05-01T00:00:00Z' },
      ],
      user_profiles: [{ id: 'c1', email: 'cli@x.com', created_at: '2026-05-03T00:00:00Z' }],
      user_roles: [
        { user_id: 's1', role_key: 'hse' },
        { user_id: 'c1', role_key: 'client' },
      ],
    };
  });

  it('no pide role, sub_role ni role_key a staff_members ni a user_profiles: el rol sale de user_roles', async () => {
    await fetchAllPeople();
    expect(mocks.selects.staff_members).not.toMatch(/\brole\b|sub_role|role_key/);
    expect(mocks.selects.user_profiles).not.toMatch(/\brole\b|sub_role|role_key/);
    expect(mocks.selects.user_roles).toBe('user_id, role_key');
  });

  it('cada persona del personal lleva el rol de user_roles (sin fila, null); el cliente, client', async () => {
    const people = await fetchAllPeople();
    expect(people.find((p) => p.id === 's1')).toMatchObject({ kind: 'staff', role_key: 'hse' });
    expect(people.find((p) => p.id === 's2')).toMatchObject({ kind: 'staff', role_key: null });
    expect(people.find((p) => p.id === 'c1')).toMatchObject({ kind: 'client', role_key: 'client' });
    expect(people.every((p) => !('role' in p) && !('sub_role' in p))).toBe(true);
    expect(people.map((p) => p.id)).toEqual(['c1', 's1', 's2']); // del más reciente al más antiguo
  });

  it('si user_roles falla, lanza el error (la pantalla avisa)', async () => {
    mocks.errors.user_roles = new Error('sin permiso');
    await expect(fetchAllPeople()).rejects.toThrow('sin permiso');
  });
});
