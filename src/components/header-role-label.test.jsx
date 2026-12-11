import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, act } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import i18n from '@/i18n/i18n';
import Header from './Header';

// El selector de idioma no interviene en la etiqueta del rol (y depende de localStorage)
vi.mock('./LanguageSwitcher', () => ({ default: () => null }));
vi.mock('@/contexts/PermissionsContext', () => ({ useOptionalPermissions: () => null })); // sin rol fino: se usa el rol de siempre

const mocks = vi.hoisted(() => ({ role: 'management', subRole: 'hr', getSubRole: vi.fn() }));
vi.mock('@/utils/userManagement', () => ({
  getCurrentUserRole: () => Promise.resolve(mocks.role),
  getCurrentSubRole: (...a) => mocks.getSubRole(...a),
}));

const renderHeader = async () => {
  render(
    <>
      <MemoryRouter>
        <Header user={{ email: 'persona@x.com' }} onLogout={() => {}} />
      </MemoryRouter>
    </>,
  );
  // espera a que el rol (y el sub-rol) se resuelvan
  await screen.findByText(/GERENCIA|TÉCNICO|DESARROLLADOR|CLIENTE|DEVELOPER|MANAGEMENT|TECHNICIAN|CLIENT/);
};
const roleText = () => screen.getByTestId('user-role').textContent;

beforeEach(() => {
  mocks.getSubRole.mockReset();
  mocks.getSubRole.mockImplementation(() => Promise.resolve(mocks.subRole));
});

describe('Header: etiqueta del rol con sub-rol', () => {
  it.each([
    ['hr', 'GERENCIA · RH'],
    ['administrative', 'GERENCIA · ADMINISTRATIVO'],
    ['quality', 'GERENCIA · CALIDAD'],
  ])('management con sub-rol %s -> «%s»', async (sub, esperado) => {
    mocks.role = 'management';
    mocks.subRole = sub;
    await renderHeader();
    expect(roleText()).toBe(esperado);
  });

  it.each([
    ['technician', 'TÉCNICO'],
    ['client', 'CLIENTE'],
    ['dev', 'DESARROLLADOR'],
  ])('%s: solo la etiqueta del rol y sin consultar el sub-rol', async (role, esperado) => {
    mocks.role = role;
    await renderHeader();
    expect(roleText()).toBe(esperado);
    expect(mocks.getSubRole).not.toHaveBeenCalled();
  });

  it('management cuyo sub-rol no se pudo leer: muestra solo GERENCIA (sin romper la cabecera)', async () => {
    mocks.role = 'management';
    mocks.getSubRole.mockImplementation(() => Promise.resolve(null));
    await renderHeader();
    expect(roleText()).toBe('GERENCIA');
  });

  it('en inglés: MANAGEMENT · HR', async () => {
    await act(async () => { await i18n.changeLanguage('en'); });
    try {
      mocks.role = 'management';
      mocks.subRole = 'hr';
      await renderHeader();
      expect(roleText()).toBe('MANAGEMENT · HR');
    } finally {
      await act(async () => { await i18n.changeLanguage('es'); });
    }
  });
});
