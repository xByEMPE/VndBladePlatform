import fs from 'node:fs';
import path from 'node:path';
import React from 'react';
import { describe, it, expect, vi } from 'vitest';
import { render, screen, within, fireEvent, waitFor, act, cleanup } from '@testing-library/react';
import AdminPage from './AdminPage';
import { BTN_SUCCESS, BTN_DANGER } from '@/lib/classes';

const mocks = vi.hoisted(() => {
  const rows = {
    user_profiles: [
      { id: 'u1', email: 'ada@x.com', full_name: 'Ada', role: 'management', is_active: true, created_at: '2026-05-01T00:00:00Z' },
      { id: 'u2', email: 'tec@x.com', role: 'technician', is_active: true, created_at: '2026-05-02T00:00:00Z' },
      { id: 'u3', email: 'cli@x.com', role: 'client', is_active: false, created_at: '2026-05-03T00:00:00Z' },
    ],
    projects: [
      { id: 'p1', name: 'OAXACA 1', wind_farm: 'OAXACA I', client: 'EAOSA', status: 'Completado', turbine_count: 5, created_at: '2026-04-01T00:00:00Z' },
      { id: 'p2', name: 'SEDENA', wind_farm: 'SEDENA', client: 'SEDENA', status: 'En progreso', turbine_count: 3, created_at: '2026-04-02T00:00:00Z' },
      { id: 'p3', name: 'NUEVO', wind_farm: 'N', client: 'C', status: 'Planeación', turbine_count: 0, created_at: '2026-04-03T00:00:00Z' },
    ],
  };
  return {
    rows,
    rpc: vi.fn().mockResolvedValue({ data: null, error: null }),
    update: vi.fn().mockResolvedValue({ error: null }),
    currentEmail: 'enrique.hernandez@bo.vindgroup.com.mx',
    invoke: vi.fn().mockResolvedValue({ data: { ok: true }, error: null }),
    insert: vi.fn().mockResolvedValue({ error: null }),
  };
});

vi.mock('@/lib/supabase', () => ({
  supabase: {
    from: (table) => ({
      // fetchAllPeople une staff_members + user_profiles; aquí todas las filas viven en user_profiles.
      select: () => {
        const res = Promise.resolve({ data: mocks.rows[table] ?? [], error: null });
        return { then: res.then.bind(res), order: () => res };
      },
      update: (values) => ({ eq: (col, val) => mocks.update(table, values, col, val) }),
      insert: (values) => mocks.insert(table, values),
    }),
    rpc: mocks.rpc,
    functions: { invoke: (...a) => mocks.invoke(...a) },
    auth: { getUser: () => Promise.resolve({ data: { user: { id: 'u1', email: mocks.currentEmail } } }) },
  },
}));
vi.mock('@/components/ui/use-toast', () => ({ toast: vi.fn() }));
vi.mock('@/data/repositories/collaboratorRolesRepository', () => ({ getCollaboratorRolesRepository: () => ({ listMappedCollaborators: async () => [] }) }));
vi.mock('@/i18n/tx', () => ({ tx: (s) => s, dateLocale: () => 'es' }));
vi.mock('react-i18next', () => ({
  useTranslation: () => ({ t: (k, d) => (typeof d === 'string' ? d : k) }),
}));

const read = (rel) => fs.readFileSync(path.resolve(__dirname, rel), 'utf8');
const renderPage = async () => {
  const utils = render(<AdminPage />);
  await screen.findByText('ada@x.com'); // espera a que cargue
  return utils;
};
const rowOf = (email) => screen.getByText(email).closest('tr');

describe('AdminPage: cabecera y estadísticas', () => {
  it('PageHeader: icono en línea con sobretítulo celeste y título blanco sobrio (no el amarillo 4xl)', async () => {
    await renderPage();
    const h1 = screen.getByRole('heading', { level: 1, name: 'Gestión de Usuarios' });
    expect(h1).toHaveClass('text-ink');
    expect(h1.className).not.toMatch(/yellow|text-4xl/);
    const overline = screen.getByText('Gestión de activos eólicos');
    expect(overline).toHaveClass('text-info', 'flex', 'items-center');
    expect(overline.querySelector('svg')).not.toBeNull();
  });

  it('no hay badge de rol en la cabecera', async () => {
    await renderPage();
    const h1 = screen.getByRole('heading', { level: 1 });
    // Un badge sería un texto suelto con el nombre del rol (el subtítulo sí puede mencionar «clientes»).
    expect(within(h1.parentElement).queryByText(/^\s*(administrador|gerencia|técnico|cliente)\s*$/i)).toBeNull();
  });

  it('5 KPIs: total de usuarios y un contador por cada rol, calculados por la lógica', async () => {
    await renderPage();
    const card = (label) => screen.getByText(label).closest('div[class*="p-5"]');
    expect(card('admin.stats.totalUsers')).toHaveTextContent('3');
    expect(card('admin.stats.developers')).toHaveTextContent('0');
    expect(card('admin.stats.management')).toHaveTextContent('1');
    expect(card('admin.stats.technicians')).toHaveTextContent('1');
    expect(card('admin.stats.clients')).toHaveTextContent('1');
    expect(screen.queryByText('admin.stats.totalProjects')).toBeNull();
    expect(screen.queryByText('admin.stats.activeUsers')).toBeNull();
  });
});

describe('AdminPage: iconos de las tarjetas con su color original', () => {
  it('Total Usuarios sigue en azul', async () => {
    await renderPage();
    const iconOf = (label) => screen.getByText(label).closest('div[class*="p-5"]').querySelector('[aria-hidden="true"]');
    expect(iconOf('admin.stats.totalUsers')).toHaveClass('text-blue-400');
  });

  it('los contadores de rol usan los mismos colores que sus chips (gerencia oro, técnico celeste, cliente verde)', async () => {
    await renderPage();
    const iconOf = (label) => screen.getByText(label).closest('div[class*="p-5"]').querySelector('[aria-hidden="true"]');
    expect(iconOf('admin.stats.management')).toHaveClass('text-brand');
    expect(iconOf('admin.stats.technicians')).toHaveClass('text-info');
    expect(iconOf('admin.stats.clients')).toHaveClass('text-status-done');
  });
});

describe('AdminPage: tabla de usuarios', () => {
  it('una sola columna de rol: el selector se tiñe con el color del rol (admin oro, técnico celeste); el cliente es chip verde de solo lectura', async () => {
    await renderPage();
    const roleSelect = (email) => within(rowOf(email)).getByRole('combobox');
    expect(roleSelect('ada@x.com')).toHaveClass('text-brand', 'bg-brand/10');
    expect(roleSelect('tec@x.com')).toHaveClass('text-info', 'bg-info/10');
    // Clientes (user_profiles): su rol no se cambia aquí
    expect(within(rowOf('cli@x.com')).queryByRole('combobox')).toBeNull();
    expect(within(rowOf('cli@x.com')).getByText('roles.client')).toHaveClass('text-status-done');
    // ya no hay un segundo selector en la columna de acciones
    expect(within(rowOf('ada@x.com')).getAllByRole('combobox')).toHaveLength(1);
  });

  it('la columna de estado ya no se muestra en la tabla de usuarios', async () => {
    await renderPage();
    expect(screen.queryByText('admin.userManagement.table.status')).not.toBeInTheDocument();
    expect(screen.queryByText('admin.userManagement.status.active')).not.toBeInTheDocument();
    expect(screen.queryByText('admin.userManagement.status.inactive')).not.toBeInTheDocument();
  });

  it('cambiar un rol NO desmonta la tabla (sin spinner a pantalla completa) y la fila se actualiza al momento', async () => {
    mocks.rpc.mockClear();
    let resolveRpc;
    mocks.rpc.mockImplementationOnce(() => new Promise((r) => { resolveRpc = r; }));
    await renderPage();
    const table = screen.getByRole('table');
    fireEvent.click(within(rowOf('tec@x.com')).getByRole('combobox'));
    fireEvent.click(within(screen.getByRole('listbox')).getByRole('option', { name: /roles\.dev/ }));
    const tec = mocks.rows.user_profiles.find((u) => u.id === 'u2');
    try {
      tec.role = 'dev'; // lo que devolverá la base en la recarga silenciosa
      await act(async () => { resolveRpc({ data: true, error: null }); });
      expect(within(rowOf('tec@x.com')).getByRole('combobox')).toHaveTextContent('roles.dev');
      expect(screen.queryByText('admin.loading')).toBeNull();
      expect(screen.getByRole('table')).toBe(table); // misma tabla: no se volvió a montar
    } finally {
      tec.role = 'technician';
    }
  });

  it('si la base rechaza el cambio de rol, la fila conserva su rol y se avisa sin romper la página', async () => {
    const { toast } = await import('@/components/ui/use-toast');
    toast.mockClear();
    mocks.rpc.mockResolvedValueOnce({ data: null, error: { message: 'No puedes cambiar tu propio rol' } });
    await renderPage();
    fireEvent.click(within(rowOf('tec@x.com')).getByRole('combobox'));
    fireEvent.click(within(screen.getByRole('listbox')).getByRole('option', { name: /roles\.dev/ }));
    await waitFor(() => expect(toast).toHaveBeenCalledWith(expect.objectContaining({ variant: 'destructive', description: 'No puedes cambiar tu propio rol' })));
    expect(within(rowOf('tec@x.com')).getByRole('combobox')).toHaveTextContent('roles.technician');
  });

  it('no existe ningún botón de activar/desactivar usuarios y nunca se escribe is_active', async () => {
    mocks.update.mockClear();
    await renderPage();
    expect(screen.queryByRole('button', { name: /activ|deactivat|desactiv/i })).toBeNull();
    expect(screen.queryByText(/admin\.userManagement\.actions\.(de)?activate/)).toBeNull();
    expect(mocks.update.mock.calls.some(([, values]) => values && 'is_active' in values)).toBe(false);
  });


  it('el selector de rol es un menú accesible con foco del color del rol; elegir una opción llama al RPC (lógica intacta)', async () => {
    await renderPage();
    const trigger = within(rowOf('tec@x.com')).getByRole('combobox');
    expect(trigger).toHaveAccessibleName('admin.userManagement.table.role: tec@x.com');
    // el foco toma el color del rol (técnico = celeste), no el dorado fijo
    expect(trigger).toHaveClass('focus:border-info/60', 'focus:ring-info/30');
    expect(trigger.className).not.toMatch(/focus:border-brand/);
    expect(trigger).toHaveAttribute('aria-expanded', 'false');

    fireEvent.click(trigger);
    expect(trigger).toHaveAttribute('aria-expanded', 'true');
    fireEvent.click(within(screen.getByRole('listbox')).getByRole('option', { name: /roles\.dev/ }));
    await waitFor(() => expect(mocks.rpc).toHaveBeenCalledWith('update_user_role', { target_user_id: 'u2', new_role: 'dev', new_sub_role: null }));
    expect(screen.queryByRole('listbox')).toBeNull(); // se cierra al elegir
  });

  it('el menú de rol se cierra con Escape y al hacer clic fuera', async () => {
    await renderPage();
    const trigger = within(rowOf('tec@x.com')).getByRole('combobox');

    fireEvent.click(trigger);
    expect(screen.getByRole('listbox')).toBeInTheDocument();
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(screen.queryByRole('listbox')).toBeNull();

    fireEvent.click(trigger);
    expect(screen.getByRole('listbox')).toBeInTheDocument();
    fireEvent.mouseDown(document.body);
    expect(screen.queryByRole('listbox')).toBeNull();
  });

  it('Master Dev ve la opción "Desarrollador"; cualquier otro usuario no', async () => {
    // Master (por defecto en el mock)
    const master = await renderPage();
    fireEvent.click(within(rowOf('tec@x.com')).getByRole('combobox'));
    expect(within(screen.getByRole('listbox')).getByRole('option', { name: /roles\.dev/ })).toBeInTheDocument();
    master.unmount();

    // Otro dev: no existe la opción
    mocks.currentEmail = 'otro@x.com';
    mocks.rows.user_profiles[0].role = 'dev'; // la fila actual (u1) es un dev
    try {
      await renderPage();
      fireEvent.click(within(rowOf('tec@x.com')).getByRole('combobox'));
      expect(screen.getByRole('listbox')).toBeInTheDocument();
      expect(within(screen.getByRole('listbox')).queryByRole('option', { name: /roles\.dev/ })).toBeNull();
    } finally {
      mocks.rows.user_profiles[0].role = 'management';
      mocks.currentEmail = 'enrique.hernandez@bo.vindgroup.com.mx';
    }
  });

  it('la búsqueda filtra y el estado vacío usa EmptyState', async () => {
    await renderPage();
    fireEvent.change(screen.getByRole('searchbox'), { target: { value: 'zzzz' } });
    expect(await screen.findByText('admin.userManagement.noUsersFound')).toBeInTheDocument();
    expect(screen.queryByText('ada@x.com')).toBeNull();
  });

  it('el filtro por rol es un menú propio, incluye "Desarrollador" y filtra la tabla', async () => {
    await renderPage();
    const trigger = screen.getByLabelText('admin.userManagement.filterByRole');
    expect(trigger.tagName).toBe('BUTTON'); // ya no es un <select> nativo
    fireEvent.click(trigger);
    const list = within(screen.getByRole('listbox'));
    expect(list.getByRole('option', { name: /roles\.dev/ })).toBeInTheDocument();
    fireEvent.click(list.getByRole('option', { name: /roles\.client/ }));
    expect(screen.queryByRole('listbox')).toBeNull();
    expect(screen.queryByText('ada@x.com')).toBeNull();
    expect(screen.getByText('cli@x.com')).toBeInTheDocument();
  });
});

describe('AdminPage: tabla de usuarios', () => {
  it('Configuración ya no muestra el resumen de proyectos', async () => {
    await renderPage();
    expect(screen.queryByText('Completado')).toBeNull();
    expect(screen.queryByText('admin.projectSummary.title')).toBeNull();
  });

  it('fila bloqueada (no eres Master Dev y es tu propia fila): chip RoleChip en solo lectura, sin selector', async () => {
    mocks.currentEmail = 'otro@x.com';
    try {
      await renderPage();
      const row = rowOf('ada@x.com');
      expect(within(row).queryByRole('combobox')).toBeNull();
      const chip = row.querySelector('[data-role="management"]');
      expect(chip).not.toBeNull();
      expect(chip).toHaveClass('rounded-full', 'border');
    } finally {
      mocks.currentEmail = 'enrique.hernandez@bo.vindgroup.com.mx';
    }
  });
});

describe('AdminPage: cambio de correo asistido por dev', () => {
  const MASTER_ROW = { id: 'u-master', email: 'enrique.hernandez@bo.vindgroup.com.mx', full_name: 'Enrique', role: 'dev', is_active: true, created_at: '2026-05-04T00:00:00Z' };
  const changeBtn = (email) => within(rowOf(email)).getByRole('button', { name: 'Cambiar correo' });

  const hasChangeBtn = (email) => within(rowOf(email)).queryByRole('button', { name: 'Cambiar correo' }) !== null;

  it('"Cambiar correo" aparece SOLO en las filas client (abre el diálogo con su correo)', async () => {
    mocks.rows.user_profiles.push(MASTER_ROW);
    try {
      await renderPage();
      // client: sí
      const btn = changeBtn('cli@x.com');
      expect(btn).toBeEnabled();
      expect(btn).toHaveClass('text-info', 'bg-info/10'); // receta BTN_INFO (azul)
      // admin (ada, la cuenta actual), technician y dev (Master): no hay botón
      expect(hasChangeBtn('ada@x.com')).toBe(false);
      expect(hasChangeBtn('tec@x.com')).toBe(false);
      expect(hasChangeBtn(MASTER_ROW.email)).toBe(false);
      expect(screen.getAllByRole('button', { name: 'Cambiar correo' })).toHaveLength(1);

      fireEvent.click(btn);
      const dialog = await screen.findByRole('dialog', { name: 'Cambiar correo de usuario' });
      expect(within(dialog).getByLabelText('Correo actual')).toHaveValue('cli@x.com');
    } finally {
      mocks.rows.user_profiles.pop();
    }
  });

  it('un usuario que pasa a ser client recibe el botón (depende del rol, no de la fila)', async () => {
    const original = mocks.rows.user_profiles[1].role; // tec@x.com
    mocks.rows.user_profiles[1].role = 'client';
    try {
      await renderPage();
      expect(hasChangeBtn('tec@x.com')).toBe(true);
    } finally {
      mocks.rows.user_profiles[1].role = original;
    }
  });

  it('al terminar el cambio se recarga la tabla y se cierra el diálogo', async () => {
    mocks.invoke.mockResolvedValue({ data: { ok: true, old_email: 'cli@x.com', new_email: 'cli.nuevo@x.com', projects_with_old_email: 0 }, error: null });
    await renderPage();
    fireEvent.click(changeBtn('cli@x.com'));
    const dialog = await screen.findByRole('dialog');
    fireEvent.change(within(dialog).getByLabelText('Correo nuevo'), { target: { value: 'cli.nuevo@x.com' } });
    fireEvent.change(within(dialog).getByLabelText('Motivo'), { target: { value: 'cambio de correo corporativo' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Verificar' }));
    fireEvent.click(await within(dialog).findByRole('button', { name: 'Confirmar cambio' }));

    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(mocks.invoke).toHaveBeenLastCalledWith('admin-change-user-email', {
      body: { target_user_id: 'u3', new_email: 'cli.nuevo@x.com', reason: 'cambio de correo corporativo', dry_run: false },
    });
  });

  it('si la base rechaza el cambio (p. ej. la cuenta ya no es client) se muestra su mensaje en el diálogo', async () => {
    mocks.invoke.mockResolvedValue({
      data: null,
      error: { message: 'non-2xx', context: { json: async () => ({ error: 'Solo se puede cambiar el correo de cuentas client por esta via' }) } },
    });
    await renderPage();
    fireEvent.click(changeBtn('cli@x.com'));
    const dialog = await screen.findByRole('dialog');
    fireEvent.change(within(dialog).getByLabelText('Correo nuevo'), { target: { value: 'otro@x.com' } });
    fireEvent.change(within(dialog).getByLabelText('Motivo'), { target: { value: 'cambio de correo corporativo' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Verificar' }));
    expect(await within(dialog).findByRole('alert')).toHaveTextContent('Solo se puede cambiar el correo de cuentas client');
    expect(screen.queryByRole('button', { name: 'Confirmar cambio' })).toBeNull();
  });
});


describe('AdminPage: un admin (no dev) gestiona usuarios como un dev no Master, sin tocar cuentas dev', () => {
  const DEV_ROW = { id: 'u-dev9', email: 'dev9@x.com', full_name: 'Dev Nueve', role: 'dev', is_active: true, created_at: '2026-05-05T00:00:00Z' };

  it('cambia el rol del technician (sin ofrecer dev ni cliente) y cambia el correo de client', async () => {
    mocks.currentEmail = 'ada@x.com'; // fila u1 = admin, no es el Master
    mocks.update.mockClear();
    mocks.rpc.mockClear();
    try {
      await renderPage();
      expect(screen.getByRole('button', { name: 'Cambiar correo' })).toBeInTheDocument(); // solo la fila client
      expect(within(rowOf('cli@x.com')).queryByRole('combobox')).toBeNull(); // el rol del cliente no se cambia aquí
      fireEvent.click(within(rowOf('tec@x.com')).getByRole('combobox'));
      const listbox = screen.getByRole('listbox');
      expect(within(listbox).queryByRole('option', { name: /roles\.dev/ })).toBeNull();
      expect(within(listbox).queryByRole('option', { name: /roles\.client/ })).toBeNull();
      expect(within(listbox).getByRole('option', { name: /roles\.management/ })).toBeInTheDocument();

    } finally {
      mocks.currentEmail = 'enrique.hernandez@bo.vindgroup.com.mx';
    }
  });

  it('gerencia asigna «Gerencia» + sub-rol: el RPC recibe rol y sub-rol juntos', async () => {
    mocks.currentEmail = 'ada@x.com';
    mocks.rpc.mockClear();
    try {
      await renderPage();
      fireEvent.click(within(rowOf('tec@x.com')).getByRole('combobox'));
      fireEvent.click(within(screen.getByRole('listbox')).getByRole('option', { name: /roles\.management/ }));
      fireEvent.click(within(rowOf('tec@x.com')).getByRole('combobox', { name: /Sub-rol/ }));
      fireEvent.click(within(screen.getByRole('listbox')).getByRole('option', { name: /Calidad|Quality/ }));
      fireEvent.click(within(rowOf('tec@x.com')).getByRole('button', { name: 'Guardar' }));
      await waitFor(() =>
        expect(mocks.rpc).toHaveBeenCalledWith('update_user_role', { target_user_id: 'u2', new_role: 'management', new_sub_role: 'quality' }),
      );
    } finally {
      mocks.currentEmail = 'enrique.hernandez@bo.vindgroup.com.mx';
    }
  });

  it('las cuentas dev quedan bloqueadas (sin menú de rol) y no se escribe nada', async () => {
    mocks.currentEmail = 'ada@x.com';
    mocks.rows.user_profiles.push(DEV_ROW);
    mocks.update.mockClear();
    mocks.rpc.mockClear();
    try {
      await renderPage();
      const row = rowOf('dev9@x.com');
      expect(within(row).queryByRole('combobox')).toBeNull();
      await act(async () => {});
      expect(mocks.update).not.toHaveBeenCalled();
      expect(mocks.rpc).not.toHaveBeenCalled();
    } finally {
      mocks.rows.user_profiles.pop();
      mocks.currentEmail = 'enrique.hernandez@bo.vindgroup.com.mx';
    }
  });
});

describe('contratos', () => {
  it('BTN_SUCCESS es la receta de rojos y amarillos en verde salvia', () => {
    expect(BTN_SUCCESS).toContain('border-status-done/40');
    expect(BTN_SUCCESS).toContain('bg-status-done/10');
    expect(BTN_SUCCESS).toContain('hover:bg-status-done/25');
    expect(BTN_DANGER).toContain('hover:bg-error-border/40');
  });

  it('la lógica de datos de la página sigue intacta (RPC y tablas)', () => {
    const src = read('./AdminPage.jsx');
    expect(src).toContain('supabase.rpc("update_user_role"');
    // Personal (staff_members) y clientes (user_profiles) se cargan juntos con fetchAllPeople.
    expect(src).toContain('fetchAllPeople()');
  });
});

describe('AdminPage: eliminar usuario (doble confirmación)', () => {
  const deleteCalls = () => mocks.invoke.mock.calls.filter(([name]) => name === 'admin-delete-user');

  it('el Master Dev ve «Eliminar»; pide confirmar dos veces y el correo exacto antes de borrar', async () => {
    mocks.invoke.mockReset();
    mocks.invoke.mockResolvedValue({ data: { ok: true }, error: null });
    await renderPage(); // el usuario actual por defecto es el Master Dev
    fireEvent.click(within(rowOf('tec@x.com')).getByRole('button', { name: /Eliminar: tec@x.com/ }));

    // Paso 1: aviso
    let dialog = screen.getByRole('alertdialog');
    expect(within(dialog).getByText('Paso 1 de 2')).toBeInTheDocument();
    fireEvent.click(within(dialog).getByRole('button', { name: 'Sí, continuar' }));
    expect(deleteCalls()).toHaveLength(0);

    // Paso 2: escribir el correo
    dialog = screen.getByRole('alertdialog');
    const final = within(dialog).getByRole('button', { name: 'Eliminar definitivamente' });
    expect(final).toBeDisabled();
    fireEvent.change(within(dialog).getByLabelText('Correo de confirmación'), { target: { value: 'otro@x.com' } });
    expect(final).toBeDisabled();
    fireEvent.change(within(dialog).getByLabelText('Correo de confirmación'), { target: { value: ' TEC@x.com ' } });
    expect(final).toBeEnabled();
    fireEvent.click(final);

    await waitFor(() => expect(deleteCalls()).toHaveLength(1));
    expect(deleteCalls()[0][1]).toEqual({ body: { target_user_id: 'u2' } });
    await waitFor(() => expect(screen.queryByRole('alertdialog')).toBeNull());
  });

  it('Cancelar en el paso 1 no borra nada', async () => {
    mocks.invoke.mockClear();
    await renderPage();
    fireEvent.click(within(rowOf('tec@x.com')).getByRole('button', { name: /Eliminar: tec@x.com/ }));
    fireEvent.click(within(screen.getByRole('alertdialog')).getByRole('button', { name: 'Cancelar' }));
    expect(screen.queryByRole('alertdialog')).toBeNull();
    expect(deleteCalls()).toHaveLength(0);
  });

  it('gerencia que no es RH no ve el botón', async () => {
    const original = mocks.currentEmail;
    try {
      mocks.currentEmail = 'ada@x.com'; // u1 = gerencia sin sub-rol RH
      await renderPage();
      expect(screen.queryAllByRole('button', { name: /^Eliminar/ })).toHaveLength(0);
    } finally {
      mocks.currentEmail = original;
    }
  });

  it('gerencia RH sí lo ve', async () => {
    const original = mocks.currentEmail;
    const ada = mocks.rows.user_profiles[0];
    try {
      mocks.currentEmail = 'ada@x.com';
      ada.sub_role = 'hr';
      await renderPage();
      expect(within(rowOf('tec@x.com')).getByRole('button', { name: /Eliminar: tec@x.com/ })).toBeInTheDocument();
      expect(within(rowOf('ada@x.com')).queryByRole('button', { name: /Eliminar/ })).toBeNull(); // su propia fila
    } finally {
      mocks.currentEmail = original;
      delete ada.sub_role;
    }
  });
});

describe('AdminPage: «Registrar Usuario» (personal interno)', () => {
  const MASTER = 'enrique.hernandez@bo.vindgroup.com.mx';
  // «Registrar Usuario» es una tarjeta plegable: al abrirla aparece el formulario #register-staff-panel.
  const toggle = () => screen.getByRole('button', { name: /Registrar Usuario/ });
  const panel = () => document.getElementById('register-staff-panel');
  const openDialog = async () => {
    await renderPage();
    fireEvent.click(toggle());
    return panel();
  };
  const PASS = 'Inicial#2026'; // valor ficticio de prueba
  const fill = (dialog, { name, email, role, password = PASS, confirm = password }) => {
    fireEvent.change(within(dialog).getByLabelText('Nombre'), { target: { value: name } });
    fireEvent.change(within(dialog).getByLabelText('Correo'), { target: { value: email } });
    fireEvent.click(within(dialog).getByRole('combobox', { name: 'Rol' }));
    fireEvent.click(screen.getByRole('option', { name: role }));
    fireEvent.change(within(dialog).getByLabelText('Contraseña inicial'), { target: { value: password } });
    fireEvent.change(within(dialog).getByLabelText('Confirmar contraseña'), { target: { value: confirm } });
  };
  const createCalls = () => mocks.invoke.mock.calls.filter(([name]) => name === 'admin-create-staff-user');

  it('es una tarjeta plegable como «Nuevo Proyecto»: empieza cerrada y se abre/cierra con su cabecera', async () => {
    await renderPage();
    expect(toggle()).toHaveAttribute('aria-expanded', 'false');
    expect(panel()).toBeNull();
    fireEvent.click(toggle());
    expect(toggle()).toHaveAttribute('aria-expanded', 'true');
    expect(toggle()).toHaveAttribute('aria-controls', 'register-staff-panel');
    expect(panel()).not.toBeNull();
    fireEvent.click(toggle());
    expect(panel()).toBeNull();
  });

  it('crea la cuenta de una vez con admin-create-staff-user (nunca user_profiles ni invitaciones) y recarga la tabla', async () => {
    mocks.invoke.mockReset(); // descarta respuestas «Once» que dejaron otras pruebas
    mocks.invoke.mockResolvedValue({ data: { user_id: 'nuevo' }, error: null });
    mocks.insert.mockClear();
    const dialog = await openDialog();
    fill(dialog, { name: 'Ana Pérez', email: '  Ana@X.com ', role: 'Técnico' });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Registrar' }));
    await waitFor(() => expect(createCalls()).toHaveLength(1));
    expect(createCalls()[0][1]).toEqual({
      body: { full_name: 'Ana Pérez', email: 'ana@x.com', role: 'technician', sub_role: null, password: PASS },
    });
    expect(mocks.insert).not.toHaveBeenCalled();
    await waitFor(() => expect(panel()).toBeNull()); // al registrar, la tarjeta se limpia y se pliega
  });

  it('Gerencia exige sub-rol y lo envía junto con el rol', async () => {
    mocks.invoke.mockClear();
    const dialog = await openDialog();
    fill(dialog, { name: 'Luis', email: 'luis@x.com', role: 'Gerencia' });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Registrar' }));
    expect(within(dialog).getByRole('alert')).toHaveTextContent('Gerencia requiere un sub-rol.');
    expect(createCalls()).toHaveLength(0);
    fireEvent.click(within(dialog).getByRole('combobox', { name: 'Sub-rol' }));
    fireEvent.click(screen.getByRole('option', { name: 'RH' }));
    fireEvent.click(within(dialog).getByRole('button', { name: 'Registrar' }));
    await waitFor(() => expect(createCalls()).toHaveLength(1));
    expect(createCalls()[0][1].body).toMatchObject({ role: 'management', sub_role: 'hr' });
  });

  it('la contraseña inicial debe ser fuerte y coincidir con la confirmación', async () => {
    mocks.invoke.mockClear();
    const dialog = await openDialog();
    fill(dialog, { name: 'Ana', email: 'ana@x.com', role: 'Técnico', password: 'abc' });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Registrar' }));
    expect(within(dialog).getByRole('alert')).toHaveTextContent(/al menos 8 caracteres/);
    fill(dialog, { name: 'Ana', email: 'ana@x.com', role: 'Técnico', password: PASS, confirm: 'Otra#2026' });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Registrar' }));
    expect(within(dialog).getByRole('alert')).toHaveTextContent('Las contraseñas no coinciden.');
    expect(createCalls()).toHaveLength(0);
  });

  it('si la base rechaza el alta, el modal queda abierto con el mensaje de la función', async () => {
    mocks.invoke.mockResolvedValueOnce({
      data: null,
      error: { name: 'FunctionsHttpError', context: { json: async () => ({ error: 'Ese correo ya tiene cuenta' }) } },
    });
    const dialog = await openDialog();
    fill(dialog, { name: 'Ana', email: 'ana@x.com', role: 'Técnico' });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Registrar' }));
    expect(await within(dialog).findByRole('alert')).toHaveTextContent('Ese correo ya tiene cuenta');
  });

  it('solo el Master Dev ve «Desarrollador» como opción', async () => {
    const original = mocks.currentEmail;
    try {
      mocks.currentEmail = MASTER;
      let dialog = await openDialog();
      fireEvent.click(within(dialog).getByRole('combobox', { name: 'Rol' }));
      expect(screen.getAllByRole('option').map((o) => o.textContent)).toEqual(['Desarrollador', 'Gerencia', 'Técnico']);
      cleanup();
      mocks.currentEmail = 'ger@x.com';
      dialog = await openDialog();
      fireEvent.click(within(dialog).getByRole('combobox', { name: 'Rol' }));
      expect(screen.getAllByRole('option').map((o) => o.textContent)).toEqual(['Gerencia', 'Técnico']);
    } finally {
      mocks.currentEmail = original;
    }
  });
});
