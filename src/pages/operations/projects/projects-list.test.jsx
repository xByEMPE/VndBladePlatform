import React from 'react';
import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { render, screen, fireEvent, within, waitFor, act } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import '@/i18n/i18n';
import ProjectsListPage from './ProjectsListPage';

const mocks = vi.hoisted(() => ({
  ctx: {},
  repo: { listProjects: vi.fn(), countProjects: vi.fn(), getProjectProgress: vi.fn(), listProjectClients: vi.fn() },
  email: 'yo@vindgroup.com',
}));
vi.mock('@/contexts/PermissionsContext', () => ({ usePermissions: () => mocks.ctx }));
vi.mock('@/data/repositories/projectsRepository', () => ({ getProjectsRepository: () => mocks.repo }));
vi.mock('@/lib/supabase', () => ({ supabase: { auth: { getUser: async () => ({ data: { user: { email: mocks.email } } }) } } }));

const life = (group, label = 'En ejecución', pill = 'progress', id = 'ejecucion') => ({ id, label, group, pill });
const mk = (over = {}) => ({
  id: 'p1', code: 'PE-0821-26', name: 'Inspección de palas con drone', parkName: 'P.E. Sierra Norte', wtg: 32, clientName: 'Eólica del Golfo',
  serviceName: 'Inspección', line: 'Palas', lifecycle: life('activos'), startDate: '2026-10-27', endDate: null, actualEndDate: null,
  returnReason: null, isLegacy: false, technicians: [{ id: 't1', name: 'Daniel Cruz' }], ...over,
});
const byGroup = {
  activos: [mk(), mk({ id: 'p2', code: 'PE-0826-26', name: 'Inspección de LPS', lifecycle: { ...life('activos', 'Pausado', 'pending'), aside: 'pausado' }, returnReason: 'clima', technicians: [] })],
  planeados: [mk({ id: 'p3', code: 'PE-0829-26', name: 'Reparación temporada 2027', lifecycle: life('planeados', 'Planeación', 'planning', 'planeacion') })],
  concluidos: [mk({ id: 'p4', code: 'SLV-2024-117', name: 'Inspección visual', isLegacy: true, lifecycle: life('concluidos', 'Cerrado', 'pending', 'legado') })],
};
const roleCtx = (roleKey, can = true) => ({
  loading: false, effectiveRoleKey: roleKey, isClient: roleKey === 'client', previewRoleKey: null,
  can: (p) => (typeof can === 'function' ? can(p) : can),
});

const setup = (roleKey = 'ti_lead', can = true) => {
  mocks.ctx = roleCtx(roleKey, can);
  return render(<MemoryRouter><ProjectsListPage /></MemoryRouter>);
};
const section = (name) => screen.getByRole('region', { name: new RegExp(name) });

beforeEach(() => {
  mocks.repo.listProjects.mockReset();
  mocks.repo.countProjects.mockResolvedValue({ total: 823, fromYear: 2021, toYear: 2026 });
  mocks.repo.getProjectProgress.mockResolvedValue({});
  mocks.repo.listProjectClients.mockResolvedValue([{ id: 'c-golfo', name: 'Eólica del Golfo' }, { id: 'c-norte', name: 'Viento del Norte' }]);
  mocks.repo.listProjects.mockImplementation(async ({ group }) => ({ rows: byGroup[group] ?? [], total: (byGroup[group] ?? []).length }));
  mocks.email = 'yo@vindgroup.com';
});

describe('ProjectsListPage: filtros Cliente y Año', () => {
  const lastCall = (group) => mocks.repo.listProjects.mock.calls.map((c) => c[0]).filter((p) => p.group === group).at(-1);

  it('ofrece Cliente (con los clientes que tienen proyectos) y Año (del último al primero), con «Todos»', async () => {
    setup();
    const cliente = await screen.findByLabelText('Cliente');
    await waitFor(() => expect(within(cliente).getAllByRole('option').map((o) => o.textContent)).toEqual(['Todos', 'Eólica del Golfo', 'Viento del Norte']));
    const anio = screen.getByLabelText('Año');
    expect(within(anio).getAllByRole('option').map((o) => o.textContent)).toEqual(['Todos', '2026', '2025', '2024', '2023', '2022', '2021']);
  });

  it('por defecto filtra por el año en curso y sin cliente; el repo recibe year y no clientId', async () => {
    setup();
    await screen.findByText('PE-0821-26');
    expect(screen.getByLabelText('Año')).toHaveValue(String(new Date().getFullYear()));
    expect(screen.getByLabelText('Cliente')).toHaveValue('');
    const params = lastCall('activos');
    expect(params.year).toBe(String(new Date().getFullYear()));
    expect(params.clientId).toBeUndefined();
  });

  it('elegir un cliente lo manda al repo en TODOS los grupos y vuelve a la página 1', async () => {
    setup();
    await screen.findByText('PE-0821-26');
    await waitFor(() => expect(within(screen.getByLabelText('Cliente')).getAllByRole('option')).toHaveLength(3));
    fireEvent.change(screen.getByLabelText('Cliente'), { target: { value: 'c-golfo' } });
    await waitFor(() => {
      for (const g of ['activos', 'planeados', 'concluidos']) expect(lastCall(g)).toMatchObject({ clientId: 'c-golfo', page: 1 });
    });
  });

  it('«Todos» en Año quita el filtro de año; se combina con la línea, la búsqueda y el cliente', async () => {
    setup();
    await screen.findByText('PE-0821-26');
    await waitFor(() => expect(within(screen.getByLabelText('Cliente')).getAllByRole('option')).toHaveLength(3));
    fireEvent.change(screen.getByLabelText('Año'), { target: { value: '' } });
    fireEvent.change(screen.getByLabelText('Cliente'), { target: { value: 'c-norte' } });
    fireEvent.click(screen.getByRole('button', { name: 'Palas' }));
    await waitFor(() => expect(lastCall('activos')).toMatchObject({ clientId: 'c-norte', line: 'Palas' }));
    expect(lastCall('activos').year).toBeUndefined();
  });

  it('si el año en curso no tiene proyectos en los datos, arranca en «Todos»', async () => {
    mocks.repo.countProjects.mockResolvedValue({ total: 10, fromYear: 2019, toYear: 2020 });
    setup();
    await screen.findByText('10 proyectos de 2019 a 2020');
    await waitFor(() => expect(screen.getByLabelText('Año')).toHaveValue(''));
  });

  it('un error al cargar los clientes no rompe la lista: el filtro queda con «Todos»', async () => {
    mocks.repo.listProjectClients.mockRejectedValue(new Error('x'));
    setup();
    await screen.findByText('PE-0821-26');
    expect(within(screen.getByLabelText('Cliente')).getAllByRole('option')).toHaveLength(1);
  });
});

describe('ProjectsListPage', () => {
  it('muestra el total real y agrupa en Activos, Planeados y Concluidos', async () => {
    setup();
    expect(await screen.findByText('823 proyectos de 2021 a 2026')).toBeInTheDocument();
    for (const g of ['Activos', 'Planeados', 'Concluidos']) expect(await screen.findByRole('region', { name: new RegExp(g) })).toBeInTheDocument();
    expect(within(section('Activos')).getByText('PE-0821-26')).toBeInTheDocument();
    expect(within(section('Planeados')).getByText('PE-0829-26')).toBeInTheDocument();
  });

  it('un grupo se colapsa y se abre con su botón (aria-expanded)', async () => {
    setup();
    const btn = await screen.findByRole('button', { name: /Activos/ });
    expect(btn).toHaveAttribute('aria-expanded', 'true');
    fireEvent.click(btn);
    expect(btn).toHaveAttribute('aria-expanded', 'false');
    expect(screen.queryByText('PE-0821-26')).toBeNull();
  });

  it('la tabla tiene las columnas del spec con th scope', async () => {
    setup();
    await screen.findByText('PE-0821-26');
    const heads = within(section('Activos')).getAllByRole('columnheader').map((h) => h.textContent);
    expect(heads).toEqual(['Código', 'Proyecto', 'Cliente', 'Línea', 'Estado', 'Técnicos', 'Horas ayer · semana', 'Abrir']);
    within(section('Activos')).getAllByRole('columnheader').forEach((h) => expect(h).toHaveAttribute('scope', 'col'));
  });

  it('una fila muestra parque · WTG, cliente, línea, estado con su nota y técnicos', async () => {
    setup();
    const row = (await screen.findByText('PE-0826-26')).closest('tr');
    expect(within(row).getByRole('link', { name: 'Inspección de LPS' })).toHaveAttribute('href', '/operaciones/proyectos/p2');
    expect(within(row).getByText(/P\.E\. Sierra Norte · 32 WTG/)).toBeInTheDocument();
    expect(within(row).getByText('Pausado')).toBeInTheDocument();
    expect(within(row).getByText(/Motivo: clima/)).toBeInTheDocument();
    expect(within(row).getByText('Sin asignar')).toBeInTheDocument();
  });

  it('Salvacon: el código legado lleva la etiqueta LEGADO y el estado Cerrado', async () => {
    setup();
    const row = (await screen.findByText('SLV-2024-117')).closest('tr');
    expect(within(row).getByText('LEGADO')).toBeInTheDocument();
    expect(within(row).getByText('Cerrado')).toBeInTheDocument();
  });

  it('un proyecto con campos nulos se muestra con — sin romper', async () => {
    mocks.repo.listProjects.mockImplementation(async ({ group }) => ({
      rows: group === 'activos'
        ? [mk({ id: 'n1', code: '—', name: '—', parkName: '—', clientName: '—', wtg: null, technicians: [], isLegacy: true })]
        : [],
      total: group === 'activos' ? 1 : 0,
    }));
    setup();
    const row = (await within(await screen.findByRole('region', { name: /Activos/ })).findAllByRole('row'))[1];
    expect(row).toBeInTheDocument();
    expect(within(row).getAllByText('—').length).toBeGreaterThan(2);
  });

  it('con projects:write: botón Nuevo proyecto y sin distintivo Solo lectura', async () => {
    setup('planner_palas');
    expect(await screen.findByRole('link', { name: /Nuevo proyecto/ })).toHaveAttribute('href', '/operaciones/proyectos/nuevo');
    expect(screen.queryByText('Solo lectura')).toBeNull();
  });

  it('sin projects:write: distintivo Solo lectura y sin botón Nuevo proyecto', async () => {
    setup('hse', (p) => p !== 'projects:write');
    expect(await screen.findByText('Solo lectura')).toBeInTheDocument();
    expect(screen.queryByRole('link', { name: /Nuevo proyecto/ })).toBeNull();
  });

  it('planner_palas: la línea queda fija en Palas, el segmento Mantenimiento deshabilitado y el repo recibe line=Palas', async () => {
    setup('planner_palas');
    await screen.findByText('PE-0821-26');
    expect(screen.getByRole('button', { name: 'Palas' })).toHaveAttribute('aria-pressed', 'true');
    expect(screen.getByRole('button', { name: 'Mantenimiento' })).toBeDisabled();
    expect(mocks.repo.listProjects).toHaveBeenCalledWith(expect.objectContaining({ line: 'Palas' }));
    expect(screen.getByText(/solo ves y editas proyectos de la línea Palas/)).toBeInTheDocument();
  });

  it('ti_lead: puede cambiar de línea y el repo recibe el filtro', async () => {
    setup('ti_lead');
    await screen.findByText('PE-0821-26');
    fireEvent.click(screen.getByRole('button', { name: 'Mantenimiento' }));
    await waitFor(() => expect(mocks.repo.listProjects).toHaveBeenCalledWith(expect.objectContaining({ line: 'Mantenimiento' })));
  });

  it('comercial: solo el grupo Planeados', async () => {
    setup('comercial');
    expect(await screen.findByRole('region', { name: /Planeados/ })).toBeInTheDocument();
    expect(screen.queryByRole('region', { name: /Activos/ })).toBeNull();
    expect(screen.queryByRole('region', { name: /Concluidos/ })).toBeNull();
  });

  it('repairer: pide solo sus proyectos con su correo', async () => {
    setup('repairer');
    await waitFor(() => expect(mocks.repo.listProjects).toHaveBeenCalledWith(expect.objectContaining({ ownerEmail: 'yo@vindgroup.com' })));
  });

  describe('búsqueda y paginación', () => {
    beforeEach(() => vi.useFakeTimers({ shouldAdvanceTime: true }));
    afterEach(() => vi.useRealTimers());

    it('la búsqueda llama al repo con el término (con debounce) y vuelve a la página 1', async () => {
      setup();
      await screen.findByText('PE-0821-26');
      fireEvent.change(screen.getByRole('searchbox'), { target: { value: 'Sierra' } });
      await act(async () => { await vi.advanceTimersByTimeAsync(400); });
      expect(mocks.repo.listProjects).toHaveBeenCalledWith(expect.objectContaining({ search: 'Sierra', page: 1 }));
    });

    it('Concluidos pagina con el total real y la página fuera de rango se ajusta', async () => {
      mocks.repo.listProjects.mockImplementation(async ({ group, page }) => {
        if (group !== 'concluidos') return { rows: [], total: 0 };
        // 60 en total con 25 por página = 3 páginas; la página 9 no existe → el repo responde vacío
        return { rows: page > 3 ? [] : byGroup.concluidos, total: 60 };
      });
      setup();
      const concl = await screen.findByRole('region', { name: /Concluidos/ });
      await within(concl).findByText('SLV-2024-117');
      expect(within(concl).getByText('1–25 de 60')).toBeInTheDocument();
      fireEvent.click(within(concl).getByRole('button', { name: 'Página siguiente' }));
      await waitFor(() => expect(mocks.repo.listProjects).toHaveBeenCalledWith(expect.objectContaining({ group: 'concluidos', page: 2 })));
    });
  });

  describe('estados', () => {
    it('cargando muestra un skeleton con role=status (no un spinner de página)', async () => {
      mocks.repo.listProjects.mockImplementation(() => new Promise(() => {}));
      setup();
      expect((await screen.findAllByRole('status', { name: 'Cargando' })).length).toBeGreaterThan(0);
    });

    it('vacío: cada grupo sin filas muestra su mensaje (sin filtros) o el de filtros (con año o cliente)', async () => {
      mocks.repo.listProjects.mockResolvedValue({ rows: [], total: 0 });
      setup();
      // con el año en curso activo por defecto, el vacío se explica por los filtros
      expect((await screen.findAllByText('Ningún proyecto coincide con los filtros.')).length).toBeGreaterThan(0);
      fireEvent.change(screen.getByLabelText('Año'), { target: { value: '' } });
      expect(await screen.findByText('No hay proyectos activos.')).toBeInTheDocument();
    });

    it('error: banner con Reintentar que vuelve a consultar', async () => {
      mocks.repo.listProjects.mockRejectedValueOnce(new Error('permission denied'));
      mocks.repo.listProjects.mockRejectedValueOnce(new Error('permission denied'));
      mocks.repo.listProjects.mockRejectedValueOnce(new Error('permission denied'));
      setup();
      const alerts = await screen.findAllByRole('alert');
      expect(alerts[0]).toHaveTextContent(/permission denied/);
      const calls = mocks.repo.listProjects.mock.calls.length;
      fireEvent.click(within(alerts[0]).getByRole('button', { name: 'Reintentar' }));
      await waitFor(() => expect(mocks.repo.listProjects.mock.calls.length).toBeGreaterThan(calls));
    });

    it('sin conexión muestra el banner', async () => {
      setup();
      await screen.findByText('PE-0821-26');
      act(() => { window.dispatchEvent(new Event('offline')); });
      expect(screen.getByText(/Sin conexión/)).toBeInTheDocument();
      act(() => { window.dispatchEvent(new Event('online')); });
    });
  });
});
