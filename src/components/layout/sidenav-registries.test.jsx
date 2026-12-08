import React from 'react';
import { describe, it, expect, vi } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import '@/i18n/i18n';
import SideNav from './SideNav';

const mocks = vi.hoisted(() => ({ perms: {} }));
vi.mock('@/hooks/useRolePermissions', () => ({ useRolePermissions: () => mocks.perms }));


const base = { registriesLoading: false, registries: [], isAdmin: () => false };
const renderNav = (perms, path = '/centro-admin/rh') => {
  mocks.perms = { ...base, ...perms };
  return render(
    <MemoryRouter initialEntries={[path]}>
      <SideNav />
    </MemoryRouter>,
  );
};
const adminLinks = () => {
  const list = document.getElementById('nav-admin');
  return list && list.tagName === 'UL' ? within(list).getAllByRole('link').map((a) => a.getAttribute('href')) : [];
};

describe('SideNav: Centro Administrativo según my_registry_access', () => {
  it('hr: solo cliente, R.H. y vehículos, en el orden del menú', () => {
    renderNav({ registries: ['vehiculos', 'rh', 'cliente'], isAdmin: () => true });
    expect(screen.getByRole('button', { name: /Centro Administrativo/ })).toBeInTheDocument();
    expect(adminLinks()).toEqual(['/centro-admin/cliente', '/centro-admin/rh', '/centro-admin/vehiculos']);
  });

  it('administrative: 7 registros, incluido «Componentes»', () => {
    renderNav({
      registries: ['procedimientos', 'servicios', 'proyectos', 'pe', 'fabricantes', 'componentes', 'materiales'],
      isAdmin: () => true,
    }, '/centro-admin/pe');
    expect(adminLinks()).toEqual([
      '/centro-admin/pe', '/centro-admin/fabricantes', '/centro-admin/componentes', '/centro-admin/materiales',
      '/centro-admin/proyectos', '/centro-admin/servicios', '/centro-admin/procedimientos',
    ]);
    expect(screen.getByRole('link', { name: 'Componentes' })).toBeInTheDocument();
  });

  it('technician y client: el bloque Centro Administrativo no existe (ni encabezado ni acordeón)', () => {
    renderNav({ registries: [] }, '/');
    expect(screen.queryByRole('button', { name: /Centro Administrativo/ })).toBeNull();
    expect(document.getElementById('nav-admin')).toBeNull();
    expect(screen.getByRole('button', { name: /Centro de Operaciones/ })).toBeInTheDocument();
  });

  it('management sin sub-rol (la base no lo permite; fallo cerrado): sin bloque', () => {
    renderNav({ registries: [], isAdmin: () => true }, '/');
    expect(screen.queryByRole('button', { name: /Centro Administrativo/ })).toBeNull();
  });

  it('mientras se consulta: no se pinta el bloque (sin parpadeo de registros que luego desaparezcan)', () => {
    renderNav({ registries: ['rh'], registriesLoading: true, isAdmin: () => true });
    expect(screen.queryByRole('button', { name: /Centro Administrativo/ })).toBeNull();
  });

  it('Centro de Operaciones: gerencia ve las tres inspecciones y el generador; technician no', () => {
    const { unmount } = renderNav({ isAdmin: () => true }, '/');
    expect(screen.getByRole('link', { name: /Inspecciones de Palas/ })).toBeInTheDocument();
    expect(screen.getByRole('link', { name: /Inspecciones LPS/ })).toBeInTheDocument();
    expect(screen.getByRole('link', { name: /Generador WTG/ })).toBeInTheDocument();
    unmount();
    renderNav({ isAdmin: () => false }, '/');
    expect(screen.queryByRole('link', { name: /Inspecciones de Palas/ })).toBeNull();
    expect(screen.getByRole('link', { name: /Portal de Reportes/ })).toBeInTheDocument();
  });
});
