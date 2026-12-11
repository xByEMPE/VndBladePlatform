import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import '@/i18n/i18n';
import PermissionGuard from './PermissionGuard';

const mocks = vi.hoisted(() => ({ ctx: {} }));
vi.mock('@/contexts/PermissionsContext', () => ({ usePermissions: () => mocks.ctx }));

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
    mocks.ctx = ctx({ effectiveRoleKey: null, legacyRole: null, can: () => false });
    renderGuard('projects:read');
    expect(screen.getByRole('heading', { name: /No tienes permiso/ })).toBeInTheDocument();
  });
});

describe('Reportar desde el 403', () => {
  it('el enlace lleva al formulario del Portal de soporte', () => {
    renderGuard('tickets:manage', '/ti/tickets');
    expect(screen.getByRole('link', { name: 'Reportar un problema' })).toHaveAttribute('href', '/soporte/nuevo');
  });

  it('un rol sin tickets:report (cliente) no ve el enlace, ni en el 403', () => {
    mocks.ctx = ctx({ effectiveRoleKey: 'client', legacyRole: 'client', can: () => false });
    renderGuard('tickets:manage');
    expect(screen.getByRole('heading', { name: /No tienes permiso/ })).toBeInTheDocument();
    expect(screen.queryByRole('link', { name: /Reportar un problema/ })).toBeNull();
  });
});

