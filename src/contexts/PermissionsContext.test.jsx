import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, waitFor, cleanup } from '@testing-library/react';
import { PermissionsProvider, usePermissions } from './PermissionsContext';

// roleKey: lo que devuelve get_current_role_key ('fail' = la consulta falla). dbPerms: null = la base no tiene
// my_permissions(); arreglo = lo que devuelve la base; 'fail' = la consulta falla. registries: my_registry_access.
const mocks = vi.hoisted(() => ({ roleKey: null, dbPerms: [], registries: [] }));
vi.mock('@/utils/userManagement', () => ({
  getCurrentRoleKey: vi.fn(async () => {
    if (mocks.roleKey === 'fail') throw new Error('function get_current_role_key does not exist');
    return mocks.roleKey;
  }),
  getMyPermissions: vi.fn(async () => {
    if (mocks.dbPerms === 'fail') throw new Error('permission denied');
    return mocks.dbPerms;
  }),
  getMyRegistryAccess: vi.fn(async () => mocks.registries),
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
// Para los casos que reintentan (rol vacío o desconocido): avanza los reintentos sin esperar de verdad
const mountRetrying = async (ms = 3000) => {
  vi.useFakeTimers({ shouldAdvanceTime: true });
  try {
    render(<PermissionsProvider userId="u1"><Probe /></PermissionsProvider>);
    await vi.advanceTimersByTimeAsync(ms);
    await waitFor(() => expect(screen.getByTestId('state')).not.toHaveTextContent('loading'));
  } finally {
    vi.useRealTimers();
  }
};

beforeEach(async () => {
  // los tests de reintento reemplazan las implementaciones: se restauran para no contaminar a los demás
  const um = await import('@/utils/userManagement');
  um.getCurrentRoleKey.mockReset().mockImplementation(async () => {
    if (mocks.roleKey === 'fail') throw new Error('function get_current_role_key does not exist');
    return mocks.roleKey;
  });
  um.getMyRegistryAccess.mockClear();
  mocks.roleKey = null;
  mocks.dbPerms = [];
  mocks.registries = [];
});

describe('PermissionsProvider: permisos de la base (§1.4 paso 2), sin respaldo en la app', () => {
  it('usa los permisos que devuelve my_permissions()', async () => {
    mocks.roleKey = 'ti_dev';
    mocks.dbPerms = ['projects:read', 'repair_reviews:read_published'];
    await mount();
    expect(api.permissions).toEqual(['projects:read', 'repair_reviews:read_published']);
    expect(api.can('repair_reviews:read_published')).toBe(true);
    expect(api.can('tickets:manage')).toBe(false); // lo que la base no da, no se tiene
  });

  it('un rol con módulos del modelo nuevo (almacén) recibe sus permisos de la base', async () => {
    mocks.roleKey = 'almacen';
    mocks.dbPerms = ['projects:read', 'warehouse:read', 'warehouse:write'];
    await mount();
    expect(api.effectiveRoleKey).toBe('almacen');
    expect(api.can('warehouse:write')).toBe(true);
  });

  it('si la base no tiene my_permissions() (null), la cuenta queda sin permisos: ya no hay respaldo de catalog.js', async () => {
    mocks.roleKey = 'hse';
    mocks.dbPerms = null;
    await mount();
    expect(api.effectiveRoleKey).toBe('hse');
    expect(api.permissions).toEqual([]);
    expect(api.can('hse:write')).toBe(false);
    expect(api.can('hse:read')).toBe(false);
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
  it('el rol sale solo de get_current_role_key (user_roles); ya no hay rol heredado en el contexto', async () => {
    mocks.roleKey = 'hse';
    mocks.dbPerms = ['hse:read', 'hse:write'];
    await mount();
    expect(api.effectiveRoleKey).toBe('hse');
    expect(api.realRoleKey).toBe('hse');
    expect(api).not.toHaveProperty('legacyRole');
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
  });

  it('isClient solo para la cuenta de cliente', async () => {
    mocks.roleKey = 'client';
    await mount();
    expect(api.isClient).toBe(true);
    cleanup();
    mocks.roleKey = 'repairer';
    await mount();
    expect(api.isClient).toBe(false);
    expect(api).not.toHaveProperty('startPreview');
  });

  it('si la función falla o devuelve una clave desconocida, reintenta y al final queda sin rol (no cae a otro rol)', async () => {
    const um = await import('@/utils/userManagement');
    mocks.roleKey = 'fail';
    await mountRetrying();
    expect(api.effectiveRoleKey).toBeNull();
    expect(api.isClient).toBe(false);
    expect(um.getCurrentRoleKey).toHaveBeenCalledTimes(4);
    cleanup();
    mocks.roleKey = 'inventado';
    await mountRetrying();
    expect(api.effectiveRoleKey).toBeNull();
  });
});

describe('PermissionsProvider: registros del Centro Administrativo', () => {
  it('el personal recibe los registros de my_registry_access', async () => {
    mocks.roleKey = 'hr_admin';
    mocks.registries = ['cliente', 'rh', 'vehiculos'];
    await mount();
    expect(api.registries).toEqual(['cliente', 'rh', 'vehiculos']);
    expect(api.registriesLoading).toBe(false);
  });

  it('al cliente no se le consulta: sin registros', async () => {
    const um = await import('@/utils/userManagement');
    mocks.roleKey = 'client';
    mocks.registries = ['rh'];
    await mount();
    expect(api.registries).toEqual([]);
    expect(api.registriesLoading).toBe(false);
    expect(um.getMyRegistryAccess).not.toHaveBeenCalled();
  });

  it('mientras carga, los registros también están cargando', () => {
    mocks.roleKey = 'hr_admin';
    render(<PermissionsProvider userId="u1"><Probe /></PermissionsProvider>);
    expect(api.loading).toBe(true);
    expect(api.registriesLoading).toBe(true);
  });
});

describe('PermissionsProvider: justo después de iniciar sesión', () => {
  it('si al principio no se conoce el rol (sesión aún no lista) reintenta y termina mostrando todo el menú del rol', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    try {
      const um = await import('@/utils/userManagement');
      um.getCurrentRoleKey.mockResolvedValueOnce(null).mockResolvedValueOnce(null).mockResolvedValue('ti_lead');
      mocks.dbPerms = ['tickets:manage'];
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
    mocks.roleKey = null;
    await mountRetrying();
    expect(screen.getByTestId('state')).toHaveTextContent('none');
    expect(api.permissions).toEqual([]);
  });
});

describe('PermissionsProvider', () => {
  it('sin sesión no hay rol, permisos ni registros', async () => {
    await mount(null);
    expect(api.effectiveRoleKey).toBeNull();
    expect(api.permissions).toEqual([]);
    expect(api.registries).toEqual([]);
    expect(api.registriesLoading).toBe(false);
  });
});
