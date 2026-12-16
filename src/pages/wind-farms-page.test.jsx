import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, within, fireEvent, waitFor } from '@testing-library/react';
import WindFarmsPage from './WindFarmsPage';

const mocks = vi.hoisted(() => ({
  manufacturers: [],
  farms: [],
  mfrCalls: [],
  stateCalls: [],
  updates: [],
  update: { data: [{ id: 'ok' }], error: null },
  toast: vi.fn(),
}));

vi.mock('@/lib/supabase', () => ({
  supabase: {
    from: (table) => {
      if (table === 'manufacturers') {
        return {
          select: (cols) => ({
            order: (col) => ({
              order: (col2, opts) => {
                mocks.mfrCalls.push({ cols, col, col2, opts });
                return Promise.resolve({ data: mocks.manufacturers, error: null });
              },
            }),
          }),
        };
      }
      if (table === 'mx_states') {
        return {
          select: (cols) => ({
            order: (col) => {
              mocks.stateCalls.push({ cols, col });
              return Promise.resolve({ data: STATES, error: null });
            },
          }),
        };
      }
      return {
        update: (payload) => ({
          eq: (col, val) => ({
            select: () => {
              mocks.updates.push({ table, payload, col, val });
              return Promise.resolve(mocks.update);
            },
          }),
        }),
      };
    },
  },
}));
vi.mock('./shared/data', () => ({ fetchWindFarms: () => Promise.resolve({ data: mocks.farms, error: null }) }));
vi.mock('@/components/PageGuard', () => ({ default: ({ children }) => <>{children}</> }));
vi.mock('@/components/windFarms/WindFarmsMap', () => ({ default: () => <div data-testid="mapa" /> }));
vi.mock('@/components/ui/use-toast', () => ({ toast: mocks.toast }));
vi.mock('@/i18n/tx', () => ({
  tx: (s, vars) => (vars ? s.replace(/\{\{\s*(\w+)\s*\}\}/g, (_, k) => vars[k] ?? '') : s),
  dateLocale: () => 'es-MX',
}));
vi.mock('react-i18next', () => ({ useTranslation: () => ({ t: (k) => k }) }));
vi.mock('react-helmet', () => ({ Helmet: () => null }));

const MANUFACTURERS = [
  { id: 'm1', name: 'VESTAS', manufacturer_models: [{ id: 'v1', model: 'V117/3300', capacity_mw: 3.3 }, { id: 'v2', model: 'V90', capacity_mw: null }] },
  { id: 'm2', name: 'NORDEX', manufacturer_models: [{ id: 'n1', model: 'AW-3000/132', capacity_mw: 3 }] },
  { id: 'm3', name: 'GE VERNOVA', manufacturer_models: [] },
];
// Catálogo de estados (mx_states): en la prueba, tres de los 32
const STATES = [{ code: 'COA', name: 'Coahuila' }, { code: 'OAX', name: 'Oaxaca' }, { code: 'TAM', name: 'Tamaulipas' }];
// La lista trae la clave (state_code) y el nombre del catálogo aplanado como `state`
const farm = (id, name, extra) => ({
  id, name, city: 'Llera', state_code: 'TAM', state: 'Tamaulipas', lat: null, lon: null, turbine_count: 10, wtg_capacity_mw: 2,
  construction_year: 2015, manufacturer: null, manufacturer_id: null, wtg_model: null, wtg_model_id: null, operational_status: null, ...extra,
});
const LA_MESA = farm('f1', 'LA MESA', { developer: 'Vestas Wind', market_scheme: 'Autoabastecimiento', manufacturer: 'VESTAS', manufacturer_id: 'm1', wtg_model: 'V117/3300', wtg_model_id: 'v1', operational_status: 'operacion' });
const VIEJO = farm('f2', 'PARQUE VIEJO', { developer: 'Enel Green Power', market_scheme: 'LIE (1ra SLP)', manufacturer: 'GE', manufacturer_id: 'm3', operational_status: 'no_operativo' });
const SOLO_TEXTO = farm('f3', 'SOLO TEXTO', { manufacturer: 'XYZ', wtg_model: 'ABC' });

const cardOf = async (name) => (await screen.findByRole('heading', { level: 3, name })).closest('li');
const openEdit = async (name) => {
  fireEvent.click(within(await cardOf(name)).getByRole('button', { name: /Editar parque/ }));
  return screen.findByRole('dialog');
};
const save = (dialog) => fireEvent.click(within(dialog).getByRole('button', { name: 'Guardar cambios' }));

beforeEach(() => {
  mocks.manufacturers = MANUFACTURERS;
  mocks.farms = [LA_MESA, VIEJO, SOLO_TEXTO];
  mocks.mfrCalls.length = 0;
  mocks.stateCalls.length = 0;
  mocks.updates.length = 0;
  mocks.update = { data: [{ id: 'ok' }], error: null };
  mocks.toast.mockClear();
});

describe('WindFarmsPage: tarjeta y catálogo', () => {
  it('pide los fabricantes con sus modelos (ordenados) y muestra el estado operativo en la tarjeta', async () => {
    render(<WindFarmsPage />);
    const mesa = await cardOf('LA MESA');
    expect(mocks.mfrCalls[0]).toEqual({
      cols: 'id, name, manufacturer_models(id, model, capacity_mw)', col: 'name', col2: 'model', opts: { referencedTable: 'manufacturer_models' },
    });
    expect(within(mesa).getByText('Operativo')).toHaveAttribute('data-status', 'done');
    expect(within(await cardOf('PARQUE VIEJO')).getByText('No operativo')).toHaveAttribute('data-status', 'cancelled');
    expect(within(await cardOf('SOLO TEXTO')).queryByText(/Operativo/)).toBeNull(); // sin estado: no hay píldora
  });
});

describe('WindFarmsPage: edición sin perder datos', () => {
  it('guarda fabricante y modelo por id (texto sincronizado), ciudad, estado, estado operativo y capacidad total', async () => {
    render(<WindFarmsPage />);
    const dialog = await openEdit('LA MESA');
    expect(within(dialog).getByLabelText('Fabricante')).toHaveValue('m1');
    expect(within(dialog).getByLabelText('Modelo WTG')).toHaveValue('v1');
    expect(within(dialog).getByLabelText('Estado operativo')).toHaveValue('operacion');
    expect(within(dialog).getByLabelText('Estado')).toHaveValue('TAM');
    fireEvent.change(within(dialog).getByLabelText('Ciudad'), { target: { value: 'Ciudad Victoria' } });
    fireEvent.change(within(dialog).getByLabelText('Estado'), { target: { value: 'OAX' } });
    fireEvent.change(within(dialog).getByLabelText('Cantidad de WTGs'), { target: { value: '100' } });
    fireEvent.change(within(dialog).getByLabelText('Estado operativo'), { target: { value: 'no_operativo' } });
    expect(within(dialog).getByText('200 MW')).toBeInTheDocument(); // total en vivo: 100 × 2
    save(dialog);
    await waitFor(() => expect(mocks.updates).toHaveLength(1));
    expect(mocks.updates[0]).toMatchObject({ table: 'wind_farms', col: 'id', val: 'f1' });
    expect(mocks.updates[0].payload).toMatchObject({
      name: 'LA MESA', city: 'Ciudad Victoria', state_code: 'OAX', manufacturer_id: 'm1', manufacturer: 'VESTAS',
      wtg_model_id: 'v1', wtg_model: 'V117/3300', turbine_count: 100, wtg_capacity_mw: 2, total_capacity_mw: 200, operational_status: 'no_operativo',
    });
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ title: 'Parque actualizado' }));
  });

  it('parque con texto de fabricante obsoleto pero id vigente: aparece el fabricante correcto y se conserva al guardar', async () => {
    render(<WindFarmsPage />);
    const dialog = await openEdit('PARQUE VIEJO');
    expect(within(dialog).getByLabelText('Fabricante')).toHaveValue('m3');
    save(dialog);
    await waitFor(() => expect(mocks.updates).toHaveLength(1));
    expect(mocks.updates[0].payload).toMatchObject({ manufacturer_id: 'm3', manufacturer: 'GE VERNOVA' }); // el texto se corrige al catálogo
  });

  it('parque solo con texto (sin enlazar): lo muestra como «sin enlazar» y guardar NO escribe fabricante ni modelo', async () => {
    render(<WindFarmsPage />);
    const dialog = await openEdit('SOLO TEXTO');
    const fabricante = within(dialog).getByLabelText('Fabricante');
    expect(fabricante).toHaveValue('__legacy__');
    expect(within(fabricante).getByRole('option', { name: /XYZ.*sin enlazar/ })).toBeInTheDocument();
    expect(within(dialog).getByLabelText('Modelo WTG')).toHaveValue('__legacy__');
    fireEvent.change(within(dialog).getByLabelText('Cantidad de WTGs'), { target: { value: '12' } });
    save(dialog);
    await waitFor(() => expect(mocks.updates).toHaveLength(1));
    const { payload } = mocks.updates[0];
    for (const k of ['manufacturer', 'manufacturer_id', 'wtg_model', 'wtg_model_id']) expect(payload, k).not.toHaveProperty(k);
    expect(payload.turbine_count).toBe(12);
  });

  it('si la base rechaza la escritura (RLS: ninguna fila) avisa sin detalle técnico y no cierra la hoja', async () => {
    mocks.update = { data: [], error: null };
    vi.spyOn(console, 'error').mockImplementation(() => {});
    render(<WindFarmsPage />);
    const dialog = await openEdit('LA MESA');
    save(dialog);
    await waitFor(() =>
      expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ title: 'No se pudo guardar', variant: 'destructive', description: 'Intenta de nuevo o avisa al administrador.' })),
    );
    expect(screen.getByRole('dialog')).toBeInTheDocument();
    expect(mocks.toast).not.toHaveBeenCalledWith(expect.objectContaining({ title: 'Parque actualizado' }));
  });
});

describe('WindFarmsPage: campos numéricos con decimales', () => {
  it('capacidad por WTG, latitud y longitud admiten decimales (step="any"): el navegador no bloquea el guardado con «4 y 5»', async () => {
    render(<WindFarmsPage />);
    const dialog = await openEdit('LA MESA');
    const form = dialog.querySelector('form');
    for (const label of ['Capacidad por WTG (MW)', 'Latitud', 'Longitud']) {
      expect(within(dialog).getByLabelText(label), label).toHaveAttribute('step', 'any');
    }
    fireEvent.change(within(dialog).getByLabelText('Capacidad por WTG (MW)'), { target: { value: '4.5' } });
    fireEvent.change(within(dialog).getByLabelText('Latitud'), { target: { value: '25.79685' } });
    fireEvent.change(within(dialog).getByLabelText('Longitud'), { target: { value: '-98.23314' } });
    expect(form.checkValidity()).toBe(true);
  });
});

describe('WindFarmsPage: modelo WTG como selector del catálogo', () => {
  it('lista solo los modelos del fabricante elegido; al cambiar de fabricante se limpia el modelo', async () => {
    render(<WindFarmsPage />);
    const dialog = await openEdit('LA MESA');
    const modelo = within(dialog).getByLabelText('Modelo WTG');
    expect(within(modelo).getAllByRole('option').map((o) => o.textContent)).toEqual(['Seleccione un modelo', 'V117/3300', 'V90']);
    fireEvent.change(within(dialog).getByLabelText('Fabricante'), { target: { value: 'm2' } });
    expect(within(modelo).getAllByRole('option').map((o) => o.textContent)).toEqual(['Seleccione un modelo', 'AW-3000/132']);
    expect(modelo).toHaveValue('');
  });

  it('al elegir un modelo con capacidad rellena la capacidad por WTG y el total; sin capacidad la deja como estaba', async () => {
    render(<WindFarmsPage />);
    const dialog = await openEdit('LA MESA');
    const cap = within(dialog).getByLabelText('Capacidad por WTG (MW)');
    fireEvent.change(within(dialog).getByLabelText('Modelo WTG'), { target: { value: 'v1' } });
    expect(cap).toHaveValue(3.3);
    expect(within(dialog).getByText('33 MW')).toBeInTheDocument(); // 10 × 3.3
    fireEvent.change(cap, { target: { value: '2.5' } }); // corrección manual
    fireEvent.change(within(dialog).getByLabelText('Modelo WTG'), { target: { value: 'v2' } }); // V90 sin capacidad
    expect(cap).toHaveValue(2.5);
  });

  it('fabricante sin modelos: el selector queda sin opciones y lo explica', async () => {
    render(<WindFarmsPage />);
    const dialog = await openEdit('LA MESA');
    fireEvent.change(within(dialog).getByLabelText('Fabricante'), { target: { value: 'm3' } });
    expect(within(within(dialog).getByLabelText('Modelo WTG')).getAllByRole('option')).toHaveLength(1);
    expect(within(dialog).getByText('Este fabricante aún no tiene modelos registrados.')).toBeInTheDocument();
  });

  it('ciudad y estado ya no llevan el aviso de «se guarda cuando la base tenga este campo»', async () => {
    render(<WindFarmsPage />);
    const dialog = await openEdit('LA MESA');
    expect(within(dialog).queryByText(/Se guarda cuando la base tenga este campo/)).toBeNull();
    // lo que sigue pendiente de backend conserva su aviso
    expect(within(dialog).getByText(/Pendiente en base de datos: estos campos aún no se guardan/)).toBeInTheDocument();
  });
});

describe('WindFarmsPage: desarrollador y esquema de mercado', () => {
  it('la tarjeta los muestra (con guion si faltan)', async () => {
    render(<WindFarmsPage />);
    const mesa = await cardOf('LA MESA');
    expect(mesa).toHaveTextContent('Desarrollador');
    expect(mesa).toHaveTextContent('Vestas Wind');
    expect(mesa).toHaveTextContent('Esquema de mercado');
    expect(mesa).toHaveTextContent('Autoabastecimiento');
    const sin = await cardOf('SOLO TEXTO');
    expect(within(sin).getByText('Desarrollador').closest('div')).toHaveTextContent('—');
  });

  it('el formulario los precarga, sugiere los valores que ya usan otros parques y los guarda', async () => {
    render(<WindFarmsPage />);
    const dialog = await openEdit('LA MESA');
    const dev = within(dialog).getByLabelText('Desarrollador');
    const esquema = within(dialog).getByLabelText('Esquema de mercado');
    expect(dev).toHaveValue('Vestas Wind');
    expect(esquema).toHaveValue('Autoabastecimiento');
    const opciones = (input) => [...document.getElementById(input.getAttribute('list')).querySelectorAll('option')].map((o) => o.value);
    expect(opciones(dev)).toEqual(['Enel Green Power', 'Vestas Wind']);
    expect(opciones(esquema)).toEqual(['Autoabastecimiento', 'LIE (1ra SLP)']);
    fireEvent.change(dev, { target: { value: ' Acciona ' } });
    fireEvent.change(esquema, { target: { value: 'PEE' } });
    save(dialog);
    await waitFor(() => expect(mocks.updates).toHaveLength(1));
    expect(mocks.updates[0].payload).toMatchObject({ developer: 'Acciona', market_scheme: 'PEE' });
  });

  it('un parque sin desarrollador ni esquema los guarda como NULL (no borra otros datos)', async () => {
    render(<WindFarmsPage />);
    const dialog = await openEdit('SOLO TEXTO');
    expect(within(dialog).getByLabelText('Desarrollador')).toHaveValue('');
    save(dialog);
    await waitFor(() => expect(mocks.updates).toHaveLength(1));
    expect(mocks.updates[0].payload).toMatchObject({ developer: null, market_scheme: null, city: 'Llera', state_code: 'TAM', turbine_count: 10 });
    expect(mocks.updates[0].payload).not.toHaveProperty('state'); // la columna de texto ya no existe
  });
});

describe('WindFarmsPage: estado del catálogo', () => {
  it('el estado se elige de mx_states (ordenado por nombre), no se escribe a mano', async () => {
    render(<WindFarmsPage />);
    const dialog = await openEdit('LA MESA');
    expect(mocks.stateCalls[0]).toEqual({ cols: 'code, name', col: 'name' });
    const estado = within(dialog).getByLabelText('Estado');
    expect(estado.tagName).toBe('SELECT');
    expect([...estado.querySelectorAll('option')].map((o) => o.textContent)).toEqual(['Seleccione un estado', 'Coahuila', 'Oaxaca', 'Tamaulipas']);
  });

  it('elegir «Seleccione un estado» lo guarda como NULL', async () => {
    render(<WindFarmsPage />);
    const dialog = await openEdit('LA MESA');
    fireEvent.change(within(dialog).getByLabelText('Estado'), { target: { value: '' } });
    save(dialog);
    await waitFor(() => expect(mocks.updates).toHaveLength(1));
    expect(mocks.updates[0].payload).toMatchObject({ state_code: null });
  });
});
