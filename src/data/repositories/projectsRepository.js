import { supabase } from '@/lib/supabase';
import { GROUP_STATUSES, PALAS_CATEGORY, escapeSearch, isLegacyCode, lifecycleOf, serviceLine } from './projectLifecycle';

// Repositorio de Proyectos sobre `projects_backoffice` (en Docker: el gateway local, no la nube).
// Las pantallas solo conocen estas funciones; cambiar de fuente no las toca.
// Seguridad de datos: de `collaborators` solo se piden id y nombre (nunca CURP, NSS, RFC ni contacto).

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const DASH = '—';
/** Rol por puesto que hace técnico a un colaborador (en pantalla se llama «Técnico»). */
const TECHNICIAN_ROLE_KEY = 'repairer';

const AWAITING_COMMERCIAL = ['POR_APROBAR_COMERCIAL', 'EN_PLANEACION'];
const PERSON = 'id, full_name';
const LIST_SELECT = `
  id, code, name, status, start_date, end_date, actual_end_date, commercial_approved_at, return_reason,
  turbines_planned_norm, turbines_involved,
  client:companies!projects_backoffice_client_id_fkey(name),
  farm:wind_farms!projects_backoffice_wind_farm_id_fkey(name, turbine_count),
  service:services!projects_backoffice_service_id_fkey(name, category),
  technicians:project_technicians(is_active, collaborator:collaborators(${PERSON}))`;
const DETAIL_SELECT = `
  id, code, name, status, start_date, end_date, actual_start_date, actual_end_date, planning_approved_at,
  commercial_approved_at, return_reason, turbines_planned_norm, turbines_involved,
  client:companies!projects_backoffice_client_id_fkey(name),
  farm:wind_farms!projects_backoffice_wind_farm_id_fkey(name, turbine_count, city, ...mx_states(state:name), wtg_model, manufacturer),
  service:services!projects_backoffice_service_id_fkey(name, category),
  supervisor:collaborators!projects_backoffice_supervisor_id_fkey(${PERSON}),
  planner:collaborators!projects_backoffice_planner_id_fkey(${PERSON}),
  coordinator:collaborators!projects_backoffice_coordinator_id_fkey(${PERSON}),
  technicians:project_technicians(is_active, collaborator:collaborators(${PERSON}))`;

// Códigos con los que la base avisa que una función aún no existe (PGRST202 en PostgREST v12; 42883 en Postgres).
const MISSING_FUNCTION = ['PGRST202', '42883'];

const unwrap = ({ data, error, count }) => {
  if (error) throw new Error(error.message || 'Error al consultar la base de datos');
  return { data, count };
};

const person = (p) => (p?.id ? { id: p.id, name: p.full_name ?? DASH } : null);

const toRow = (r) => ({
  id: r.id,
  code: r.code ?? DASH,
  name: r.name ?? DASH,
  parkName: r.farm?.name ?? DASH,
  wtg: r.turbines_planned_norm ?? r.turbines_involved ?? r.farm?.turbine_count ?? null,
  clientName: r.client?.name ?? DASH,
  serviceName: r.service?.name ?? DASH,
  line: serviceLine(r.service?.category),
  lifecycle: lifecycleOf({ status: r.status, code: r.code, commercialApprovedAt: r.commercial_approved_at }),
  startDate: r.start_date ?? null,
  endDate: r.end_date ?? null,
  actualEndDate: r.actual_end_date ?? null,
  returnReason: r.return_reason ?? null,
  isLegacy: isLegacyCode(r.code),
  technicians: (r.technicians ?? [])
    .filter((t) => t?.is_active !== false && t?.collaborator?.id)
    .map((t) => ({ id: t.collaborator.id, name: t.collaborator.full_name ?? DASH })),
});

const joinPlace = (city, state) => [city, state].filter(Boolean).join(', ') || DASH;

// Servicios de la línea Palas (son pocos: se consultan en cada lista para no depender de caché).
const palasServiceIds = async () => {
  const { data } = unwrap(await supabase.from('services').select('id').eq('category', PALAS_CATEGORY));
  return (data ?? []).map((s) => s.id);
};

// «Mis proyectos» (reparador/auxiliar): los proyectos donde participa el colaborador con ese correo.
// Las cuentas no están enlazadas con colaboradores, así que se resuelve por el correo de trabajo del colaborador
// (la cuenta de acceso se crea con ese mismo correo).
const projectIdsOfEmail = async (email) => {
  const pattern = String(email ?? '').replace(/[%_\\]/g, '\\$&');
  const { data: matches } = unwrap(await supabase.from('collaborators').select('id').ilike('work_email', pattern).limit(5));
  const collaboratorIds = (matches ?? []).map((c) => c.id);
  if (collaboratorIds.length === 0) return [];
  const { data } = unwrap(
    await supabase.from('project_technicians').select('project_id').in('collaborator_id', collaboratorIds).eq('is_active', true),
  );
  return [...new Set((data ?? []).map((t) => t.project_id))];
};

const repository = {
  /**
   * Página de proyectos de un grupo (activos | planeados | concluidos), con búsqueda, línea y «solo los míos».
   * @returns {Promise<{ rows: ReturnType<typeof toRow>[], total: number }>}
   */
  async listProjects({ group, line, search, clientId, year, page = 1, pageSize = 25, ownerEmail, awaitingCommercial = false } = {}) {
    let ownIds = null;
    if (ownerEmail) {
      ownIds = await projectIdsOfEmail(ownerEmail);
      if (ownIds.length === 0) return { rows: [], total: 0 };
    }

    let palasIds = null;
    if (line) {
      palasIds = await palasServiceIds();
      if (line === 'Palas' && palasIds.length === 0) return { rows: [], total: 0 };
    }

    const term = escapeSearch(search);
    let farmIds = [];
    if (term) {
      const { data } = unwrap(await supabase.from('wind_farms').select('id').ilike('name', `*${term}*`).limit(50));
      farmIds = (data ?? []).map((f) => f.id);
    }

    const from = (Math.max(1, page) - 1) * pageSize;
    let query = supabase
      .from('projects_backoffice')
      .select(LIST_SELECT, { count: 'exact' })
      .in('status', GROUP_STATUSES[group] ?? GROUP_STATUSES.concluidos);
    // Cola de aprobación comercial: sin aprobación aplicada y en el flujo que espera esa decisión
    // (los legados por aprobar y los proyectos nuevos que el asistente deja en planeación).
    if (awaitingCommercial) query = query.in('workflow_state', AWAITING_COMMERCIAL).is('commercial_approved_at', null);
    if (ownIds) query = query.in('id', ownIds);
    if (line === 'Palas') query = query.in('service_id', palasIds);
    if (line === 'Mantenimiento' && palasIds.length > 0) query = query.or(`service_id.is.null,service_id.not.in.(${palasIds.join(',')})`);
    // Cliente (solo un UUID válido) y año de inicio (los proyectos sin fecha de inicio no entran al filtrar por año)
    if (UUID.test(String(clientId ?? ''))) query = query.eq('client_id', clientId);
    const y = Number(year);
    if (Number.isInteger(y) && y >= 1900 && y <= 2100) query = query.gte('start_date', `${y}-01-01`).lte('start_date', `${y}-12-31`);
    if (term) {
      const byPark = farmIds.length > 0 ? `,wind_farm_id.in.(${farmIds.join(',')})` : '';
      query = query.or(`code.ilike.*${term}*,name.ilike.*${term}*${byPark}`);
    }
    const { data, count } = unwrap(
      await query
        .order('start_date', { ascending: false, nullsFirst: false })
        .order('created_at', { ascending: false })
        .range(from, from + pageSize - 1),
    );
    return { rows: (data ?? []).map(toRow), total: count ?? 0 };
  },

  /** Clientes que tienen proyectos (para el filtro «Cliente»), por nombre. */
  async listProjectClients() {
    const { data } = unwrap(
      await supabase
        .from('projects_backoffice')
        .select('client_id, client:companies!projects_backoffice_client_id_fkey(name)')
        .not('client_id', 'is', null)
        .limit(2000),
    );
    const byId = new Map();
    (data ?? []).forEach((r) => {
      const client = Array.isArray(r.client) ? r.client[0] : r.client;
      if (r.client_id && client?.name && !byId.has(r.client_id)) byId.set(r.client_id, client.name);
    });
    return [...byId].map(([id, name]) => ({ id, name })).sort((a, b) => a.name.localeCompare(b.name, 'es'));
  },

  /** Detalle de un proyecto; un id que no es UUID o no existe → null (sin consultar si el formato es inválido). */
  async getProject(id) {
    if (!UUID.test(String(id ?? ''))) return null;
    const { data } = unwrap(await supabase.from('projects_backoffice').select(DETAIL_SELECT).eq('id', id).maybeSingle());
    if (!data) return null;
    return {
      ...toRow(data),
      parkLocation: joinPlace(data.farm?.city, data.farm?.state),
      model: data.farm?.wtg_model ?? DASH,
      manufacturer: data.farm?.manufacturer ?? DASH,
      actualStartDate: data.actual_start_date ?? null,
      planningApprovedAt: data.planning_approved_at ?? null,
      commercialApprovedAt: data.commercial_approved_at ?? null,
      team: { supervisor: person(data.supervisor), planner: person(data.planner), coordinator: person(data.coordinator) },
    };
  },

  /**
   * Avance por proyecto = reparaciones concluidas ÷ asignadas (daños `finalizado` sobre el total). Solo hay datos
   * para proyectos de reparación; el resto devuelve null (la pantalla dice «En desarrollo»).
   * @returns {Promise<Record<string, {done: number, total: number, unit: 'reparación', pct: number}|null>>}
   */
  async getProjectProgress(ids) {
    const list = [...new Set(ids ?? [])];
    if (list.length === 0) return {};
    const acc = {};
    // Conteos de la base (project_repair_progress, per_07): da el avance también a quien no puede leer los daños
    // (RN-PER-03). En bases sin esa función se cuentan los daños como antes.
    const rpc = await supabase.rpc('project_repair_progress', { p_projects: list });
    if (!rpc.error) {
      (rpc.data ?? []).forEach((r) => { acc[r.project_id] = { done: r.done, total: r.total }; });
    } else if (MISSING_FUNCTION.includes(rpc.error.code)) {
      const { data } = unwrap(await supabase.from('repair_damages').select('project_id, status').in('project_id', list));
      (data ?? []).forEach((d) => {
        const entry = (acc[d.project_id] ??= { done: 0, total: 0 });
        entry.total += 1;
        if (d.status === 'finalizado') entry.done += 1;
      });
    } else {
      throw rpc.error;
    }
    return Object.fromEntries(
      list.map((id) => {
        const e = acc[id];
        return [id, e ? { done: e.done, total: e.total, unit: 'reparación', pct: Math.round((e.done / e.total) * 100) } : null];
      }),
    );
  },

  /** Total de proyectos y rango de años de inicio (para «823 proyectos de 2021 a 2026»). */
  async countProjects() {
    const { count } = unwrap(await supabase.from('projects_backoffice').select('id', { count: 'exact', head: true }));
    const edge = async (ascending) => {
      const { data } = unwrap(
        await supabase.from('projects_backoffice').select('start_date').not('start_date', 'is', null).order('start_date', { ascending }).limit(1),
      );
      return data?.[0]?.start_date ? Number(String(data[0].start_date).slice(0, 4)) : null;
    };
    return { total: count ?? 0, fromYear: await edge(true), toYear: await edge(false) };
  },

  /** Códigos `PE-…-AA` de un año (para sugerir el siguiente código en el asistente). */
  async listCodesForYear(year) {
    const yy = String(year % 100).padStart(2, '0');
    const { data } = unwrap(await supabase.from('projects_backoffice').select('code').like('code', `PE-%-${yy}`).limit(5000));
    return (data ?? []).map((r) => r.code).filter(Boolean);
  },

  /** Parques con su cliente y modelo, para el paso 2 del asistente. */
  async listParks() {
    const { data } = unwrap(
      await supabase
        .from('wind_farms')
        .select('id, name, city, ...mx_states(state:name), turbine_count, wtg_model, client:companies!wind_farms_client_id_fkey(id, name)')
        .order('name'),
    );
    return (data ?? []).map((f) => ({
      id: f.id,
      name: f.name,
      location: joinPlace(f.city, f.state),
      turbineCount: f.turbine_count ?? null,
      model: f.wtg_model ?? DASH,
      clientId: f.client?.id ?? null,
      clientName: f.client?.name ?? DASH,
    }));
  },

  /** Servicios activos con su línea derivada de la categoría (paso 1 del asistente). */
  async listServices() {
    const { data } = unwrap(await supabase.from('services').select('id, name, category').eq('is_active', true).order('name'));
    return (data ?? []).map((s) => ({ id: s.id, name: s.name, category: s.category ?? null, line: serviceLine(s.category) }));
  },

  /**
   * Colaboradores activos para armar el equipo (solo id, nombre y si es técnico). Es técnico quien tiene un puesto con
   * el rol «Técnico» (`job_position_roles.role_key = 'repairer'`); ya no hay una casilla aparte.
   */
  async listCollaborators() {
    const { data } = unwrap(
      await supabase
        .from('collaborators')
        .select('id, full_name, job_positions(job_position_roles(role_key))')
        .eq('is_active', true)
        .order('full_name'),
    );
    return (data ?? []).map((c) => {
      const position = Array.isArray(c.job_positions) ? c.job_positions[0] : c.job_positions;
      const link = Array.isArray(position?.job_position_roles) ? position.job_position_roles[0] : position?.job_position_roles;
      return { id: c.id, name: c.full_name ?? DASH, isTechnician: link?.role_key === TECHNICIAN_ROLE_KEY };
    });
  },

  /**
   * Crea el proyecto en Planeación con sus técnicos. Si fallan los técnicos, borra el proyecto recién creado
   * para no dejar un proyecto a medias.
   * @returns {Promise<string>} id del proyecto
   */
  async createProject(draft) {
    const { data } = unwrap(
      await supabase
        .from('projects_backoffice')
        .insert({
          code: draft.code,
          name: draft.name,
          client_id: draft.clientId ?? null,
          wind_farm_id: draft.windFarmId ?? null,
          service_id: draft.serviceId ?? null,
          supervisor_id: draft.supervisorId ?? null,
          planner_id: draft.plannerId ?? null,
          coordinator_id: draft.coordinatorId ?? null,
          start_date: draft.startDate ?? null,
          end_date: draft.endDate ?? null,
          // La base guarda los WTG planeados como texto (`turbines_planned`) y un trigger calcula `turbines_planned_norm`.
          turbines_planned: draft.turbines != null ? String(draft.turbines) : null,
          status: 'planificacion',
          workflow_state: 'EN_PLANEACION',
        })
        .select('id')
        .single(),
    );
    const projectId = data.id;
    const technicianIds = draft.technicianIds ?? [];
    if (technicianIds.length > 0) {
      const { error } = await supabase
        .from('project_technicians')
        .insert(technicianIds.map((collaboratorId) => ({ project_id: projectId, collaborator_id: collaboratorId })));
      if (error) {
        await supabase.from('projects_backoffice').delete().eq('id', projectId);
        throw new Error(error.message || 'No se pudo asignar el equipo');
      }
    }
    return projectId;
  },
};

/** Repositorio de proyectos (fuente: la base de Docker vía el gateway local). */
export const getProjectsRepository = () => repository;
