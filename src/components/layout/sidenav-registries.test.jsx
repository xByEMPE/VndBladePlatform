import React from 'react';
import { describe, it, expect, vi } from 'vitest';
import { render, screen, within, fireEvent, cleanup } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import '@/i18n/i18n';
import { can as canPerm } from '@/lib/permissions/catalog';
// Permisos validados de cada rol (la misma lista que la base entrega con my_permissions())
import { permissionsFor } from '../../../docker/local-db/modelo/permisos_por_rol.mjs';
import SideNav from './SideNav';

const mocks = vi.hoisted(() => ({ perms: {} }));
vi.mock('@/contexts/PermissionsContext', () => ({ usePermissions: () => mocks.perms }));

const renderNav = (roleKey, { registries = [], registriesLoading = false, path = '/' } = {}) => {
  // Rol, permisos y registros del Centro Administrativo salen del mismo contexto
  mocks.perms = {
    effectiveRoleKey: roleKey,
    isClient: roleKey === 'client',
    permissions: permissionsFor(roleKey),
    can: (p) => canPerm(permissionsFor(roleKey), p),
    registries,
    registriesLoading,
  };
  return render(
    <MemoryRouter initialEntries={[path]}>
      <SideNav />
    </MemoryRouter>,
  );
};
const catalogLinks = () => {
  const list = document.getElementById('nav-hub-cat');
  return list && list.tagName === 'UL' ? within(list).getAllByRole('link').map((a) => a.getAttribute('href')) : [];
};
const hubButtons = () => screen.queryAllByRole('button').filter((b) => b.hasAttribute('aria-expanded')).map((b) => b.textContent);

describe('SideNav: hubs por departamento', () => {
  it('hr_admin: sin Catálogos; Colaboradores y Puestos viven en el hub Recursos Humanos', () => {
    renderNav('hr_admin', { registries: ['vehiculos', 'rh', 'cliente'], path: '/centro-admin/rh' });
    expect(screen.queryByRole('button', { name: /Catálogos/ })).toBeNull();
    // desde per_01 RH también consulta Documentación, que tiene su propio «Colaboradores» (documentos del colaborador)
    const rh = screen.getAllByRole('link', { name: 'Colaboradores' }).find((a) => a.getAttribute('href') === '/centro-admin/rh');
    expect(rh).toBeDefined();
    // la ruta del registro marca como activo el hub de RH y abre solo
    expect(rh).toHaveAttribute('aria-current', 'page');
  });

  it('supervisor: Catálogos = registros permitidos ∩ permisos (sin Materiales), en el orden del menú', () => {
    renderNav('supervisor', {
      registries: ['procedimientos', 'servicios', 'proyectos', 'pe', 'fabricantes', 'componentes', 'materiales'],
      path: '/centro-admin/fabricantes',
    });
    // Parques Eólicos (registro `pe`) es el catálogo «Parques» del spec: no debe desaparecer
    expect(catalogLinks()).toEqual(['/centro-admin/pe', '/centro-admin/fabricantes', '/centro-admin/componentes', '/centro-admin/servicios']);
    expect(screen.getByRole('link', { name: 'Componentes' })).toBeInTheDocument();
  });

  it('repairer y client: no existe el hub Catálogos', () => {
    renderNav('repairer', { registries: [] });
    expect(screen.queryByRole('button', { name: /Catálogos/ })).toBeNull();
    expect(document.getElementById('nav-hub-cat')).toBeNull();
  });

  it('sin rol efectivo (fallo cerrado): Mi panel y, como toda cuenta con sesión, Progreso General y Portal de Reportes', () => {
    renderNav(null, { registries: [] });
    expect(hubButtons()).toEqual([]); // un solo hub: menú plano
    expect(screen.getByRole('link', { name: 'Mi panel' })).toBeInTheDocument();
    expect(screen.getByRole('link', { name: /Progreso General/ })).toBeInTheDocument();
    expect(screen.getByRole('link', { name: /Portal de Reportes/ })).toBeInTheDocument();
    expect(screen.queryByRole('link', { name: /Inspecciones de Palas/ })).toBeNull();
  });

  it('mientras se consultan los registros no se pinta Catálogos (sin parpadeo)', () => {
    renderNav('ti_lead', { registries: ['rh'], registriesLoading: true });
    expect(screen.queryByRole('button', { name: /Catálogos/ })).toBeNull();
  });

  it('Operaciones: el planner (inspections:write) ve inspecciones, LPS y generador; el reparador no', () => {
    const { unmount } = renderNav('planner_palas');
    expect(screen.getByRole('link', { name: /Inspecciones de Palas/ })).toBeInTheDocument();
    expect(screen.getByRole('link', { name: /Inspecciones LPS/ })).toBeInTheDocument();
    expect(screen.getByRole('link', { name: /Generador WTG/ })).toBeInTheDocument();
    unmount();
    renderNav('repairer');
    expect(screen.queryByRole('link', { name: /Inspecciones de Palas/ })).toBeNull();
    expect(screen.queryByRole('link', { name: /Inspecciones LPS/ })).toBeNull();
    expect(screen.getByRole('link', { name: /Portal de Reportes/ })).toBeInTheDocument();
  });

  it('Dirección (solo inspections:read) ve inspecciones y LPS, pero no el generador', () => {
    renderNav('direccion', { path: '/progress' }); // con varios hubs, Operaciones se abre por la ruta activa
    expect(screen.getByRole('link', { name: /Inspecciones de Palas/ })).toBeInTheDocument();
    expect(screen.getByRole('link', { name: /Inspecciones LPS/ })).toBeInTheDocument();
    expect(screen.queryByRole('link', { name: /Generador WTG/ })).toBeNull();
  });

  it('el cliente (inspections:read) no ve Inspecciones de Palas ni LPS: son solo del personal', () => {
    renderNav('client');
    expect(screen.queryByRole('link', { name: /Inspecciones de Palas/ })).toBeNull();
    expect(screen.queryByRole('link', { name: /Inspecciones LPS/ })).toBeNull();
    expect(screen.getByRole('link', { name: /Progreso General/ })).toBeInTheDocument();
  });

  it('con un solo hub el menú es plano (sin botón de hub)', () => {
    renderNav('client');
    expect(hubButtons()).toEqual([]);
    expect(screen.getByRole('link', { name: /Portal de Reportes/ })).toBeInTheDocument();
  });

  it('el hub de la ruta activa abre solo y el ítem lleva aria-current', () => {
    renderNav('ti_lead', { registries: ['rh'], path: '/hse/cumplimiento' });
    const hse = screen.getByRole('button', { name: /HSE/ });
    expect(hse).toHaveAttribute('aria-expanded', 'true');
    expect(screen.getByRole('link', { name: /Cumplimiento mensual/ })).toHaveAttribute('aria-current', 'page');
    expect(screen.getByRole('button', { name: /Comercial/ })).toHaveAttribute('aria-expanded', 'false');
  });

  it('el hub se colapsa y se abre con su botón (aria-expanded)', () => {
    renderNav('ti_lead', { registries: ['rh'], path: '/hse/cumplimiento' });
    const hse = screen.getByRole('button', { name: /HSE/ });
    fireEvent.click(hse);
    expect(hse).toHaveAttribute('aria-expanded', 'false');
    expect(screen.queryByRole('link', { name: /Cumplimiento mensual/ })).toBeNull();
    fireEvent.click(hse);
    expect(screen.getByRole('link', { name: /Cumplimiento mensual/ })).toBeInTheDocument();
  });

  it('Mi panel va primero y el pie trae el Portal de soporte para quien reporta', () => {
    renderNav('supervisor');
    expect(screen.getAllByRole('link')[0]).toHaveTextContent('Mi panel');
    expect(screen.getByRole('link', { name: 'Portal de soporte' })).toHaveAttribute('href', '/soporte');
  });

  it('ni el Master Dev ni los desarrolladores ven el Portal de soporte', () => {
    renderNav('ti_lead', { registries: ['rh'] });
    expect(screen.queryByRole('link', { name: 'Portal de soporte' })).toBeNull();
    cleanup();
    renderNav('ti_dev');
    expect(screen.queryByRole('link', { name: 'Portal de soporte' })).toBeNull();
  });

  it('el cliente no ve el Portal de soporte (la base no le deja crear tickets)', () => {
    renderNav('client');
    expect(screen.queryByRole('link', { name: 'Portal de soporte' })).toBeNull();
  });
});
