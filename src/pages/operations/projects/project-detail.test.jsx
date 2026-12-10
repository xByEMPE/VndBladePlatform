import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, fireEvent, within, waitFor } from '@testing-library/react';
import { MemoryRouter, Routes, Route, useLocation } from 'react-router-dom';
import '@/i18n/i18n';
import ProjectDetailPage from './ProjectDetailPage';

const mocks = vi.hoisted(() => ({ repo: { getProject: vi.fn(), getProjectProgress: vi.fn() } }));
vi.mock('@/data/repositories/projectsRepository', () => ({ getProjectsRepository: () => mocks.repo }));

const ID = '11111111-1111-4111-8111-111111111111';
const project = (over = {}) => ({
  id: ID, code: 'PE-0821-26', name: 'Inspección de palas con drone', parkName: 'P.E. Sierra Norte', parkLocation: 'San Fernando, Tamaulipas',
  model: 'Vestas V136', manufacturer: 'Vestas', clientName: 'Eólica del Golfo', serviceName: 'Inspección externa de palas con Drone',
  line: 'Palas', wtg: 32, isLegacy: false, startDate: '2026-10-27', endDate: '2026-12-19', actualStartDate: '2026-10-27', actualEndDate: null,
  planningApprovedAt: '2026-10-02T12:00:00Z', commercialApprovedAt: '2026-10-06T12:00:00Z', returnReason: null,
  lifecycle: { id: 'ejecucion', label: 'En ejecución', group: 'activos', pill: 'progress' },
  team: { supervisor: { id: 's', name: 'Ricardo Méndez' }, planner: { id: 'p', name: 'Ana Vega' }, coordinator: null },
  technicians: [{ id: 't1', name: 'Daniel Cruz' }, { id: 't2', name: 'Sofía Ramos' }],
  ...over,
});

const Where = () => <p data-testid="where">{useLocation().pathname}</p>;
const renderAt = (path) =>
  render(
    <MemoryRouter initialEntries={[path]}>
      <Routes>
        <Route path="/operaciones/proyectos/:id" element={<><ProjectDetailPage /><Where /></>} />
        <Route path="/operaciones/proyectos/:id/:tab" element={<><ProjectDetailPage /><Where /></>} />
        <Route path="/operaciones/proyectos" element={<p>lista</p>} />
      </Routes>
    </MemoryRouter>,
  );

beforeEach(() => {
  mocks.repo.getProject.mockReset().mockResolvedValue(project());
  mocks.repo.getProjectProgress.mockReset().mockResolvedValue({});
});

describe('ProjectDetailPage', () => {
  it('muestra código, nombre, línea, estado y el ciclo de vida del proyecto', async () => {
    renderAt(`/operaciones/proyectos/${ID}`);
    expect(await screen.findByRole('heading', { level: 1, name: 'Inspección de palas con drone' })).toBeInTheDocument();
    expect(screen.getByText('PE-0821-26')).toBeInTheDocument();
    expect(screen.getAllByText('Palas').length).toBeGreaterThan(0);
    const stepper = screen.getByRole('navigation', { name: 'Ciclo de vida' });
    expect(within(stepper).getAllByRole('listitem').find((i) => i.hasAttribute('aria-current'))).toHaveTextContent('En ejecución');
    expect(within(stepper).getAllByRole('listitem')[1]).toHaveTextContent('Completado');
  });

  it('Información: datos reales del proyecto', async () => {
    renderAt(`/operaciones/proyectos/${ID}`);
    const panel = await screen.findByRole('tabpanel');
    expect(within(panel).getByText('Eólica del Golfo')).toBeInTheDocument();
    expect(within(panel).getByText('San Fernando, Tamaulipas')).toBeInTheDocument();
    expect(within(panel).getByText('Vestas V136')).toBeInTheDocument();
    expect(within(panel).getByText('32')).toBeInTheDocument();
  });

  it('el panel lateral muestra el equipo (supervisor, planner y técnicos)', async () => {
    renderAt(`/operaciones/proyectos/${ID}`);
    const aside = await screen.findByRole('complementary');
    expect(within(aside).getByText('Ricardo Méndez')).toBeInTheDocument();
    expect(within(aside).getByText('Ana Vega')).toBeInTheDocument();
    expect(within(aside).getByText('Daniel Cruz')).toBeInTheDocument();
    expect(within(aside).getByText('Sofía Ramos')).toBeInTheDocument();
  });

  it('la pestaña sale de la URL; una pestaña inválida cae a Información', async () => {
    const { unmount } = renderAt(`/operaciones/proyectos/${ID}/docs`);
    expect(await screen.findByRole('tab', { name: /Documentación/ })).toHaveAttribute('aria-selected', 'true');
    unmount();
    renderAt(`/operaciones/proyectos/${ID}/inventada`);
    expect(await screen.findByRole('tab', { name: /Información/ })).toHaveAttribute('aria-selected', 'true');
  });

  it('cambiar de pestaña actualiza la URL', async () => {
    renderAt(`/operaciones/proyectos/${ID}`);
    const tab = await screen.findByRole('tab', { name: /Reporte semanal/ });
    fireEvent.mouseDown(tab);
    await waitFor(() => expect(screen.getByTestId('where')).toHaveTextContent(`/operaciones/proyectos/${ID}/semanal`));
  });

  it('Inspecciones solo aparece en la línea Palas', async () => {
    const { unmount } = renderAt(`/operaciones/proyectos/${ID}`);
    expect(await screen.findByRole('tab', { name: /Inspecciones/ })).toBeInTheDocument();
    unmount();
    mocks.repo.getProject.mockResolvedValue(project({ line: 'Mantenimiento' }));
    renderAt(`/operaciones/proyectos/${ID}`);
    await screen.findByRole('heading', { level: 1 });
    expect(screen.queryByRole('tab', { name: /Inspecciones/ })).toBeNull();
  });

  it.each(['diarios', 'semanal', 'docs', 'plan'])('la pestaña %s muestra En desarrollo', async (tab) => {
    renderAt(`/operaciones/proyectos/${ID}/${tab}`);
    expect(await screen.findByText(/se está desarrollando/)).toBeInTheDocument();
  });

  it('Inspecciones enlaza a la pantalla existente de inspecciones de palas', async () => {
    renderAt(`/operaciones/proyectos/${ID}/insp`);
    expect(await screen.findByRole('link', { name: /Abrir inspecciones de palas/ })).toHaveAttribute('href', '/projects');
  });

  it('id inexistente o no-UUID → "no encontrado", sin skeleton infinito', async () => {
    mocks.repo.getProject.mockResolvedValue(null);
    renderAt('/operaciones/proyectos/no-es-uuid');
    expect(await screen.findByText('No encontramos este proyecto.')).toBeInTheDocument();
    expect(screen.getByRole('link', { name: /Volver a Proyectos/ })).toHaveAttribute('href', '/operaciones/proyectos');
    expect(screen.queryByRole('status', { name: 'Cargando' })).toBeNull();
  });

  it('proyecto con campos nulos muestra — y no lanza', async () => {
    mocks.repo.getProject.mockResolvedValue(project({
      code: '—', name: '—', parkName: '—', parkLocation: '—', model: '—', clientName: '—', serviceName: '—', wtg: null, startDate: null, endDate: null,
      actualStartDate: null, planningApprovedAt: null, commercialApprovedAt: null, team: { supervisor: null, planner: null, coordinator: null }, technicians: [],
      lifecycle: { id: 'ninguno', label: 'Concluido', group: 'concluidos', pill: 'pending' }, isLegacy: true,
    }));
    renderAt(`/operaciones/proyectos/${ID}`);
    const panel = await screen.findByRole('tabpanel');
    expect(within(panel).getAllByText('—').length).toBeGreaterThan(3);
    expect(within(screen.getByRole('complementary')).getAllByText('Sin asignar').length).toBeGreaterThan(0);
  });

  it('proyecto de reparación con daños muestra el avance real (3 de 4 = 75%)', async () => {
    mocks.repo.getProjectProgress.mockResolvedValue({ [ID]: { done: 3, total: 4, unit: 'reparación', pct: 75 } });
    renderAt(`/operaciones/proyectos/${ID}`);
    const aside = await screen.findByRole('complementary');
    await waitFor(() => expect(within(aside).getByText(/3 de 4 reparaciones/)).toBeInTheDocument());
    expect(within(aside).getByRole('progressbar')).toHaveAttribute('aria-valuenow', '75');
  });

  it('proyecto sin daños no muestra un avance numérico', async () => {
    renderAt(`/operaciones/proyectos/${ID}`);
    const aside = await screen.findByRole('complementary');
    await waitFor(() => expect(mocks.repo.getProjectProgress).toHaveBeenCalled());
    expect(within(aside).queryByRole('progressbar')).toBeNull();
    expect(within(aside).getByText(/En desarrollo/)).toBeInTheDocument();
  });

  it('cargando muestra un skeleton', async () => {
    mocks.repo.getProject.mockImplementation(() => new Promise(() => {}));
    renderAt(`/operaciones/proyectos/${ID}`);
    expect(await screen.findByRole('status', { name: 'Cargando' })).toBeInTheDocument();
  });

  it('error: banner con Reintentar que vuelve a consultar', async () => {
    mocks.repo.getProject.mockRejectedValueOnce(new Error('permission denied')).mockResolvedValueOnce(project());
    renderAt(`/operaciones/proyectos/${ID}`);
    expect(await screen.findByRole('alert')).toHaveTextContent(/permission denied/);
    fireEvent.click(screen.getByRole('button', { name: 'Reintentar' }));
    expect(await screen.findByRole('heading', { level: 1, name: 'Inspección de palas con drone' })).toBeInTheDocument();
  });
});
