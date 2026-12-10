import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, fireEvent, waitFor } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import '@/i18n/i18n';
import PermissionGuard from './PermissionGuard';

const mocks = vi.hoisted(() => ({ ctx: {}, tickets: { createTicket: vi.fn() } }));
vi.mock('@/contexts/PermissionsContext', () => ({ usePermissions: () => mocks.ctx }));
vi.mock('@/data/repositories/ticketsRepository', () => ({ getTicketsRepository: () => mocks.tickets }));
const toastSpy = vi.hoisted(() => vi.fn());
vi.mock('@/components/ui/use-toast', () => ({ toast: toastSpy }));

const ALLOWED = ['projects:read', 'tickets:report'];
const ctx = (over = {}) => ({
  loading: false,
  effectiveRoleKey: 'planner_palas',
  legacyRole: 'management',
  previewRoleKey: null,
  can: (p) => (Array.isArray(p) ? p : [p]).some((x) => ALLOWED.includes(x)),
  ...over,
});
const renderGuard = (permission, path = '/operaciones/proyectos') => {
  mocks.ctx = mocks.ctx.can ? mocks.ctx : ctx();
  return render(
    <MemoryRouter initialEntries={[path]}>
      <PermissionGuard permission={permission}><p>contenido protegido</p></PermissionGuard>
    </MemoryRouter>,
  );
};

beforeEach(() => {
  mocks.ctx = ctx();
  mocks.tickets.createTicket.mockReset().mockResolvedValue('ticket-id');
  toastSpy.mockClear();
  try { localStorage.clear(); } catch { /* sin storage */ }
});

describe('PermissionGuard', () => {
  it('con permiso renderiza children', () => {
    renderGuard('projects:read');
    expect(screen.getByText('contenido protegido')).toBeInTheDocument();
  });

  it('acepta lista de permisos (cualquiera)', () => {
    renderGuard(['tickets:manage', 'projects:read']);
    expect(screen.getByText('contenido protegido')).toBeInTheDocument();
  });

  it('sin permiso muestra 403 con el rol actual y el botón Reportar problema', () => {
    renderGuard('tickets:manage');
    expect(screen.queryByText('contenido protegido')).toBeNull();
    expect(screen.getByRole('heading', { name: /No tienes permiso/ })).toBeInTheDocument();
    expect(screen.getByText('Planner palas')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: /Reportar problema/ })).toBeInTheDocument();
  });

  it('en vista previa el 403 muestra el rol de la vista previa', () => {
    mocks.ctx = ctx({ effectiveRoleKey: 'hse', previewRoleKey: 'hse' });
    renderGuard('tickets:manage');
    expect(screen.getByText('HSE')).toBeInTheDocument();
  });

  it('mientras carga no muestra ni contenido ni 403', () => {
    mocks.ctx = ctx({ loading: true });
    renderGuard('tickets:manage');
    expect(screen.queryByText('contenido protegido')).toBeNull();
    expect(screen.queryByRole('heading', { name: /No tienes permiso/ })).toBeNull();
  });

  it('sin rol efectivo (usuario sin permisos) muestra el 403 sin romper', () => {
    mocks.ctx = ctx({ effectiveRoleKey: null, legacyRole: null, can: () => false });
    renderGuard('projects:read');
    expect(screen.getByRole('heading', { name: /No tienes permiso/ })).toBeInTheDocument();
  });
});

describe('ReportProblemButton (desde el 403)', () => {
  const open = () => {
    renderGuard('tickets:manage', '/ti/tickets');
    fireEvent.click(screen.getByRole('button', { name: /Reportar problema/ }));
  };

  const write = (text) => fireEvent.change(screen.getByRole('textbox'), { target: { value: text } });
  const send = () => fireEvent.click(screen.getByRole('button', { name: 'Enviar' }));

  it('sin texto no envía y muestra el error; con menos de 3 caracteres, otro', () => {
    open();
    send();
    expect(screen.getByRole('alert')).toHaveTextContent(/Describe el problema/);
    write('ab');
    send();
    expect(screen.getByRole('alert')).toHaveTextContent(/al menos 3 caracteres/);
    expect(mocks.tickets.createTicket).not.toHaveBeenCalled();
    expect(toastSpy).not.toHaveBeenCalled();
  });

  it('con texto crea el ticket con la ruta y el rol, avisa y no deja nada en cola', async () => {
    open();
    write('No me abre la sección de tickets');
    send();
    await waitFor(() => expect(mocks.tickets.createTicket).toHaveBeenCalledWith({
      message: 'No me abre la sección de tickets', route: '/ti/tickets', role: 'planner_palas',
    }));
    await waitFor(() => expect(toastSpy).toHaveBeenCalledWith(expect.objectContaining({ title: 'Reporte enviado' })));
    expect(localStorage.getItem('vnd-problem-reports')).toBeNull();
  });

  it('si falla el envío lo guarda en este equipo y avisa', async () => {
    mocks.tickets.createTicket.mockRejectedValue(new Error('Failed to fetch'));
    open();
    write('Se cayó la red al reportar');
    send();
    await waitFor(() => expect(toastSpy).toHaveBeenCalledWith(expect.objectContaining({ title: 'Guardado en este equipo' })));
    const saved = JSON.parse(localStorage.getItem('vnd-problem-reports'));
    expect(saved).toHaveLength(1);
    expect(saved[0]).toMatchObject({ route: '/ti/tickets', role: 'planner_palas', message: 'Se cayó la red al reportar' });
  });

  it('un reporte guardado se envía solo al volver la conexión y sale de la cola', async () => {
    localStorage.setItem('vnd-problem-reports', JSON.stringify([{ route: '/', role: 'hse', message: 'pendiente de enviar', createdAt: '2026-12-10T10:00:00Z' }]));
    renderGuard('tickets:manage', '/ti/tickets');
    fireEvent(window, new Event('online'));
    await waitFor(() => expect(mocks.tickets.createTicket).toHaveBeenCalledWith({ message: 'pendiente de enviar', route: '/', role: 'hse' }));
    await waitFor(() => expect(JSON.parse(localStorage.getItem('vnd-problem-reports'))).toEqual([]));
  });

  it('un reporte que sigue fallando se conserva en la cola', async () => {
    localStorage.setItem('vnd-problem-reports', JSON.stringify([{ route: '/', role: 'hse', message: 'sigue fallando', createdAt: 'x' }]));
    mocks.tickets.createTicket.mockRejectedValue(new Error('sin red'));
    renderGuard('tickets:manage', '/ti/tickets');
    fireEvent(window, new Event('online'));
    await waitFor(() => expect(mocks.tickets.createTicket).toHaveBeenCalled());
    expect(JSON.parse(localStorage.getItem('vnd-problem-reports'))).toHaveLength(1);
  });

  it('un rol sin tickets:report (cliente) no ve el botón, ni en el 403', () => {
    mocks.ctx = ctx({ effectiveRoleKey: 'client', legacyRole: 'client', can: () => false });
    renderGuard('tickets:manage');
    expect(screen.getByRole('heading', { name: /No tienes permiso/ })).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: /Reportar problema/ })).toBeNull();
  });

  it('el error se limpia al escribir', () => {
    open();
    fireEvent.click(screen.getByRole('button', { name: 'Enviar' }));
    fireEvent.change(screen.getByRole('textbox'), { target: { value: 'algo' } });
    expect(screen.queryByRole('alert')).toBeNull();
  });
});
