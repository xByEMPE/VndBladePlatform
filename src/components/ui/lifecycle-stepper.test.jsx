import React from 'react';
import { describe, it, expect } from 'vitest';
import { render, screen, within } from '@testing-library/react';
import '@/i18n/i18n';
import LifecycleStepper, { LIFECYCLE_STEPS } from './LifecycleStepper';

describe('LifecycleStepper', () => {
  it('tiene los 6 pasos del spec en orden', () => {
    expect(LIFECYCLE_STEPS).toEqual(['planeacion', 'aprobado', 'documental', 'movilizacion', 'ejecucion', 'concluido']);
  });

  it('marca hechos, actual y pendientes con texto además de color', () => {
    render(<LifecycleStepper current="movilizacion" dates={{ planeacion: '2 oct' }} />);
    const items = within(screen.getByRole('list')).getAllByRole('listitem');
    expect(items).toHaveLength(6);
    expect(items[0]).toHaveTextContent('Planeación');
    expect(items[0]).toHaveTextContent('2 oct');
    expect(items[0]).toHaveTextContent('Completado');
    expect(items[3]).toHaveAttribute('aria-current', 'step');
    expect(items[3]).toHaveTextContent('Movilización ≤15 días');
    expect(items[3]).toHaveTextContent('Actual');
    expect(items[5]).toHaveTextContent('Pendiente');
    expect(items.filter((i) => i.hasAttribute('aria-current'))).toHaveLength(1);
  });

  it('aside pausado se muestra aparte y conserva el paso actual', () => {
    render(<LifecycleStepper current="ejecucion" aside="pausado" />);
    expect(screen.getByText('Pausado')).toBeInTheDocument();
    expect(screen.getAllByRole('listitem').find((i) => i.hasAttribute('aria-current'))).toHaveTextContent('En ejecución');
  });

  it('current desconocido (o legado) no lanza y no marca ningún paso', () => {
    render(<LifecycleStepper current="legado" />);
    expect(screen.getAllByRole('listitem').filter((i) => i.hasAttribute('aria-current'))).toHaveLength(0);
    expect(screen.getAllByText('Pendiente')).toHaveLength(6);
  });

  it('concluido marca los 6 pasos como completados y ninguno como actual', () => {
    render(<LifecycleStepper current="concluido" />);
    expect(screen.getAllByText('Completado')).toHaveLength(6);
    expect(screen.getAllByRole('listitem').filter((i) => i.hasAttribute('aria-current'))).toHaveLength(0);
  });
});
