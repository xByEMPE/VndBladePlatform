import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, fireEvent, within, waitFor } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import '@/i18n/i18n';
// Permisos validados de cada rol (la misma lista que la base entrega con my_permissions())
import { permissionsFor } from '../../../docker/local-db/modelo/permisos_por_rol.mjs';
import MyPanelPage from './MyPanelPage';

const mocks = vi.hoisted(() => ({
  ctx: {}, today: new Date('2026-12-10T12:00:00'), toast: vi.fn(),
  repo: { listProjects: vi.fn(), getProjectProgress: vi.fn(), getProject: vi.fn() },
}));
vi.mock('@/contexts/PermissionsContext', () => ({ usePermissions: () => mocks.ctx }));
vi.mock('./useToday', async (orig) => ({ ...(await orig()), useToday: () => mocks.today }));
vi.mock('@/components/ui/use-toast', () => ({ toast: mocks.toast }));
vi.mock('@/data/repositories/projectsRepository', () => ({ getProjectsRepository: () => mocks.repo }));
vi.mock('@/data/repositories/ticketsRepository', () => ({
  getTicketsRepository: () => ({ listUrgentTickets: async () => [], ticketStats: async () => ({ open: 0, urgent: 0, resolvedMonth: 0 }) }),
}));
vi.mock('@/pages/DashboardPage', () => ({ default: ({ embedded }) => <p>mapa de proyectos actual{embedded ? ' (incrustado)' : ''}</p> }));

const MONDAY = new Date('2026-12-07T12:00:00');
const row = (over = {}) => ({
  id: 'p1', code: 'PE-0821-26', name: 'Inspección de palas con drone', parkName: 'P.E. Sierra Norte', wtg: 32, clientName: 'Eólica del Golfo',
  serviceName: 'Inspección', line: 'Palas', lifecycle: { id: 'ejecucion', label: 'En ejecución', group: 'activos', pill: 'progress' },
  startDate: '2026-10-27', technicians: [], ...over,
});

const setup = (roleKey, { loading = false } = {}) => {
  mocks.ctx = {
    loading, effectiveRoleKey: roleKey, previewRoleKey: null, isClient: roleKey === 'client',
    permissions: permissionsFor(roleKey), can: () => true,
  };
  return render(<MemoryRouter><MyPanelPage /></MemoryRouter>);
};

beforeEach(() => {
  mocks.today = new Date('2026-12-10T12:00:00');
  mocks.toast.mockReset();
  mocks.repo.listProjects.mockReset().mockResolvedValue({ rows: [row()], total: 1 });
  mocks.repo.getProjectProgress.mockReset().mockResolvedValue({});
  mocks.repo.getProject.mockReset().mockResolvedValue(null);
});

describe('MyPanelPage', () => {
  it('muestra Mi panel con la fecha, sin chip de rol', async () => {
    setup('planner_palas');
    expect(await screen.findByRole('heading', { level: 1, name: 'Mi panel' })).toBeInTheDocument();
    expect(screen.getByText(/jueves, 10 de diciembre de 2026/i)).toBeInTheDocument();
    expect(screen.queryByText('Planner palas')).toBeNull();
  });

  it('planners: el bloque de semanales aparece solo los lunes', async () => {
    const { unmount } = setup('planner_palas');
    await screen.findByRole('heading', { level: 1 });
    expect(screen.queryByText('Reportes semanales por revisar')).toBeNull();
    expect(screen.getByText('Reportes diarios pendientes')).toBeInTheDocument();
    unmount();
    mocks.today = MONDAY;
    setup('planner_palas');
    expect(await screen.findByText('Reportes semanales por revisar')).toBeInTheDocument();
  });

  it('supervisor: sin diarios ni semanales, con avance y rendimiento por equipo', async () => {
    mocks.today = MONDAY;
    setup('supervisor');
    expect(await screen.findByText('Proyectos activos · % de avance')).toBeInTheDocument();
    expect(screen.getByText('Rendimiento por equipo')).toBeInTheDocument();
    expect(screen.queryByText('Reportes diarios pendientes')).toBeNull();
    expect(screen.queryByText('Reportes semanales por revisar')).toBeNull();
  });

  it('coordinador: "Requiere tu atención" precede al seguimiento en el DOM', async () => {
    setup('coord_palas');
    const attention = await screen.findByRole('region', { name: /Requiere tu atención/ });
    expect(within(attention).getByText('Reparaciones por revisar')).toBeInTheDocument();
    const progress = await screen.findByText('Avance de proyectos de reparación e inspección');
    expect(attention.compareDocumentPosition(progress) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
  });

  it('no existe ninguna tarjeta KPI de "propuestas opcionales"', async () => {
    mocks.today = MONDAY;
    for (const role of ['planner_palas', 'coord_palas', 'comercial', 'hse']) {
      const { unmount } = setup(role);
      await screen.findByRole('heading', { level: 1 });
      ['Avance promedio', 'Proyectos a tiempo', 'Aprobados del mes', 'Cumplimiento del mes %', 'Reportes atrasados', 'Respuesta promedio'].forEach((t) =>
        expect(screen.queryByText(t)).toBeNull());
      unmount();
    }
  });

  it('gestor documental, HSE y RH muestran sus bloques en desarrollo', async () => {
    for (const [role, texts] of [
      ['gestor_doc', ['Evidencia documental por confirmar', 'Documentos por actualizar']],
      ['hse', ['Pendientes de recabar del mes']],
      ['hr_admin', ['Cursos y certificaciones por vencer', 'Esta semana']],
      ['repairer', ['Mis proyectos y aerogeneradores']],
      ['quality', ['Reportes de reparación']],
    ]) {
      const { unmount } = setup(role);
      for (const t of texts) expect(await screen.findByText(t)).toBeInTheDocument();
      expect(screen.getAllByText(/se está desarrollando/).length).toBeGreaterThan(0);
      unmount();
    }
  });

  it('cliente: tarjeta con enlace al portal de reportes existente', async () => {
    setup('client');
    expect(await screen.findByRole('link', { name: /Abrir el portal de reportes/ })).toHaveAttribute('href', '/reports-portal');
  });

  it('cliente: debajo de los reportes ve el mapa de sus proyectos, sin pestañas y sin segundo encabezado', async () => {
    setup('client');
    expect(await screen.findByText('mapa de proyectos actual (incrustado)')).toBeInTheDocument();
    expect(screen.queryByRole('tab')).toBeNull();
    expect(screen.getAllByRole('heading', { level: 1 })).toHaveLength(1);
  });

  it('TI: pestañas Mi panel (tickets en desarrollo) y Mapa de proyectos (panel actual)', async () => {
    setup('ti_lead');
    expect(await screen.findByRole('tab', { name: 'Mi panel' })).toHaveAttribute('aria-selected', 'true');
    expect(screen.getByText('Tickets urgentes')).toBeInTheDocument();
    ['Incidencias abiertas', 'Urgentes', 'Resueltas este mes'].forEach((t) => expect(screen.getByText(t)).toBeInTheDocument());
    expect(screen.queryByText('mapa de proyectos actual')).toBeNull();
    fireEvent.mouseDown(screen.getByRole('tab', { name: 'Mapa de proyectos' }));
    expect(await screen.findByText('mapa de proyectos actual')).toBeInTheDocument();
  });

  it('los demás roles ven un solo panel, sin pestañas ni mapa', async () => {
    for (const role of ['planner_palas', 'supervisor', 'comercial', 'repairer']) {
      const { unmount } = setup(role);
      await screen.findByRole('heading', { level: 1, name: 'Mi panel' });
      expect(screen.queryByRole('tab')).toBeNull();
      expect(screen.queryByText('Mapa de proyectos')).toBeNull();
      expect(screen.queryByText('mapa de proyectos actual')).toBeNull();
      unmount();
    }
  });

  it('sin rol efectivo (sin panel definido) muestra el panel actual, sin romper', async () => {
    setup(null);
    expect(await screen.findByText('mapa de proyectos actual')).toBeInTheDocument();
  });

  it('mientras se resuelve el rol muestra un skeleton', () => {
    setup('planner_palas', { loading: true });
    expect(screen.getByRole('status', { name: 'Cargando' })).toBeInTheDocument();
  });

  it('sin conexión muestra el banner', async () => {
    setup('hse');
    await screen.findByRole('heading', { level: 1 });
    fireEvent(window, new Event('offline'));
    expect(await screen.findByText(/Sin conexión/)).toBeInTheDocument();
    fireEvent(window, new Event('online'));
  });
});

describe('Avance de proyectos (datos reales)', () => {
  it('reparación 3 de 4 muestra 75%; sin datos muestra En desarrollo', async () => {
    mocks.repo.listProjects.mockResolvedValue({ rows: [row(), row({ id: 'p2', code: 'PE-0818-26', name: 'Reparación de borde' })], total: 2 });
    mocks.repo.getProjectProgress.mockResolvedValue({ p1: null, p2: { done: 3, total: 4, unit: 'reparación', pct: 75 } });
    setup('planner_palas');
    expect(await screen.findByText(/3 de 4 reparaciones/)).toBeInTheDocument();
    expect(screen.getByRole('progressbar')).toHaveAttribute('aria-valuenow', '75');
    expect(screen.getAllByText(/Avance: En desarrollo/)).toHaveLength(1);
  });

  it('pide solo proyectos activos de la línea del rol', async () => {
    setup('planner_mtto');
    await screen.findByText('Avance de proyectos');
    expect(mocks.repo.listProjects).toHaveBeenCalledWith(expect.objectContaining({ group: 'activos', line: 'Mantenimiento' }));
  });

  it('sin proyectos activos muestra el estado vacío', async () => {
    mocks.repo.listProjects.mockResolvedValue({ rows: [], total: 0 });
    setup('supervisor');
    expect(await screen.findByText('No hay proyectos activos en tu línea.')).toBeInTheDocument();
  });

  it('error: banner con Reintentar que vuelve a consultar', async () => {
    mocks.repo.listProjects.mockRejectedValueOnce(new Error('permission denied'));
    setup('supervisor');
    expect(await screen.findByRole('alert')).toHaveTextContent(/permission denied/);
    fireEvent.click(screen.getByRole('button', { name: 'Reintentar' }));
    expect(await screen.findByRole('link', { name: 'Inspección de palas con drone' })).toBeInTheDocument();
  });

  it('con más de 8 proyectos muestra 8 y un enlace a la lista completa', async () => {
    const rows = Array.from({ length: 12 }, (_, i) => row({ id: `p${i}`, code: `PE-${100 + i}-26`, name: `Proyecto ${i}` }));
    mocks.repo.listProjects.mockResolvedValue({ rows, total: 12 });
    setup('supervisor');
    await screen.findByText('Proyecto 0');
    expect(screen.queryByText('Proyecto 9')).toBeNull();
    expect(screen.getByRole('link', { name: /Ver los 12 proyectos activos/ })).toHaveAttribute('href', '/operaciones/proyectos');
  });
});

describe('Cola de aprobación comercial (proyectos en Planeación reales)', () => {
  const planning = [
    row({ id: 'c1', code: 'PE-0829-26', name: 'Reparación de palas temporada 2027', lifecycle: { id: 'planeacion', label: 'Planeación', group: 'planeados', pill: 'planning' } }),
    row({ id: 'c2', code: 'PE-0830-26', name: 'Correctivo de multiplicadora', line: 'Mantenimiento', lifecycle: { id: 'planeacion', label: 'Planeación', group: 'planeados', pill: 'planning' } }),
  ];
  const detail = (id) => ({
    ...planning.find((p) => p.id === id), parkLocation: 'San Fernando', model: 'Vestas V136', serviceName: 'Reparación de palas', endDate: '2027-02-19',
    team: { supervisor: { id: 's', name: 'Ricardo Méndez' }, planner: null, coordinator: null }, technicians: [{ id: 't', name: 'Daniel Cruz' }],
  });
  beforeEach(() => {
    mocks.repo.listProjects.mockResolvedValue({ rows: planning, total: 2 });
    mocks.repo.getProject.mockImplementation(async (id) => detail(id));
  });

  it('pide solo los proyectos planeados y los lista con su cliente y parque', async () => {
    setup('comercial');
    expect(await screen.findByText('Reparación de palas temporada 2027')).toBeInTheDocument();
    expect(mocks.repo.listProjects).toHaveBeenCalledWith(expect.objectContaining({ group: 'planeados', awaitingCommercial: true }));
  });

  it('sin selección pide elegir un proyecto; seleccionar actualiza la vista previa', async () => {
    setup('comercial');
    expect(await screen.findByText(/Elige un proyecto para revisarlo/)).toBeInTheDocument();
    const buttons = await screen.findAllByRole('button', { name: 'Revisar' });
    fireEvent.click(buttons[1]);
    const preview = await screen.findByRole('region', { name: /Vista previa/ });
    expect(await within(preview).findByText(/Supervisor: Ricardo Méndez/)).toBeInTheDocument();
    expect(within(preview).getByText('Correctivo de multiplicadora')).toBeInTheDocument();
  });

  it('Aprobar avisa En desarrollo y no escribe en la base', async () => {
    setup('comercial');
    fireEvent.click((await screen.findAllByRole('button', { name: 'Revisar' }))[0]);
    await screen.findByRole('region', { name: /Vista previa/ });
    fireEvent.click(screen.getByRole('button', { name: 'Aprobar' }));
    expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ title: expect.stringMatching(/se está desarrollando/) }));
  });

  it('Rechazar exige motivo y, con él, avisa En desarrollo sin escribir', async () => {
    setup('comercial');
    fireEvent.click((await screen.findAllByRole('button', { name: 'Revisar' }))[0]);
    await screen.findByRole('region', { name: /Vista previa/ });
    fireEvent.click(screen.getByRole('button', { name: 'Rechazar' }));
    const dialog = await screen.findByRole('dialog');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Rechazar' }));
    expect(within(dialog).getByRole('alert')).toBeInTheDocument();
    expect(mocks.toast).not.toHaveBeenCalled();
    fireEvent.change(within(dialog).getByRole('textbox'), { target: { value: 'Falta el alcance del cliente' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Rechazar' }));
    await waitFor(() => expect(mocks.toast).toHaveBeenCalled());
    expect(Object.keys(mocks.repo)).toEqual(['listProjects', 'getProjectProgress', 'getProject']);
  });

  it('cola vacía muestra el estado vacío', async () => {
    mocks.repo.listProjects.mockResolvedValue({ rows: [], total: 0 });
    setup('comercial');
    expect(await screen.findByText('No hay proyectos en planeación esperando aprobación.')).toBeInTheDocument();
  });
});
