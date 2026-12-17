import { describe, it, expect, vi, beforeEach } from 'vitest';
import { getTicketsRepository, moduleOf, ticketTitleOf, folioLabel, MY_GROUPS } from './ticketsRepository';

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
const ME = '22222222-2222-4222-8222-222222222222';
const ATT = { file_name: 'captura.png', mime_type: 'image/png', size_bytes: 68, content: 'iVBORw0KGgo=' };

const row = (over = {}) => ({
  id: ID, folio: 7, title: 'No abre el menú', description: 'detalle', module: 'operaciones', route: '/operaciones/proyectos', reporter_role: 'repairer',
  severity: 'urgente', status: 'abierto', reporter_id: ME, reporter_email: 'ana@x.com', assigned_to: null,
  created_at: '2026-12-10T10:00:00Z', updated_at: '2026-12-10T10:00:00Z', resolved_at: null, ...over,
});

beforeEach(() => {
  state.calls.length = 0;
  state.responses = {};
  state.rpc.mockReset();
});

describe('moduleOf, ticketTitleOf y folioLabel', () => {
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

  it('folioLabel: TCK- con 4 dígitos; sin folio, «—»', () => {
    expect(folioLabel(4)).toBe('TCK-0004');
    expect(folioLabel(12345)).toBe('TCK-12345');
    expect(folioLabel(null)).toBe('—');
  });
});

describe('createTicket', () => {
  it('inserta título, descripción, parte del sistema, ruta y rol; devuelve id y folio', async () => {
    state.responses.tickets = { data: { id: ID, folio: 7 }, error: null };
    const res = await repo.createTicket({ title: ' No abre el menú ', description: 'al hacer clic no pasa nada', module: 'Proyectos', route: '/operaciones/proyectos', role: 'repairer' });
    expect(res).toEqual({ id: ID, folio: 7, attachmentError: '' });
    expect(opsOf(callsOf('tickets')[0], 'insert')[0][1]).toEqual({
      title: 'No abre el menú', description: 'al hacer clic no pasa nada', route: '/operaciones/proyectos', module: 'Proyectos', reporter_role: 'repairer',
    });
    expect(callsOf('ticket_attachments')).toHaveLength(0);
  });

  it('sin parte del sistema elegida usa la de la ruta', async () => {
    state.responses.tickets = { data: { id: ID, folio: 1 }, error: null };
    await repo.createTicket({ title: 'Falla', description: 'detalle', route: '/calidad/kpi' });
    expect(opsOf(callsOf('tickets')[0], 'insert')[0][1].module).toBe('calidad');
  });

  it('título o descripción de menos de 3 caracteres se rechazan sin consultar', async () => {
    await expect(repo.createTicket({ title: ' a ', description: 'bien escrito' })).rejects.toThrow(/título/);
    await expect(repo.createTicket({ title: 'Falla', description: ' ' })).rejects.toThrow(/qué pasó/);
    expect(state.calls).toHaveLength(0);
  });

  it('recorta la descripción a 5000 y propaga el error de la base', async () => {
    state.responses.tickets = { data: null, error: { message: 'new row violates row-level security policy' } };
    await expect(repo.createTicket({ title: 'Falla', description: 'y'.repeat(6000) })).rejects.toThrow(/row-level security/);
    expect(opsOf(callsOf('tickets')[0], 'insert')[0][1].description).toHaveLength(5000);
  });

  it('adjunta los archivos al ticket (sin comentario)', async () => {
    state.responses.tickets = { data: { id: ID, folio: 8 }, error: null };
    const res = await repo.createTicket({ title: 'Con captura', description: 'ver imagen', attachments: [ATT] });
    expect(res.attachmentError).toBe('');
    expect(opsOf(callsOf('ticket_attachments')[0], 'insert')[0][1]).toEqual([{ ticket_id: ID, comment_id: null, ...ATT }]);
  });

  it('si los adjuntos fallan, el ticket YA existe: devuelve el folio y el motivo', async () => {
    state.responses.tickets = { data: { id: ID, folio: 9 }, error: null };
    state.responses.ticket_attachments = { data: null, error: { message: 'new row violates check constraint "ticket_attachments_size_bytes_check"' } };
    const res = await repo.createTicket({ title: 'Con captura', description: 'ver imagen', attachments: [ATT] });
    expect(res.id).toBe(ID);
    expect(res.folio).toBe(9);
    expect(res.attachmentError).toMatch(/check constraint/);
  });
});

describe('listTickets (bandeja de TI)', () => {
  it('filtra por estado, ordena por fecha y aplica el rango', async () => {
    state.responses.tickets = { data: [row()], count: 40, error: null };
    const res = await repo.listTickets({ status: 'en_proceso', page: 2, pageSize: 25 });
    const call = callsOf('tickets')[0];
    expect(opsOf(call, 'eq')[0]).toEqual(['eq', 'status', 'en_proceso']);
    expect(opsOf(call, 'range')[0]).toEqual(['range', 25, 49]);
    expect(opsOf(call, 'order')[0][1]).toBe('created_at');
    expect(res.total).toBe(40);
    expect(res.rows[0]).toMatchObject({ id: ID, folio: 7, title: 'No abre el menú', reporterEmail: 'ana@x.com', reporterId: ME, severity: 'urgente', reporterRole: 'repairer' });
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

describe('Mis tickets', () => {
  it('pide solo los del usuario (aunque sea TI), por grupo de estado y del más reciente al más antiguo', async () => {
    state.responses.tickets = { data: [row()], count: 12, error: null };
    const res = await repo.listMyTickets({ userId: ME, group: 'esperando', page: 2, pageSize: 5 });
    const call = callsOf('tickets')[0];
    expect(opsOf(call, 'eq')[0]).toEqual(['eq', 'reporter_id', ME]);
    expect(opsOf(call, 'in')[0]).toEqual(['in', 'status', MY_GROUPS.esperando]);
    expect(opsOf(call, 'order')[0]).toEqual(['order', 'created_at', { ascending: false }]);
    expect(opsOf(call, 'range')[0]).toEqual(['range', 5, 9]);
    expect(res.total).toBe(12);
    expect(res.rows[0].folio).toBe(7);
  });

  it('los grupos agrupan los estados: abiertos, esperando y resueltos (resuelto + cerrado)', () => {
    expect(MY_GROUPS).toEqual({ abiertos: ['abierto', 'en_proceso'], esperando: ['esperando_usuario'], resueltos: ['resuelto', 'cerrado'] });
  });

  it('«todos» no filtra por estado; un usuario inválido no consulta', async () => {
    state.responses.tickets = { data: [], count: 0, error: null };
    await repo.listMyTickets({ userId: ME, group: 'todos' });
    expect(opsOf(callsOf('tickets')[0], 'in')).toHaveLength(0);
    state.calls.length = 0;
    expect(await repo.listMyTickets({ userId: 'x' })).toEqual({ rows: [], total: 0 });
    expect(state.calls).toHaveLength(0);
  });

  it('countAwaitingMine cuenta los que esperan su respuesta', async () => {
    state.responses.tickets = { data: null, count: 2, error: null };
    expect(await repo.countAwaitingMine(ME)).toBe(2);
    const call = callsOf('tickets')[0];
    expect(opsOf(call, 'eq')).toEqual([['eq', 'reporter_id', ME], ['eq', 'status', 'esperando_usuario']]);
    expect(await repo.countAwaitingMine('x')).toBe(0);
  });
});

describe('getTicket', () => {
  it('un id que no es UUID → null sin llamar a la red', async () => {
    expect(await repo.getTicket('no-uuid')).toBeNull();
    expect(state.calls).toHaveLength(0);
  });

  it('devuelve el ticket mapeado; inexistente → null', async () => {
    state.responses.tickets = { data: row({ assigned_to: 'u1' }), error: null };
    expect(await repo.getTicket(ID)).toMatchObject({ id: ID, folio: 7, assignedTo: 'u1', module: 'operaciones' });
    state.responses.tickets = { data: null, error: null };
    expect(await repo.getTicket(ID)).toBeNull();
  });
});

describe('comentarios', () => {
  it('listComments une el nombre del autor, marca las notas internas y deja "—" si no existe', async () => {
    state.responses.ticket_comments = {
      data: [
        { id: 'c1', body: 'hola', author_id: 'u1', is_internal: false, created_at: 'x' },
        { id: 'c2', body: 'sin autor', author_id: null, is_internal: true, created_at: 'y' },
      ],
      error: null,
    };
    state.responses.staff_members = { data: [{ user_id: 'u1', full_name: 'Ana Vega', email: 'ana@x.com' }], error: null };
    const res = await repo.listComments(ID);
    expect(res).toEqual([
      { id: 'c1', body: 'hola', authorId: 'u1', authorName: 'Ana Vega', isInternal: false, createdAt: 'x' },
      { id: 'c2', body: 'sin autor', authorId: null, authorName: '—', isInternal: true, createdAt: 'y' },
    ]);
    expect(opsOf(callsOf('ticket_comments')[0], 'select')[0][1]).toBe('id, body, author_id, is_internal, created_at');
    expect(opsOf(callsOf('staff_members')[0], 'select')[0][1]).toBe('user_id, full_name, email');
  });

  it('addComment recorta, es público por defecto, rechaza vacíos y propaga errores', async () => {
    state.responses.ticket_comments = { data: { id: 'c9' }, error: null };
    expect(await repo.addComment(ID, '  respuesta  ')).toBe('c9');
    expect(opsOf(callsOf('ticket_comments')[0], 'insert')[0][1]).toEqual({ ticket_id: ID, body: 'respuesta', is_internal: false });
    await expect(repo.addComment(ID, '   ')).rejects.toThrow(/vacío/);
    state.responses.ticket_comments = { data: null, error: { message: 'violates row-level security' } };
    await expect(repo.addComment(ID, 'x')).rejects.toThrow(/row-level security/);
  });

  it('addComment con nota interna y adjuntos: los archivos se ligan al comentario', async () => {
    state.responses.ticket_comments = { data: { id: 'c10' }, error: null };
    await repo.addComment(ID, 'nota', { internal: true, attachments: [ATT] });
    expect(opsOf(callsOf('ticket_comments')[0], 'insert')[0][1].is_internal).toBe(true);
    expect(opsOf(callsOf('ticket_attachments')[0], 'insert')[0][1]).toEqual([{ ticket_id: ID, comment_id: 'c10', ...ATT }]);
  });
});

describe('adjuntos', () => {
  it('listAttachments pide solo metadatos (nunca el contenido) y los mapea', async () => {
    state.responses.ticket_attachments = {
      data: [{ id: 'a1', ticket_id: ID, comment_id: null, file_name: 'captura.png', mime_type: 'image/png', size_bytes: 68, created_at: 'x' }],
      error: null,
    };
    const res = await repo.listAttachments(ID);
    expect(opsOf(callsOf('ticket_attachments')[0], 'select')[0][1]).not.toMatch(/content|storage_path/);
    expect(res).toEqual([{ id: 'a1', commentId: null, fileName: 'captura.png', mimeType: 'image/png', sizeBytes: 68, createdAt: 'x' }]);
  });

  it('getAttachmentUrl arma la URL de datos; id inválido, inexistente o en Storage → error', async () => {
    state.responses.ticket_attachments = { data: { mime_type: 'image/png', content: 'AAA=', storage_path: null }, error: null };
    expect(await repo.getAttachmentUrl(ID)).toBe('data:image/png;base64,AAA=');
    await expect(repo.getAttachmentUrl('x')).rejects.toThrow(/inválido/);
    state.responses.ticket_attachments = { data: null, error: null };
    await expect(repo.getAttachmentUrl(ID)).rejects.toThrow(/No se encontró/);
    state.responses.ticket_attachments = { data: { mime_type: 'image/png', content: null, storage_path: 'a/b.png' }, error: null };
    await expect(repo.getAttachmentUrl(ID)).rejects.toThrow(/Storage/);
  });

  it('addAttachments sin archivos no consulta', async () => {
    await repo.addAttachments(ID, null, []);
    expect(state.calls).toHaveLength(0);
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

  it('listUrgentTickets pide los urgentes abiertos, en proceso o esperando, los más antiguos primero', async () => {
    state.responses.tickets = { data: [row()], error: null };
    const res = await repo.listUrgentTickets(5);
    const call = callsOf('tickets')[0];
    expect(opsOf(call, 'eq')[0]).toEqual(['eq', 'severity', 'urgente']);
    expect(opsOf(call, 'in')[0]).toEqual(['in', 'status', ['abierto', 'en_proceso', 'esperando_usuario']]);
    expect(opsOf(call, 'order')[0]).toEqual(['order', 'created_at', { ascending: true }]);
    expect(opsOf(call, 'limit')[0]).toEqual(['limit', 5]);
    expect(res[0].id).toBe(ID);
  });
});

describe('listAssignees', () => {
  it('saca a TI por rol fino (ti_lead y ti_dev en user_roles), solo con ficha activa, y usa el nombre o, si falta, el correo', async () => {
    state.responses.user_roles = { data: [{ user_id: 'u1' }, { user_id: 'u2' }, { user_id: 'u1' }], error: null };
    state.responses.staff_members = {
      data: [{ user_id: 'u1', full_name: 'Ana Dev', email: 'ana@x.com' }, { user_id: 'u2', full_name: null, email: 'enrique@x.com' }],
      error: null,
    };
    const res = await repo.listAssignees();
    const roles = callsOf('user_roles')[0];
    expect(opsOf(roles, 'select')).toEqual([['select', 'user_id']]);
    expect(opsOf(roles, 'in')).toEqual([['in', 'role_key', ['ti_lead', 'ti_dev']]]);
    const staff = callsOf('staff_members')[0];
    expect(opsOf(staff, 'select')).toEqual([['select', 'user_id, full_name, email']]);
    expect(opsOf(staff, 'in')).toEqual([['in', 'user_id', ['u1', 'u2']]]); // sin repetir
    expect(opsOf(staff, 'eq')).toEqual([['eq', 'is_active', true]]);
    // ya no se filtra por el rol grueso de staff_members
    expect(opsOf(staff, 'eq').some((o) => o[1] === 'role')).toBe(false);
    expect(res).toEqual([{ id: 'u1', name: 'Ana Dev' }, { id: 'u2', name: 'enrique@x.com' }]);
  });

  it('sin cuentas de TI no consulta staff_members y devuelve []', async () => {
    state.responses.user_roles = { data: [], error: null };
    expect(await repo.listAssignees()).toEqual([]);
    expect(callsOf('staff_members')).toHaveLength(0);
  });

  it('un error de la base se lanza (user_roles o staff_members)', async () => {
    state.responses.user_roles = { data: null, error: { message: 'permission denied for table user_roles' } };
    await expect(repo.listAssignees()).rejects.toThrow(/permission denied/);
    state.responses.user_roles = { data: [{ user_id: 'u1' }], error: null };
    state.responses.staff_members = { data: null, error: { message: 'permission denied for table staff_members' } };
    await expect(repo.listAssignees()).rejects.toThrow(/permission denied/);
  });
});
