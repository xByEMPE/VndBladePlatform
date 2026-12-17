import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, fireEvent, within, waitFor } from '@testing-library/react';
import { MemoryRouter, useLocation } from 'react-router-dom';
import '@/i18n/i18n';
import UserProfile from './UserProfile';

const mocks = vi.hoisted(() => ({ perms: null, stats: vi.fn() }));
vi.mock('@/contexts/PermissionsContext', () => ({ useOptionalPermissions: () => mocks.perms }));
vi.mock('@/data/repositories/ticketsRepository', () => ({ getTicketsRepository: () => ({ ticketStats: mocks.stats }) }));

const Where = () => <p data-testid="where">{useLocation().pathname}</p>;
const renderMenu = (props = {}) =>
  render(
    <MemoryRouter initialEntries={['/']}>
      <UserProfile email="enrique@x.com" role="DESARROLLADOR" {...props} />
      <Where />
    </MemoryRouter>,
  );
const open = () => fireEvent.click(screen.getByRole('button', { expanded: false }));
const items = () => screen.getAllByRole('menuitem').map((el) => el.textContent.replace(/\d+\+?$/, '').trim());

beforeEach(() => {
  mocks.perms = { can: (p) => p === 'changes:approve' };
  mocks.stats.mockReset().mockResolvedValue({ open: 5, urgent: 1, resolvedMonth: 0 });
});

describe('Menú del usuario: Herramientas de TI', () => {
  it('un dev ve «Mi perfil» y la sección «Herramientas de TI» con Tickets, Aprobación de cambios, Gestión de usuarios y Auditoría y registros', () => {
    renderMenu({ isDev: true, canConfigure: true, onLogout: () => {} });
    open();
    expect(screen.getByText('Herramientas de TI')).toBeInTheDocument();
    expect(items()).toEqual(['Mi perfil', 'Tickets', 'Aprobación de cambios', 'Gestión de usuarios', 'Auditoría y registros', 'Cerrar sesión']);
  });

  it('«Ver como rol» ya no existe en el menú', () => {
    renderMenu({ isDev: true, canConfigure: true, onLogout: () => {} });
    open();
    expect(screen.queryByText(/Ver como rol/)).toBeNull();
  });

  it('«Aprobación de cambios» es solo del Master Dev (changes:approve)', () => {
    mocks.perms = { can: () => false };
    renderMenu({ isDev: true, canConfigure: true });
    open();
    expect(items()).toEqual(['Mi perfil', 'Tickets', 'Gestión de usuarios', 'Auditoría y registros']);
  });

  it('Tickets muestra el contador de abiertos y se actualiza cada vez que se abre el menú', async () => {
    renderMenu({ isDev: true, canConfigure: true });
    open();
    expect(await screen.findByLabelText('5 tickets abiertos')).toHaveTextContent('5');
    mocks.stats.mockResolvedValue({ open: 7, urgent: 0, resolvedMonth: 0 });
    fireEvent.click(screen.getByRole('button', { expanded: true })); // cierra
    fireEvent.click(screen.getByRole('button', { expanded: false })); // abre de nuevo
    expect(await screen.findByLabelText('7 tickets abiertos')).toBeInTheDocument();
    expect(mocks.stats).toHaveBeenCalledTimes(2);
  });

  it('sin tickets abiertos no hay contador; si falla la consulta, el menú sigue funcionando sin él', async () => {
    mocks.stats.mockResolvedValue({ open: 0, urgent: 0, resolvedMonth: 0 });
    const { unmount } = renderMenu({ isDev: true });
    open();
    await waitFor(() => expect(mocks.stats).toHaveBeenCalled());
    expect(screen.queryByLabelText(/tickets abiertos/)).toBeNull();
    unmount();
    mocks.stats.mockRejectedValue(new Error('x'));
    renderMenu({ isDev: true });
    open();
    await waitFor(() => expect(mocks.stats).toHaveBeenCalledTimes(2));
    expect(screen.getByRole('menuitem', { name: /Tickets/ })).toBeInTheDocument();
  });

  it('no se consulta nada para quien no es dev; gerencia ve Gestión de usuarios suelta, sin la sección de TI', () => {
    renderMenu({ canConfigure: true });
    open();
    expect(mocks.stats).not.toHaveBeenCalled();
    expect(screen.queryByText('Herramientas de TI')).toBeNull();
    expect(items()).toEqual(['Mi perfil', 'Gestión de usuarios']);
  });

  it('cada opción navega a su ruta y cierra el menú', () => {
    renderMenu({ isDev: true, canConfigure: true });
    for (const [name, path] of [['Tickets', '/ti/tickets'], ['Aprobación de cambios', '/ti/aprobaciones'], ['Gestión de usuarios', '/settings'], ['Auditoría y registros', '/dev/auditoria'], ['Mi perfil', '/profile']]) {
      open();
      fireEvent.click(within(screen.getByRole('menu')).getByRole('menuitem', { name: new RegExp(name) }));
      expect(screen.getByTestId('where')).toHaveTextContent(path);
      expect(screen.queryByRole('menu')).toBeNull();
    }
  });

  it('en el menú, Tickets queda marcado como activo cuando se está en esa pantalla', () => {
    render(
      <MemoryRouter initialEntries={['/ti/tickets/abc']}>
        <UserProfile email="a@b.c" role="X" isDev />
      </MemoryRouter>,
    );
    open();
    expect(screen.getByRole('menuitem', { name: /Tickets/ })).toHaveClass('text-info');
  });
});
