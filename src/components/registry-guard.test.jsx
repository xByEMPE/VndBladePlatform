import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen } from '@testing-library/react';
import { MemoryRouter, Routes, Route, useLocation, useParams } from 'react-router-dom';
import '@/i18n/i18n';
import RegistryGuard from './RegistryGuard';

const mocks = vi.hoisted(() => ({ perms: {}, toast: vi.fn() }));
// La lista de registros (my_registry_access) y su estado de carga vienen del contexto de permisos
vi.mock('@/contexts/PermissionsContext', () => ({ usePermissions: () => mocks.perms }));
vi.mock('@/components/ui/use-toast', () => ({ toast: mocks.toast }));


const Where = () => <p data-testid="where">{useLocation().pathname}</p>;

// Igual que AdminRegistryRoute en App.jsx: el id sale de la URL, así la redirección vuelve a evaluar el guard.
const Guarded = () => {
  const { registryId } = useParams();
  return (
    <RegistryGuard registryId={registryId}>
      <p data-testid="vista">{registryId}</p>
    </RegistryGuard>
  );
};

const renderAt = (path) =>
  render(
    <MemoryRouter initialEntries={[path]}>
      <Routes>
        <Route path="/centro-admin/:registryId" element={<Guarded />} />
        <Route path="*" element={<Where />} />
      </Routes>
    </MemoryRouter>,
  );

const perms = (registries, extra = {}) => ({ loading: false, registriesLoading: false, registries, ...extra });
const HR = ['cliente', 'rh', 'vehiculos'];
const AVISO = /No tienes acceso a ese módulo|You do not have access to that module/;

beforeEach(() => {
  mocks.toast.mockClear();
});

describe('RegistryGuard', () => {
  it('registro permitido: muestra la vista y no avisa', () => {
    mocks.perms = perms(HR);
    renderAt('/centro-admin/rh');
    expect(screen.getByTestId('vista')).toHaveTextContent('rh');
    expect(mocks.toast).not.toHaveBeenCalled();
  });

  it('registro prohibido: aterriza en el primer registro permitido y avisa una sola vez', () => {
    mocks.perms = perms(HR);
    renderAt('/centro-admin/indicadores');
    expect(screen.getByTestId('vista')).toHaveTextContent('cliente'); // aterrizaje de hr
    expect(mocks.toast).toHaveBeenCalledTimes(1);
    expect(mocks.toast).toHaveBeenCalledWith({ title: expect.stringMatching(AVISO) });
  });

  it('id inexistente: se trata como prohibido', () => {
    mocks.perms = perms(HR);
    renderAt('/centro-admin/no_existe');
    expect(screen.getByTestId('vista')).toHaveTextContent('cliente');
    expect(mocks.toast).toHaveBeenCalledTimes(1);
  });

  it('un registro que la base permite pero la app no conoce tampoco se muestra', () => {
    mocks.perms = perms(['fantasma']);
    renderAt('/centro-admin/fantasma');
    expect(screen.queryByTestId('vista')).toBeNull();
    expect(screen.getByTestId('where')).toHaveTextContent(/^\/$/);
  });

  it('sin ningún registro (technician, client): va a «/» con aviso', () => {
    mocks.perms = perms([]);
    renderAt('/centro-admin/rh');
    expect(screen.queryByTestId('vista')).toBeNull();
    expect(screen.getByTestId('where')).toHaveTextContent(/^\/$/);
    expect(mocks.toast).toHaveBeenCalledTimes(1);
  });

  it('mientras se consulta el rol: spinner, sin redirigir ni avisar', () => {
    mocks.perms = perms([], { loading: true });
    renderAt('/centro-admin/rh');
    expect(screen.queryByTestId('vista')).toBeNull();
    expect(screen.queryByTestId('where')).toBeNull();
    expect(mocks.toast).not.toHaveBeenCalled();
  });

  it('mientras se consulta la lista de registros: spinner, sin redirigir ni avisar', () => {
    mocks.perms = perms([], { registriesLoading: true });
    renderAt('/centro-admin/rh');
    expect(screen.queryByTestId('vista')).toBeNull();
    expect(screen.queryByTestId('where')).toBeNull();
    expect(mocks.toast).not.toHaveBeenCalled();
  });
});
