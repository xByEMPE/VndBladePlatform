import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, within, fireEvent, waitFor } from '@testing-library/react';
import { MemoryRouter, Routes, Route } from 'react-router-dom';
import AdminRegistryPage from './AdminRegistryPage';

const mocks = vi.hoisted(() => ({ result: { data: [], error: null }, calls: [] }));

vi.mock('@/lib/supabase', () => ({
  supabase: {
    from: (table) => ({
      select: (cols) => ({
        order: (col) => {
          mocks.calls.push({ table, cols, col });
          return Promise.resolve(mocks.result);
        },
      }),
    }),
  },
}));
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
const bodyRows = () => within(screen.getAllByRole('rowgroup')[1]).getAllByRole('row');
const toList = () => fireEvent.click(screen.getByRole('button', { name: 'Lista' }));
const cellsOf = (tr) => within(tr).getAllByRole('cell').map((c) => c.textContent);

beforeEach(() => {
  mocks.calls.length = 0;
  mocks.result = { data: [], error: null };
});

describe('AdminRegistryPage: registros de solo lectura', () => {
  it('fabricantes: consulta manufacturers con el conteo de modelos y aplana la relación', async () => {
    mocks.result = {
      error: null,
      data: [
        { id: 'a', name: 'VESTAS', location: 'CDMX', contact: null, manufacturer_models: [{ count: 7 }] },
        { id: 'b', name: 'GE', location: null, contact: null, manufacturer_models: [] },
      ],
    };
    renderAt('fabricantes');
    await screen.findByText('VESTAS');
    toList();
    expect(mocks.calls[0]).toEqual({
      table: 'manufacturers',
      cols: 'id, name, location, contact, manufacturer_models(count)',
      col: 'name',
    });
    expect(cellsOf(bodyRows()[0])).toEqual(['VESTAS', 'CDMX', '—', '7']);
    expect(cellsOf(bodyRows()[1])).toEqual(['GE', '—', '—', '0']);
    expect(screen.getByText('Solo lectura', { exact: false })).toBeInTheDocument();
  });

  it('abre en tarjetas (como Parques Eólicos): título, modelos con singular/plural y campos vacíos con guion', async () => {
    mocks.result = {
      error: null,
      data: [
        { id: 'a', name: 'VESTAS', location: 'CDMX', contact: null, manufacturer_models: [{ count: 7 }] },
        { id: 'b', name: 'GE', location: null, contact: null, manufacturer_models: [{ count: 1 }] },
      ],
    };
    renderAt('fabricantes');
    const vestas = (await screen.findByRole('heading', { level: 3, name: 'VESTAS' })).closest('li');
    expect(screen.queryByRole('table')).toBeNull();
    expect(vestas).toHaveTextContent('7 modelos');
    expect(vestas).toHaveTextContent('CDMX');
    const ge = screen.getByRole('heading', { level: 3, name: 'GE' }).closest('li');
    expect(ge).toHaveTextContent('1 modelo');
    expect(ge).not.toHaveTextContent('1 modelos');
    expect(within(ge).getAllByText('—')).toHaveLength(2);
    expect(screen.getByRole('button', { name: 'Tarjetas' })).toHaveAttribute('aria-pressed', 'true');
    expect(screen.getByRole('heading', { level: 1, name: 'Fabricantes' })).toBeInTheDocument();
  });

  it('materiales: la categoría va como píldora de estado en la tarjeta', async () => {
    mocks.result = { data: [{ id: '1', category: 'tool', name: 'Llave', description: null, brands: null }], error: null };
    renderAt('materiales');
    const card = (await screen.findByRole('heading', { level: 3, name: 'Llave' })).closest('li');
    const pill = within(card).getByText('Herramienta');
    expect(pill).toHaveAttribute('data-status', 'progress');
  });

  it('alterna entre Tarjetas y Lista y la búsqueda filtra en ambas', async () => {
    mocks.result = {
      error: null,
      data: [{ id: '1', name: 'Montaje', updated_at: null }, { id: '2', name: 'Balizado', updated_at: null }],
    };
    renderAt('servicios');
    await screen.findByRole('heading', { level: 3, name: 'Montaje' });
    fireEvent.change(screen.getByPlaceholderText('Buscar...'), { target: { value: 'bali' } });
    expect(screen.queryByRole('heading', { level: 3, name: 'Montaje' })).toBeNull();
    toList();
    expect(bodyRows()).toHaveLength(1);
    expect(screen.getByText('1 / 2')).toBeInTheDocument();
  });

  it('no ofrece alta ni muestra el aviso de «en desarrollo»', async () => {
    mocks.result = { data: [{ id: 'a', name: 'Montaje', updated_at: '2026-11-27T10:00:00Z' }], error: null };
    renderAt('servicios');
    await screen.findByText('Montaje');
    expect(screen.queryByRole('button', { name: /Nuevo registro/ })).toBeNull();
    expect(screen.queryByText(/en desarrollo/)).toBeNull();
  });

  it('materiales: traduce la categoría de la base a su etiqueta', async () => {
    mocks.result = {
      error: null,
      data: [
        { id: '1', category: 'tool', name: 'Llave', description: null, brands: 'Stanley' },
        { id: '2', category: 'substance', name: 'Resina', description: 'Epóxica', brands: null },
      ],
    };
    renderAt('materiales');
    await screen.findByText('Llave');
    toList();
    expect(cellsOf(bodyRows()[0])).toEqual(['Herramienta', 'Llave', '—', 'Stanley']);
    expect(cellsOf(bodyRows()[1])[0]).toBe('Sustancia');
  });

  it('ordena por columna (asc, desc y vuelve al orden de la consulta) con aria-sort', async () => {
    mocks.result = {
      error: null,
      data: [
        { id: '1', name: 'B', location: null, contact: null, manufacturer_models: [{ count: 10 }] },
        { id: '2', name: 'A', location: null, contact: null, manufacturer_models: [{ count: 2 }] },
        { id: '3', name: 'C', location: null, contact: null, manufacturer_models: [{ count: 30 }] },
      ],
    };
    renderAt('fabricantes');
    await screen.findByText('B');
    toList();
    const names = () => bodyRows().map((r) => cellsOf(r)[0]);
    const header = screen.getByRole('columnheader', { name: /Modelos/ });
    const toggle = within(header).getByRole('button');

    expect(names()).toEqual(['B', 'A', 'C']);
    fireEvent.click(toggle);
    expect(names()).toEqual(['A', 'B', 'C']); // numérico: 2 < 10 < 30
    expect(header).toHaveAttribute('aria-sort', 'ascending');
    fireEvent.click(toggle);
    expect(names()).toEqual(['C', 'B', 'A']);
    expect(header).toHaveAttribute('aria-sort', 'descending');
    fireEvent.click(toggle);
    expect(names()).toEqual(['B', 'A', 'C']);
    expect(header).toHaveAttribute('aria-sort', 'none');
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
    await screen.findByText('Llave');
    toList();
    const search = screen.getByPlaceholderText('Buscar...');
    fireEvent.change(search, { target: { value: 'mart' } });
    expect(bodyRows().map((r) => cellsOf(r)[1])).toEqual(['Martillo']);
    fireEvent.change(search, { target: { value: 'abc-123' } });
    expect(screen.getByText('No hay registros para mostrar')).toBeInTheDocument();
  });

  it('error de lectura: muestra alerta y reintenta la consulta', async () => {
    mocks.result = { data: null, error: { message: 'permission denied' } };
    renderAt('servicios');
    const alert = await screen.findByRole('alert');
    expect(alert).toHaveTextContent('No se pudieron cargar los registros');
    expect(alert).not.toHaveTextContent('permission denied');
    mocks.result = { data: [{ id: '1', name: 'Montaje', updated_at: null }], error: null };
    fireEvent.click(screen.getByRole('button', { name: 'Reintentar' }));
    await screen.findByText('Montaje');
    expect(mocks.calls).toHaveLength(2);
  });

  it('registros sin fuente (componentes) siguen en estado vacío con el aviso y sin consultar la base', async () => {
    renderAt('componentes');
    expect(await screen.findByText('No hay registros para mostrar')).toBeInTheDocument();
    expect(screen.getByText(/en desarrollo/)).toBeInTheDocument();
    await waitFor(() => expect(mocks.calls).toHaveLength(0));
  });
});
