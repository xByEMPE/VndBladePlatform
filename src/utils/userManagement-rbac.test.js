import { describe, it, expect, vi, beforeEach } from 'vitest';
import { USER_ROLES, SUB_ROLES, updateUserRole, getMyRegistryAccess, hasRole } from './userManagement';

const mocks = vi.hoisted(() => ({ rpc: vi.fn() }));
vi.mock('@/lib/supabase', () => ({ supabase: { rpc: mocks.rpc, auth: { getUser: vi.fn() } } }));


beforeEach(() => {
  mocks.rpc.mockReset();
  mocks.rpc.mockResolvedValue({ data: null, error: null });
  vi.spyOn(console, 'error').mockImplementation(() => {});
});

describe('updateUserRole: rol y sub-rol viajan juntos', () => {
  it('management con sub-rol: una sola llamada con new_sub_role', async () => {
    const r = await updateUserRole('u1', 'management', 'hr');
    expect(r.success).toBe(true);
    expect(mocks.rpc).toHaveBeenCalledTimes(1);
    expect(mocks.rpc).toHaveBeenCalledWith('update_user_role', { target_user_id: 'u1', new_role: 'management', new_sub_role: 'hr' });
  });

  it.each([SUB_ROLES.ADMINISTRATIVE, SUB_ROLES.HR, SUB_ROLES.QUALITY])('acepta el sub-rol %s', async (sub) => {
    expect((await updateUserRole('u1', 'management', sub)).success).toBe(true);
  });

  it('management sin sub-rol o con uno inválido: se rechaza antes de llamar a la base', async () => {
    for (const sub of [undefined, null, '', 'ceo']) {
      const r = await updateUserRole('u1', 'management', sub);
      expect(r.success).toBe(false);
    }
    expect(mocks.rpc).not.toHaveBeenCalled();
  });

  it('un rol que no es management no admite sub-rol', async () => {
    const r = await updateUserRole('u1', 'technician', 'hr');
    expect(r.success).toBe(false);
    expect(mocks.rpc).not.toHaveBeenCalled();
  });

  it('technician / client / dev: new_sub_role va en null (llamada compatible)', async () => {
    await updateUserRole('u1', 'client');
    expect(mocks.rpc).toHaveBeenCalledWith('update_user_role', { target_user_id: 'u1', new_role: 'client', new_sub_role: null });
  });

  it('el rol admin retirado ya no es válido', async () => {
    const r = await updateUserRole('u1', 'admin');
    expect(r.success).toBe(false);
    expect(mocks.rpc).not.toHaveBeenCalled();
    expect(Object.values(USER_ROLES)).not.toContain('admin');
  });

  it('propaga el error de la base (p. ej. «solo un dev puede asignar management»)', async () => {
    mocks.rpc.mockResolvedValue({ data: null, error: { message: 'Solo un dev puede asignar management o cambiar su sub_role' } });
    const r = await updateUserRole('u1', 'management', 'quality');
    expect(r.success).toBe(false);
    expect(r.error.message).toMatch(/Solo un dev/);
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

describe('hasRole con management', () => {
  it('management está entre technician y dev', () => {
    expect(hasRole('management', 'technician')).toBe(true);
    expect(hasRole('management', 'dev')).toBe(false);
    expect(hasRole('dev', 'management')).toBe(true);
    expect(hasRole('technician', 'management')).toBe(false);
  });
});
