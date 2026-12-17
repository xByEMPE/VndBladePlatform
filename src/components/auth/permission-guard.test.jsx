import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, cleanup } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import '@/i18n/i18n';
import PermissionGuard from './PermissionGuard';

const mocks = vi.hoisted(() => ({ ctx: {} }));
vi.mock('@/contexts/PermissionsContext', () => ({ usePermissions: () => mocks.ctx }));

const ALLOWED = ['projects:read', 'tickets:report'];
const ctx = (over = {}) => {
  const base = {
    loading: false,
    effectiveRoleKey: 'planner_palas',
    isClient: false,
    previewRoleKey: null,
    can: (p) => (Array.isArray(p) ? p : [p]).some((x) => ALLOWED.includes(x)),
    ...over,
  };
  return { realRoleKey: base.effectiveRoleKey, ...base };
};
const renderGuard = (permission, path = '/operaciones/proyectos', props = {}) => {
  mocks.ctx = mocks.ctx.can ? mocks.ctx : ctx();
  return render(
    <MemoryRouter initialEntries={[path]}>
      <PermissionGuard permission={permission} {...props}><p>contenido protegido</p></PermissionGuard>
    </MemoryRouter>,
  );
};

beforeEach(() => {
  mocks.ctx = ctx();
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

  it('sin permiso muestra 403 con el rol actual y el enlace a reportar en el Portal de soporte', () => {
    renderGuard('tickets:manage');
    expect(screen.queryByText('contenido protegido')).toBeNull();
    expect(screen.getByRole('heading', { name: /No tienes permiso/ })).toBeInTheDocument();
    expect(screen.getByText('Planner palas')).toBeInTheDocument();
    expect(screen.getByRole('link', { name: /Reportar un problema/ })).toHaveAttribute('href', '/soporte/nuevo');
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
    mocks.ctx = ctx({ effectiveRoleKey: null, can: () => false });
    renderGuard('projects:read');
    expect(screen.getByRole('heading', { name: /No tienes permiso/ })).toBeInTheDocument();
  });

  it('sin permiso ni staff basta con la sesión (cualquier cuenta, también sin permisos o cliente)', () => {
    mocks.ctx = ctx({ effectiveRoleKey: 'client', isClient: true, can: () => false });
    renderGuard(undefined);
    expect(screen.getByText('contenido protegido')).toBeInTheDocument();
  });
});

describe('PermissionGuard con `staff` (solo personal)', () => {
  it('una cuenta de personal entra (sin permiso pedido)', () => {
    mocks.ctx = ctx({ effectiveRoleKey: 'repairer', can: () => false });
    renderGuard(undefined, '/capture', { staff: true });
    expect(screen.getByText('contenido protegido')).toBeInTheDocument();
  });

  it('el cliente ve el 403 aunque no se pida permiso', () => {
    mocks.ctx = ctx({ effectiveRoleKey: 'client', isClient: true, can: () => true });
    renderGuard(undefined, '/capture', { staff: true });
    expect(screen.queryByText('contenido protegido')).toBeNull();
    expect(screen.getByRole('heading', { name: /No tienes permiso/ })).toBeInTheDocument();
  });

  it('con permiso y staff: el cliente no entra aunque tenga el permiso', () => {
    mocks.ctx = ctx({ effectiveRoleKey: 'client', isClient: true, can: (p) => p === 'inspections:read' });
    renderGuard('inspections:read', '/projects', { staff: true });
    expect(screen.queryByText('contenido protegido')).toBeNull();
    expect(screen.getByRole('heading', { name: /No tienes permiso/ })).toBeInTheDocument();
  });

  it('con permiso y staff: el personal necesita además el permiso', () => {
    mocks.ctx = ctx({ effectiveRoleKey: 'repairer', can: () => false });
    renderGuard('inspections:read', '/projects', { staff: true });
    expect(screen.getByRole('heading', { name: /No tienes permiso/ })).toBeInTheDocument();
    cleanup();
    mocks.ctx = ctx({ effectiveRoleKey: 'supervisor', can: (p) => p === 'inspections:read' });
    renderGuard('inspections:read', '/projects', { staff: true });
    expect(screen.getByText('contenido protegido')).toBeInTheDocument();
  });

  it('una cuenta sin rol no pasa como personal (falla cerrado, RN-CTA-11)', () => {
    mocks.ctx = ctx({ effectiveRoleKey: null, can: () => false });
    renderGuard(undefined, '/capture', { staff: true });
    expect(screen.queryByText('contenido protegido')).toBeNull();
    expect(screen.getByRole('heading', { name: /No tienes permiso/ })).toBeInTheDocument();
  });

  it('mientras carga, esqueleto (ni contenido ni 403)', () => {
    mocks.ctx = ctx({ loading: true, isClient: false });
    renderGuard(undefined, '/capture', { staff: true });
    expect(screen.queryByText('contenido protegido')).toBeNull();
    expect(screen.queryByRole('heading', { name: /No tienes permiso/ })).toBeNull();
  });
});

describe('Reportar desde el 403', () => {
  it('el enlace lleva al formulario del Portal de soporte', () => {
    renderGuard('tickets:manage', '/ti/tickets');
    expect(screen.getByRole('link', { name: 'Reportar un problema' })).toHaveAttribute('href', '/soporte/nuevo');
  });

  it('un rol sin tickets:report (cliente) no ve el enlace, ni en el 403', () => {
    mocks.ctx = ctx({ effectiveRoleKey: 'client', isClient: true, can: () => false });
    renderGuard('tickets:manage');
    expect(screen.getByRole('heading', { name: /No tienes permiso/ })).toBeInTheDocument();
    expect(screen.queryByRole('link', { name: /Reportar un problema/ })).toBeNull();
  });
});

