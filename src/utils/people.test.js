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

describe('fetchPeopleByIds: el rol sale de la ficha de la persona, no de project_access', () => {
  beforeEach(() => {
    mocks.calls = [];
    mocks.errors = {};
    mocks.rows = {
      staff_members: [{ user_id: 's1', full_name: 'Tec', email: 't@x', role: 'technician', sub_role: null }],
      user_profiles: [{ id: 'c1', full_name: 'Cli', email: 'c@x', role: 'client', sub_role: null }],
    };
  });

  it('une personal (staff_members) y clientes (user_profiles) con su rol actual', async () => {
    const people = await fetchPeopleByIds(['s1', 'c1', 's1', null]);
    expect(people.get('s1')).toMatchObject({ id: 's1', role: 'technician', kind: 'staff' });
    expect(people.get('c1')).toMatchObject({ id: 'c1', role: 'client', kind: 'client' });
    // ids sin repetir ni vacíos, y el rol se pide a cada tabla de personas
    expect(mocks.calls.map((c) => c.ids)).toEqual([['s1', 'c1'], ['s1', 'c1']]);
    expect(mocks.calls.every((c) => c.cols.includes('role'))).toBe(true);
    expect(mocks.calls.map((c) => c.table)).not.toContain('project_access');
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
        { user_id: 's1', email: 'ana@x.com', role: 'management', sub_role: 'administrative', created_at: '2026-05-02T00:00:00Z' },
        { user_id: 's2', email: 'sin@x.com', role: 'technician', sub_role: null, created_at: '2026-05-01T00:00:00Z' },
      ],
      user_profiles: [{ id: 'c1', email: 'cli@x.com', role: 'client', created_at: '2026-05-03T00:00:00Z' }],
      user_roles: [
        { user_id: 's1', role_key: 'hse' },
        { user_id: 'c1', role_key: 'client' },
      ],
    };
  });

  it('ya no pide role_key a staff_members (la columna se quitó en rol_01)', async () => {
    await fetchAllPeople();
    expect(mocks.selects.staff_members).not.toMatch(/role_key/);
    expect(mocks.selects.user_roles).toBe('user_id, role_key');
  });

  it('cada persona del personal lleva el rol de user_roles; sin fila, null', async () => {
    const people = await fetchAllPeople();
    expect(people.find((p) => p.id === 's1')).toMatchObject({ kind: 'staff', role_key: 'hse' });
    expect(people.find((p) => p.id === 's2')).toMatchObject({ kind: 'staff', role_key: null });
    expect(people.map((p) => p.id)).toEqual(['c1', 's1', 's2']); // del más reciente al más antiguo
  });

  it('si user_roles falla, lanza el error (la pantalla avisa)', async () => {
    mocks.errors.user_roles = new Error('sin permiso');
    await expect(fetchAllPeople()).rejects.toThrow('sin permiso');
  });
});
