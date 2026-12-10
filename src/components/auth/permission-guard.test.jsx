import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, fireEvent } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import '@/i18n/i18n';
import PermissionGuard from './PermissionGuard';

const mocks = vi.hoisted(() => ({ ctx: {} }));
vi.mock('@/contexts/PermissionsContext', () => ({ usePermissions: () => mocks.ctx }));
const toastSpy = vi.hoisted(() => vi.fn());
vi.mock('@/components/ui/use-toast', () => ({ toast: toastSpy }));

const ctx = (over = {}) => ({
  loading: false,
  effectiveRoleKey: 'planner_palas',
  legacyRole: 'management',
  previewRoleKey: null,
  can: (p) => (Array.isArray(p) ? p : [p]).includes('projects:read'),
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

  it('sin texto no envía y muestra el error', () => {
    open();
    fireEvent.click(screen.getByRole('button', { name: 'Enviar' }));
    expect(screen.getByRole('alert')).toHaveTextContent(/Describe el problema/);
    expect(toastSpy).not.toHaveBeenCalled();
  });

  it('con texto guarda ruta y rol en este equipo y avisa', () => {
    open();
    fireEvent.change(screen.getByRole('textbox'), { target: { value: 'No me abre la sección de tickets' } });
    fireEvent.click(screen.getByRole('button', { name: 'Enviar' }));
    const saved = JSON.parse(localStorage.getItem('vnd-problem-reports'));
    expect(saved).toHaveLength(1);
    expect(saved[0]).toMatchObject({ route: '/ti/tickets', role: 'planner_palas', message: 'No me abre la sección de tickets' });
    expect(toastSpy).toHaveBeenCalled();
  });

  it('el error se limpia al escribir', () => {
    open();
    fireEvent.click(screen.getByRole('button', { name: 'Enviar' }));
    fireEvent.change(screen.getByRole('textbox'), { target: { value: 'algo' } });
    expect(screen.queryByRole('alert')).toBeNull();
  });
});
