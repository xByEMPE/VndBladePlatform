import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, act, waitFor } from '@testing-library/react';
import { PermissionsProvider, usePermissions } from './PermissionsContext';

const mocks = vi.hoisted(() => ({ role: 'dev', subRole: null }));
vi.mock('@/utils/userManagement', () => ({
  getCurrentUserRole: vi.fn(async () => mocks.role),
  getCurrentSubRole: vi.fn(async () => mocks.subRole),
  onRoleChange: vi.fn(() => () => {}),
}));

let api;
const Probe = () => {
  api = usePermissions();
  return <div data-testid="state">{api.loading ? 'loading' : api.effectiveRoleKey ?? 'none'}</div>;
};
const mount = async () => {
  render(<PermissionsProvider userId="u1"><Probe /></PermissionsProvider>);
  await waitFor(() => expect(screen.getByTestId('state')).not.toHaveTextContent('loading'));
};

beforeEach(() => {
  mocks.role = 'dev';
  mocks.subRole = null;
  try { sessionStorage.clear(); } catch { /* sin storage */ }
});

describe('PermissionsProvider', () => {
  it('sin sesión de TI no hay vista previa: startPreview no cambia el rol efectivo', async () => {
    mocks.role = 'technician';
    await mount();
    expect(api.canPreview).toBe(false);
    act(() => api.startPreview('planner_palas'));
    expect(api.effectiveRoleKey).toBe('repairer');
    expect(api.previewRoleKey).toBeNull();
  });

  it("ti_lead: startPreview('planner_palas') cambia effectiveRoleKey y permissions, no realRoleKey", async () => {
    await mount();
    expect(api.canPreview).toBe(true);
    expect(api.can('tickets:manage')).toBe(true);
    act(() => api.startPreview('planner_palas'));
    expect(api.realRoleKey).toBe('ti_lead');
    expect(api.effectiveRoleKey).toBe('planner_palas');
    expect(api.can('tickets:manage')).toBe(false);
    expect(api.can('projects:write')).toBe(true);
    expect(api.legacyRole).toBe('management');
  });

  it('stopPreview restaura el rol real', async () => {
    await mount();
    act(() => api.startPreview('client'));
    act(() => api.stopPreview());
    expect(api.effectiveRoleKey).toBe('ti_lead');
    expect(api.previewRoleKey).toBeNull();
  });

  it('el valor de sessionStorage inválido o ajeno a ROLE_KEYS se ignora', async () => {
    sessionStorage.setItem('vnd-view-as', 'superadmin');
    await mount();
    expect(api.previewRoleKey).toBeNull();
    expect(api.effectiveRoleKey).toBe('ti_lead');
  });

  it('una vista previa guardada válida se restaura al montar (solo TI)', async () => {
    sessionStorage.setItem('vnd-view-as', 'hse');
    await mount();
    expect(api.effectiveRoleKey).toBe('hse');
  });

  it('sessionStorage que lanza no rompe el provider', async () => {
    const spy = vi.spyOn(Storage.prototype, 'getItem').mockImplementation(() => { throw new Error('bloqueado'); });
    const setSpy = vi.spyOn(Storage.prototype, 'setItem').mockImplementation(() => { throw new Error('bloqueado'); });
    await mount();
    act(() => api.startPreview('hse'));
    expect(api.effectiveRoleKey).toBe('hse');
    spy.mockRestore();
    setSpy.mockRestore();
  });

  it('management sin sub-rol: sin rol efectivo y sin permisos', async () => {
    mocks.role = 'management';
    mocks.subRole = null;
    await mount();
    expect(api.effectiveRoleKey).toBeNull();
    expect(api.permissions).toEqual([]);
    expect(api.can('projects:read')).toBe(false);
  });
});
