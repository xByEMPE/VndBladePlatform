import React from 'react';
import { describe, it, expect, vi } from 'vitest';
import { render, screen, fireEvent, act } from '@testing-library/react';
import '@/i18n/i18n';
import PageState from './PageState';
import Skeleton from './Skeleton';
import InDevelopment from './InDevelopment';
import OfflineBanner from './OfflineBanner';

describe('PageState', () => {
  const base = { skeleton: <div>forma-final</div>, empty: <div>sin-datos</div> };

  it('cargando muestra el skeleton, no el contenido', () => {
    render(<PageState status="loading" {...base}><p>contenido</p></PageState>);
    expect(screen.getByText('forma-final')).toBeInTheDocument();
    expect(screen.queryByText('contenido')).toBeNull();
  });

  it('vacío muestra el estado vacío', () => {
    render(<PageState status="empty" {...base}><p>contenido</p></PageState>);
    expect(screen.getByText('sin-datos')).toBeInTheDocument();
  });

  it('error muestra un banner con role=alert y Reintentar llama onRetry', () => {
    const onRetry = vi.fn();
    render(<PageState status="error" error="Falló la consulta" onRetry={onRetry} {...base}><p>contenido</p></PageState>);
    expect(screen.getByRole('alert')).toHaveTextContent('Falló la consulta');
    fireEvent.click(screen.getByRole('button', { name: /Reintentar/ }));
    expect(onRetry).toHaveBeenCalledTimes(1);
  });

  it('error conserva el contenido previo cuando keepPrevious', () => {
    render(<PageState status="error" keepPrevious onRetry={() => {}} {...base}><p>contenido</p></PageState>);
    expect(screen.getByRole('alert')).toBeInTheDocument();
    expect(screen.getByText('contenido')).toBeInTheDocument();
  });

  it('listo muestra el contenido', () => {
    render(<PageState status="ready" {...base}><p>contenido</p></PageState>);
    expect(screen.getByText('contenido')).toBeInTheDocument();
  });
});

describe('Skeleton', () => {
  it('es decorativo para lectores de pantalla', () => {
    const { container } = render(<Skeleton lines={3} />);
    expect(container.firstChild).toHaveAttribute('aria-hidden', 'true');
    expect(container.querySelectorAll('[data-skeleton-line]')).toHaveLength(3);
  });
});

describe('OfflineBanner', () => {
  it('aparece al disparar el evento offline y desaparece con online', () => {
    render(<OfflineBanner />);
    expect(screen.queryByRole('status')).toBeNull();
    act(() => { window.dispatchEvent(new Event('offline')); });
    expect(screen.getByRole('status')).toHaveTextContent(/Sin conexión/);
    act(() => { window.dispatchEvent(new Event('online')); });
    expect(screen.queryByRole('status')).toBeNull();
  });
});

describe('InDevelopment', () => {
  it('es accesible (role=status) y dice que se está desarrollando', () => {
    render(<InDevelopment title="Reportes diarios" description="Aquí verás los reportes." />);
    const box = screen.getByRole('status');
    expect(box).toHaveTextContent('Reportes diarios');
    expect(box).toHaveTextContent(/se está desarrollando/i);
    expect(box).toHaveTextContent('Aquí verás los reportes.');
  });
});
