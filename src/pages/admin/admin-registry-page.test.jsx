import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, within, fireEvent, waitFor } from '@testing-library/react';
import { MemoryRouter, Routes, Route } from 'react-router-dom';
import AdminRegistryPage from './AdminRegistryPage';

const mocks = vi.hoisted(() => ({
  result: { data: [], error: null },
  childResult: { data: [], error: null },
  childCalls: [],
  isResult: { data: [], error: null },
  isCalls: [],
  headCount: 0,
  byTable: {}, // resultado por tabla (opciones de relación); sin entrada usa \`result\`
  write: { data: [{ id: 'new' }], error: null },
  calls: [],
  writes: [],
  toast: vi.fn(),
  // roles técnicos (rh_06): catálogo, puestos técnicos y guardado en la tabla hija
  techRepo: { listCatalog: vi.fn(), listTechnicianPositionIds: vi.fn(), replaceCollaboratorRoles: vi.fn() },
}));
vi.mock('@/data/repositories/technicianRolesRepository', async (importOriginal) => ({
  ...(await importOriginal()),
  getTechnicianRolesRepository: () => mocks.techRepo,
}));

vi.mock('@/contexts/PermissionsContext', () => ({ usePermissions: () => ({ realRoleKey: 'hr_admin' }) })); // sin acceso al sistema: no es DEV
vi.mock('@/lib/supabase', () => ({
  supabase: {
    from: (table) => ({
      select: (cols, opts) =>
        opts?.head
          ? // Conteo para la pestaña: select('id', { count: 'exact', head: true }).is(columna, null)
            { is: () => Promise.resolve({ count: mocks.headCount, error: null }) }
          : {
        // Lista filtrada por columna nula (contactos sin cliente)
        is: (column, value) => ({
          order: (col) => {
            mocks.isCalls.push({ table, cols, col, is: [column, value] });
            return Promise.resolve(mocks.isResult);
          },
        }),
        order: (col) => {
          mocks.calls.push({ table, cols, col });
          const response = Promise.resolve(mocks.byTable[table] ?? mocks.result);
          // segundo criterio de orden (p. ej. sort_order y luego name): se anota en la misma consulta
          response.order = (col2) => {
            mocks.calls[mocks.calls.length - 1].col = `${col},${col2}`;
            return Promise.resolve(mocks.byTable[table] ?? mocks.result);
          };
          return response;
        },
        // Lista filtrada por valores (materiales activos, alm_03): se anota con su filtro y se ordena
        match: (filter) => ({
          order: (col) => {
            mocks.calls.push({ table, cols, col, match: filter });
            return Promise.resolve(mocks.byTable[table] ?? mocks.result);
          },
        }),
        // Consulta de hijos: se filtra por el padre y luego se ordena
        eq: (column, value) => ({
          order: (col) => {
            mocks.childCalls.push({ table, cols, col, eq: [column, value] });
            return Promise.resolve(mocks.childResult);
          },
        }),
      },
      insert: (payload) => ({
        select: () => {
          mocks.writes.push({ op: 'insert', table, payload });
          return Promise.resolve(mocks.write);
        },
      }),
      update: (payload) => ({
        eq: (col, val) => ({
          select: () => {
            mocks.writes.push({ op: 'update', table, payload, col, val });
            return Promise.resolve(mocks.write);
          },
        }),
      }),
    }),
  },
}));
vi.mock('@/components/ui/use-toast', () => ({ toast: mocks.toast }));
vi.mock('@/pages/WindFarmsPage', () => ({ default: () => <p>parques</p> }));
vi.mock('@/i18n/tx', () => ({
  tx: (s, vars) => (vars ? s.replace(/\{\{\s*(\w+)\s*\}\}/g, (_, k) => vars[k] ?? '') : s),
  dateLocale: () => 'es-MX',
}));
vi.mock('react-i18next', () => ({ useTranslation: () => ({ t: (k) => k }) }));

const renderAt = (id) =>
  render(
    <MemoryRouter initialEntries={[`/centro-admin/${id}`]}>
      <Routes>
        <Route path="/centro-admin/:registryId" element={<AdminRegistryPage />} />
      </Routes>
    </MemoryRouter>,
  );
const cardOf = async (name) => (await screen.findByRole('heading', { level: 3, name })).closest('li');
// Campo de un formulario abierto (no los filtros de la lista, que pueden llamarse igual: «Empresa», «Técnico»…)
const field = (label) => {
  const matches = screen.getAllByLabelText(new RegExp(`^${label}`));
  return matches.find((el) => el.closest('form')) ?? matches[0];
};

const MANUFACTURER_COLS =
  'id, name, location, contact, contact_name, contact_email, contact_phone, address_street, address_city, address_state, address_postal_code, manufacturer_models(count)';
const COMPANY_COLS =
  'id, name, legal_name, tax_id, address, address_street, address_neighborhood, address_city, address_state, address_postal_code, is_active, roles, company_contacts(count)';
const NO_ADDRESS = { address_street: null, address_city: null, address_state: null, address_postal_code: null };
const VESTAS = { id: 'a', name: 'VESTAS', location: 'CDMX', contact: null, manufacturer_models: [{ count: 7 }] };

beforeEach(() => {
  mocks.calls.length = 0;
  mocks.childCalls.length = 0;
  mocks.childResult = { data: [], error: null };
  mocks.isCalls.length = 0;
  mocks.byTable = {};
  mocks.isResult = { data: [], error: null };
  mocks.headCount = 0;
  mocks.writes.length = 0;
  mocks.toast.mockClear();
  mocks.result = { data: [], error: null };
  mocks.write = { data: [{ id: 'new' }], error: null };
  mocks.techRepo.listCatalog.mockReset().mockResolvedValue([
    { code: 'verticales_of_basic', name: 'Técnico de verticales Nivel Of Basic', role_group: 'verticales', sort_order: 1 },
    { code: 'verticales_nivel_ii', name: 'Técnico de verticales Nivel II', role_group: 'verticales', sort_order: 2 },
    { code: 'verticales_nivel_iii', name: 'Técnico de verticales Nivel III', role_group: 'verticales', sort_order: 3 },
    { code: 'reparacion_palas', name: 'Técnico en reparación de palas', role_group: 'palas', sort_order: 4 },
  ]);
  mocks.techRepo.listTechnicianPositionIds.mockReset().mockResolvedValue(new Set(['p3']));
  mocks.techRepo.replaceCollaboratorRoles.mockReset().mockResolvedValue(undefined);
});

describe('AdminRegistryPage: lectura (solo tarjetas)', () => {
  it('fabricantes: consulta manufacturers con el conteo de modelos y muestra tarjetas, sin selector Lista/Tarjetas ni tabla', async () => {
    mocks.result = { error: null, data: [VESTAS, { id: 'b', name: 'GE', location: null, contact: null, manufacturer_models: [{ count: 1 }] }] };
    renderAt('fabricantes');
    const vestas = await cardOf('VESTAS');
    expect(mocks.calls[0]).toEqual({ table: 'manufacturers', cols: MANUFACTURER_COLS, col: 'name' });
    expect(vestas).toHaveTextContent('7 modelos');
    expect(vestas).toHaveTextContent('CDMX');
    const ge = await cardOf('GE');
    expect(ge).toHaveTextContent('1 modelo');
    expect(ge).not.toHaveTextContent('1 modelos');
    expect(within(ge).getAllByText('—')).toHaveLength(2);
    expect(screen.queryByRole('table')).toBeNull();
    expect(screen.queryByRole('button', { name: 'Lista' })).toBeNull();
    expect(screen.queryByRole('button', { name: 'Tarjetas' })).toBeNull();
    expect(screen.getByRole('heading', { level: 1, name: 'Fabricantes' })).toBeInTheDocument();
  });

  it('materiales: la categoría va como píldora de estado en la tarjeta', async () => {
    mocks.result = { data: [{ id: '1', category: 'tool', name: 'Llave', description: null, brands: null }], error: null };
    renderAt('materiales');
    const card = await cardOf('Llave');
    expect(within(card).getByText('Herramienta')).toHaveAttribute('data-status', 'progress');
  });

  it('materiales: solo los activos, con código, grupo, unidad y presentación del catálogo de Almacén (alm_03)', async () => {
    mocks.result = {
      error: null,
      data: [{
        id: '1', code: 'MAT-QUÍ-0020', category: 'substance', name: 'Thinner', description: null, brands: null, unit: 'kg',
        group_code: 'solventes_limpiadores', commercial_presentation: 'Galón',
        material_groups: { name: 'Solventes y limpiadores' }, measurement_units: { name: 'Kilogramo' },
      }],
    };
    renderAt('materiales');
    const card = await cardOf('Thinner');
    expect(mocks.calls.find((c) => c.table === 'materials').match).toEqual({ is_active: true });
    for (const text of ['MAT-QUÍ-0020', 'Kilogramo', 'Solventes y limpiadores', 'Galón']) expect(within(card).getByText(text)).toBeInTheDocument();
  });

  it('busca solo en las columnas visibles (no en el id) y muestra el vacío si no hay coincidencias', async () => {
    mocks.result = {
      error: null,
      data: [
        { id: 'abc-123', category: 'tool', name: 'Llave', description: null, brands: null },
        { id: 'zzz-999', category: 'tool', name: 'Martillo', description: null, brands: null },
      ],
    };
    renderAt('materiales');
    await cardOf('Llave');
    const search = screen.getByPlaceholderText('Buscar...');
    fireEvent.change(search, { target: { value: 'mart' } });
    expect(screen.queryByRole('heading', { level: 3, name: 'Llave' })).toBeNull();
    expect(screen.getByRole('heading', { level: 3, name: 'Martillo' })).toBeInTheDocument();
    expect(screen.getByText('1 / 2')).toBeInTheDocument();
    fireEvent.change(search, { target: { value: 'abc-123' } });
    expect(screen.getByText('No hay registros para mostrar')).toBeInTheDocument();
  });

  it('error de lectura: muestra alerta sin detalle técnico y reintenta la consulta', async () => {
    mocks.result = { data: null, error: { message: 'permission denied' } };
    renderAt('servicios');
    const alert = await screen.findByRole('alert');
    expect(alert).toHaveTextContent('No se pudieron cargar los registros');
    expect(alert).not.toHaveTextContent('permission denied');
    mocks.result = { data: [{ id: '1', name: 'Montaje', updated_at: null }], error: null };
    fireEvent.click(screen.getByRole('button', { name: 'Reintentar' }));
    await cardOf('Montaje');
    expect(mocks.calls).toHaveLength(2);
  });

  it('registros sin fuente (procedimientos) siguen en estado vacío, con aviso, alta deshabilitada y sin consultar la base', async () => {
    renderAt('procedimientos');
    expect(await screen.findByText('No hay registros para mostrar')).toBeInTheDocument();
    expect(screen.getByText(/en desarrollo/)).toBeInTheDocument();
    expect(screen.getByRole('button', { name: /Nuevo registro/ })).toBeDisabled();
    await waitFor(() => expect(mocks.calls).toHaveLength(0));
  });
});

describe('AdminRegistryPage: alta', () => {
  it('abre el panel «Nuevo …», guarda con texto recortado y vacíos como NULL, avisa y recarga', async () => {
    mocks.result = { data: [VESTAS], error: null };
    renderAt('fabricantes');
    await cardOf('VESTAS');
    fireEvent.click(screen.getByRole('button', { name: /Nuevo fabricante/ }));
    fireEvent.change(field('Nombre'), { target: { value: '  ENERCON  ' } });
    fireEvent.change(field('Nombre del contacto'), { target: { value: 'Ana' } });
    fireEvent.click(screen.getByRole('button', { name: 'Guardar fabricante' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0]).toEqual({
      op: 'insert', table: 'manufacturers',
      payload: { name: 'ENERCON', contact_name: 'Ana', contact_email: null, contact_phone: null, ...NO_ADDRESS },
    });
    await waitFor(() => expect(mocks.calls).toHaveLength(2)); // recarga
    expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ title: 'Fabricante creado', description: 'ENERCON' }));
    expect(screen.queryByRole('button', { name: 'Guardar fabricante' })).toBeNull(); // el panel se cierra
  });

  it('materiales: la categoría arranca en «Consumible» y es un select con las cuatro opciones (tela incluida)', async () => {
    renderAt('materiales');
    await screen.findByText('No hay registros para mostrar');
    fireEvent.click(screen.getByRole('button', { name: /Nuevo material/ }));
    const select = field('Categoría');
    expect(select).toHaveValue('consumable');
    expect(within(select).getAllByRole('option').map((o) => o.textContent)).toEqual(['Consumible', 'Herramienta', 'Sustancia', 'Tela']);
  });

  it('exige los campos obligatorios y no escribe en la base', async () => {
    renderAt('servicios');
    await screen.findByText('No hay registros para mostrar');
    fireEvent.click(screen.getByRole('button', { name: /Nuevo servicio/ }));
    fireEvent.change(field('Nombre'), { target: { value: '   ' } });
    fireEvent.submit(field('Nombre').closest('form'));
    await waitFor(() => expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ title: 'Revisa el formulario', variant: 'destructive' })));
    expect(mocks.writes).toHaveLength(0);
  });

  it('nombre duplicado: avisa con un mensaje claro y deja el panel abierto', async () => {
    mocks.write = { data: null, error: { code: '23505', message: 'duplicate key value violates unique constraint "services_name_key"' } };
    vi.spyOn(console, 'error').mockImplementation(() => {});
    renderAt('servicios');
    await screen.findByText('No hay registros para mostrar');
    fireEvent.click(screen.getByRole('button', { name: /Nuevo servicio/ }));
    fireEvent.change(field('Nombre'), { target: { value: 'Montaje' } });
    fireEvent.click(screen.getByRole('button', { name: 'Guardar servicio' }));
    await waitFor(() => expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ description: 'Ya existe un registro con ese nombre.' })));
    expect(screen.getByRole('button', { name: 'Guardar servicio' })).toBeInTheDocument();
    expect(JSON.stringify(mocks.toast.mock.calls)).not.toContain('services_name_key');
  });
});

describe('AdminRegistryPage: edición', () => {
  it('cada tarjeta tiene «Editar»; la hoja precarga los valores y guarda con update por id', async () => {
    mocks.result = { data: [VESTAS], error: null };
    renderAt('fabricantes');
    const card = await cardOf('VESTAS');
    fireEvent.click(within(card).getByRole('button', { name: /Editar/ }));
    const dialog = screen.getByRole('dialog');
    expect(within(dialog).getByRole('heading', { level: 2, name: 'VESTAS' })).toBeInTheDocument();
    expect(field('Nombre')).toHaveValue('VESTAS');
    expect(field('Ciudad')).toHaveValue('');
    expect(field('Nombre del contacto')).toHaveValue('');
    fireEvent.change(field('Ciudad'), { target: { value: 'Madrid' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Guardar cambios' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0]).toEqual({
      op: 'update', table: 'manufacturers', col: 'id', val: 'a',
      payload: { name: 'VESTAS', contact_name: null, contact_email: null, contact_phone: null, ...NO_ADDRESS, address_city: 'Madrid' },
    });
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ title: 'Fabricante actualizado' }));
  });

  it('Escape y Cancelar cierran la hoja sin guardar', async () => {
    mocks.result = { data: [VESTAS], error: null };
    renderAt('fabricantes');
    fireEvent.click(within(await cardOf('VESTAS')).getByRole('button', { name: /Editar/ }));
    fireEvent.keyDown(window, { key: 'Escape' });
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    fireEvent.click(within(await cardOf('VESTAS')).getByRole('button', { name: /Editar/ }));
    fireEvent.click(screen.getByRole('button', { name: 'Cancelar' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(mocks.writes).toHaveLength(0);
  });

  it('si la base no afecta ninguna fila (RLS niega la escritura) avisa que no hay permiso y no cierra la hoja', async () => {
    mocks.write = { data: [], error: null };
    mocks.result = { data: [VESTAS], error: null };
    renderAt('fabricantes');
    fireEvent.click(within(await cardOf('VESTAS')).getByRole('button', { name: /Editar/ }));
    fireEvent.click(screen.getByRole('button', { name: 'Guardar cambios' }));
    await waitFor(() =>
      expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ description: 'No tienes permiso para modificar este registro.' })),
    );
    expect(screen.getByRole('dialog')).toBeInTheDocument();
  });
});

describe('AdminRegistryPage: modelos de un fabricante (hoja de hijos)', () => {
  const MODELO = { id: 'm1', model: 'V100/2000', platform: null, type: null, tower_height_m: 80, capacity_mw: 1.8, rotor_diameter_m: 100, rated_power_kw: 2000, voltage_v: null, frequency_hz: null };
  const open = async () => {
    mocks.result = { data: [VESTAS], error: null };
    renderAt('fabricantes');
    fireEvent.click(within(await cardOf('VESTAS')).getByRole('button', { name: /Ver modelos/ }));
    return screen.findByRole('dialog');
  };

  it('«Ver modelos» abre la hoja con los modelos de ese fabricante (consulta filtrada por manufacturer_id)', async () => {
    mocks.childResult = { data: [MODELO], error: null };
    const dialog = await open();
    expect(within(dialog).getByRole('heading', { level: 2, name: 'Modelos de VESTAS' })).toBeInTheDocument();
    const card = (await within(dialog).findByRole('heading', { level: 3, name: 'V100/2000' })).closest('li');
    expect(mocks.childCalls[0]).toEqual({
      table: 'manufacturer_models',
      cols: 'id, model, platform, type, tower_height_m, capacity_mw, rotor_diameter_m, rated_power_kw, voltage_v, frequency_hz',
      col: 'model',
      eq: ['manufacturer_id', 'a'],
    });
    // solo los campos con valor (sin guiones por plataforma, tipo, voltaje ni frecuencia)
    expect(card).toHaveTextContent('Altura de torre (m)');
    expect(card).toHaveTextContent('80');
    expect(card).not.toHaveTextContent('Voltaje');
    expect(within(card).queryByText('—')).toBeNull();
  });

  it('fabricante sin modelos: estado vacío con su texto y acceso a «Agregar modelo»', async () => {
    const dialog = await open();
    expect(await within(dialog).findByText('Este fabricante aún no tiene modelos.')).toBeInTheDocument();
    expect(within(dialog).getByRole('button', { name: 'Agregar modelo' })).toBeInTheDocument();
  });

  it('agrega un modelo: ficha técnica numérica, enlazado al fabricante, y refresca modelos y contador del padre', async () => {
    const dialog = await open();
    await within(dialog).findByText('Este fabricante aún no tiene modelos.');
    const parentCalls = mocks.calls.length;
    fireEvent.click(within(dialog).getByRole('button', { name: 'Agregar modelo' }));
    expect(within(dialog).getByRole('heading', { level: 2, name: 'Agregar modelo' })).toBeInTheDocument();
    fireEvent.change(field('Modelo'), { target: { value: '  V110/2000  ' } });
    fireEvent.change(field('Altura de torre'), { target: { value: '95.5' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Guardar modelo' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0]).toEqual({
      op: 'insert',
      table: 'manufacturer_models',
      payload: {
        model: 'V110/2000', platform: null, type: null, tower_height_m: 95.5, rotor_diameter_m: null,
        capacity_mw: null, rated_power_kw: null, voltage_v: null, frequency_hz: null, manufacturer_id: 'a',
      },
    });
    expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ title: 'Modelo creado', description: 'V110/2000' }));
    await waitFor(() => expect(mocks.childCalls).toHaveLength(2)); // recarga la lista de modelos
    await waitFor(() => expect(mocks.calls.length).toBeGreaterThan(parentCalls)); // y el contador del fabricante
    expect(within(dialog).getByRole('heading', { level: 2, name: 'Modelos de VESTAS' })).toBeInTheDocument(); // vuelve a la lista
  });

  it('edita un modelo: precarga los valores y actualiza por id sin tocar el enlace al fabricante', async () => {
    mocks.childResult = { data: [MODELO], error: null };
    const dialog = await open();
    fireEvent.click(within(await within(dialog).findByRole('heading', { level: 3, name: 'V100/2000' }).then((h) => h.closest('li'))).getByRole('button', { name: /Editar/ }));
    expect(within(dialog).getByRole('heading', { level: 2, name: 'Editar modelo' })).toBeInTheDocument();
    expect(field('Modelo')).toHaveValue('V100/2000');
    expect(field('Altura de torre')).toHaveValue(80);
    expect(field('Voltaje')).toHaveValue(null);
    fireEvent.change(field('Voltaje'), { target: { value: '690' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Guardar cambios' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0]).toMatchObject({ op: 'update', table: 'manufacturer_models', col: 'id', val: 'm1' });
    expect(mocks.writes[0].payload).toMatchObject({ model: 'V100/2000', voltage_v: 690, tower_height_m: 80 });
    expect(mocks.writes[0].payload).not.toHaveProperty('manufacturer_id');
  });

  it('rechaza números cero o negativos y el nombre vacío sin escribir en la base', async () => {
    const dialog = await open();
    await within(dialog).findByText('Este fabricante aún no tiene modelos.');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Agregar modelo' }));
    fireEvent.change(field('Modelo'), { target: { value: 'X1' } });
    fireEvent.change(field('Capacidad'), { target: { value: '0' } });
    fireEvent.submit(field('Modelo').closest('form'));
    await waitFor(() =>
      expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ description: 'Los valores numéricos deben ser mayores que cero.' })),
    );
    fireEvent.change(field('Capacidad'), { target: { value: '' } });
    fireEvent.change(field('Modelo'), { target: { value: ' ' } });
    fireEvent.submit(field('Modelo').closest('form'));
    await waitFor(() => expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ description: 'Completa los campos obligatorios.' })));
    expect(mocks.writes).toHaveLength(0);
  });

  it('modelo repetido del mismo fabricante: mensaje claro y se queda en el formulario', async () => {
    mocks.write = { data: null, error: { code: '23505', message: 'duplicate key value violates unique constraint "manufacturer_models_manufacturer_model_key"' } };
    vi.spyOn(console, 'error').mockImplementation(() => {});
    const dialog = await open();
    await within(dialog).findByText('Este fabricante aún no tiene modelos.');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Agregar modelo' }));
    fireEvent.change(field('Modelo'), { target: { value: 'V90/3000' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Guardar modelo' }));
    await waitFor(() => expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ description: 'Ya existe un registro con ese nombre.' })));
    expect(JSON.stringify(mocks.toast.mock.calls)).not.toContain('manufacturer_models_manufacturer_model_key');
    expect(within(dialog).getByRole('button', { name: 'Guardar modelo' })).toBeInTheDocument();
  });

  it('Escape: del formulario vuelve a la lista; desde la lista cierra la hoja', async () => {
    const dialog = await open();
    await within(dialog).findByText('Este fabricante aún no tiene modelos.');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Agregar modelo' }));
    fireEvent.keyDown(window, { key: 'Escape' });
    expect(await within(dialog).findByRole('heading', { level: 2, name: 'Modelos de VESTAS' })).toBeInTheDocument();
    fireEvent.keyDown(window, { key: 'Escape' });
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
  });

  it('error al leer los modelos: alerta sin detalle técnico y reintento', async () => {
    mocks.childResult = { data: null, error: { message: 'permission denied for table manufacturer_models' } };
    const dialog = await open();
    const alert = await within(dialog).findByRole('alert');
    expect(alert).not.toHaveTextContent('permission denied');
    mocks.childResult = { data: [MODELO], error: null };
    fireEvent.click(within(dialog).getByRole('button', { name: 'Reintentar' }));
    await within(dialog).findByRole('heading', { level: 3, name: 'V100/2000' });
  });

  it('los registros sin hijos (materiales) no muestran «Ver modelos»', async () => {
    mocks.result = { data: [{ id: '1', category: 'tool', name: 'Llave', description: null, brands: null }], error: null };
    renderAt('materiales');
    await cardOf('Llave');
    expect(screen.queryByRole('button', { name: /Ver modelos/ })).toBeNull();
  });
});

describe('AdminRegistryPage: Clientes con contactos y pestaña «Contactos sin asignar»', () => {
  const ACME = { id: 'c1', name: 'ACME', legal_name: 'ACME SA de CV', tax_id: 'AAA010101AAA', address: null, is_active: true, company_contacts: [{ count: 2 }] };
  const BETA = { id: 'c2', name: 'BETA', legal_name: null, tax_id: null, address: null, is_active: false, company_contacts: [] };
  const HUERFANO = { id: 'k1', name: 'Ana Pérez', job_title: 'Compras', email: 'ana@x.com', phone: null, is_active: true, company_id: null };
  const tab = (name) => screen.getByRole('tab', { name: new RegExp(name) });

  it('muestra las pestañas Clientes y «Contactos sin asignar» (con su conteo) y abre en Clientes', async () => {
    mocks.result = { data: [ACME, BETA], error: null };
    mocks.headCount = 105;
    renderAt('cliente');
    const acme = await cardOf('ACME');
    expect(tab('Clientes')).toHaveAttribute('aria-selected', 'true');
    await waitFor(() => expect(tab('Contactos sin asignar')).toHaveTextContent('105'));
    expect(screen.getByRole('heading', { level: 1, name: 'Cliente' })).toBeInTheDocument();
    expect(mocks.calls[0]).toEqual({
      table: 'companies',
      cols: COMPANY_COLS,
      col: 'name',
    });
    expect(acme).toHaveTextContent('2 contactos');
    expect(within(acme).getByText('Activo')).toHaveAttribute('data-status', 'done');
    const beta = await cardOf('BETA');
    expect(within(beta).getByText('Inactivo')).toHaveAttribute('data-status', 'cancelled');
    expect(beta).toHaveTextContent('0 contactos');
  });

  it('«Ver contactos» abre la hoja del cliente y agrega un contacto enlazado a él', async () => {
    mocks.result = { data: [ACME], error: null };
    renderAt('cliente');
    fireEvent.click(within(await cardOf('ACME')).getByRole('button', { name: /Ver contactos/ }));
    const dialog = await screen.findByRole('dialog');
    expect(within(dialog).getByRole('heading', { level: 2, name: 'Contactos de ACME' })).toBeInTheDocument();
    expect(mocks.childCalls[0]).toEqual({
      table: 'company_contacts',
      cols: 'id, name, job_title, email, phone, is_active',
      col: 'name',
      eq: ['company_id', 'c1'],
    });
    expect(await within(dialog).findByText('Este cliente aún no tiene contactos.')).toBeInTheDocument();
    fireEvent.click(within(dialog).getByRole('button', { name: 'Agregar contacto' }));
    fireEvent.change(field('Nombre'), { target: { value: 'Luis Gómez' } });
    fireEvent.change(field('Correo'), { target: { value: 'luis@acme.com' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Guardar contacto' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0]).toEqual({
      op: 'insert',
      table: 'company_contacts',
      payload: { name: 'Luis Gómez', job_title: null, email: 'luis@acme.com', phone: null, is_active: true, company_id: 'c1' },
    });
    expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ title: 'Contacto creado', description: 'Luis Gómez' }));
  });

  it('el estado activo/inactivo se guarda como booleano al editar un cliente', async () => {
    mocks.result = { data: [ACME], error: null };
    renderAt('cliente');
    fireEvent.click(within(await cardOf('ACME')).getByRole('button', { name: /Editar/ }));
    expect(field('Estado')).toHaveValue('true');
    fireEvent.change(field('Estado'), { target: { value: 'false' } });
    fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Guardar cambios' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0]).toMatchObject({ op: 'update', table: 'companies', val: 'c1' });
    expect(mocks.writes[0].payload).toMatchObject({ name: 'ACME', is_active: false });
  });

  it('«Contactos sin asignar»: lista los contactos con company_id nulo y permite asignarles un cliente', async () => {
    mocks.result = { data: [ACME, BETA], error: null }; // clientes (también alimentan el selector)
    mocks.isResult = { data: [HUERFANO], error: null };
    mocks.headCount = 1;
    renderAt('cliente');
    await cardOf('ACME');
    fireEvent.click(tab('Contactos sin asignar'));
    const card = await cardOf('Ana Pérez');
    expect(mocks.isCalls[0]).toEqual({
      table: 'company_contacts',
      cols: 'id, name, job_title, email, phone, is_active, company_id',
      col: 'name',
      is: ['company_id', null],
    });
    expect(tab('Contactos sin asignar')).toHaveAttribute('aria-selected', 'true');
    expect(card).toHaveTextContent('Compras');
    expect(card).toHaveTextContent('ana@x.com');
    // editar: el selector de cliente ofrece «Sin cliente» y los clientes de la base
    fireEvent.click(within(card).getByRole('button', { name: /Editar/ }));
    const select = await screen.findByLabelText(/^Cliente/);
    await waitFor(() => expect(within(select).getAllByRole('option').map((o) => o.textContent)).toEqual(['Sin cliente', 'ACME', 'BETA']));
    expect(select).toHaveValue('');
    fireEvent.change(select, { target: { value: 'c2' } });
    mocks.isResult = { data: [], error: null }; // al recargar ya no es huérfano
    fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Guardar cambios' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0]).toMatchObject({ op: 'update', table: 'company_contacts', val: 'k1' });
    expect(mocks.writes[0].payload).toMatchObject({ name: 'Ana Pérez', company_id: 'c2', is_active: true });
    await waitFor(() => expect(screen.queryByRole('heading', { level: 3, name: 'Ana Pérez' })).toBeNull());
    await waitFor(() => expect(tab('Contactos sin asignar')).toHaveTextContent('0')); // la pestaña refleja el nuevo conteo
  });

  it('cada pestaña tiene su propia búsqueda (al cambiar de pestaña empieza limpia)', async () => {
    mocks.result = { data: [ACME, BETA], error: null };
    mocks.isResult = { data: [HUERFANO], error: null };
    renderAt('cliente');
    await cardOf('ACME');
    fireEvent.change(screen.getByPlaceholderText('Buscar...'), { target: { value: 'beta' } });
    expect(screen.queryByRole('heading', { level: 3, name: 'ACME' })).toBeNull();
    fireEvent.click(tab('Contactos sin asignar'));
    await cardOf('Ana Pérez');
    expect(screen.getByPlaceholderText('Buscar...')).toHaveValue('');
    fireEvent.click(tab('Clientes'));
    await cardOf('ACME');
    expect(screen.getByPlaceholderText('Buscar...')).toHaveValue('');
  });

  it('«Nuevo contacto» en «Contactos sin asignar» guarda sin cliente (NULL) por omisión', async () => {
    mocks.result = { data: [ACME], error: null };
    renderAt('cliente');
    await cardOf('ACME');
    fireEvent.click(tab('Contactos sin asignar'));
    await screen.findByText('No hay registros para mostrar');
    fireEvent.click(screen.getByRole('button', { name: /Nuevo contacto/ }));
    fireEvent.change(field('Nombre'), { target: { value: 'Sin dueño' } });
    fireEvent.click(screen.getByRole('button', { name: 'Guardar contacto' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0]).toEqual({
      op: 'insert',
      table: 'company_contacts',
      payload: { name: 'Sin dueño', job_title: null, email: null, phone: null, company_id: null, is_active: true },
    });
  });
});

describe('AdminRegistryPage: Recursos Humanos (Colaboradores y Puestos)', () => {
  const ANA = {
    id: 'u1', full_name: 'Ana Ruiz', first_name: 'Ana', last_name: 'Ruiz', second_last_name: null,
    hire_date: '2020-01-15', work_email: 'ana@vnd.com', department_code: 'operaciones', technician_role: null, is_active: true,
    job_position_id: 'p1', manager_id: 'u2',
    job_positions: { name: 'PLANNER', company: 'VND GROUP' }, department: { name: 'Operaciones' }, manager: { full_name: 'Luis Mora' },
    // aunque llegara (no debe: el select no lo pide), la tarjeta nunca muestra datos personales
    curp: 'RUIA900101MDFXXX00', nss: '12345678901',
  };
  const LUIS = { ...ANA, id: 'u2', full_name: 'Luis Mora', manager_id: null, manager: null, job_positions: null, job_position_id: null, hire_date: null, work_email: null, department_code: null, department: null };
  const PUESTOS = [
    { id: 'p1', name: 'PLANNER', company: 'VND GROUP' },
    { id: 'p2', name: 'PLANNER', company: 'SALVACON' },
  ];
  const DEPARTAMENTOS = [
    { code: 'operaciones', name: 'Operaciones' },
    { code: 'tecnologia', name: 'Tecnología' },
  ];
  const tab = (name) => screen.getByRole('tab', { name: new RegExp(name) });
  const nombre = () => screen.getByLabelText(/^Nombre\(s\)/); // obligatorio (lleva *): el nombre completo lo arma la base

  it('Colaboradores: pide solo la ficha laboral (nunca datos personales) y muestra puesto, empresa y jefe', async () => {
    mocks.result = { data: [ANA, LUIS], error: null };
    renderAt('rh');
    const card = await cardOf('Ana Ruiz');
    expect(tab('Colaboradores')).toHaveAttribute('aria-selected', 'true');
    const select = mocks.calls.find((c) => c.table === 'collaborators').cols;
    expect(select).toContain('job_positions(name, company, job_position_roles(role_key))'); // el rol del puesto decide si aplican roles técnicos
    expect(select).toContain('manager:collaborators!manager_id(full_name)');
    expect(select).toContain('department:departments(name)');
    // rh_05: esas columnas ya no existen; pedirlas haría fallar la consulta
    for (const quitada of ['*', 'curp', 'nss', 'rfc', 'birth_date', 'gender', 'marital', 'children', 'blood', 'health', 'residence', 'personal_', 'home_phone', 'emergency', 'risk_premium', 'contract', 'education', 'degree', 'area', 'position_type', 'staff_category']) {
      expect(select, quitada).not.toContain(quitada);
    }
    expect(card).toHaveTextContent('Operaciones'); // nombre del departamento desde el catálogo
    expect(card).toHaveTextContent('PLANNER');
    expect(card).toHaveTextContent('VND GROUP');
    expect(card).toHaveTextContent('Luis Mora');
    expect(card).toHaveTextContent('ana@vnd.com');
    expect(card).toHaveTextContent('15/1/2020'); // fecha de columna date: sin correrse un día por la zona horaria
    expect(card).not.toHaveTextContent('RUIA900101');
    expect(card).not.toHaveTextContent('12345678901');
    expect(within(card).getByText('Activo')).toHaveAttribute('data-status', 'done');
    // el jefe sin datos: la tarjeta oculta lo vacío (sin guiones)
    expect(within(await cardOf('Luis Mora')).queryByText('—')).toBeNull();
  });

  it('la búsqueda encuentra por puesto, empresa o jefe, pero no por id', async () => {
    mocks.result = { data: [ANA, LUIS], error: null };
    renderAt('rh');
    await cardOf('Ana Ruiz');
    const search = screen.getByPlaceholderText('Buscar...');
    fireEvent.change(search, { target: { value: 'planner' } });
    expect(screen.queryByRole('heading', { level: 3, name: 'Luis Mora' })).toBeNull();
    fireEvent.change(search, { target: { value: 'p1' } }); // el id del puesto no se busca
    expect(screen.getByText('No hay registros para mostrar')).toBeInTheDocument();
  });

  it('alta: puesto (nombre · empresa), jefe y departamento (catálogo por código) como relaciones; full_name no se envía', async () => {
    mocks.result = { data: [ANA], error: null };
    mocks.byTable = { job_positions: { data: PUESTOS, error: null }, departments: { data: DEPARTAMENTOS, error: null } };
    renderAt('rh');
    await cardOf('Ana Ruiz');
    fireEvent.click(screen.getByRole('button', { name: /Nuevo colaborador/ }));
    const puesto = await screen.findByLabelText(/^Puesto/);
    await waitFor(() => expect(within(puesto).getAllByRole('option').map((o) => o.textContent)).toEqual(['Sin puesto', 'PLANNER · VND GROUP', 'PLANNER · SALVACON']));
    const depto = screen.getByLabelText(/^Departamento/);
    await waitFor(() => expect(within(depto).getAllByRole('option').map((o) => o.textContent)).toEqual(['Sin departamento', 'Operaciones', 'Tecnología']));
    expect(mocks.calls.find((c) => c.table === 'departments').cols).toBe('code, name'); // la llave del catálogo es el código
    expect(nombre()).toBeRequired();
    fireEvent.change(nombre(), { target: { value: ' Beto ' } });
    fireEvent.change(field('Apellido paterno'), { target: { value: 'Díaz' } });
    fireEvent.change(puesto, { target: { value: 'p2' } });
    fireEvent.change(screen.getByLabelText(/^Jefe directo/), { target: { value: 'u1' } });
    fireEvent.change(depto, { target: { value: 'tecnologia' } });
    fireEvent.change(field('Fecha de ingreso'), { target: { value: '2024-03-05' } });
    fireEvent.click(screen.getByRole('button', { name: 'Guardar colaborador' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0].table).toBe('collaborators');
    expect(mocks.writes[0].payload).toMatchObject({
      first_name: 'Beto', last_name: 'Díaz', job_position_id: 'p2', manager_id: 'u1', department_code: 'tecnologia',
      hire_date: '2024-03-05', is_active: true, work_email: null,
    });
    expect(mocks.writes[0].payload).not.toHaveProperty('full_name'); // columna generada por la base
    expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ description: 'Beto Díaz' }));
    expect(Object.keys(mocks.writes[0].payload)).not.toEqual(expect.arrayContaining(['curp', 'nss', 'rfc', 'department', 'area']));
  });

  it('edición: un colaborador no puede ser su propio jefe y guarda puesto y jefe por id', async () => {
    mocks.result = { data: [ANA, LUIS], error: null };
    renderAt('rh');
    fireEvent.click(within(await cardOf('Ana Ruiz')).getByRole('button', { name: /Editar/ }));
    const jefe = await screen.findByLabelText(/^Jefe directo/);
    await waitFor(() => expect(within(jefe).getAllByRole('option').map((o) => o.textContent)).toEqual(['Sin jefe directo', 'Luis Mora']));
    expect(jefe).toHaveValue('u2');
    expect(field('Fecha de ingreso')).toHaveValue('2020-01-15');
    expect(screen.queryByLabelText(/No\. de empleado/)).toBeNull(); // el no. de empleado ya no existe
    fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Guardar cambios' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0]).toMatchObject({ op: 'update', table: 'collaborators', val: 'u1' });
    expect(mocks.writes[0].payload).toMatchObject({ manager_id: 'u2', job_position_id: 'p1', department_code: 'operaciones', first_name: 'Ana' });
    expect(mocks.writes[0].payload).not.toHaveProperty('employee_number');
    expect(mocks.writes[0].payload).not.toHaveProperty('full_name');
  });

  it('Puestos: pestaña propia con conteo de colaboradores (singular/plural) y alta', async () => {
    mocks.result = { data: [ANA], error: null };
    renderAt('rh');
    await cardOf('Ana Ruiz');
    mocks.result = {
      error: null,
      data: [
        { id: 'p1', name: 'PLANNER', company: 'VND GROUP', is_active: true, collaborators: [{ count: 3 }] },
        { id: 'p2', name: 'AUDITOR', company: null, is_active: false, collaborators: [{ count: 1 }] },
        { id: 'p3', name: 'VACANTE', company: 'ZONA EPI', is_active: true, collaborators: [] },
      ],
    };
    fireEvent.click(tab('Puestos'));
    const planner = await cardOf('PLANNER');
    expect(mocks.calls.find((c) => c.table === 'job_positions' && c.cols.includes('collaborators(count)'))).toBeTruthy();
    expect(planner).toHaveTextContent('3 colaboradores');
    expect(planner).toHaveTextContent('VND GROUP');
    expect(await cardOf('AUDITOR')).toHaveTextContent('1 colaborador');
    expect(await cardOf('AUDITOR')).not.toHaveTextContent('1 colaboradores');
    expect(within(await cardOf('AUDITOR')).getByText('Inactivo')).toHaveAttribute('data-status', 'cancelled');
    expect(await cardOf('VACANTE')).toHaveTextContent('0 colaboradores');
    fireEvent.click(screen.getByRole('button', { name: /Nuevo puesto/ }));
    fireEvent.change(field('Puesto'), { target: { value: 'COORDINADOR' } });
    fireEvent.change(field('Empresa'), { target: { value: 'SALVACON' } });
    fireEvent.click(screen.getByRole('button', { name: 'Guardar puesto' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0]).toEqual({ op: 'insert', table: 'job_positions', payload: { name: 'COORDINADOR', company: 'SALVACON', is_active: true } });
  });

  it('nombre de puesto repetido en la misma empresa: mensaje claro', async () => {
    mocks.write = { data: null, error: { code: '23505', message: 'duplicate key value violates unique constraint "job_positions_name_company_key"' } };
    vi.spyOn(console, 'error').mockImplementation(() => {});
    renderAt('rh');
    await screen.findByText('No hay registros para mostrar');
    fireEvent.click(tab('Puestos'));
    await screen.findByText('No hay registros para mostrar');
    fireEvent.click(screen.getByRole('button', { name: /Nuevo puesto/ }));
    fireEvent.change(field('Puesto'), { target: { value: 'PLANNER' } });
    fireEvent.click(screen.getByRole('button', { name: 'Guardar puesto' }));
    await waitFor(() => expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ description: 'Ya existe un registro con ese nombre.' })));
    expect(JSON.stringify(mocks.toast.mock.calls)).not.toContain('job_positions_name_company_key');
  });
});

describe('AdminRegistryPage: roles técnicos de colaboradores (rh_06)', () => {
  const TEC_PUESTO = { name: 'TECNICO DE MANTENIMIENTO', company: 'VND GROUP', job_position_roles: { role_key: 'repairer' } };
  const base = {
    first_name: null, last_name: null, second_last_name: null, hire_date: null, work_email: null,
    department_code: null, department: null, manager_id: null, manager: null, is_active: true,
  };
  const TERE = {
    ...base, id: 'u3', full_name: 'Tere Técnica', first_name: 'Tere', job_position_id: 'p3', job_positions: TEC_PUESTO,
    technician_roles: [
      { role_code: 'reparacion_palas', role_group: 'palas', role: { name: 'Técnico en reparación de palas', sort_order: 4 } },
      { role_code: 'verticales_nivel_iii', role_group: 'verticales', role: { name: 'Técnico de verticales Nivel III', sort_order: 3 } },
    ],
  };
  const TOMAS = { ...base, id: 'u4', full_name: 'Tomás Sin Rol', first_name: 'Tomás', job_position_id: 'p3', job_positions: TEC_PUESTO, technician_roles: [] };
  const PAULA = {
    ...base, id: 'u5', full_name: 'Paula Planner', first_name: 'Paula', job_position_id: 'p1',
    job_positions: { name: 'PLANNER', company: 'VND GROUP', job_position_roles: { role_key: 'planner_palas' } }, technician_roles: [],
  };
  const PUESTOS = [{ id: 'p1', name: 'PLANNER', company: 'VND GROUP' }, { id: 'p3', name: 'TECNICO DE MANTENIMIENTO', company: 'VND GROUP' }];
  const NA = 'N/A: solo aplica al puesto Técnico de mantenimiento.';
  const options = () => ({ job_positions: { data: PUESTOS, error: null }, departments: { data: [], error: null } });

  it('tarjeta: roles en el orden del catálogo; técnico sin roles = N/A; en otro puesto no aparece', async () => {
    mocks.result = { data: [TERE, TOMAS, PAULA], error: null };
    renderAt('rh');
    expect(await cardOf('Tere Técnica')).toHaveTextContent('Técnico de verticales Nivel III, Técnico en reparación de palas');
    expect(await cardOf('Tomás Sin Rol')).toHaveTextContent('N/A');
    expect(await cardOf('Paula Planner')).not.toHaveTextContent('Roles técnicos');
    const select = mocks.calls.find((c) => c.table === 'collaborators').cols;
    expect(select).toContain('job_positions(name, company, job_position_roles(role_key))');
    expect(select).toContain('technician_roles:collaborator_technician_roles(role_code, role_group, role:technician_roles(name, sort_order))');
    expect(select).not.toMatch(/\btechnician_role,/); // la columna de texto ya no existe
  });

  it('alta: con otro puesto es N/A; con Técnico de mantenimiento elige un nivel y reparación, y los guarda aparte', async () => {
    mocks.result = { data: [PAULA], error: null };
    mocks.byTable = options();
    renderAt('rh');
    await cardOf('Paula Planner');
    fireEvent.click(screen.getByRole('button', { name: /Nuevo colaborador/ }));
    expect(await screen.findByText(NA)).toBeInTheDocument();
    fireEvent.change(screen.getByLabelText(/^Nombre\(s\)/), { target: { value: 'Rita' } });
    const puesto = screen.getByLabelText(/^Puesto/);
    await waitFor(() => expect(within(puesto).getAllByRole('option')).toHaveLength(3));
    fireEvent.change(puesto, { target: { value: 'p3' } });
    const nivel = await screen.findByLabelText('Trabajos verticales');
    expect(within(nivel).getAllByRole('option').map((o) => o.textContent)).toEqual([
      'Ninguno', 'Técnico de verticales Nivel Of Basic', 'Técnico de verticales Nivel II', 'Técnico de verticales Nivel III',
    ]);
    expect(screen.queryByText(NA)).toBeNull();
    fireEvent.change(nivel, { target: { value: 'verticales_nivel_ii' } });
    fireEvent.click(screen.getByLabelText('Técnico en reparación de palas'));
    fireEvent.click(screen.getByRole('button', { name: 'Guardar colaborador' }));
    await waitFor(() => expect(mocks.techRepo.replaceCollaboratorRoles).toHaveBeenCalledWith('new', ['verticales_nivel_ii', 'reparacion_palas']));
    expect(mocks.writes[0]).toMatchObject({ op: 'insert', table: 'collaborators', payload: { first_name: 'Rita', job_position_id: 'p3' } });
    expect(mocks.writes[0].payload).not.toHaveProperty('technician_roles'); // van en su tabla, no en collaborators
  });

  it('edición: precarga sus roles; al cambiar a otro puesto queda en N/A y se guarda sin roles', async () => {
    mocks.result = { data: [TERE], error: null };
    mocks.byTable = options();
    renderAt('rh');
    fireEvent.click(within(await cardOf('Tere Técnica')).getByRole('button', { name: /Editar/ }));
    const dialog = screen.getByRole('dialog');
    expect(await within(dialog).findByLabelText('Trabajos verticales')).toHaveValue('verticales_nivel_iii');
    expect(within(dialog).getByLabelText('Técnico en reparación de palas')).toBeChecked();
    const puesto = within(dialog).getByLabelText(/^Puesto/);
    await waitFor(() => expect(within(puesto).getAllByRole('option')).toHaveLength(3));
    fireEvent.change(puesto, { target: { value: 'p1' } });
    expect(await within(dialog).findByText(NA)).toBeInTheDocument();
    fireEvent.click(within(dialog).getByRole('button', { name: 'Guardar cambios' }));
    await waitFor(() => expect(mocks.techRepo.replaceCollaboratorRoles).toHaveBeenCalledWith('new', []));
    expect(mocks.writes[0]).toMatchObject({ op: 'update', table: 'collaborators', val: 'u3', payload: { job_position_id: 'p1' } });
  });

  it('si fallan los roles, el colaborador ya quedó guardado y se avisa aparte', async () => {
    mocks.techRepo.replaceCollaboratorRoles.mockRejectedValue(new Error('rechazado'));
    vi.spyOn(console, 'error').mockImplementation(() => {});
    mocks.result = { data: [TERE], error: null };
    mocks.byTable = options();
    renderAt('rh');
    fireEvent.click(within(await cardOf('Tere Técnica')).getByRole('button', { name: /Editar/ }));
    await within(screen.getByRole('dialog')).findByLabelText('Trabajos verticales');
    fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Guardar cambios' }));
    await waitFor(() =>
      expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ title: 'Colaborador guardado, pero sin roles técnicos', variant: 'destructive' })),
    );
    expect(mocks.writes).toHaveLength(1);
    expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ title: 'Colaborador actualizado' }));
  });
});

describe('AdminRegistryPage: filtros de Recursos Humanos', () => {
  const base = {"first_name":null,"last_name":null,"second_last_name":null,"hire_date":null,"work_email":null,"department_code":null,"department":null,"technician_role":null,"job_position_id":null,"manager_id":null,"manager":null};
  const mk = (id, name, extra) => ({ ...base, id, full_name: name, is_active: true, job_positions: null, ...extra });
  const DATOS = [
    mk('a', 'Ana Activa', { job_positions: { name: 'TECNICO', company: 'VND GROUP' } }),
    mk('b', 'Beto Baja', { is_active: false, job_positions: { name: 'TECNICO', company: 'SALVACON' } }),
    mk('c', 'Carla Oficina', { job_positions: { name: 'ADMIN', company: 'SALVACON' } }),
    mk('d', 'Dani Sin Puesto', {}),
  ];
  const filtro = (nombre) => within(screen.getByRole('group', { name: 'Filtros' })).getByLabelText(nombre);
  const nombres = () => screen.queryAllByRole('heading', { level: 3 }).map((h) => h.textContent);
  const open = async () => {
    mocks.result = { data: DATOS, error: null };
    renderAt('rh');
    await cardOf('Ana Activa');
  };

  it('ofrece Estado y Empresa; las empresas salen de los datos y «Sin dato» aparece si hay colaboradores sin puesto', async () => {
    await open();
    expect(within(filtro('Estado')).getAllByRole('option').map((o) => o.textContent)).toEqual(['Todos', 'Activo', 'Inactivo']);
    expect(within(filtro('Empresa')).getAllByRole('option').map((o) => o.textContent)).toEqual(['Todos', 'SALVACON', 'VND GROUP', 'Sin dato']);
    expect(nombres()).toHaveLength(4);
  });

  it('filtra por estado y por empresa, y los filtros se combinan entre sí', async () => {
    await open();
    fireEvent.change(filtro('Estado'), { target: { value: 'false' } });
    expect(nombres()).toEqual(['Beto Baja']);
    fireEvent.change(filtro('Estado'), { target: { value: '' } });
    fireEvent.change(filtro('Empresa'), { target: { value: 'SALVACON' } });
    expect(nombres()).toEqual(['Beto Baja', 'Carla Oficina']);
    fireEvent.change(filtro('Estado'), { target: { value: 'false' } });
    expect(nombres()).toEqual(['Beto Baja']);
    expect(screen.getByText('1 / 4')).toBeInTheDocument();
  });

  it('«Sin dato» encuentra a quien no tiene puesto; se combina con la búsqueda; «Limpiar filtros» restablece', async () => {
    await open();
    fireEvent.change(filtro('Empresa'), { target: { value: '__empty__' } });
    expect(nombres()).toEqual(['Dani Sin Puesto']);
    fireEvent.change(filtro('Empresa'), { target: { value: 'SALVACON' } });
    fireEvent.change(screen.getByPlaceholderText('Buscar...'), { target: { value: 'carla' } });
    expect(nombres()).toEqual(['Carla Oficina']);
    fireEvent.click(screen.getByRole('button', { name: 'Limpiar filtros' }));
    expect(filtro('Empresa')).toHaveValue('');
    expect(nombres()).toEqual(['Carla Oficina']); // la búsqueda sigue; solo se quitaron los filtros
    expect(screen.queryByRole('button', { name: 'Limpiar filtros' })).toBeNull();
  });

  it('sin coincidencias muestra el estado vacío; cada pestaña tiene sus propios filtros', async () => {
    await open();
    fireEvent.change(filtro('Estado'), { target: { value: 'false' } });
    fireEvent.change(filtro('Empresa'), { target: { value: 'VND GROUP' } });
    expect(screen.getByText('No hay registros para mostrar')).toBeInTheDocument();
    mocks.result = { data: [{ id: 'p1', name: 'ADMIN', company: 'SALVACON', is_active: true, collaborators: [] }], error: null };
    fireEvent.click(screen.getByRole('tab', { name: /Puestos/ }));
    await cardOf('ADMIN');
    expect(within(filtro('Estado')).getAllByRole('option').map((o) => o.textContent)).toEqual(['Todos', 'Activo']);
    expect(filtro('Estado')).toHaveValue('');
  });

  it('los registros sin filtros definidos (fabricantes) no muestran la barra de filtros', async () => {
    mocks.result = { data: [VESTAS], error: null };
    renderAt('fabricantes');
    await cardOf('VESTAS');
    expect(screen.queryByRole('group', { name: 'Filtros' })).toBeNull();
  });
});

describe('AdminRegistryPage: Servicios sin campo Estado', () => {
  const SERVICIOS = [
    { id: 's1', name: 'Montaje', updated_at: '2026-11-27T10:00:00Z' },
    { id: 's2', name: 'Servicio Dummy', updated_at: '2026-11-27T10:00:00Z' },
  ];

  it('no pide ni muestra is_active: sin píldora, sin filtro de estado', async () => {
    mocks.result = { data: SERVICIOS, error: null };
    renderAt('servicios');
    const montaje = await cardOf('Montaje');
    expect(mocks.calls[0].cols).toBe('id, name, category, updated_at');
    expect(within(montaje).queryByText('Activo')).toBeNull();
    expect(within(montaje).queryByText('Inactivo')).toBeNull();
    expect(screen.queryByLabelText('Estado')).toBeNull();
  });

  it('alta: no envía is_active (lo llena el DEFAULT de la base) y el formulario no tiene Estado', async () => {
    renderAt('servicios');
    await screen.findByText('No hay registros para mostrar');
    fireEvent.click(screen.getByRole('button', { name: /Nuevo servicio/ }));
    expect(screen.queryByLabelText('Estado')).toBeNull();
    fireEvent.change(field('Nombre'), { target: { value: 'Servicio A' } });
    fireEvent.click(screen.getByRole('button', { name: 'Guardar servicio' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0]).toEqual({ op: 'insert', table: 'services', payload: { name: 'Servicio A', category: null } });
  });

  it('edición: no toca is_active', async () => {
    mocks.result = { data: SERVICIOS, error: null };
    renderAt('servicios');
    fireEvent.click(within(await cardOf('Montaje')).getByRole('button', { name: /Editar/ }));
    expect(screen.queryByLabelText('Estado')).toBeNull();
    fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Guardar cambios' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0]).toMatchObject({ op: 'update', table: 'services', val: 's1', payload: { name: 'Montaje' } });
    expect(mocks.writes[0].payload).not.toHaveProperty('is_active');
  });

  it('companies.roles (NOT NULL con DEFAULT en la base) nunca se envía: ni en el alta ni en la edición de un cliente', async () => {
    mocks.result = { data: [{ id: 'c1', name: 'ACME', legal_name: null, tax_id: null, address: null, is_active: true, company_contacts: [] }], error: null };
    renderAt('cliente');
    fireEvent.click(await screen.findByRole('button', { name: /Nuevo cliente/ }));
    fireEvent.change(field('Nombre'), { target: { value: 'NUEVA SA' } });
    fireEvent.click(screen.getByRole('button', { name: 'Guardar cliente' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0].payload).toEqual({
      name: 'NUEVA SA', legal_name: null, tax_id: null, is_active: true,
      address_street: null, address_neighborhood: null, address_city: null, address_state: null, address_postal_code: null,
    });
    expect(mocks.writes[0].payload).not.toHaveProperty('roles');
    fireEvent.click(within(await cardOf('ACME')).getByRole('button', { name: /Editar/ }));
    fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Guardar cambios' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(2));
    expect(mocks.writes[1].payload).not.toHaveProperty('roles');
  });
});

describe('AdminRegistryPage: roles de las empresas (chips y filtro, solo lectura)', () => {
  const emp = (id, name, roles) => ({ id, name, legal_name: null, tax_id: null, address: null, is_active: true, roles, company_contacts: [] });
  const DATOS = [
    emp('c1', 'ENEL', ['client']),
    emp('c2', 'VESTAS', ['oem', 'client']),
    emp('c3', 'GE ENERGY', ['oem']),
    emp('c4', 'INPROCA SALVACON', ['group']),
  ];
  const filtro = (nombre) => within(screen.getByRole('group', { name: 'Filtros' })).getByLabelText(nombre);
  const nombres = () => screen.queryAllByRole('heading', { level: 3 }).map((h) => h.textContent);
  const open = async () => {
    mocks.result = { data: DATOS, error: null };
    renderAt('cliente');
    await cardOf('ENEL');
  };

  it('cada tarjeta muestra sus roles como chips de color; una empresa puede tener varios', async () => {
    await open();
    const vestas = await cardOf('VESTAS');
    const chips = within(within(vestas).getByRole('list', { name: 'Roles' })).getAllByRole('listitem').map((li) => li.textContent);
    expect(chips).toEqual(['Fabricante', 'Cliente']);
    expect(within(vestas).getByText('Fabricante')).toHaveAttribute('data-status', 'review');
    expect(within(vestas).getByText('Cliente')).toHaveAttribute('data-status', 'progress');
    expect(within(await cardOf('INPROCA SALVACON')).getByText('Grupo')).toHaveAttribute('data-status', 'done');
  });

  it('el filtro por rol ofrece solo los roles que hay y filtra por pertenencia (VESTAS cuenta como cliente y como fabricante)', async () => {
    await open();
    expect(within(filtro('Roles')).getAllByRole('option').map((o) => o.textContent)).toEqual(['Todos', 'Cliente', 'Fabricante', 'Grupo']);
    fireEvent.change(filtro('Roles'), { target: { value: 'oem' } });
    expect(nombres()).toEqual(['VESTAS', 'GE ENERGY']);
    fireEvent.change(filtro('Roles'), { target: { value: 'client' } });
    expect(nombres()).toEqual(['ENEL', 'VESTAS']);
    fireEvent.change(filtro('Roles'), { target: { value: 'group' } });
    expect(nombres()).toEqual(['INPROCA SALVACON']);
    expect(screen.getByText('1 / 4')).toBeInTheDocument();
  });

  it('el rol se combina con el estado y con la búsqueda, y la búsqueda encuentra por el nombre del rol', async () => {
    mocks.result = { data: [...DATOS, { ...emp('c5', 'VENTIKA', ['client']), is_active: false }], error: null };
    renderAt('cliente');
    await cardOf('ENEL');
    fireEvent.change(filtro('Roles'), { target: { value: 'client' } });
    fireEvent.change(filtro('Estado'), { target: { value: 'false' } });
    expect(nombres()).toEqual(['VENTIKA']);
    fireEvent.click(screen.getByRole('button', { name: 'Limpiar filtros' }));
    fireEvent.change(screen.getByPlaceholderText('Buscar...'), { target: { value: 'fabricante' } });
    expect(nombres()).toEqual(['VESTAS', 'GE ENERGY']);
  });

  it('los roles son solo lectura: ni el alta ni la edición los envían (la base usa su DEFAULT)', async () => {
    await open();
    fireEvent.click(within(await cardOf('VESTAS')).getByRole('button', { name: /Editar/ }));
    expect(within(screen.getByRole('dialog')).queryByLabelText(/^Roles/)).toBeNull(); // no hay campo de roles en el formulario
    fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Guardar cambios' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0].payload).not.toHaveProperty('roles');
  });

  it('empresas sin roles en la respuesta (p. ej. fixtures viejos) no rompen la tarjeta', async () => {
    mocks.result = { data: [{ id: 'x', name: 'SIN ROLES', legal_name: null, tax_id: null, address: null, is_active: true, company_contacts: [] }], error: null };
    renderAt('cliente');
    const card = await cardOf('SIN ROLES');
    expect(within(card).queryByRole('list', { name: 'Roles' })).toBeNull();
  });
});

describe('AdminRegistryPage: Servicios con categoría', () => {
  const SERV = [
    { id: 's1', name: 'Inspección interna', category: 'Servicios de palas', updated_at: '2026-11-27T10:00:00Z', is_active: true },
    { id: 's2', name: 'Cambio de aceite', category: 'Mantenimiento', updated_at: '2026-11-27T10:00:00Z', is_active: true },
    { id: 's3', name: 'Tensionado', category: 'Servicios de palas', updated_at: '2026-11-27T10:00:00Z', is_active: false },
    { id: 's4', name: 'Sin categoría', category: null, updated_at: '2026-11-27T10:00:00Z', is_active: true },
  ];
  const filtro = (nombre) => within(screen.getByRole('group', { name: 'Filtros' })).getByLabelText(nombre);
  const nombres = () => screen.queryAllByRole('heading', { level: 3 }).map((h) => h.textContent);

  it('la tarjeta muestra la categoría (y la oculta si no tiene)', async () => {
    mocks.result = { data: SERV, error: null };
    renderAt('servicios');
    expect(await cardOf('Inspección interna')).toHaveTextContent('Servicios de palas');
    expect(await cardOf('Sin categoría')).not.toHaveTextContent('Categoría —');
  });

  it('filtro por categoría con las categorías que hay (y «Sin dato»)', async () => {
    mocks.result = { data: SERV, error: null };
    renderAt('servicios');
    await cardOf('Inspección interna');
    expect(within(filtro('Categoría')).getAllByRole('option').map((o) => o.textContent)).toEqual(['Todos', 'Mantenimiento', 'Servicios de palas', 'Sin dato']);
    fireEvent.change(filtro('Categoría'), { target: { value: 'Servicios de palas' } });
    expect(nombres()).toEqual(['Inspección interna', 'Tensionado']);
    fireEvent.change(filtro('Categoría'), { target: { value: '__empty__' } });
    expect(nombres()).toEqual(['Sin categoría']);
  });

  it('el formulario sugiere las categorías existentes (sin repetirlas), guarda la categoría recortada o NULL si queda vacía', async () => {
    mocks.result = { data: SERV, error: null };
    renderAt('servicios');
    await cardOf('Inspección interna');
    fireEvent.click(screen.getByRole('button', { name: /Nuevo servicio/ }));
    const campo = field('Categoría');
    const lista = document.getElementById(campo.getAttribute('list'));
    expect([...lista.querySelectorAll('option')].map((o) => o.value)).toEqual(['Mantenimiento', 'Servicios de palas']);
    fireEvent.change(field('Nombre'), { target: { value: 'Nuevo' } });
    fireEvent.change(campo, { target: { value: '  Supervisión ' } });
    fireEvent.click(screen.getByRole('button', { name: 'Guardar servicio' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0].payload).toEqual({ name: 'Nuevo', category: 'Supervisión' });
  });

  it('edición: precarga la categoría y permite cambiarla', async () => {
    mocks.result = { data: SERV, error: null };
    renderAt('servicios');
    fireEvent.click(within(await cardOf('Cambio de aceite')).getByRole('button', { name: /Editar/ }));
    expect(field('Categoría')).toHaveValue('Mantenimiento');
    fireEvent.change(field('Categoría'), { target: { value: 'Servicios de verticales' } });
    fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Guardar cambios' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0]).toMatchObject({ op: 'update', table: 'services', val: 's2', payload: { name: 'Cambio de aceite', category: 'Servicios de verticales' } });
  });
});

describe('AdminRegistryPage: Componentes (catálogo con orden y estado)', () => {
  const COMP = [
    { id: 'k1', name: 'Palas', sort_order: 1, is_active: true },
    { id: 'k2', name: 'Rotor', sort_order: 2, is_active: true },
    { id: 'k3', name: 'Cono', sort_order: 16, is_active: false },
  ];
  const filtro = (nombre) => within(screen.getByRole('group', { name: 'Filtros' })).getByLabelText(nombre);

  it('ya no es un registro vacío: lee components ordenado por orden y luego nombre, con tarjetas, orden y estado', async () => {
    mocks.result = { data: COMP, error: null };
    renderAt('componentes');
    const palas = await cardOf('Palas');
    expect(mocks.calls[0]).toEqual({ table: 'components', cols: 'id, name, sort_order, is_active', col: 'sort_order,name' });
    expect(screen.queryByText(/en desarrollo/)).toBeNull();
    expect(palas).toHaveTextContent('Orden');
    expect(palas).toHaveTextContent('1');
    expect(within(palas).getByText('Activo')).toHaveAttribute('data-status', 'done');
    expect(within(await cardOf('Cono')).getByText('Inactivo')).toHaveAttribute('data-status', 'cancelled');
    expect(screen.getByRole('heading', { level: 1, name: 'Componentes' })).toBeInTheDocument();
  });

  it('filtra por estado y busca por nombre; no ofrece eliminar', async () => {
    mocks.result = { data: COMP, error: null };
    renderAt('componentes');
    await cardOf('Palas');
    fireEvent.change(filtro('Estado'), { target: { value: 'false' } });
    expect(screen.queryAllByRole('heading', { level: 3 }).map((h) => h.textContent)).toEqual(['Cono']);
    expect(screen.queryByRole('button', { name: /Eliminar/ })).toBeNull();
  });

  it('es de solo lectura: sin botón de alta, sin editar y sin eliminar', async () => {
    mocks.result = { data: COMP, error: null };
    renderAt('componentes');
    await cardOf('Palas');
    expect(screen.queryByRole('button', { name: /Nuevo componente|Nuevo registro/ })).toBeNull();
    expect(screen.queryByRole('button', { name: /Editar/ })).toBeNull();
    expect(screen.queryByRole('button', { name: /Eliminar/ })).toBeNull();
    expect(mocks.writes).toHaveLength(0);
  });

  it('la Pala lista los modelos con su fabricante (de manufacturer_models -> manufacturers) y la longitud en «—»; los demás componentes no', async () => {
    mocks.result = { data: COMP, error: null };
    mocks.byTable = {
      manufacturer_models: {
        data: [
          { id: 'o1', model: 'V90', manufacturers: { name: 'VESTAS' } },
          { id: 'o2', model: 'G114', manufacturers: { name: 'GAMESA' } },
        ],
        error: null,
      },
    };
    renderAt('componentes');
    const palas = await cardOf('Palas');
    await waitFor(() => expect(within(palas).getByText('V90')).toBeInTheDocument());
    expect(mocks.calls.find((c) => c.table === 'manufacturer_models').cols).toBe('id, model, manufacturers(name)');
    for (const etiqueta of ['Fabricante', 'Modelo', 'Longitud de pala']) expect(within(palas).getByText(etiqueta)).toBeInTheDocument();
    const filas = within(palas).getAllByRole('row').slice(1).map((r) => [...r.querySelectorAll('td')].map((td) => td.textContent));
    expect(filas).toEqual([['GAMESA', 'G114', '—'], ['VESTAS', 'V90', '—']]);
    const rotor = await cardOf('Rotor');
    expect(within(rotor).queryByText('Fabricante')).toBeNull();
  });
});

describe('AdminRegistryPage: Materiales con filtro por categoría', () => {
  const MAT = [
    { id: 'm1', category: 'consumable', name: 'Cinta', description: null, brands: null },
    { id: 'm2', category: 'tool', name: 'Espátula', description: null, brands: null },
    { id: 'm3', category: 'substance', name: 'Resina', description: null, brands: null },
  ];
  const filtro = (nombre) => within(screen.getByRole('group', { name: 'Filtros' })).getByLabelText(nombre);

  it('ofrece el filtro de categoría con las categorías presentes y filtra las tarjetas', async () => {
    mocks.result = { data: MAT, error: null };
    renderAt('materiales');
    await cardOf('Cinta');
    expect(within(filtro('Categoría')).getAllByRole('option').map((o) => o.textContent)).toEqual(['Todos', 'Consumible', 'Herramienta', 'Sustancia']);
    fireEvent.change(filtro('Categoría'), { target: { value: 'tool' } });
    expect(screen.queryAllByRole('heading', { level: 3 }).map((h) => h.textContent)).toEqual(['Espátula']);
  });
});
