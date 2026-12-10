import React from 'react';
import { describe, it, expect, vi } from 'vitest';
import { render, screen, fireEvent } from '@testing-library/react';
import '@/i18n/i18n';
import ServiceLineBadge from './ServiceLineBadge';
import AvatarStack from './AvatarStack';
import FilterBar from './FilterBar';

describe('ServiceLineBadge', () => {
  it('muestra el texto de la línea (no solo color)', () => {
    const { unmount } = render(<ServiceLineBadge line="Palas" />);
    expect(screen.getByText('Palas')).toBeInTheDocument();
    unmount();
    render(<ServiceLineBadge line="Mantenimiento" />);
    expect(screen.getByText('Mantenimiento')).toBeInTheDocument();
  });

  it('short abrevia Mantenimiento a Mtto y conserva el nombre completo accesible', () => {
    render(<ServiceLineBadge line="Mantenimiento" short />);
    expect(screen.getByText('Mtto')).toHaveAttribute('title', 'Mantenimiento');
  });

  it('una línea desconocida o vacía no se pinta', () => {
    const { container } = render(<ServiceLineBadge line={null} />);
    expect(container).toBeEmptyDOMElement();
  });
});

describe('AvatarStack', () => {
  const p = (id, name) => ({ id, name });

  it('sin personas muestra "Sin asignar"', () => {
    render(<AvatarStack people={[]} />);
    expect(screen.getByText('Sin asignar')).toBeInTheDocument();
  });

  it('una persona: iniciales y total accesible', () => {
    render(<AvatarStack people={[p(1, 'Daniel Cruz')]} />);
    expect(screen.getByRole('group', { name: '1 técnicos asignados' })).toBeInTheDocument();
    expect(screen.getByText('DC')).toBeInTheDocument();
  });

  it('más de max muestra +N y el total completo', () => {
    render(<AvatarStack max={2} people={[p(1, 'Ana Vega'), p(2, 'Beto Ruiz'), p(3, 'Carla Soto'), p(4, 'Dan Paz')]} />);
    expect(screen.getByText('+2')).toBeInTheDocument();
    expect(screen.getByRole('group', { name: '4 técnicos asignados' })).toBeInTheDocument();
    expect(screen.queryByText('CS')).toBeNull();
  });

  it('un nombre vacío o de una palabra no rompe', () => {
    render(<AvatarStack people={[p(1, ''), p(2, 'Madonna')]} />);
    expect(screen.getByText('M')).toBeInTheDocument();
    expect(screen.getByText('?')).toBeInTheDocument();
  });
});

describe('FilterBar', () => {
  const setup = (over = {}) => {
    const onSearch = vi.fn();
    const onLine = vi.fn();
    render(
      <FilterBar
        search={{ value: '', onChange: onSearch, label: 'Buscar proyecto' }}
        segments={[{
          label: 'Línea', value: 'Todas', onChange: onLine,
          options: [{ value: 'Todas', label: 'Todas' }, { value: 'Palas', label: 'Palas' }, { value: 'Mantenimiento', label: 'Mantenimiento', disabled: true }],
        }]}
        {...over}
      />,
    );
    return { onSearch, onLine };
  };

  it('el campo de búsqueda llama onChange', () => {
    const { onSearch } = setup();
    fireEvent.change(screen.getByRole('searchbox', { name: 'Buscar proyecto' }), { target: { value: 'drone' } });
    expect(onSearch).toHaveBeenCalledWith('drone');
  });

  it('el segmento marca la opción activa con aria-pressed y cambia al hacer clic', () => {
    const { onLine } = setup();
    expect(screen.getByRole('button', { name: 'Todas' })).toHaveAttribute('aria-pressed', 'true');
    fireEvent.click(screen.getByRole('button', { name: 'Palas' }));
    expect(onLine).toHaveBeenCalledWith('Palas');
  });

  it('una opción deshabilitada no dispara onChange', () => {
    const { onLine } = setup();
    const btn = screen.getByRole('button', { name: 'Mantenimiento' });
    expect(btn).toBeDisabled();
    fireEvent.click(btn);
    expect(onLine).not.toHaveBeenCalled();
  });

  it('sin búsqueda ni segmentos renderiza solo children', () => {
    render(<FilterBar><p>extra</p></FilterBar>);
    expect(screen.getByText('extra')).toBeInTheDocument();
  });
});
