import { describe, it, expect, vi, beforeEach } from 'vitest';
import { getNotificationsRepository, safeLink } from './notificationsRepository';

const mocks = vi.hoisted(() => ({ calls: [], result: { data: [], error: null, count: 0 } }));
vi.mock('@/lib/supabase', () => {
  const chain = (table) => {
    const q = { table, ops: [] };
    const api = new Proxy({}, {
      get: (_, op) => {
        if (op === 'then') return (res) => res(mocks.result);
        return (...args) => { q.ops.push([op, ...args]); return api; };
      },
    });
    mocks.calls.push(q);
    return api;
  };
  return { supabase: { from: (t) => chain(t), rpc: (name) => { mocks.calls.push({ rpc: name }); return Promise.resolve(mocks.result); } } };
});

beforeEach(() => {
  mocks.calls.length = 0;
  mocks.result = { data: [], error: null, count: 0 };
});

describe('safeLink', () => {
  it('solo acepta rutas internas', () => {
    expect(safeLink('/ti/tickets/1')).toBe('/ti/tickets/1');
    for (const bad of ['https://malo.example', '//malo.example', ['java', 'script:alert(1)'].join(''),'', null, undefined, 5]) expect(safeLink(bad)).toBeNull();
  });
});

describe('notificationsRepository', () => {
  it('list pide las más recientes y normaliza (enlace inseguro → null, texto nulo → vacío)', async () => {
    mocks.result = { error: null, data: [
      { id: 'a', kind: 'ticket', title: 'T', body: null, link: 'https://x.y', created_at: '2026-12-10T10:00:00Z', read_at: null },
    ] };
    const rows = await getNotificationsRepository().list({ limit: 5 });
    expect(rows).toEqual([{ id: 'a', kind: 'ticket', title: 'T', body: '', link: null, createdAt: '2026-12-10T10:00:00Z', readAt: null }]);
    const ops = mocks.calls[0].ops;
    expect(mocks.calls[0].table).toBe('notifications');
    expect(ops).toContainEqual(['order', 'created_at', { ascending: false }]);
    expect(ops).toContainEqual(['limit', 5]);
  });

  it('unreadCount cuenta las sin leer sin traer filas', async () => {
    mocks.result = { error: null, data: null, count: 3 };
    expect(await getNotificationsRepository().unreadCount()).toBe(3);
    expect(mocks.calls[0].ops).toContainEqual(['is', 'read_at', null]);
  });

  it('markRead actualiza solo esa fila y solo si seguía sin leer', async () => {
    await getNotificationsRepository().markRead('n1');
    const ops = mocks.calls[0].ops;
    expect(ops).toContainEqual(['eq', 'id', 'n1']);
    expect(ops).toContainEqual(['is', 'read_at', null]);
    expect(ops.find(([o]) => o === 'update')[1]).toHaveProperty('read_at');
  });

  it('markAllRead llama a la función de la base y devuelve cuántas cambió', async () => {
    mocks.result = { error: null, data: 4 };
    expect(await getNotificationsRepository().markAllRead()).toBe(4);
    expect(mocks.calls[0]).toEqual({ rpc: 'mark_all_notifications_read' });
  });

  it('un error de la base se lanza con su mensaje', async () => {
    mocks.result = { error: { message: 'permission denied' }, data: null };
    await expect(getNotificationsRepository().list()).rejects.toThrow('permission denied');
  });
});
