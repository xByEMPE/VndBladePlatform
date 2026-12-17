import React from 'react';
import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { render, screen, act, within } from '@testing-library/react';
import i18n from '@/i18n/i18n';
import ProfilePage from './ProfilePage';

const MASTER = 'enrique.hernandez@bo.vindgroup.com.mx';

const mocks = vi.hoisted(() => ({
  user: { id: 'u1', email: 'x@x.com' },
  roleKey: 'client', // rol fino de la cuenta (contexto de permisos)
  fullName: 'Ada Lovelace',
  selects: {},
  updateUser: vi.fn().mockResolvedValue({ error: null }),
  update: vi.fn(),
}));

vi.mock('@/lib/supabase', () => ({
  supabase: {
    auth: {
      getUser: () => Promise.resolve({ data: { user: mocks.user }, error: null }),
      updateUser: (...a) => mocks.updateUser(...a),
    },
    // fetchPerson: el personal sale de staff_members y el cliente de user_profiles (ninguna trae ya rol ni sub-rol).
    from: (table) => ({
      select: (cols) => {
        mocks.selects[table] = cols;
        return {
          eq: () => ({
            maybeSingle: () => {
              const isStaff = mocks.roleKey !== 'client';
              if (table === 'staff_members') {
                return Promise.resolve({ data: isStaff ? { user_id: mocks.user.id, full_name: mocks.fullName } : null, error: null });
              }
              return Promise.resolve({ data: isStaff ? null : { id: mocks.user.id, full_name: mocks.fullName }, error: null });
            },
          }),
        };
      },
      update: (values) => ({ eq: () => { mocks.update(values); return Promise.resolve({ error: null }); } }),
    }),
  },
}));
vi.mock('@/components/ui/use-toast', () => ({ toast: vi.fn() }));
vi.mock('react-helmet', () => ({ Helmet: () => null }));
vi.mock('@/contexts/PermissionsContext', () => ({
  useOptionalPermissions: () => ({ effectiveRoleKey: mocks.roleKey, realRoleKey: mocks.roleKey, isClient: mocks.roleKey === 'client' }),
}));

const setUser = (email, roleKey, extra = {}) => {
  mocks.user = { id: 'u1', email, ...extra };
  mocks.roleKey = roleKey;
  mocks.fullName = 'Ada Lovelace';
};
// La página muestra un spinner hasta cargar; el encabezado aparece cuando ya cargó el perfil
const renderPage = async () => {
  render(<ProfilePage />);
  await screen.findByRole('heading', { level: 1 });
};
const emailInput = () => document.getElementById('profile-email');
const nameInput = () => document.getElementById('profile-name');
// Ficha de solo lectura: <dl> con nombre, correo y "miembro desde"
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
    setUser(MASTER, 'ti_lead', { created_at: '2026-01-15T12:00:00Z' });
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

  it.each([['supervisor'], ['repairer'], ['ti_dev'], ['hse']])('%s: ficha limpia como el Master Dev (sin campos, leyendas ni botón de guardar); solo cambia su contraseña', async (roleKey) => {
    setUser('persona@x.com', roleKey, { created_at: '2026-01-15T12:00:00Z' });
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

  it.each([['client', 'cli@x.com'], ['supervisor', 'a@x.com'], ['repairer', 't@x.com'], ['ti_dev', 'd@x.com'], ['ti_lead', MASTER]])(
    '%s (%s): "Nivel de acceso" va sin candado y sin "· Solo lectura"',
    async (roleKey, email) => {
      setUser(email, roleKey);
      await renderPage();
      const level = screen.getByText('Nivel de acceso');
      expect(level.querySelector('svg')).toBeNull();
      expect(screen.queryByText(/Nivel de acceso · Solo lectura/)).toBeNull();
    },
  );

  it('ya no pide rol ni sub-rol a staff_members ni a user_profiles', async () => {
    mocks.selects = {};
    setUser('persona@x.com', 'supervisor');
    const { unmount } = render(<ProfilePage />);
    await screen.findByRole('heading', { level: 1 });
    expect(mocks.selects.staff_members).toBeTruthy();
    expect(mocks.selects.staff_members).not.toMatch(/\brole\b|sub_role/);
    unmount();
    setUser('cli@x.com', 'client');
    await renderPage();
    expect(mocks.selects.user_profiles).toBeTruthy();
    expect(mocks.selects.user_profiles).not.toMatch(/\brole\b|sub_role/);
  });
});

describe('ProfilePage: rol fino', () => {
  it('muestra el rol fino y su categoría (Gerencia · Recursos Humanos), sin sub-rol', async () => {
    setUser('rh@x.com', 'hr_admin');
    await renderPage();
    expect(screen.getByText('Recursos Humanos')).toBeInTheDocument();
    expect(screen.getByText('Gerencia')).toBeInTheDocument();
    expect(screen.queryByText('Sub-rol')).toBeNull();
  });

  it('un rol sin categoría (Técnico) muestra solo su rol', async () => {
    setUser('t@x.com', 'repairer');
    await renderPage();
    expect(screen.getByText('Técnico')).toBeInTheDocument();
    expect(screen.queryByText('Gerencia')).toBeNull();
    expect(screen.queryByText('Administrativo')).toBeNull();
  });

  it('sin rol: sin chip de rol, y el perfil carga igual', async () => {
    setUser('x@x.com', null);
    await renderPage();
    expect(within(ficha()).getByText('Ada Lovelace')).toBeInTheDocument();
    expect(screen.queryByText('Cliente')).toBeNull();
    expect(screen.queryByText('Sub-rol')).toBeNull();
  });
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

  it('el personal y el Master Dev ven la misma ficha limpia en inglés: sin "Save Changes" ni "Read only"', async () => {
    setUser('persona@x.com', 'hr_admin');
    const { unmount } = render(<ProfilePage />);
    await screen.findByRole('heading', { level: 1 });
    expect(screen.getByText('Access level')).toBeInTheDocument();
    expect(screen.getByText('Management')).toBeInTheDocument();
    expect(screen.getByText('Human Resources')).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Save Changes' })).toBeNull();
    expect(screen.queryByText('Read only')).toBeNull();
    unmount();

    setUser(MASTER, 'ti_lead');
    render(<ProfilePage />);
    await screen.findByRole('heading', { level: 1 });
    expect(screen.getByText('Access level')).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Save Changes' })).toBeNull();
    expect(screen.queryByText('Read only')).toBeNull();
  });

  it('el rol Desarrollador se llama Developer', async () => {
    setUser('dev@x.com', 'ti_dev');
    await renderPage();
    expect(screen.getByText('Developer')).toBeInTheDocument();
  });
});
