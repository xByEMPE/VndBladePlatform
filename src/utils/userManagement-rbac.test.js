import { describe, it, expect, vi, beforeEach } from 'vitest';
import * as userManagement from './userManagement';
import { getMyRegistryAccess, getCurrentRoleKey, getMyPermissions, onRoleChange, notifyRoleChange } from './userManagement';

const mocks = vi.hoisted(() => ({ rpc: vi.fn() }));
vi.mock('@/lib/supabase', () => ({ supabase: { rpc: mocks.rpc, auth: { getUser: vi.fn() } } }));


beforeEach(() => {
  mocks.rpc.mockReset();
  mocks.rpc.mockResolvedValue({ data: null, error: null });
  vi.spyOn(console, 'error').mockImplementation(() => {});
});

describe('sin rol grueso ni sub-rol', () => {
  it('ya no existen las funciones del rol de siempre (rol + sub-rol) ni la API vieja update_user_role', () => {
    for (const gone of [
      'getCurrentUserRole', 'getCurrentSubRole', 'updateUserRole', 'getUserInfo', 'getAllUsers', 'getUsersByRole',
      'hasRole', 'USER_ROLES', 'SUB_ROLES',
    ]) {
      expect(userManagement).not.toHaveProperty(gone);
    }
  });
});

describe('getCurrentRoleKey: rol fino de user_roles', () => {
  it('devuelve la clave que entrega get_current_role_key', async () => {
    mocks.rpc.mockResolvedValue({ data: 'hse', error: null });
    expect(await getCurrentRoleKey()).toBe('hse');
    expect(mocks.rpc).toHaveBeenCalledWith('get_current_role_key');
  });

  it('sin rol → null; error de la base → lanza (el contexto reintenta)', async () => {
    mocks.rpc.mockResolvedValue({ data: null, error: null });
    expect(await getCurrentRoleKey()).toBeNull();
    mocks.rpc.mockResolvedValue({ data: null, error: { message: 'boom' } });
    await expect(getCurrentRoleKey()).rejects.toMatchObject({ message: 'boom' });
  });
});

describe('getMyPermissions: permisos de la base', () => {
  it('devuelve la lista de my_permissions', async () => {
    mocks.rpc.mockResolvedValue({ data: ['projects:read'], error: null });
    expect(await getMyPermissions()).toEqual(['projects:read']);
    expect(mocks.rpc).toHaveBeenCalledWith('my_permissions');
  });

  it('función inexistente → null; otro error → lanza', async () => {
    mocks.rpc.mockResolvedValue({ data: null, error: { code: 'PGRST202', message: 'no existe' } });
    expect(await getMyPermissions()).toBeNull();
    mocks.rpc.mockResolvedValue({ data: null, error: { code: '42501', message: 'permission denied' } });
    await expect(getMyPermissions()).rejects.toMatchObject({ code: '42501' });
  });
});

describe('getMyRegistryAccess: única fuente de la matriz, falla cerrado', () => {
  it('devuelve los ids que entrega la base', async () => {
    mocks.rpc.mockResolvedValue({ data: ['cliente', 'rh', 'vehiculos'], error: null });
    expect(await getMyRegistryAccess()).toEqual(['cliente', 'rh', 'vehiculos']);
    expect(mocks.rpc).toHaveBeenCalledWith('my_registry_access');
  });

  it('error de la base, función inexistente o respuesta rara: lista vacía', async () => {
    mocks.rpc.mockResolvedValue({ data: null, error: { message: 'function public.my_registry_access() does not exist' } });
    expect(await getMyRegistryAccess()).toEqual([]);
    mocks.rpc.mockResolvedValue({ data: 'no-es-una-lista', error: null });
    expect(await getMyRegistryAccess()).toEqual([]);
    mocks.rpc.mockRejectedValue(new Error('red'));
    expect(await getMyRegistryAccess()).toEqual([]);
  });
});

describe('onRoleChange / notifyRoleChange', () => {
  it('avisa a los suscritos sin consultar el rol, y darse de baja funciona', async () => {
    const cb = vi.fn();
    const off = onRoleChange(cb);
    await notifyRoleChange();
    expect(cb).toHaveBeenCalledTimes(1);
    expect(mocks.rpc).not.toHaveBeenCalled();
    off();
    await notifyRoleChange();
    expect(cb).toHaveBeenCalledTimes(1);
  });
});
