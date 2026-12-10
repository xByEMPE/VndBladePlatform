import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, fireEvent, within } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import '@/i18n/i18n';
import TiTicketsSection from '@/pages/panel/sections/TiTicketsSection';

const mocks = vi.hoisted(() => ({ repo: { listUrgentTickets: vi.fn(), ticketStats: vi.fn() } }));
vi.mock('@/data/repositories/ticketsRepository', () => ({ getTicketsRepository: () => mocks.repo }));

const urgent = (over = {}) => ({
  id: 't1', title: 'No abre el menú', module: 'operaciones', reporterEmail: 'ana@vindgroup.com', severity: 'urgente', status: 'abierto',
  createdAt: new Date(Date.now() - 2 * 24 * 3600 * 1000).toISOString(), ...over,
});
const renderSection = () => render(<MemoryRouter><TiTicketsSection /></MemoryRouter>);

beforeEach(() => {
  mocks.repo.listUrgentTickets.mockReset().mockResolvedValue([urgent(), urgent({ id: 't2', title: 'Se pierde la sesión' })]);
  mocks.repo.ticketStats.mockReset().mockResolvedValue({ open: 7, urgent: 2, resolvedMonth: 11 });
});

describe('Panel de TI: tickets urgentes e incidencias (datos reales)', () => {
  it('muestra los tickets urgentes con su antigüedad y un enlace al detalle', async () => {
    renderSection();
    expect(await screen.findByText('No abre el menú')).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: /Tickets urgentes/ })).toHaveTextContent('2');
    const row = screen.getByText('No abre el menú').closest('li');
    expect(within(row).getByText(/hace 2 d/)).toBeInTheDocument();
    expect(within(row).getByText(/operaciones · ana@vindgroup.com/)).toBeInTheDocument();
    expect(within(row).getByRole('link', { name: 'Abrir' })).toHaveAttribute('href', '/ti/tickets/t1');
    expect(within(row).getByText('Prioridad alta')).toBeInTheDocument();
  });

  it('muestra los 3 conteos de incidencias', async () => {
    renderSection();
    await screen.findByText('No abre el menú');
    const card = screen.getByText('Incidencias abiertas').closest('div');
    expect(card.parentElement).toHaveTextContent('7');
    expect(screen.getByText('Resueltas este mes').closest('div').parentElement).toHaveTextContent('11');
    expect(screen.getByText('Urgentes').closest('div').parentElement).toHaveTextContent('2');
  });

  it('sin tickets urgentes muestra un mensaje positivo, no "en desarrollo"', async () => {
    mocks.repo.listUrgentTickets.mockResolvedValue([]);
    mocks.repo.ticketStats.mockResolvedValue({ open: 0, urgent: 0, resolvedMonth: 0 });
    renderSection();
    expect(await screen.findByText('No hay tickets urgentes.')).toBeInTheDocument();
    expect(screen.queryByText(/se está desarrollando/)).toBeNull();
  });

  it('enlaza a la bandeja completa', async () => {
    renderSection();
    expect(await screen.findByRole('link', { name: /Ver todos los tickets/ })).toHaveAttribute('href', '/ti/tickets');
  });

  it('cargando muestra skeleton; error muestra banner con Reintentar que vuelve a consultar', async () => {
    mocks.repo.listUrgentTickets.mockImplementationOnce(() => new Promise(() => {}));
    const { unmount } = renderSection();
    expect(await screen.findByRole('status', { name: 'Cargando' })).toBeInTheDocument();
    unmount();
    mocks.repo.listUrgentTickets.mockRejectedValueOnce(new Error('permission denied')).mockResolvedValueOnce([urgent()]);
    renderSection();
    expect(await screen.findByRole('alert')).toHaveTextContent(/permission denied/);
    fireEvent.click(screen.getByRole('button', { name: 'Reintentar' }));
    expect(await screen.findByText('No abre el menú')).toBeInTheDocument();
  });

  it('si solo fallan los conteos, los tickets urgentes igual se ven', async () => {
    mocks.repo.ticketStats.mockRejectedValue(new Error('sin permiso'));
    renderSection();
    expect(await screen.findByText('No abre el menú')).toBeInTheDocument();
  });
});
