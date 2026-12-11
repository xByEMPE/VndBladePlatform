import React from 'react';
import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { render, screen, act, within } from '@testing-library/react';
import i18n from '@/i18n/i18n';
import ProfilePage from './ProfilePage';

const MASTER = 'enrique.hernandez@bo.vindgroup.com.mx';

const mocks = vi.hoisted(() => ({
  user: { id: 'u1', email: 'x@x.com' },
  role: 'client',
  fullName: 'Ada Lovelace',
  subRole: null,
  subRoleError: null,
  updateUser: vi.fn().mockResolvedValue({ error: null }),
  update: vi.fn(),
}));

vi.mock('@/lib/supabase', () => ({
  supabase: {
    auth: {
      getUser: () => Promise.resolve({ data: { user: mocks.user }, error: null }),
      updateUser: (...a) => mocks.updateUser(...a),
    },
    // fetchPerson: el personal sale de staff_members (con sub_role en la fila) y el cliente de user_profiles.
    from: (table) => ({
      select: () => ({
        eq: () => ({
          maybeSingle: () => {
            const isStaff = mocks.role !== 'client';
            if (table === 'staff_members') {
              return Promise.resolve({
                data: isStaff
                  ? {
                      user_id: mocks.user.id,
                      full_name: mocks.fullName,
                      role: mocks.role,
                      sub_role: mocks.subRoleError ? null : mocks.subRole,
                    }
                  : null,
                error: null,
              });
            }
            return Promise.resolve({
              data: isStaff ? null : { id: mocks.user.id, full_name: mocks.fullName, role: mocks.role, sub_role: null },
              error: null,
            });
          },
        }),
      }),
      update: (values) => ({ eq: () => { mocks.update(values); return Promise.resolve({ error: null }); } }),
    }),
  },
}));
vi.mock('@/components/ui/use-toast', () => ({ toast: vi.fn() }));
vi.mock('react-helmet', () => ({ Helmet: () => null }));
vi.mock('@/contexts/PermissionsContext', () => ({ useOptionalPermissions: () => null }));

const setUser = (email, role, extra = {}) => {
  mocks.user = { id: 'u1', email, ...extra };
  mocks.role = role;
  mocks.fullName = 'Ada Lovelace';
  mocks.subRole = null;
  mocks.subRoleError = null;
};
// La página muestra un spinner hasta cargar; el encabezado aparece cuando ya conoce el rol
const renderPage = async () => {
  render(<ProfilePage />);
  await screen.findByRole('heading', { level: 1 });
};
const emailInput = () => document.getElementById('profile-email');
const nameInput = () => document.getElementById('profile-name');
// Ficha de solo lectura (client y Master Dev): <dl> con nombre, correo y "miembro desde"
const ficha = () => screen.queryByText(/Nombre del usuario|User name/)?.closest('dl') ?? null;

describe('ProfilePage: reglas de edición según el rol', () => {
  beforeEach(() => {
    mocks.updateUser.mockClear();
    mocks.update.mockClear();
  });

  it('client: ficha de solo lectura (con leyendas y nota de TI), sin campos ni botón de guardar; solo cambia su contraseña', async () => {
    setUser('cli@x.com', 'client', { created_at: '2026-01-15T12:00:00Z' });
    await renderPage();
    expect(nameInput()).toBeNull();
    expect(emailInput()).toBeNull(); // ya no son campos apagados
    const card = within(ficha());
    expect(card.getByText('Ada Lovelace')).toBeInTheDocument();
    expect(card.getByText('cli@x.com')).toBeInTheDocument();
    expect(card.getByText('Miembro desde')).toBeInTheDocument();
    expect(card.getByText(/enero de 2026/)).toBeInTheDocument();
    expect(screen.getAllByText('Solo lectura')).toHaveLength(2); // nombre y correo
    expect(screen.getByText('Para cambiar tu correo, solicítalo al equipo de TI.')).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Guardar Cambios' })).toBeNull();
    // la contraseña sí se puede cambiar
    expect(screen.getByRole('button', { name: 'Actualizar Contraseña' })).toBeInTheDocument();
    expect(mocks.update).not.toHaveBeenCalled();
    expect(mocks.updateUser).not.toHaveBeenCalled();
  });

  it('client sin nombre: dice "Sin nombre registrado" en lugar del texto de ejemplo de un campo', async () => {
    setUser('cli@x.com', 'client');
    mocks.fullName = '';
    await renderPage();
    expect(within(ficha()).getByText('Sin nombre registrado')).toBeInTheDocument();
    expect(screen.queryByText('Ej. Ing. Carlos Mendoza')).toBeNull();
    expect(screen.queryByPlaceholderText('Ej. Ing. Carlos Mendoza')).toBeNull();
  });

  it('Master Dev: ficha limpia, SIN leyendas, nota ni botón de guardar; solo cambia su contraseña', async () => {
    setUser(MASTER, 'dev', { created_at: '2026-01-15T12:00:00Z' });
    await renderPage();
    expect(nameInput()).toBeNull();
    expect(emailInput()).toBeNull();
    const card = within(ficha());
    expect(card.getByText('Ada Lovelace')).toBeInTheDocument();
    expect(card.getByText(MASTER)).toBeInTheDocument();
    expect(card.getByText('Miembro desde')).toBeInTheDocument();
    // perfil limpio: ni "Solo lectura", ni el aviso de TI
    expect(screen.queryByText('Solo lectura')).toBeNull();
    expect(screen.queryByText('Para cambiar tu correo, solicítalo al equipo de TI.')).toBeNull();
    expect(screen.queryByRole('button', { name: 'Guardar Cambios' })).toBeNull();
    expect(screen.getByRole('button', { name: 'Actualizar Contraseña' })).toBeInTheDocument();
  });

  it('sin fecha de alta no se muestra la fila "Miembro desde"', async () => {
    setUser('cli@x.com', 'client'); // sin created_at
    await renderPage();
    expect(within(ficha()).queryByText('Miembro desde')).toBeNull();
  });

  it.each([['management'], ['technician'], ['dev']])('%s: ficha limpia como el Master Dev (sin campos, leyendas ni botón de guardar); solo cambia su contraseña', async (role) => {
    setUser('persona@x.com', role, { created_at: '2026-01-15T12:00:00Z' });
    await renderPage();
    expect(nameInput()).toBeNull();
    expect(emailInput()).toBeNull();
    const card = within(ficha());
    expect(card.getByText('Ada Lovelace')).toBeInTheDocument();
    expect(card.getByText('persona@x.com')).toBeInTheDocument();
    expect(card.getByText('Miembro desde')).toBeInTheDocument();
    expect(screen.queryByText('Solo lectura')).toBeNull();
    expect(screen.queryByText('Para cambiar tu correo, solicítalo al equipo de TI.')).toBeNull();
    expect(screen.queryByRole('button', { name: 'Guardar Cambios' })).toBeNull();
    expect(screen.getByRole('button', { name: 'Actualizar Contraseña' })).toBeInTheDocument();
    // nunca escribe datos personales ni pide cambio de correo
    expect(mocks.update).not.toHaveBeenCalled();
    expect(mocks.updateUser).not.toHaveBeenCalled();
  });

  it.each([['client', 'cli@x.com'], ['management', 'a@x.com'], ['technician', 't@x.com'], ['dev', 'd@x.com'], ['dev', MASTER]])(
    '%s (%s): "Nivel de acceso" va sin candado y sin "· Solo lectura"',
    async (role, email) => {
      setUser(email, role);
      await renderPage();
      const level = screen.getByText('Nivel de acceso');
      expect(level.querySelector('svg')).toBeNull();
      expect(screen.queryByText(/Nivel de acceso · Solo lectura/)).toBeNull();
    },
  );

});

describe('ProfilePage: inglés', () => {
  beforeEach(async () => {
    await act(async () => { await i18n.changeLanguage('en'); });
  });
  afterEach(async () => {
    await act(async () => { await i18n.changeLanguage('es'); });
  });

  it('muestra los textos en inglés (títulos, ficha, leyendas y rol)', async () => {
    setUser('cli@x.com', 'client', { created_at: '2026-01-15T12:00:00Z' });
    await renderPage();
    expect(screen.getByRole('heading', { level: 1, name: 'User Profile' })).toBeInTheDocument();
    expect(screen.getByText('Personal Details')).toBeInTheDocument();
    expect(screen.getByText('Security and Password')).toBeInTheDocument();
    const card = within(ficha());
    expect(card.getByText('Member since')).toBeInTheDocument();
    expect(card.getByText(/January 15, 2026/)).toBeInTheDocument(); // fecha en inglés
    expect(screen.getAllByText('Read only')).toHaveLength(2);
    expect(screen.getByText('To change your email, ask the IT team.')).toBeInTheDocument();
    expect(screen.getByText('Client')).toBeInTheDocument();
    expect(screen.getByText('Access level')).toBeInTheDocument();
    expect(screen.queryByText(/Access level · Read only/)).toBeNull();
  });

  it('client sin nombre: "No name on record"', async () => {
    setUser('cli@x.com', 'client');
    mocks.fullName = '';
    await renderPage();
    expect(within(ficha()).getByText('No name on record')).toBeInTheDocument();
  });

  it('admin y Master Dev ven la misma ficha limpia en inglés: sin "Save Changes" ni "Read only"', async () => {
    setUser('persona@x.com', 'management');
    const { unmount } = render(<ProfilePage />);
    await screen.findByRole('heading', { level: 1 });
    expect(screen.getByText('Access level')).toBeInTheDocument();
    expect(screen.getByText('Management')).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Save Changes' })).toBeNull();
    expect(screen.queryByText('Read only')).toBeNull();
    unmount();

    setUser(MASTER, 'dev');
    render(<ProfilePage />);
    await screen.findByRole('heading', { level: 1 });
    expect(screen.getByText('Access level')).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Save Changes' })).toBeNull();
    expect(screen.queryByText('Read only')).toBeNull();
  });

  it('el rol Desarrollador se llama Developer', async () => {
    setUser('dev@x.com', 'dev');
    await renderPage();
    expect(screen.getByText('Developer')).toBeInTheDocument();
  });

  it('management con sub-rol: Sub-role y Administrative', async () => {
    setUser('gte@x.com', 'management');
    mocks.subRole = 'administrative';
    await renderPage();
    expect(within(ficha()).getByText('Sub-role')).toBeInTheDocument();
    expect(screen.getAllByText('Administrative')).toHaveLength(2); // chip + fila
  });
});

describe('ProfilePage: sub-rol de gerencia', () => {
  it('management con sub-rol: lo muestra como chip junto al rol y como fila de solo lectura', async () => {
    setUser('gte@x.com', 'management');
    mocks.subRole = 'hr';
    await renderPage();
    expect(screen.getByText('Gerencia')).toBeInTheDocument();
    // chip en el resumen + fila «Sub-rol» en la ficha
    expect(screen.getAllByText('RH')).toHaveLength(2);
    expect(within(ficha()).getByText('Sub-rol')).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Guardar Cambios' })).toBeNull();
  });

  it.each([['administrative', 'Administrativo'], ['quality', 'Calidad']])('sub-rol %s se muestra como «%s»', async (sub, etiqueta) => {
    setUser('gte@x.com', 'management');
    mocks.subRole = sub;
    await renderPage();
    expect(screen.getAllByText(etiqueta)).toHaveLength(2);
  });

  it.each(['client', 'technician', 'dev'])('%s: sin chip ni fila de sub-rol', async (role) => {
    setUser('x@x.com', role);
    mocks.subRole = 'hr'; // aunque la base devolviera algo, a estos roles no se les consulta ni se les muestra
    await renderPage();
    expect(screen.queryByText('Sub-rol')).toBeNull();
    expect(screen.queryByText('RH')).toBeNull();
  });

  it('si la fila del personal no trae sub-rol, el perfil carga igual y sin fila', async () => {
    setUser('gte@x.com', 'management');
    mocks.subRoleError = true; // staff_members devuelve sub_role null
    await renderPage();
    expect(screen.getByText('Gerencia')).toBeInTheDocument();
    expect(screen.queryByText('Sub-rol')).toBeNull();
    expect(within(ficha()).getByText('Ada Lovelace')).toBeInTheDocument();
  });
});
