import React from 'react';
import { describe, it, expect, vi } from 'vitest';
import { render, screen, fireEvent, within } from '@testing-library/react';
import ActiveProjectsMap from './ActiveProjectsMap';

// jsdom no tiene WebGL: se simula react-map-gl con contenedores simples.
vi.mock('@/lib/supabase', () => ({ supabase: {} }));
vi.mock('maplibre-gl/dist/maplibre-gl.css', () => ({}));
vi.mock('@/lib/maplibre', () => ({ default: { __fake: 'maplibre' } }));
vi.mock('react-map-gl/maplibre', async () => {
  const React = await import('react');
  const Map = React.forwardRef(({ children }, ref) => {
    React.useImperativeHandle(ref, () => ({}));
    return <div data-testid="map">{children}</div>;
  });
  const Marker = ({ children }) => <div data-testid="marker">{children}</div>;
  return { default: Map, Map, Marker, NavigationControl: () => null };
});

const farm = {
  name: 'SIERRA JUAREZ II',
  manufacturer: 'VESTAS',
  turbine_count: 26,
  total_capacity_mw: 117,
  city: 'Tecate',
  state: 'Baja California',
  lat: 32.563,
  lon: -116.0714,
};
const items = [
  { id: 'p1', name: 'Inspección SJ 2026', statusLabel: 'En progreso', position: { lat: farm.lat, lon: farm.lon }, farm },
  { id: 'p2', name: 'Proyecto sin parque', statusLabel: 'Planeación', position: { lat: 16.5, lon: -94.9 }, farm: null },
];

const marker = (name) => screen.getByRole('button', { name: new RegExp(name) });

describe('ActiveProjectsMap', () => {
  it('no muestra tarjeta hasta interactuar', () => {
    render(<ActiveProjectsMap items={items} />);
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('al pasar el mouse muestra la tarjeta del parque sin editar ni cerrar', () => {
    render(<ActiveProjectsMap items={items} />);
    fireEvent.mouseEnter(marker('SIERRA JUAREZ II'));
    const card = screen.getByRole('dialog', { name: 'SIERRA JUAREZ II' });
    expect(within(card).getByText('VESTAS')).toBeInTheDocument();
    expect(within(card).getByText('26')).toBeInTheDocument();
    expect(within(card).getByText(/117/)).toBeInTheDocument();
    expect(within(card).getByText('Tecate, Baja California')).toBeInTheDocument();
    expect(within(card).getByText(/Inspección SJ 2026/)).toBeInTheDocument();
    expect(within(card).queryByRole('button', { name: /Editar parque/ })).toBeNull();
    expect(within(card).queryByRole('button', { name: 'Cerrar' })).toBeNull();

    fireEvent.mouseLeave(marker('SIERRA JUAREZ II'));
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('al hacer clic la tarjeta queda fija y se cierra con la X o con Escape', () => {
    render(<ActiveProjectsMap items={items} />);
    const btn = marker('SIERRA JUAREZ II');
    fireEvent.click(btn);
    expect(btn).toHaveAttribute('aria-pressed', 'true');
    fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Cerrar' }));
    expect(screen.queryByRole('dialog')).toBeNull();

    fireEvent.click(btn);
    expect(screen.getByRole('dialog')).toBeInTheDocument();
    fireEvent.keyDown(window, { key: 'Escape' });
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('el hover de otro punto tiene prioridad sobre el fijado y al salir vuelve el fijado', () => {
    render(<ActiveProjectsMap items={items} />);
    fireEvent.click(marker('SIERRA JUAREZ II'));
    fireEvent.mouseEnter(marker('Proyecto sin parque'));
    expect(screen.getByRole('dialog', { name: 'Proyecto sin parque' })).toBeInTheDocument();
    fireEvent.mouseLeave(marker('Proyecto sin parque'));
    expect(screen.getByRole('dialog', { name: 'SIERRA JUAREZ II' })).toBeInTheDocument();
  });

  it('sin registro de parque usa el nombre del proyecto y sus coordenadas', () => {
    render(<ActiveProjectsMap items={items} />);
    fireEvent.mouseEnter(marker('Proyecto sin parque'));
    const card = screen.getByRole('dialog', { name: 'Proyecto sin parque' });
    expect(within(card).getByText('Fabricante sin definir')).toBeInTheDocument();
    expect(within(card).getByRole('link', { name: /16\.5000, -94\.9000/ })).toBeInTheDocument();
  });
});
