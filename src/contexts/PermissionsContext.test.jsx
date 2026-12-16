import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, waitFor, cleanup } from '@testing-library/react';
import { PermissionsProvider, usePermissions } from './PermissionsContext';

// dbPerms: null = la base no tiene my_permissions() (respaldo de catalog.js); arreglo = lo que devuelve la base;
// 'fail' = la consulta falla por otra razón (falla cerrado)
const mocks = vi.hoisted(() => ({ role: 'dev', subRole: null, roleKey: null, dbPerms: null }));
vi.mock('@/utils/userManagement', () => ({
  // null = la base aún no tiene role_key: se deriva de rol + sub-rol; una clave real manda sobre el rol de siempre
  getCurrentRoleKey: vi.fn(async () => {
    if (mocks.roleKey === 'fail') throw new Error('function get_current_role_key does not exist');
    return mocks.roleKey;
  }),
  getCurrentUserRole: vi.fn(async () => mocks.role),
  getCurrentSubRole: vi.fn(async () => mocks.subRole),
  getMyPermissions: vi.fn(async () => {
    if (mocks.dbPerms === 'fail') throw new Error('permission denied');
    return mocks.dbPerms;
  }),
  onRoleChange: vi.fn(() => () => {}),
}));

let api;
const Probe = () => {
  api = usePermissions();
  return <div data-testid="state">{api.loading ? 'loading' : api.effectiveRoleKey ?? 'none'}</div>;
};
const mount = async (userId = 'u1') => {
  render(<PermissionsProvider userId={userId}><Probe /></PermissionsProvider>);
  await waitFor(() => expect(screen.getByTestId('state')).not.toHaveTextContent('loading'));
};

beforeEach(async () => {
  // los tests de reintento reemplazan las implementaciones: se restauran para no contaminar a los demás
  const um = await import('@/utils/userManagement');
  um.getCurrentRoleKey.mockReset().mockImplementation(async () => {
    if (mocks.roleKey === 'fail') throw new Error('function get_current_role_key does not exist');
    return mocks.roleKey;
  });
  um.getCurrentUserRole.mockReset().mockImplementation(async () => mocks.role);
  mocks.role = 'dev';
  mocks.subRole = null;
  mocks.roleKey = null;
  mocks.dbPerms = null;
});

describe('PermissionsProvider: permisos de la base (§1.4 paso 2)', () => {
  it('usa los permisos que devuelve my_permissions(), no la lista de catalog.js', async () => {
    mocks.roleKey = 'ti_dev';
    mocks.dbPerms = ['projects:read', 'repair_reviews:read_published'];
    await mount();
    expect(api.permissions).toEqual(['projects:read', 'repair_reviews:read_published']);
    expect(api.can('repair_reviews:read_published')).toBe(true); // catalog.js no se lo da a ti_dev: manda la base
    expect(api.can('tickets:manage')).toBe(false); // catalog.js sí se lo da: tampoco manda
  });

  it('un rol que catalog.js no trae en su respaldo (almacén) recibe sus permisos de la base', async () => {
    mocks.roleKey = 'almacen';
    mocks.dbPerms = ['projects:read', 'warehouse:read', 'warehouse:write'];
    await mount();
    expect(api.effectiveRoleKey).toBe('almacen');
    expect(api.can('warehouse:write')).toBe(true);
  });

  it('si la base no tiene my_permissions() usa el respaldo de catalog.js para el rol', async () => {
    mocks.roleKey = 'hse';
    mocks.dbPerms = null;
    await mount();
    expect(api.can('hse:write')).toBe(true);
  });

  it('si la consulta de permisos falla por otra razón, la cuenta queda sin permisos (RN-CTA-11)', async () => {
    mocks.roleKey = 'ti_lead';
    mocks.dbPerms = 'fail';
    await mount();
    expect(api.effectiveRoleKey).toBe('ti_lead');
    expect(api.permissions).toEqual([]);
    expect(api.can('projects:read')).toBe(false);
  });
});

describe('PermissionsProvider: rol fino de la base', () => {
  it('usa el rol fino de la base (hse) aunque el rol de siempre sea management/administrative', async () => {
    mocks.role = 'management'; mocks.subRole = 'administrative'; mocks.roleKey = 'hse';
    await mount();
    expect(api.effectiveRoleKey).toBe('hse');
    expect(api.realRoleKey).toBe('hse');
    expect(api.legacyRole).toBe('technician'); // HSE no es administrativo: se trata como personal de módulos propios
    expect(api.can('hse:write')).toBe(true);
  });

  it('un DEV (ti_dev) y el DEV master (ti_lead) son roles distintos', async () => {
    mocks.roleKey = 'ti_dev';
    await mount();
    expect(api.realRoleKey).toBe('ti_dev');
    cleanup();
    mocks.roleKey = 'ti_lead';
    await mount();
    expect(api.realRoleKey).toBe('ti_lead');
    expect(api.can('tickets:manage')).toBe(true);
  });

  it('si la base no tiene la función o devuelve una clave desconocida, cae al rol de siempre', async () => {
    mocks.roleKey = 'fail';
    await mount();
    expect(api.effectiveRoleKey).toBe('ti_lead');
    cleanup();
    mocks.roleKey = 'inventado'; mocks.role = 'technician';
    await mount();
    expect(api.effectiveRoleKey).toBe('repairer');
  });

  it('un técnico (repairer) no tiene permisos de TI ni se le abre una vista previa de otros roles', async () => {
    mocks.role = 'technician';
    await mount();
    expect(api.effectiveRoleKey).toBe('repairer');
    expect(api.can('tickets:manage')).toBe(false);
    expect(api).not.toHaveProperty('startPreview');
  });
});

describe('PermissionsProvider: justo después de iniciar sesión', () => {
  it('si al principio no se conoce el rol (sesión aún no lista) reintenta y termina mostrando todo el menú del rol', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    try {
      const um = await import('@/utils/userManagement');
      um.getCurrentRoleKey.mockResolvedValueOnce(null).mockResolvedValueOnce(null).mockResolvedValue('ti_lead');
      um.getCurrentUserRole.mockResolvedValueOnce(null).mockResolvedValueOnce(null).mockResolvedValue('dev');
      render(<PermissionsProvider userId="u1"><Probe /></PermissionsProvider>);
      expect(screen.getByTestId('state')).toHaveTextContent('loading'); // mientras reintenta, sigue cargando (no «sin permisos»)
      await vi.advanceTimersByTimeAsync(1600);
      await waitFor(() => expect(screen.getByTestId('state')).toHaveTextContent('ti_lead'));
      expect(api.can('tickets:manage')).toBe(true);
    } finally {
      vi.useRealTimers();
    }
  });

  it('si nunca se llega a conocer el rol, tras los reintentos queda sin rol (no se cuelga)', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    try {
      const um = await import('@/utils/userManagement');
      um.getCurrentRoleKey.mockResolvedValue(null);
      um.getCurrentUserRole.mockResolvedValue(null);
      render(<PermissionsProvider userId="u1"><Probe /></PermissionsProvider>);
      await vi.advanceTimersByTimeAsync(3000);
      await waitFor(() => expect(screen.getByTestId('state')).toHaveTextContent('none'));
      expect(api.permissions).toEqual([]);
    } finally {
      vi.useRealTimers();
    }
  });
});

describe('PermissionsProvider', () => {
  it('sin sesión no hay rol ni permisos', async () => {
    await mount(null);
    expect(api.effectiveRoleKey).toBeNull();
    expect(api.permissions).toEqual([]);
  });

  it('management sin sub-rol (y sin rol fino): sin rol efectivo y sin permisos', async () => {
    mocks.role = 'management';
    mocks.subRole = null;
    vi.useFakeTimers({ shouldAdvanceTime: true });
    try {
      render(<PermissionsProvider userId="u1"><Probe /></PermissionsProvider>);
      await vi.advanceTimersByTimeAsync(3000); // reintenta (el sub-rol null también es lo que da una consulta fallida) y se rinde
      await waitFor(() => expect(screen.getByTestId('state')).not.toHaveTextContent('loading'));
    } finally {
      vi.useRealTimers();
    }
    expect(api.effectiveRoleKey).toBeNull();
    expect(api.permissions).toEqual([]);
    expect(api.can('projects:read')).toBe(false);
  });
});
