import { describe, it, expect, vi, beforeEach } from 'vitest';

import { fetchPeopleByIds } from './people';

const mocks = vi.hoisted(() => ({ calls: [], rows: {} }));

vi.mock('@/lib/supabase', () => ({
  supabase: {
    from: (table) => ({
      select: (cols) => ({
        in: (col, ids) => {
          mocks.calls.push({ table, cols, col, ids });
          return Promise.resolve({ data: mocks.rows[table] ?? [], error: null });
        },
      }),
    }),
  },
}));

describe('fetchPeopleByIds: el rol sale de la ficha de la persona, no de project_access', () => {
  beforeEach(() => {
    mocks.calls = [];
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
