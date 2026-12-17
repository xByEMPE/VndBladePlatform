import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, act, fireEvent } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import i18n from '@/i18n/i18n';
import Header from './Header';

// El selector de idioma y la campana no intervienen en la etiqueta del rol (y dependen de localStorage / la base)
vi.mock('./LanguageSwitcher', () => ({ default: () => null }));
vi.mock('./NotificationBell', () => ({ default: () => null }));

// El rol que se muestra sale solo del contexto de permisos (rol fino): ya no se consulta el rol de siempre ni el sub-rol
const mocks = vi.hoisted(() => ({ ctx: null }));
vi.mock('@/contexts/PermissionsContext', () => ({ useOptionalPermissions: () => mocks.ctx }));

const setRole = (roleKey, can = () => false) => {
  mocks.ctx = { loading: false, realRoleKey: roleKey, effectiveRoleKey: roleKey, isClient: roleKey === 'client', can };
};
const renderHeader = () =>
  render(
    <MemoryRouter>
      <Header user={{ email: 'persona@x.com' }} onLogout={() => {}} />
    </MemoryRouter>,
  );
const roleText = () => screen.getByTestId('user-role').textContent;
const menuItems = () => {
  fireEvent.click(screen.getByRole('button', { expanded: false }));
  return screen.getAllByRole('menuitem').map((el) => el.textContent);
};

beforeEach(() => {
  mocks.ctx = null;
});

describe('Header: etiqueta del rol fino', () => {
  it.each([
    ['hr_admin', 'GERENCIA · RECURSOS HUMANOS'],
    ['direccion', 'GERENCIA · DIRECCIÓN GENERAL'],
    ['planner_palas', 'ADMINISTRATIVO · PLANNER PALAS'],
    ['supervisor', 'ADMINISTRATIVO · SUPERVISOR'],
    ['repairer', 'TÉCNICO'],
    ['hse', 'HSE'],
    ['quality', 'CALIDAD'],
    ['client', 'CLIENTE'],
    ['ti_lead', 'MASTER DEV'],
    ['ti_dev', 'DESARROLLADOR'],
  ])('%s -> «%s»', (roleKey, esperado) => {
    setRole(roleKey);
    renderHeader();
    expect(roleText()).toBe(esperado);
  });

  it('sin rol (o fuera del proveedor) no muestra etiqueta y no rompe la cabecera', () => {
    setRole(null);
    const { unmount } = renderHeader();
    expect(roleText()).toBe('');
    unmount();
    mocks.ctx = null;
    renderHeader();
    expect(roleText()).toBe('');
  });

  it('en inglés: MANAGEMENT · HUMAN RESOURCES', async () => {
    await act(async () => { await i18n.changeLanguage('en'); });
    try {
      setRole('hr_admin');
      renderHeader();
      expect(roleText()).toBe('MANAGEMENT · HUMAN RESOURCES');
    } finally {
      await act(async () => { await i18n.changeLanguage('es'); });
    }
  });
});

describe('Header: menú de TI según el rol fino', () => {
  it('Master Dev y desarrolladores ven el menú de TI (Tickets, Auditoría)', () => {
    for (const roleKey of ['ti_lead', 'ti_dev']) {
      setRole(roleKey, () => true);
      const { unmount } = renderHeader();
      expect(menuItems()).toEqual(expect.arrayContaining(['Tickets', 'Auditoría y registros']));
      unmount();
    }
  });

  it('RH (con permisos de usuarios) ve Gestión de usuarios, pero no el menú de TI', () => {
    setRole('hr_admin', (p) => (Array.isArray(p) ? p : [p]).includes('users:create'));
    renderHeader();
    const items = menuItems();
    expect(items).toContain('Gestión de usuarios');
    expect(items).not.toContain('Tickets');
  });
});
