import { describe, it, expect, vi, beforeEach } from 'vitest';
import { renderHook, act } from '@testing-library/react';
import { useRegistryMutations } from './useRegistryMutations';

const mocks = vi.hoisted(() => ({
  inserts: [], updates: [], invoke: vi.fn(), toast: vi.fn(), insertResult: { data: [{ id: 'c1' }], error: null },
}));
vi.mock('@/components/ui/use-toast', () => ({ toast: mocks.toast }));
vi.mock('@/i18n/tx', () => ({ tx: (s) => s }));
vi.mock('@/lib/supabase', () => ({
  supabase: {
    from: () => ({
      insert: (p) => ({ select: async () => { mocks.inserts.push(p); return mocks.insertResult; } }),
      update: (p) => ({ eq: () => ({ select: async () => { mocks.updates.push(p); return mocks.insertResult; } }) }),
    }),
    functions: { invoke: (...a) => mocks.invoke(...a) },
  },
}));

const registry = (access = true) => ({
  source: { table: 'collaborators' },
  form: {
    texts: { created: 'Colaborador creado', updated: 'Colaborador actualizado' },
    access,
    // como RH (rh_05): full_name lo genera la base; `describe` arma el nombre para el aviso y la cuenta
    describe: (p) => [p.first_name, p.last_name].filter(Boolean).join(' '),
    fields: [{ key: 'first_name', required: true }, { key: 'last_name' }, { key: 'work_email' }],
  },
});
const values = (over = {}) => ({ first_name: 'Ana', last_name: 'Ruiz', work_email: ' Ana.Ruiz@Vindgroup.com ', __access: { enabled: true, roleKey: 'hse', touched: true }, ...over });
const setup = (reg = registry(), onAccess = vi.fn()) => ({ onAccess, ...renderHook(() => useRegistryMutations(reg, vi.fn(), undefined, { onAccess })) });
const strong = (p) => p.length >= 8 && /[A-Z]/.test(p) && /[a-z]/.test(p) && /[^A-Za-z0-9]/.test(p);

beforeEach(() => {
  mocks.inserts.length = 0; mocks.updates.length = 0;
  mocks.invoke.mockReset().mockResolvedValue({ data: { user_id: 'u1' }, error: null });
  mocks.toast.mockReset();
  mocks.insertResult = { data: [{ id: 'c1' }], error: null };
});

describe('alta de colaborador con acceso', () => {
  it('guarda al colaborador y crea la cuenta con rol fino y contraseña temporal fuerte; la entrega una sola vez', async () => {
    const { result, onAccess } = setup();
    let ok;
    await act(async () => { ok = await result.current.create(values()); });
    expect(ok).toBe(true);
    expect(mocks.inserts).toHaveLength(1);
    expect(mocks.inserts[0]).not.toHaveProperty('__access'); // el acceso nunca viaja a la tabla
    expect(mocks.inserts[0]).not.toHaveProperty('full_name'); // columna generada: escribirla da error
    expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ title: 'Colaborador creado', description: 'Ana Ruiz' }));
    const [fn, { body }] = mocks.invoke.mock.calls[0];
    expect(fn).toBe('admin-create-staff-user');
    expect(body).toMatchObject({ full_name: 'Ana Ruiz', email: 'ana.ruiz@vindgroup.com', role_key: 'hse' });
    expect(strong(body.password)).toBe(true);
    expect(onAccess).toHaveBeenCalledWith({ name: 'Ana Ruiz', email: 'ana.ruiz@vindgroup.com', password: body.password, roleKey: 'hse' });
  });

  it('cada alta usa una contraseña distinta', async () => {
    const { result } = setup();
    await act(async () => { await result.current.create(values()); await result.current.create(values()); });
    const [a, b] = mocks.invoke.mock.calls.map((c) => c[1].body.password);
    expect(a).not.toBe(b);
  });

  it('sin la casilla no crea cuenta', async () => {
    const { result, onAccess } = setup();
    await act(async () => { await result.current.create(values({ __access: { enabled: false, roleKey: 'hse' } })); });
    expect(mocks.inserts).toHaveLength(1);
    expect(mocks.invoke).not.toHaveBeenCalled();
    expect(onAccess).not.toHaveBeenCalled();
  });

  it('con la casilla pero sin correo válido o sin rol NO guarda nada y avisa', async () => {
    const { result } = setup();
    for (const bad of [values({ work_email: '' }), values({ work_email: 'no-es-correo' }), values({ __access: { enabled: true, roleKey: '' } })]) {
      let ok;
      await act(async () => { ok = await result.current.create(bad); });
      expect(ok).toBe(false);
    }
    expect(mocks.inserts).toHaveLength(0);
    expect(mocks.invoke).not.toHaveBeenCalled();
    expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ variant: 'destructive' }));
  });

  it('si la cuenta falla, el colaborador YA quedó guardado: avisa con el motivo y devuelve true', async () => {
    mocks.invoke.mockResolvedValue({ data: null, error: { context: { json: async () => ({ error: 'Ese correo ya tiene cuenta' }) } } });
    const { result, onAccess } = setup();
    let ok;
    await act(async () => { ok = await result.current.create(values()); });
    expect(ok).toBe(true);
    expect(mocks.inserts).toHaveLength(1);
    expect(onAccess).not.toHaveBeenCalled();
    expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({
      title: 'Colaborador guardado, pero sin acceso', description: 'Ese correo ya tiene cuenta', variant: 'destructive',
    }));
  });

  it('si el colaborador no se guarda (RLS), no se intenta crear la cuenta', async () => {
    mocks.insertResult = { data: [], error: null };
    const { result } = setup();
    let ok;
    await act(async () => { ok = await result.current.create(values()); });
    expect(ok).toBe(false);
    expect(mocks.invoke).not.toHaveBeenCalled();
  });

  it('la edición nunca crea cuentas, ni con __access', async () => {
    const { result } = setup();
    await act(async () => { await result.current.update('c1', values()); });
    expect(mocks.updates).toHaveLength(1);
    expect(mocks.invoke).not.toHaveBeenCalled();
  });

  it('un registro sin `access` en su formulario ignora __access', async () => {
    const { result } = setup(registry(false));
    await act(async () => { await result.current.create(values()); });
    expect(mocks.invoke).not.toHaveBeenCalled();
  });
});
