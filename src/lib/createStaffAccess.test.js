import { describe, it, expect, vi, beforeEach } from 'vitest';
import { createStaffAccess } from './createStaffAccess';

const mocks = vi.hoisted(() => ({ invoke: vi.fn() }));
vi.mock('@/lib/supabase', () => ({ supabase: { functions: { invoke: (...a) => mocks.invoke(...a) } } }));

const strong = (p) => p.length >= 8 && /[A-Z]/.test(p) && /[a-z]/.test(p) && /[^A-Za-z0-9]/.test(p);

beforeEach(() => mocks.invoke.mockReset().mockResolvedValue({ data: { user_id: 'u1' }, error: null }));

describe('createStaffAccess', () => {
  it('crea la cuenta con el rol fino y una contraseña temporal fuerte, y la devuelve una sola vez', async () => {
    const res = await createStaffAccess({ name: 'Ana Ruiz', email: ' Ana@Vindgroup.com ', roleKey: 'hse' });
    expect(res.ok).toBe(true);
    const [fn, { body }] = mocks.invoke.mock.calls[0];
    expect(fn).toBe('admin-create-staff-user');
    expect(body).toMatchObject({ full_name: 'Ana Ruiz', email: 'ana@vindgroup.com', role_key: 'hse' });
    expect(strong(body.password)).toBe(true);
    expect(res.access).toEqual({ name: 'Ana Ruiz', email: 'ana@vindgroup.com', password: body.password, roleKey: 'hse' });
  });

  it('devuelve el motivo que da la función cuando falla', async () => {
    mocks.invoke.mockResolvedValue({ data: null, error: { context: { json: async () => ({ error: 'Ese correo ya tiene cuenta' }) } } });
    expect(await createStaffAccess({ name: 'A', email: 'a@x.com', roleKey: 'hse' })).toEqual({ ok: false, message: 'Ese correo ya tiene cuenta' });
  });

  it('si el error no trae cuerpo, falla con mensaje vacío (la pantalla pone el suyo)', async () => {
    mocks.invoke.mockResolvedValue({ data: null, error: {} });
    expect(await createStaffAccess({ name: 'A', email: 'a@x.com', roleKey: 'hse' })).toEqual({ ok: false, message: '' });
  });

  it('cada llamada usa una contraseña distinta', async () => {
    await createStaffAccess({ name: 'A', email: 'a@x.com', roleKey: 'hse' });
    await createStaffAccess({ name: 'A', email: 'a@x.com', roleKey: 'hse' });
    expect(mocks.invoke.mock.calls[0][1].body.password).not.toBe(mocks.invoke.mock.calls[1][1].body.password);
  });
});
