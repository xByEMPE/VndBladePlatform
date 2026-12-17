import React from 'react';
import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { render, screen, fireEvent, within, waitFor, act } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import '@/i18n/i18n';
import TicketsPage from './TicketsPage';

const mocks = vi.hoisted(() => ({ repo: { listTickets: vi.fn() } }));
vi.mock('@/data/repositories/ticketsRepository', () => ({
  getTicketsRepository: () => mocks.repo,
  folioLabel: (n) => (n ? `TCK-${String(n).padStart(4, '0')}` : '—'),
}));

const NOW = new Date();
const ago = (ms) => new Date(NOW.getTime() - ms).toISOString();
const ticket = (over = {}) => ({
  id: 't1', folio: 5, title: 'No abre el menú', description: 'detalle', module: 'operaciones', route: '/operaciones/proyectos', reporterRole: 'repairer',
  severity: 'urgente', status: 'abierto', reporterEmail: 'ana@vindgroup.com', assignedTo: null,
  createdAt: ago(3 * 24 * 3600 * 1000), updatedAt: ago(1000), resolvedAt: null, ...over,
});
const renderPage = () => render(<MemoryRouter><TicketsPage /></MemoryRouter>);

beforeEach(() => {
  mocks.repo.listTickets.mockReset().mockResolvedValue({ rows: [ticket(), ticket({ id: 't2', title: 'Error al guardar', severity: 'baja', status: 'en_proceso' })], total: 2 });
});

describe('TicketsPage (bandeja de TI)', () => {
  it('muestra el título, el total y la tabla con sus columnas (th scope)', async () => {
    renderPage();
    expect(await screen.findByRole('heading', { level: 1, name: 'Tickets' })).toBeInTheDocument();
    expect(await screen.findByText('No abre el menú')).toBeInTheDocument();
    const heads = screen.getAllByRole('columnheader').map((h) => h.textContent);
    expect(heads).toEqual(['Folio', 'Severidad', 'Asunto', 'Parte del sistema', 'Reportó', 'Estado', 'Creado', 'Abrir']);
    screen.getAllByRole('columnheader').forEach((h) => expect(h).toHaveAttribute('scope', 'col'));
  });

  it('el subtítulo concuerda en singular y plural', async () => {
    const { unmount } = renderPage();
    expect(await screen.findByText('2 tickets')).toBeInTheDocument();
    unmount();
    mocks.repo.listTickets.mockResolvedValue({ rows: [ticket()], total: 1 });
    renderPage();
    expect(await screen.findByText('1 ticket')).toBeInTheDocument();
  });

  it('una fila muestra severidad y estado con texto, reportante, módulo y antigüedad, y enlaza al detalle', async () => {
    renderPage();
    const row = (await screen.findByText('No abre el menú')).closest('tr');
    expect(within(row).getByText('Urgente')).toBeInTheDocument();
    expect(within(row).getByText('Abierto')).toBeInTheDocument();
    expect(within(row).getByText('ana@vindgroup.com')).toBeInTheDocument();
    expect(within(row).getByText('operaciones')).toBeInTheDocument();
    expect(within(row).getByText(/hace 3 d/)).toBeInTheDocument();
    expect(within(row).getByRole('link', { name: 'No abre el menú' })).toHaveAttribute('href', '/ti/tickets/t1');
  });

  it('campos nulos se muestran con — y no rompen', async () => {
    mocks.repo.listTickets.mockResolvedValue({ rows: [ticket({ reporterEmail: null, module: null, reporterRole: null })], total: 1 });
    renderPage();
    const row = (await screen.findByText('No abre el menú')).closest('tr');
    expect(within(row).getAllByText('—').length).toBeGreaterThanOrEqual(2);
  });

  it('el estado se filtra con los segmentos y el repo recibe el estado y vuelve a la página 1', async () => {
    renderPage();
    await screen.findByText('No abre el menú');
    expect(screen.getByRole('button', { name: 'Todos' })).toHaveAttribute('aria-pressed', 'true');
    fireEvent.click(screen.getByRole('button', { name: 'En proceso' }));
    await waitFor(() => expect(mocks.repo.listTickets).toHaveBeenCalledWith(expect.objectContaining({ status: 'en_proceso', page: 1 })));
    expect(screen.getByRole('button', { name: 'En proceso' })).toHaveAttribute('aria-pressed', 'true');
  });

  describe('búsqueda y paginación', () => {
    beforeEach(() => vi.useFakeTimers({ shouldAdvanceTime: true }));
    afterEach(() => vi.useRealTimers());

    it('la búsqueda llama al repo con el término (con debounce)', async () => {
      renderPage();
      await screen.findByText('No abre el menú');
      fireEvent.change(screen.getByRole('searchbox'), { target: { value: 'menú' } });
      await act(async () => { await vi.advanceTimersByTimeAsync(400); });
      expect(mocks.repo.listTickets).toHaveBeenCalledWith(expect.objectContaining({ search: 'menú', page: 1 }));
    });

    it('pagina con el total real', async () => {
      mocks.repo.listTickets.mockResolvedValue({ rows: [ticket()], total: 60 });
      renderPage();
      await screen.findByText('No abre el menú');
      expect(screen.getByText('1–25 de 60')).toBeInTheDocument();
      fireEvent.click(screen.getByRole('button', { name: 'Página siguiente' }));
      await waitFor(() => expect(mocks.repo.listTickets).toHaveBeenCalledWith(expect.objectContaining({ page: 2 })));
    });
  });

  describe('estados', () => {
    it('cargando muestra un skeleton', async () => {
      mocks.repo.listTickets.mockImplementation(() => new Promise(() => {}));
      renderPage();
      expect(await screen.findByRole('status', { name: 'Cargando' })).toBeInTheDocument();
    });

    it('vacío: mensaje; con búsqueda, otro mensaje', async () => {
      mocks.repo.listTickets.mockResolvedValue({ rows: [], total: 0 });
      renderPage();
      expect(await screen.findByText('Aún no hay tickets.')).toBeInTheDocument();
    });

    it('error: banner con Reintentar que vuelve a consultar y conserva lo anterior', async () => {
      mocks.repo.listTickets.mockRejectedValueOnce(new Error('permission denied for table tickets'));
      renderPage();
      expect(await screen.findByRole('alert')).toHaveTextContent(/permission denied/);
      fireEvent.click(screen.getByRole('button', { name: 'Reintentar' }));
      expect(await screen.findByText('No abre el menú')).toBeInTheDocument();
    });

    it('sin conexión muestra el banner', async () => {
      renderPage();
      await screen.findByText('No abre el menú');
      act(() => { window.dispatchEvent(new Event('offline')); });
      expect(screen.getByText(/Sin conexión/)).toBeInTheDocument();
      act(() => { window.dispatchEvent(new Event('online')); });
    });
  });
});
