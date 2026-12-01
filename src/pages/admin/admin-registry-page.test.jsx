import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, within, fireEvent, waitFor } from '@testing-library/react';
import { MemoryRouter, Routes, Route } from 'react-router-dom';
import AdminRegistryPage from './AdminRegistryPage';

const mocks = vi.hoisted(() => ({
  result: { data: [], error: null },
  write: { data: [{ id: 'new' }], error: null },
  calls: [],
  writes: [],
  toast: vi.fn(),
}));

vi.mock('@/lib/supabase', () => ({
  supabase: {
    from: (table) => ({
      select: (cols) => ({
        order: (col) => {
          mocks.calls.push({ table, cols, col });
          return Promise.resolve(mocks.result);
        },
      }),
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
vi.mock('@/i18n/tx', () => ({ tx: (s) => s, dateLocale: () => 'es-MX' }));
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
const field = (label) => screen.getByLabelText(new RegExp(`^${label}`));

const VESTAS = { id: 'a', name: 'VESTAS', location: 'CDMX', contact: null, manufacturer_models: [{ count: 7 }] };

beforeEach(() => {
  mocks.calls.length = 0;
  mocks.writes.length = 0;
  mocks.toast.mockClear();
  mocks.result = { data: [], error: null };
  mocks.write = { data: [{ id: 'new' }], error: null };
});

describe('AdminRegistryPage: lectura (solo tarjetas)', () => {
  it('fabricantes: consulta manufacturers con el conteo de modelos y muestra tarjetas, sin selector Lista/Tarjetas ni tabla', async () => {
    mocks.result = { error: null, data: [VESTAS, { id: 'b', name: 'GE', location: null, contact: null, manufacturer_models: [{ count: 1 }] }] };
    renderAt('fabricantes');
    const vestas = await cardOf('VESTAS');
    expect(mocks.calls[0]).toEqual({ table: 'manufacturers', cols: 'id, name, location, contact, manufacturer_models(count)', col: 'name' });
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

  it('registros sin fuente (componentes) siguen en estado vacío, con aviso, alta deshabilitada y sin consultar la base', async () => {
    renderAt('componentes');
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
    fireEvent.change(field('Contacto'), { target: { value: 'a@x.com' } });
    fireEvent.click(screen.getByRole('button', { name: 'Guardar fabricante' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0]).toEqual({ op: 'insert', table: 'manufacturers', payload: { name: 'ENERCON', location: null, contact: 'a@x.com' } });
    await waitFor(() => expect(mocks.calls).toHaveLength(2)); // recarga
    expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ title: 'Fabricante creado', description: 'ENERCON' }));
    expect(screen.queryByRole('button', { name: 'Guardar fabricante' })).toBeNull(); // el panel se cierra
  });

  it('materiales: la categoría arranca en «Consumible» y es un select con las tres opciones', async () => {
    renderAt('materiales');
    await screen.findByText('No hay registros para mostrar');
    fireEvent.click(screen.getByRole('button', { name: /Nuevo material/ }));
    const select = field('Categoría');
    expect(select).toHaveValue('consumable');
    expect(within(select).getAllByRole('option').map((o) => o.textContent)).toEqual(['Consumible', 'Herramienta', 'Sustancia']);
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
    expect(field('Ubicación')).toHaveValue('CDMX');
    expect(field('Contacto')).toHaveValue('');
    fireEvent.change(field('Ubicación'), { target: { value: 'Madrid' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Guardar cambios' }));
    await waitFor(() => expect(mocks.writes).toHaveLength(1));
    expect(mocks.writes[0]).toEqual({
      op: 'update', table: 'manufacturers', col: 'id', val: 'a', payload: { name: 'VESTAS', location: 'Madrid', contact: null },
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
