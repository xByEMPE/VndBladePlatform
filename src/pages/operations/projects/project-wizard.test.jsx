import React from 'react';
import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { render, screen, fireEvent, waitFor, act, within } from '@testing-library/react';
import { MemoryRouter, Routes, Route } from 'react-router-dom';
import '@/i18n/i18n';
import ProjectWizardPage from './ProjectWizardPage';
import { INITIAL_DRAFT, validateStep, avanceUnit } from './projectWizardLogic';

const mocks = vi.hoisted(() => ({
  repo: {
    listServices: vi.fn(), listParks: vi.fn(), listCollaborators: vi.fn(), listCodesForYear: vi.fn(), createProject: vi.fn(),
  },
}));
vi.mock('@/data/repositories/projectsRepository', () => ({ getProjectsRepository: () => mocks.repo }));

const YY = String(new Date().getFullYear() % 100).padStart(2, '0'); // el código usa el año en curso
const SERVICES = [
  { id: 's-rep', name: 'Reparación de palas', category: 'Servicios de palas', line: 'Palas' },
  { id: 's-mtto', name: 'Mantenimiento correctivo', category: 'Mantenimiento', line: 'Mantenimiento' },
];
const PARKS = [
  { id: 'f1', name: 'P.E. Sierra Norte', location: 'San Fernando, Tamaulipas', turbineCount: 32, model: 'Vestas V136', clientId: 'cl1', clientName: 'Eólica del Golfo' },
  { id: 'f2', name: 'P.E. Altiplano', location: 'Villa de Cos, Zacatecas', turbineCount: 18, model: 'Siemens Gamesa', clientId: 'cl2', clientName: 'Energía Altiplano' },
];
const PEOPLE = [
  { id: 'c1', name: 'Ricardo Méndez', isTechnician: false },
  { id: 'c2', name: 'Ana Vega', isTechnician: false },
  { id: 'c3', name: 'Daniel Cruz', isTechnician: true },
  { id: 'c4', name: 'Sofía Ramos', isTechnician: true },
];

const renderWizard = () =>
  render(
    <MemoryRouter initialEntries={['/operaciones/proyectos/nuevo']}>
      <Routes>
        <Route path="/operaciones/proyectos/nuevo" element={<ProjectWizardPage />} />
        <Route path="/operaciones/proyectos/:id" element={<p>detalle creado</p>} />
      </Routes>
    </MemoryRouter>,
  );

const choose = (label, value) => fireEvent.change(screen.getByLabelText(label), { target: { value } });
const next = () => fireEvent.click(screen.getByRole('button', { name: 'Siguiente' }));
const waitReady = () => screen.findByLabelText('Servicio');

// Llena los 4 pasos con datos válidos y deja el asistente en el paso 4
const fillAll = async () => {
  await waitReady();
  choose('Servicio', 's-rep');
  next();
  choose('Parque', 'f1');
  next();
  choose('Fecha de inicio', '2026-12-01');
  choose('Fecha de fin', '2027-01-15');
  choose('Aerogeneradores asignados', '12');
  next();
  choose('Supervisor', 'c1');
  choose('Planner de palas', 'c2');
};

beforeEach(() => {
  localStorage.clear();
  Object.values(mocks.repo).forEach((f) => f.mockReset());
  mocks.repo.listServices.mockResolvedValue(SERVICES);
  mocks.repo.listParks.mockResolvedValue(PARKS);
  mocks.repo.listCollaborators.mockResolvedValue(PEOPLE);
  mocks.repo.listCodesForYear.mockResolvedValue([`PE-162-${YY}`, `PE-160-${YY}`]);
  mocks.repo.createProject.mockResolvedValue('new-id');
});
afterEach(() => localStorage.clear());

describe('lógica del asistente', () => {
  const draft = (over) => ({ ...INITIAL_DRAFT, ...over });
  const ctx = { service: SERVICES[0], park: PARKS[0] };

  it('paso 1 exige servicio; paso 2 exige parque', () => {
    expect(validateStep('service', draft(), {})).not.toEqual([]);
    expect(validateStep('service', draft({ serviceId: 's-rep' }), ctx)).toEqual([]);
    expect(validateStep('location', draft(), ctx)).not.toEqual([]);
    expect(validateStep('location', draft({ parkId: 'f1' }), ctx)).toEqual([]);
  });

  it('paso 3: fin anterior al inicio y # WTG fuera de rango son errores', () => {
    const ok = draft({ startDate: '2026-12-01', endDate: '2027-01-15', turbines: '12' });
    expect(validateStep('dates', ok, ctx)).toEqual([]);
    expect(validateStep('dates', { ...ok, endDate: '2026-11-01' }, ctx)).toContain('La fecha de fin no puede ser anterior a la de inicio.');
    expect(validateStep('dates', { ...ok, turbines: '33' }, ctx).join(' ')).toMatch(/32/);
    expect(validateStep('dates', { ...ok, turbines: '0' }, ctx)).not.toEqual([]);
    expect(validateStep('dates', { ...ok, turbines: 'abc' }, ctx)).not.toEqual([]);
  });

  it('paso 4 exige supervisor y planner', () => {
    expect(validateStep('team', draft(), ctx)).toHaveLength(2);
    expect(validateStep('team', draft({ supervisorId: 'c1', plannerId: 'c2' }), ctx)).toEqual([]);
  });

  it('avanceUnit: reparación de palas se mide por reparación; lo demás por máquina', () => {
    expect(avanceUnit(SERVICES[0])).toBe('reparación');
    expect(avanceUnit(SERVICES[1])).toBe('máquina (WTG)');
    expect(avanceUnit(null)).toBe('máquina (WTG)');
  });
});

describe('ProjectWizardPage', () => {
  it('servicio de una línea fuerza esa línea y la otra queda deshabilitada', async () => {
    renderWizard();
    await waitReady();
    choose('Servicio', 's-mtto');
    expect(screen.getByRole('radio', { name: /Mantenimiento/ })).toBeChecked();
    expect(screen.getByRole('radio', { name: /Palas/ })).toBeDisabled();
    expect(screen.getByText(/solo existe en la línea Mantenimiento/)).toBeInTheDocument();
  });

  it('sin servicio no se puede avanzar', async () => {
    renderWizard();
    await waitReady();
    expect(screen.getByRole('button', { name: 'Siguiente' })).toBeDisabled();
  });

  it('elegir parque autollena ubicación, cliente, modelo y encargado', async () => {
    renderWizard();
    await waitReady();
    choose('Servicio', 's-rep');
    next();
    choose('Parque', 'f1');
    const info = screen.getByRole('group', { name: 'Datos del parque' });
    expect(within(info).getByText('San Fernando, Tamaulipas')).toBeInTheDocument();
    expect(within(info).getByText('Eólica del Golfo')).toBeInTheDocument();
    expect(within(info).getByText('Vestas V136')).toBeInTheDocument();
    expect(within(info).getByText('Encargado del parque').nextSibling).toHaveTextContent('—');
  });

  it('fin anterior al inicio bloquea Siguiente con un error visible', async () => {
    renderWizard();
    await waitReady();
    choose('Servicio', 's-rep');
    next();
    choose('Parque', 'f1');
    next();
    choose('Fecha de inicio', '2026-12-10');
    choose('Fecha de fin', '2026-12-01');
    choose('Aerogeneradores asignados', '5');
    expect(screen.getByRole('alert')).toHaveTextContent(/fecha de fin no puede ser anterior/);
    expect(screen.getByRole('button', { name: 'Siguiente' })).toBeDisabled();
  });

  it('# WTG mayor que los del parque se rechaza', async () => {
    renderWizard();
    await waitReady();
    choose('Servicio', 's-rep');
    next();
    choose('Parque', 'f2');
    next();
    choose('Fecha de inicio', '2026-12-01');
    choose('Fecha de fin', '2026-12-30');
    choose('Aerogeneradores asignados', '19');
    expect(screen.getByRole('alert')).toHaveTextContent(/18/);
    expect(screen.getByRole('button', { name: 'Siguiente' })).toBeDisabled();
  });

  it('el paso 3 muestra la unidad de avance del servicio', async () => {
    renderWizard();
    await waitReady();
    choose('Servicio', 's-rep');
    next();
    choose('Parque', 'f1');
    next();
    expect(screen.getByText(/El avance se mide por reparación/)).toBeInTheDocument();
  });

  it('el resumen lateral muestra el código sugerido (siguiente al máximo del año) y el estado al enviar', async () => {
    renderWizard();
    await waitReady();
    const summary = await screen.findByRole('complementary');
    await waitFor(() => expect(within(summary).getByText(`PE-0163-${YY}`)).toBeInTheDocument());
    expect(within(summary).getByText('Planeación')).toBeInTheDocument();
  });

  describe('autoguardado', () => {
    beforeEach(() => vi.useFakeTimers({ shouldAdvanceTime: true }));
    afterEach(() => vi.useRealTimers());

    it('recargar a mitad conserva los datos y el paso', async () => {
      const first = renderWizard();
      await waitReady();
      choose('Servicio', 's-rep');
      next();
      choose('Parque', 'f2');
      await act(async () => { await vi.advanceTimersByTimeAsync(600); });
      expect(screen.getByText(/Guardado en este equipo/)).toBeInTheDocument();
      first.unmount();

      renderWizard();
      expect(await screen.findByLabelText('Parque')).toHaveValue('f2');
    });

    it('borrador corrupto arranca limpio en el paso 1', async () => {
      localStorage.setItem('vnd-draft:project-wizard', '{ no es json');
      renderWizard();
      expect(await screen.findByLabelText('Servicio')).toHaveValue('');
    });

    it('borrador de otra versión se descarta', async () => {
      localStorage.setItem('vnd-draft:project-wizard', JSON.stringify({ version: 99, value: { ...INITIAL_DRAFT, serviceId: 's-rep' } }));
      renderWizard();
      expect(await screen.findByLabelText('Servicio')).toHaveValue('');
    });
  });

  describe('enviar', () => {
    it('llama createProject con los datos del asistente, limpia el borrador y abre el detalle', async () => {
      renderWizard();
      await fillAll();
      fireEvent.click(screen.getByRole('button', { name: 'Enviar a planeación' }));
      expect(await screen.findByText('detalle creado')).toBeInTheDocument();
      expect(mocks.repo.createProject).toHaveBeenCalledWith(
        expect.objectContaining({
          code: `PE-0163-${YY}`, name: 'Reparación de palas · P.E. Sierra Norte', clientId: 'cl1', windFarmId: 'f1', serviceId: 's-rep',
          supervisorId: 'c1', plannerId: 'c2', coordinatorId: null, startDate: '2026-12-01', endDate: '2027-01-15', turbines: 12,
        }),
      );
      expect(localStorage.getItem('vnd-draft:project-wizard')).toBeNull();
    });

    it('error de createProject muestra el banner con Reintentar y conserva el borrador', async () => {
      mocks.repo.createProject.mockRejectedValueOnce(new Error('permission denied')).mockResolvedValueOnce('new-id');
      renderWizard();
      await fillAll();
      fireEvent.click(screen.getByRole('button', { name: 'Enviar a planeación' }));
      expect(await screen.findByRole('alert')).toHaveTextContent(/permission denied/);
      expect(screen.getByLabelText('Supervisor')).toHaveValue('c1');
      fireEvent.click(screen.getByRole('button', { name: 'Reintentar' }));
      expect(await screen.findByText('detalle creado')).toBeInTheDocument();
    });

    it('no envía dos veces con doble clic', async () => {
      let resolve;
      mocks.repo.createProject.mockImplementation(() => new Promise((r) => { resolve = r; }));
      renderWizard();
      await fillAll();
      const btn = screen.getByRole('button', { name: 'Enviar a planeación' });
      fireEvent.click(btn);
      fireEvent.click(btn);
      await waitFor(() => expect(mocks.repo.createProject).toHaveBeenCalledTimes(1));
      await act(async () => resolve('new-id'));
      expect(mocks.repo.createProject).toHaveBeenCalledTimes(1);
    });
  });

  it('error al cargar los catálogos muestra el banner con Reintentar', async () => {
    mocks.repo.listParks.mockRejectedValueOnce(new Error('sin conexión con la base'));
    renderWizard();
    expect(await screen.findByRole('alert')).toHaveTextContent(/sin conexión con la base/);
    fireEvent.click(screen.getByRole('button', { name: 'Reintentar' }));
    expect(await screen.findByLabelText('Servicio')).toBeInTheDocument();
  });
});
