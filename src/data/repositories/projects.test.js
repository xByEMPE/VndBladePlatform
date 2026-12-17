import { describe, it, expect, vi, beforeEach } from 'vitest';
import { getProjectsRepository } from './projectsRepository';

// Cliente falso encadenable: registra cada llamada y responde según la tabla consultada.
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

const repo = getProjectsRepository();
const callsOf = (table) => state.calls.filter((c) => c.table === table);
const opsOf = (call, name) => call.ops.filter((o) => o[0] === name);

const row = (over = {}) => ({
  id: '11111111-1111-4111-8111-111111111111', code: 'PE-162-26', name: 'Servicio de Supervisión P.E. PER I', status: 'programado',
  start_date: '2026-11-03', end_date: null, actual_end_date: null, commercial_approved_at: null, return_reason: null,
  turbines_planned_norm: 12, turbines_involved: null,
  client: { name: 'Eólica del Golfo' }, farm: { name: 'P.E. Sierra Norte', turbine_count: 32 },
  service: { name: 'Reparación de palas', category: 'Servicios de palas' },
  technicians: [
    { is_active: true, collaborator: { id: 'c1', full_name: 'Daniel Cruz' } },
    { is_active: false, collaborator: { id: 'c2', full_name: 'Persona Inactiva' } },
  ],
  ...over,
});

beforeEach(() => {
  state.calls.length = 0;
  state.responses = {};
  state.rpc.mockReset();
});

describe('listProjects', () => {
  it('filtra por los estados del grupo, ordena y aplica el rango de la página', async () => {
    state.responses.projects_backoffice = { data: [row()], count: 59, error: null };
    const res = await repo.listProjects({ group: 'concluidos', page: 3, pageSize: 25 });
    const call = callsOf('projects_backoffice')[0];
    expect(opsOf(call, 'in')[0]).toEqual(['in', 'status', ['finalizado', 'cancelado', 'rechazado']]);
    expect(opsOf(call, 'range')[0]).toEqual(['range', 50, 74]);
    expect(opsOf(call, 'order').length).toBeGreaterThan(0);
    expect(res.total).toBe(59);
  });

  it('mapea la fila: línea, ciclo de vida, técnicos activos y WTG', async () => {
    state.responses.projects_backoffice = { data: [row()], count: 1, error: null };
    const { rows } = await repo.listProjects({ group: 'planeados' });
    expect(rows[0]).toMatchObject({
      code: 'PE-162-26', parkName: 'P.E. Sierra Norte', clientName: 'Eólica del Golfo', line: 'Palas', wtg: 12, isLegacy: false,
      lifecycle: { id: 'aprobado', group: 'planeados' },
    });
    expect(rows[0].technicians).toEqual([{ id: 'c1', name: 'Daniel Cruz' }]);
  });

  it('un proyecto con todos los campos nulos produce un ProjectRow completo con "—"', async () => {
    state.responses.projects_backoffice = {
      data: [{ id: 'x', code: null, name: null, status: null, client: null, farm: null, service: null, technicians: null }],
      count: 1, error: null,
    };
    const { rows } = await repo.listProjects({ group: 'concluidos' });
    expect(rows[0]).toMatchObject({
      code: '—', name: '—', parkName: '—', clientName: '—', line: 'Mantenimiento', wtg: null, technicians: [], isLegacy: true,
    });
  });

  it('un error de la base se propaga con su mensaje', async () => {
    state.responses.projects_backoffice = { data: null, count: null, error: { message: 'permission denied for table projects_backoffice' } };
    await expect(repo.listProjects({ group: 'activos' })).rejects.toThrow(/permission denied/);
  });

  it('awaitingCommercial: solo los que esperan aprobación comercial y no están aprobados', async () => {
    state.responses.projects_backoffice = { data: [], count: 0, error: null };
    await repo.listProjects({ group: 'planeados', awaitingCommercial: true });
    const call = callsOf('projects_backoffice')[0];
    expect(opsOf(call, 'in').find((o) => o[1] === 'workflow_state')[2]).toEqual(['POR_APROBAR_COMERCIAL', 'EN_PLANEACION']);
    expect(opsOf(call, 'is')[0]).toEqual(['is', 'commercial_approved_at', null]);
  });

  it('cliente (UUID válido) filtra por client_id; un valor que no es UUID se ignora', async () => {
    state.responses.projects_backoffice = { data: [], count: 0, error: null };
    const CLIENT = '11111111-1111-4111-8111-111111111111';
    await repo.listProjects({ group: 'activos', clientId: CLIENT });
    await repo.listProjects({ group: 'activos', clientId: "x'; drop table projects" });
    const [withClient, bad] = callsOf('projects_backoffice');
    expect(opsOf(withClient, 'eq')).toContainEqual(['eq', 'client_id', CLIENT]);
    expect(opsOf(bad, 'eq').find((o) => o[1] === 'client_id')).toBeUndefined();
  });

  it('año filtra por fecha de inicio dentro de ese año; un año inválido se ignora', async () => {
    state.responses.projects_backoffice = { data: [], count: 0, error: null };
    await repo.listProjects({ group: 'concluidos', year: '2024' });
    await repo.listProjects({ group: 'concluidos', year: 'abc' });
    await repo.listProjects({ group: 'concluidos', year: 99999 });
    const [ok, nan, huge] = callsOf('projects_backoffice');
    expect(opsOf(ok, 'gte')).toContainEqual(['gte', 'start_date', '2024-01-01']);
    expect(opsOf(ok, 'lte')).toContainEqual(['lte', 'start_date', '2024-12-31']);
    for (const c of [nan, huge]) expect(opsOf(c, 'gte').find((o) => o[1] === 'start_date')).toBeUndefined();
  });

  it('listProjectClients: clientes con proyectos, sin repetir y por nombre', async () => {
    state.responses.projects_backoffice = {
      data: [
        { client_id: 'b', client: { name: 'Viento del Norte' } },
        { client_id: 'a', client: [{ name: 'Eólica del Golfo' }] },
        { client_id: 'b', client: { name: 'Viento del Norte' } },
        { client_id: 'c', client: null },
      ],
      error: null,
    };
    expect(await repo.listProjectClients()).toEqual([{ id: 'a', name: 'Eólica del Golfo' }, { id: 'b', name: 'Viento del Norte' }]);
  });

  it('sin awaitingCommercial no filtra por flujo ni por aprobación', async () => {
    state.responses.projects_backoffice = { data: [], count: 0, error: null };
    await repo.listProjects({ group: 'planeados' });
    const call = callsOf('projects_backoffice')[0];
    expect(opsOf(call, 'in').find((o) => o[1] === 'workflow_state')).toBeUndefined();
    expect(opsOf(call, 'is')).toHaveLength(0);
  });

  it('línea Palas filtra por los servicios de palas', async () => {
    state.responses.services = { data: [{ id: 's1' }, { id: 's2' }], error: null };
    state.responses.projects_backoffice = { data: [], count: 0, error: null };
    await repo.listProjects({ group: 'activos', line: 'Palas' });
    const call = callsOf('projects_backoffice')[0];
    expect(opsOf(call, 'in').find((o) => o[1] === 'service_id')[2]).toEqual(['s1', 's2']);
  });

  it('línea Mantenimiento incluye los proyectos sin servicio', async () => {
    state.responses.services = { data: [{ id: 's1' }], error: null };
    state.responses.projects_backoffice = { data: [], count: 0, error: null };
    await repo.listProjects({ group: 'activos', line: 'Mantenimiento' });
    const orArg = opsOf(callsOf('projects_backoffice')[0], 'or')[0][1];
    expect(orArg).toBe('service_id.is.null,service_id.not.in.(s1)');
  });

  it('línea Palas sin servicios de palas devuelve vacío sin consultar proyectos', async () => {
    state.responses.services = { data: [], error: null };
    const res = await repo.listProjects({ group: 'activos', line: 'Palas' });
    expect(res).toEqual({ rows: [], total: 0 });
    expect(callsOf('projects_backoffice')).toHaveLength(0);
  });

  it('búsqueda: escapa , ( ) % * y busca en código, nombre y parque', async () => {
    state.responses.wind_farms = { data: [{ id: 'f1' }], error: null };
    state.responses.projects_backoffice = { data: [], count: 0, error: null };
    await repo.listProjects({ group: 'activos', search: 'x)or(y,%Sierra*' });
    const farm = callsOf('wind_farms')[0];
    expect(opsOf(farm, 'ilike')[0]).toEqual(['ilike', 'name', '*x or y Sierra*']);
    const orArg = opsOf(callsOf('projects_backoffice')[0], 'or')[0][1];
    expect(orArg).toBe('code.ilike.*x or y Sierra*,name.ilike.*x or y Sierra*,wind_farm_id.in.(f1)');
    expect(orArg).not.toMatch(/\)or\(/);
  });

  it('búsqueda vacía o solo de símbolos no agrega filtro', async () => {
    state.responses.projects_backoffice = { data: [], count: 0, error: null };
    await repo.listProjects({ group: 'activos', search: '  ,,()  ' });
    expect(opsOf(callsOf('projects_backoffice')[0], 'or')).toHaveLength(0);
    expect(callsOf('wind_farms')).toHaveLength(0);
  });

  it('ownerEmail: sin colaborador coincidente devuelve vacío sin consultar proyectos', async () => {
    state.responses.collaborators = { data: [], error: null };
    const res = await repo.listProjects({ group: 'activos', ownerEmail: 'nadie@x.com' });
    expect(res).toEqual({ rows: [], total: 0 });
    expect(callsOf('projects_backoffice')).toHaveLength(0);
  });

  it('ownerEmail: busca al colaborador por su correo de trabajo (rh_05: ya no existe collaborator_emails)', async () => {
    state.responses.collaborators = { data: [], error: null };
    await repo.listProjects({ group: 'activos', ownerEmail: 'yo_100%@x.com' });
    expect(callsOf('collaborator_emails')).toHaveLength(0);
    const ilike = opsOf(callsOf('collaborators')[0], 'ilike')[0];
    expect(ilike).toEqual(['ilike', 'work_email', 'yo\\_100\\%@x.com']); // comodines escapados: coincidencia exacta
  });

  it('ownerEmail: restringe a los proyectos donde participa el colaborador', async () => {
    state.responses.collaborators = { data: [{ id: 'c1' }], error: null };
    state.responses.project_technicians = { data: [{ project_id: 'p1' }, { project_id: 'p1' }, { project_id: 'p2' }], error: null };
    state.responses.projects_backoffice = { data: [], count: 0, error: null };
    await repo.listProjects({ group: 'activos', ownerEmail: 'yo@x.com' });
    const ids = opsOf(callsOf('projects_backoffice')[0], 'in').find((o) => o[1] === 'id')[2];
    expect(ids.sort()).toEqual(['p1', 'p2']);
  });
});

describe('getProject', () => {
  it("getProject('no-uuid') → null sin llamar a la red", async () => {
    expect(await repo.getProject('no-uuid')).toBeNull();
    expect(await repo.getProject('')).toBeNull();
    expect(await repo.getProject(undefined)).toBeNull();
    expect(state.calls).toHaveLength(0);
  });

  it('un id válido que no existe → null', async () => {
    state.responses.projects_backoffice = { data: null, error: null };
    expect(await repo.getProject('11111111-1111-4111-8111-111111111111')).toBeNull();
  });

  it('devuelve el detalle con parque, equipo y fechas', async () => {
    state.responses.projects_backoffice = {
      data: row({
        farm: { name: 'P.E. Sierra Norte', turbine_count: 32, city: 'San Fernando', state: 'Tamaulipas', wtg_model: 'Vestas V136', manufacturer: 'Vestas' },
        supervisor: { id: 's1', full_name: 'Ricardo Méndez' }, planner: null, coordinator: { id: 'k1', full_name: 'Marco Torres' },
        actual_start_date: '2026-10-27', planning_approved_at: '2026-10-02T00:00:00Z', commercial_approved_at: '2026-10-06T00:00:00Z',
      }),
      error: null,
    };
    const p = await repo.getProject('11111111-1111-4111-8111-111111111111');
    expect(p).toMatchObject({
      code: 'PE-162-26', parkLocation: 'San Fernando, Tamaulipas', model: 'Vestas V136', actualStartDate: '2026-10-27',
      team: { supervisor: { name: 'Ricardo Méndez' }, planner: null, coordinator: { name: 'Marco Torres' } },
    });
    expect(p.technicians).toEqual([{ id: 'c1', name: 'Daniel Cruz' }]);
  });
});

describe('getProjectProgress', () => {
  it('pide los conteos a la base (project_repair_progress): 3 de 4 → 75%; sin daños → null', async () => {
    state.rpc.mockResolvedValue({ data: [{ project_id: 'a', done: 3, total: 4 }], error: null });
    const res = await repo.getProjectProgress(['a', 'b', 'a']);
    expect(state.rpc).toHaveBeenCalledWith('project_repair_progress', { p_projects: ['a', 'b'] });
    expect(res.a).toEqual({ done: 3, total: 4, unit: 'reparación', pct: 75 });
    expect(res.b).toBeNull();
    expect(callsOf('repair_damages')).toHaveLength(0); // no lee los daños: el avance no los expone (RN-PER-03)
  });

  it('si la base no tiene la función, cuenta los daños como antes', async () => {
    state.rpc.mockResolvedValue({ data: null, error: { code: 'PGRST202', message: 'Could not find the function' } });
    state.responses.repair_damages = {
      data: [
        { project_id: 'a', status: 'finalizado' }, { project_id: 'a', status: 'finalizado' }, { project_id: 'a', status: 'finalizado' },
        { project_id: 'a', status: 'en_proceso' },
      ],
      error: null,
    };
    const res = await repo.getProjectProgress(['a', 'b']);
    expect(res.a).toEqual({ done: 3, total: 4, unit: 'reparación', pct: 75 });
    expect(res.b).toBeNull();
  });

  it('cualquier otro error de la base se propaga (la pantalla dice «En desarrollo»)', async () => {
    state.rpc.mockResolvedValue({ data: null, error: { code: '42501', message: 'permission denied' } });
    await expect(repo.getProjectProgress(['a'])).rejects.toMatchObject({ code: '42501' });
  });

  it('lista vacía no consulta', async () => {
    expect(await repo.getProjectProgress([])).toEqual({});
    expect(state.calls).toHaveLength(0);
    expect(state.rpc).not.toHaveBeenCalled();
  });
});

describe('countProjects', () => {
  it('devuelve total y rango de años', async () => {
    state.responses.projects_backoffice = (call) =>
      opsOf(call, 'select')[0]?.[2]?.head
        ? { data: null, count: 823, error: null }
        : { data: [{ start_date: opsOf(call, 'order')[0][2]?.ascending ? '2021-02-21' : '2026-12-07' }], error: null };
    expect(await repo.countProjects()).toEqual({ total: 823, fromYear: 2021, toYear: 2026 });
  });
});

describe('listCodesForYear', () => {
  it('pide los códigos PE-%-AA del año y descarta los nulos', async () => {
    state.responses.projects_backoffice = { data: [{ code: 'PE-162-26' }, { code: null }, { code: 'PE-160-26' }], error: null };
    expect(await repo.listCodesForYear(2026)).toEqual(['PE-162-26', 'PE-160-26']);
    expect(opsOf(callsOf('projects_backoffice')[0], 'like')[0]).toEqual(['like', 'code', 'PE-%-26']);
  });
});

describe('catálogos del asistente', () => {
  it('listParks entrega parque con cliente y modelo', async () => {
    state.responses.wind_farms = {
      data: [{ id: 'f1', name: 'P.E. Sierra Norte', city: 'San Fernando', state: 'Tamaulipas', turbine_count: 32, wtg_model: 'Vestas V136', client: { id: 'cl1', name: 'Eólica del Golfo' } }],
      error: null,
    };
    expect(await repo.listParks()).toEqual([
      { id: 'f1', name: 'P.E. Sierra Norte', location: 'San Fernando, Tamaulipas', turbineCount: 32, model: 'Vestas V136', clientId: 'cl1', clientName: 'Eólica del Golfo' },
    ]);
  });

  it('listServices agrega la línea derivada de la categoría', async () => {
    state.responses.services = {
      data: [{ id: 's1', name: 'Reparación de palas', category: 'Servicios de palas' }, { id: 's2', name: 'Apoyo a Service', category: 'Mantenimiento' }],
      error: null,
    };
    const res = await repo.listServices();
    expect(res.map((s) => s.line)).toEqual(['Palas', 'Mantenimiento']);
  });

  it('listCollaborators pide solo columnas no sensibles', async () => {
    state.responses.collaborators = { data: [{ id: 'c1', full_name: 'Ana Vega', job_positions: null }], error: null };
    await repo.listCollaborators();
    const select = opsOf(callsOf('collaborators')[0], 'select')[0][1];
    expect(select).toBe('id, full_name, job_positions(job_position_roles(role_key))');
    expect(select).not.toMatch(/curp|nss|rfc|\*|is_technician/i);
  });

  it('es técnico quien tiene un puesto con rol «Técnico» (objeto o lista); sin puesto o con otro rol, no', async () => {
    const pos = (role) => ({ job_position_roles: role ? { role_key: role } : null });
    state.responses.collaborators = {
      data: [
        { id: 'c1', full_name: 'Con rol técnico', job_positions: pos('repairer') },
        { id: 'c2', full_name: 'Relación en lista', job_positions: [{ job_position_roles: [{ role_key: 'repairer' }] }] },
        { id: 'c3', full_name: 'Supervisor', job_positions: pos('supervisor') },
        { id: 'c4', full_name: 'Puesto sin rol', job_positions: pos(null) },
        { id: 'c5', full_name: 'Sin puesto', job_positions: null },
      ],
      error: null,
    };
    const res = await repo.listCollaborators();
    expect(res.map((c) => [c.name, c.isTechnician])).toEqual([
      ['Con rol técnico', true], ['Relación en lista', true], ['Supervisor', false], ['Puesto sin rol', false], ['Sin puesto', false],
    ]);
  });
});

describe('createProject', () => {
  const draft = {
    code: 'PE-0163-26', name: 'Reparación · P.E. Sierra Norte', clientId: 'cl1', windFarmId: 'f1', serviceId: 's1',
    supervisorId: 'sup', plannerId: 'pl', coordinatorId: null, startDate: '2026-12-01', endDate: '2027-01-15', turbines: 12,
    technicianIds: ['t1', 't2'],
  };

  it('inserta el proyecto en Planeación y sus técnicos; devuelve el id', async () => {
    state.responses.projects_backoffice = { data: { id: 'new-id' }, error: null };
    state.responses.project_technicians = { data: null, error: null };
    const id = await repo.createProject(draft);
    expect(id).toBe('new-id');
    const insert = opsOf(callsOf('projects_backoffice')[0], 'insert')[0][1];
    expect(insert).toMatchObject({
      code: 'PE-0163-26', status: 'planificacion', workflow_state: 'EN_PLANEACION', client_id: 'cl1', wind_farm_id: 'f1',
      service_id: 's1', supervisor_id: 'sup', planner_id: 'pl', coordinator_id: null, turbines_planned: '12',
    });
    const techs = opsOf(callsOf('project_technicians')[0], 'insert')[0][1];
    expect(techs).toEqual([{ project_id: 'new-id', collaborator_id: 't1' }, { project_id: 'new-id', collaborator_id: 't2' }]);
  });

  it('si fallan los técnicos, borra el proyecto recién creado y propaga el error', async () => {
    state.responses.projects_backoffice = (call) =>
      opsOf(call, 'delete').length ? { data: null, error: null } : { data: { id: 'new-id' }, error: null };
    state.responses.project_technicians = { data: null, error: { message: 'violates foreign key' } };
    await expect(repo.createProject(draft)).rejects.toThrow(/foreign key/);
    const deletes = callsOf('projects_backoffice').filter((c) => opsOf(c, 'delete').length);
    expect(deletes).toHaveLength(1);
    expect(opsOf(deletes[0], 'eq')[0]).toEqual(['eq', 'id', 'new-id']);
  });

  it('error al insertar el proyecto se propaga y no toca técnicos', async () => {
    state.responses.projects_backoffice = { data: null, error: { message: 'permission denied' } };
    await expect(repo.createProject(draft)).rejects.toThrow(/permission denied/);
    expect(callsOf('project_technicians')).toHaveLength(0);
  });

  it('sin técnicos no inserta en project_technicians', async () => {
    state.responses.projects_backoffice = { data: { id: 'new-id' }, error: null };
    await repo.createProject({ ...draft, technicianIds: [] });
    expect(callsOf('project_technicians')).toHaveLength(0);
  });
});
