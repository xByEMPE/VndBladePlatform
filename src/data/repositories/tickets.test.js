import { describe, it, expect, vi, beforeEach } from 'vitest';
import { getTicketsRepository, moduleOf, ticketTitleOf } from './ticketsRepository';

const state = vi.hoisted(() => ({ calls: [], responses: {}, rpc: vi.fn() }));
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
            return Promise.resolve(out ?? { data: [], count: 0, error: null }).then(resolve, reject);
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
  return { supabase: { from: builder, rpc: (...a) => state.rpc(...a) } };
});

const repo = getTicketsRepository();
const callsOf = (table) => state.calls.filter((c) => c.table === table);
const opsOf = (call, name) => call.ops.filter((o) => o[0] === name);
const ID = '11111111-1111-4111-8111-111111111111';

const row = (over = {}) => ({
  id: ID, title: 'No abre el menú', description: 'detalle', module: 'operaciones', route: '/operaciones/proyectos', reporter_role: 'repairer',
  severity: 'urgente', status: 'abierto', reporter_email: 'ana@x.com', assigned_to: null,
  created_at: '2026-12-10T10:00:00Z', updated_at: '2026-12-10T10:00:00Z', resolved_at: null, ...over,
});

beforeEach(() => {
  state.calls.length = 0;
  state.responses = {};
  state.rpc.mockReset();
});

describe('moduleOf y ticketTitleOf', () => {
  it('moduleOf toma el primer segmento de la ruta', () => {
    expect(moduleOf('/operaciones/proyectos/abc')).toBe('operaciones');
    expect(moduleOf('/ti/tickets')).toBe('ti');
    expect(moduleOf('/')).toBe('panel');
    expect(moduleOf('')).toBeNull();
    expect(moduleOf(null)).toBeNull();
  });

  it('ticketTitleOf usa la primera línea, recortada a 120 caracteres', () => {
    expect(ticketTitleOf('No abre el menú\nal hacer clic no pasa nada')).toBe('No abre el menú');
    expect(ticketTitleOf('x'.repeat(300)).length).toBe(120);
    expect(ticketTitleOf('\n\n  Primera con texto  \nsegunda')).toBe('Primera con texto');
  });
});

describe('createTicket', () => {
  it('inserta título, descripción, ruta, módulo y rol; devuelve el id', async () => {
    state.responses.tickets = { data: { id: ID }, error: null };
    const id = await repo.createTicket({ message: 'No abre el menú\nal hacer clic no pasa nada', route: '/operaciones/proyectos', role: 'repairer' });
    expect(id).toBe(ID);
    expect(opsOf(callsOf('tickets')[0], 'insert')[0][1]).toEqual({
      title: 'No abre el menú', description: 'No abre el menú\nal hacer clic no pasa nada', route: '/operaciones/proyectos',
      module: 'operaciones', reporter_role: 'repairer',
    });
  });

  it('un mensaje de menos de 3 caracteres se rechaza sin consultar', async () => {
    await expect(repo.createTicket({ message: ' a ', route: '/', role: 'hse' })).rejects.toThrow(/muy corto/);
    expect(state.calls).toHaveLength(0);
  });

  it('recorta la descripción a 5000 y propaga el error de la base', async () => {
    state.responses.tickets = { data: null, error: { message: 'new row violates row-level security policy' } };
    await expect(repo.createTicket({ message: 'y'.repeat(6000), route: '/', role: 'client' })).rejects.toThrow(/row-level security/);
    expect(opsOf(callsOf('tickets')[0], 'insert')[0][1].description).toHaveLength(5000);
  });
});

describe('listTickets', () => {
  it('filtra por estado, ordena por fecha y aplica el rango', async () => {
    state.responses.tickets = { data: [row()], count: 40, error: null };
    const res = await repo.listTickets({ status: 'en_proceso', page: 2, pageSize: 25 });
    const call = callsOf('tickets')[0];
    expect(opsOf(call, 'eq')[0]).toEqual(['eq', 'status', 'en_proceso']);
    expect(opsOf(call, 'range')[0]).toEqual(['range', 25, 49]);
    expect(opsOf(call, 'order')[0][1]).toBe('created_at');
    expect(res.total).toBe(40);
    expect(res.rows[0]).toMatchObject({ id: ID, title: 'No abre el menú', reporterEmail: 'ana@x.com', severity: 'urgente', reporterRole: 'repairer' });
  });

  it('sin estado no filtra; "todos" tampoco', async () => {
    state.responses.tickets = { data: [], count: 0, error: null };
    await repo.listTickets({ status: 'todos' });
    expect(opsOf(callsOf('tickets')[0], 'eq')).toHaveLength(0);
  });

  it('búsqueda: escapa , ( ) % * y busca en título y correo', async () => {
    state.responses.tickets = { data: [], count: 0, error: null };
    await repo.listTickets({ search: 'a,b)or(c%*' });
    expect(opsOf(callsOf('tickets')[0], 'or')[0][1]).toBe('title.ilike.*a b or c*,reporter_email.ilike.*a b or c*');
  });

  it('búsqueda vacía o solo símbolos no agrega filtro; un error de la base se propaga', async () => {
    state.responses.tickets = { data: [], count: 0, error: null };
    await repo.listTickets({ search: ' ,() ' });
    expect(opsOf(callsOf('tickets')[0], 'or')).toHaveLength(0);
    state.responses.tickets = { data: null, count: null, error: { message: 'permission denied for table tickets' } };
    await expect(repo.listTickets({})).rejects.toThrow(/permission denied/);
  });
});

describe('getTicket', () => {
  it('un id que no es UUID → null sin llamar a la red', async () => {
    expect(await repo.getTicket('no-uuid')).toBeNull();
    expect(state.calls).toHaveLength(0);
  });

  it('devuelve el ticket mapeado; inexistente → null', async () => {
    state.responses.tickets = { data: row({ assigned_to: 'u1' }), error: null };
    expect(await repo.getTicket(ID)).toMatchObject({ id: ID, assignedTo: 'u1', module: 'operaciones' });
    state.responses.tickets = { data: null, error: null };
    expect(await repo.getTicket(ID)).toBeNull();
  });
});

describe('comentarios', () => {
  it('listComments une el nombre del autor desde staff_members y deja "—" si no existe', async () => {
    state.responses.ticket_comments = { data: [{ id: 'c1', body: 'hola', author_id: 'u1', created_at: 'x' }, { id: 'c2', body: 'sin autor', author_id: null, created_at: 'y' }], error: null };
    state.responses.staff_members = { data: [{ user_id: 'u1', full_name: 'Ana Vega', email: 'ana@x.com' }], error: null };
    const res = await repo.listComments(ID);
    expect(res).toEqual([
      { id: 'c1', body: 'hola', authorName: 'Ana Vega', createdAt: 'x' },
      { id: 'c2', body: 'sin autor', authorName: '—', createdAt: 'y' },
    ]);
    expect(opsOf(callsOf('staff_members')[0], 'select')[0][1]).toBe('user_id, full_name, email');
  });

  it('addComment recorta, rechaza vacíos y propaga errores', async () => {
    state.responses.ticket_comments = { data: null, error: null };
    await repo.addComment(ID, '  respuesta  ');
    expect(opsOf(callsOf('ticket_comments')[0], 'insert')[0][1]).toEqual({ ticket_id: ID, body: 'respuesta' });
    await expect(repo.addComment(ID, '   ')).rejects.toThrow(/vacío/);
    state.responses.ticket_comments = { data: null, error: { message: 'violates row-level security' } };
    await expect(repo.addComment(ID, 'x')).rejects.toThrow(/row-level security/);
  });
});

describe('updateTicket', () => {
  it('solo acepta estado, severidad y asignado', async () => {
    state.responses.tickets = { data: row({ status: 'resuelto' }), error: null };
    const t = await repo.updateTicket(ID, { status: 'resuelto', title: 'hack', reporter_id: 'x', assigned_to: 'u1' });
    expect(opsOf(callsOf('tickets')[0], 'update')[0][1]).toEqual({ status: 'resuelto', assigned_to: 'u1' });
    expect(opsOf(callsOf('tickets')[0], 'eq')[0]).toEqual(['eq', 'id', ID]);
    expect(t.status).toBe('resuelto');
  });

  it('sin campos válidos lanza y no consulta; id inválido lanza', async () => {
    await expect(repo.updateTicket(ID, { title: 'x' })).rejects.toThrow(/nada que actualizar/i);
    await expect(repo.updateTicket('no-uuid', { status: 'cerrado' })).rejects.toThrow(/inválido/i);
    expect(state.calls).toHaveLength(0);
  });

  it('si la RLS no deja actualizar (0 filas) lanza un error claro', async () => {
    state.responses.tickets = { data: null, error: null };
    await expect(repo.updateTicket(ID, { status: 'cerrado' })).rejects.toThrow(/permiso/i);
  });
});

describe('ticketStats y listUrgentTickets', () => {
  it('ticketStats mapea la fila de la función', async () => {
    state.rpc.mockResolvedValue({ data: [{ open_count: 5, urgent_count: 2, resolved_month_count: 7 }], error: null });
    expect(await repo.ticketStats()).toEqual({ open: 5, urgent: 2, resolvedMonth: 7 });
    expect(state.rpc).toHaveBeenCalledWith('ticket_stats');
  });

  it('ticketStats sin filas devuelve ceros; con error lanza', async () => {
    state.rpc.mockResolvedValue({ data: [], error: null });
    expect(await repo.ticketStats()).toEqual({ open: 0, urgent: 0, resolvedMonth: 0 });
    state.rpc.mockResolvedValue({ data: null, error: { message: 'permission denied for function ticket_stats' } });
    await expect(repo.ticketStats()).rejects.toThrow(/permission denied/);
  });

  it('listUrgentTickets pide los urgentes abiertos o en proceso, los más antiguos primero', async () => {
    state.responses.tickets = { data: [row()], error: null };
    const res = await repo.listUrgentTickets(5);
    const call = callsOf('tickets')[0];
    expect(opsOf(call, 'eq')[0]).toEqual(['eq', 'severity', 'urgente']);
    expect(opsOf(call, 'in')[0]).toEqual(['in', 'status', ['abierto', 'en_proceso']]);
    expect(opsOf(call, 'order')[0]).toEqual(['order', 'created_at', { ascending: true }]);
    expect(opsOf(call, 'limit')[0]).toEqual(['limit', 5]);
    expect(res[0].id).toBe(ID);
  });
});

describe('listAssignees', () => {
  it('pide a TODO el personal con rol dev y activo, y usa el nombre o, si falta, el correo', async () => {
    state.responses.staff_members = {
      data: [{ user_id: 'u1', full_name: 'Ana Dev', email: 'ana@x.com' }, { user_id: 'u2', full_name: null, email: 'enrique@x.com' }],
      error: null,
    };
    const res = await repo.listAssignees();
    const call = callsOf('staff_members')[0];
    expect(opsOf(call, 'eq')).toEqual([['eq', 'role', 'dev'], ['eq', 'is_active', true]]);
    expect(res).toEqual([{ id: 'u1', name: 'Ana Dev' }, { id: 'u2', name: 'enrique@x.com' }]);
  });

  it('un error de la base se lanza', async () => {
    state.responses.staff_members = { data: null, error: { message: 'permission denied for table staff_members' } };
    await expect(repo.listAssignees()).rejects.toThrow(/permission denied/);
  });
});
