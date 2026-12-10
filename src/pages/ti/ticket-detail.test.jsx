import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, fireEvent, within, waitFor } from '@testing-library/react';
import { MemoryRouter, Routes, Route } from 'react-router-dom';
import '@/i18n/i18n';
import TicketDetailPage from './TicketDetailPage';

const mocks = vi.hoisted(() => ({
  repo: { getTicket: vi.fn(), listComments: vi.fn(), addComment: vi.fn(), updateTicket: vi.fn(), listAssignees: vi.fn() },
  me: 'me-user-id',
}));
vi.mock('@/data/repositories/ticketsRepository', () => ({ getTicketsRepository: () => mocks.repo }));
vi.mock('@/lib/supabase', () => ({ supabase: { auth: { getUser: async () => ({ data: { user: { id: mocks.me } } }) } } }));

const ID = '11111111-1111-4111-8111-111111111111';
const ticket = (over = {}) => ({
  id: ID, title: 'No abre el menú', description: 'Al hacer clic no pasa nada', module: 'operaciones', route: '/operaciones/proyectos',
  reporterRole: 'repairer', severity: 'alta', status: 'abierto', reporterEmail: 'ana@vindgroup.com', assignedTo: null,
  createdAt: '2026-12-08T10:00:00Z', updatedAt: '2026-12-08T10:00:00Z', resolvedAt: null, ...over,
});
const comments = [{ id: 'c1', body: 'Me pasa en Chrome', authorName: 'Ana Vega', createdAt: '2026-12-08T11:00:00Z' }];

const renderAt = (path = `/ti/tickets/${ID}`) =>
  render(
    <MemoryRouter initialEntries={[path]}>
      <Routes>
        <Route path="/ti/tickets/:id" element={<TicketDetailPage />} />
        <Route path="/ti/tickets" element={<p>bandeja</p>} />
      </Routes>
    </MemoryRouter>,
  );

beforeEach(() => {
  mocks.repo.getTicket.mockReset().mockResolvedValue(ticket());
  mocks.repo.listComments.mockReset().mockResolvedValue(comments);
  mocks.repo.addComment.mockReset().mockResolvedValue(undefined);
  mocks.repo.listAssignees.mockReset().mockResolvedValue([
    { id: 'dev-ana', name: 'Ana Dev' }, { id: 'dev-enrique', name: 'Enrique Dev' }, { id: mocks.me, name: 'Mi Cuenta' },
  ]);
  // El repo recibe columnas de la base (assigned_to) y devuelve el ticket ya mapeado (assignedTo)
  mocks.repo.updateTicket.mockReset().mockImplementation(async (id, patch) =>
    ticket(Object.fromEntries(Object.entries(patch).map(([k, v]) => [k === 'assigned_to' ? 'assignedTo' : k, v]))));
});

describe('TicketDetailPage', () => {
  it('muestra título, descripción, pantalla, reportante, rol y severidad/estado actuales', async () => {
    renderAt();
    expect(await screen.findByRole('heading', { level: 1, name: 'No abre el menú' })).toBeInTheDocument();
    expect(screen.getByText('Al hacer clic no pasa nada')).toBeInTheDocument();
    expect(screen.getByText('/operaciones/proyectos')).toBeInTheDocument();
    expect(screen.getByText('ana@vindgroup.com')).toBeInTheDocument();
    expect(screen.getByText('Técnico')).toBeInTheDocument();
    expect(screen.getByLabelText('Estado')).toHaveValue('abierto');
    expect(screen.getByLabelText('Severidad')).toHaveValue('alta');
  });

  it('lista los comentarios con su autor', async () => {
    renderAt();
    const list = await screen.findByRole('list', { name: 'Comentarios' });
    expect(within(list).getByText('Me pasa en Chrome')).toBeInTheDocument();
    expect(within(list).getByText('Ana Vega')).toBeInTheDocument();
  });

  it('agregar un comentario lo envía, limpia el campo y recarga la lista', async () => {
    renderAt();
    await screen.findByRole('list', { name: 'Comentarios' });
    fireEvent.change(screen.getByLabelText('Escribe un comentario'), { target: { value: '  Lo reviso hoy  ' } });
    fireEvent.click(screen.getByRole('button', { name: 'Comentar' }));
    await waitFor(() => expect(mocks.repo.addComment).toHaveBeenCalledWith(ID, 'Lo reviso hoy'));
    await waitFor(() => expect(mocks.repo.listComments).toHaveBeenCalledTimes(2));
    expect(screen.getByLabelText('Escribe un comentario')).toHaveValue('');
  });

  it('un comentario vacío no se envía y avisa', async () => {
    renderAt();
    await screen.findByRole('list', { name: 'Comentarios' });
    fireEvent.click(screen.getByRole('button', { name: 'Comentar' }));
    expect(screen.getByRole('alert')).toHaveTextContent(/Escribe un comentario/);
    expect(mocks.repo.addComment).not.toHaveBeenCalled();
  });

  it('TI cambia el estado y la severidad: el repo recibe solo ese campo y la pantalla se actualiza', async () => {
    renderAt();
    await screen.findByRole('heading', { level: 1 });
    fireEvent.change(screen.getByLabelText('Estado'), { target: { value: 'en_proceso' } });
    await waitFor(() => expect(mocks.repo.updateTicket).toHaveBeenCalledWith(ID, { status: 'en_proceso' }));
    await waitFor(() => expect(screen.getByLabelText('Estado')).toHaveValue('en_proceso'));
    fireEvent.change(screen.getByLabelText('Severidad'), { target: { value: 'urgente' } });
    await waitFor(() => expect(mocks.repo.updateTicket).toHaveBeenCalledWith(ID, { severity: 'urgente' }));
  });

  it('«Asignado a» lista a TODOS los devs activos (y «Sin asignar»), con «tú» en el usuario actual', async () => {
    renderAt();
    await screen.findByRole('heading', { level: 1 });
    const select = screen.getByLabelText('Asignado a');
    await waitFor(() => expect(within(select).getAllByRole('option')).toHaveLength(4));
    expect(within(select).getAllByRole('option').map((o) => o.textContent)).toEqual(['Sin asignar', 'Ana Dev', 'Enrique Dev', 'Mi Cuenta (tú)']);
    expect(select).toHaveValue('');
  });

  it('elegir a otra persona del selector asigna a esa persona; «Sin asignar» lo libera', async () => {
    renderAt();
    await screen.findByRole('heading', { level: 1 });
    const select = screen.getByLabelText('Asignado a');
    await waitFor(() => expect(within(select).getAllByRole('option')).toHaveLength(4));
    fireEvent.change(select, { target: { value: 'dev-enrique' } });
    await waitFor(() => expect(mocks.repo.updateTicket).toHaveBeenCalledWith(ID, { assigned_to: 'dev-enrique' }));
    await waitFor(() => expect(screen.getByLabelText('Asignado a')).toHaveValue('dev-enrique'));
    fireEvent.change(screen.getByLabelText('Asignado a'), { target: { value: '' } });
    await waitFor(() => expect(mocks.repo.updateTicket).toHaveBeenCalledWith(ID, { assigned_to: null }));
  });

  it('Asignármelo asigna al usuario actual y desaparece cuando ya es tuyo', async () => {
    renderAt();
    await screen.findByRole('heading', { level: 1 });
    fireEvent.click(screen.getByRole('button', { name: 'Asignármelo' }));
    await waitFor(() => expect(mocks.repo.updateTicket).toHaveBeenCalledWith(ID, { assigned_to: mocks.me }));
    await waitFor(() => expect(screen.getByLabelText('Asignado a')).toHaveValue(mocks.me));
    expect(screen.queryByRole('button', { name: 'Asignármelo' })).toBeNull();
  });

  it('si quien lo atiende ya no es dev activo, sigue visible como «Asignado a otra persona»', async () => {
    mocks.repo.getTicket.mockResolvedValue(ticket({ assignedTo: 'ex-dev' }));
    renderAt();
    await screen.findByRole('heading', { level: 1 });
    expect(await screen.findByRole('option', { name: 'Asignado a otra persona' })).toBeInTheDocument();
    expect(screen.getByLabelText('Asignado a')).toHaveValue('ex-dev');
  });

  it('si la lista de devs no carga, el ticket sigue usable con Asignármelo', async () => {
    mocks.repo.listAssignees.mockRejectedValue(new Error('x'));
    renderAt();
    await screen.findByRole('heading', { level: 1 });
    expect(screen.getByRole('button', { name: 'Asignármelo' })).toBeEnabled();
  });

  it('si la actualización falla muestra el error y deja el valor anterior', async () => {
    mocks.repo.updateTicket.mockRejectedValue(new Error('No tienes permiso para actualizar este ticket'));
    renderAt();
    await screen.findByRole('heading', { level: 1 });
    fireEvent.change(screen.getByLabelText('Estado'), { target: { value: 'cerrado' } });
    expect(await screen.findByRole('alert')).toHaveTextContent(/No tienes permiso/);
    expect(screen.getByLabelText('Estado')).toHaveValue('abierto');
  });

  it('un ticket resuelto muestra su fecha de resolución', async () => {
    mocks.repo.getTicket.mockResolvedValue(ticket({ status: 'resuelto', resolvedAt: '2026-12-09T15:00:00Z' }));
    renderAt();
    expect(await screen.findByText(/Resuelto el/)).toBeInTheDocument();
  });

  it('id inexistente o no-UUID → "no encontrado" con enlace a la bandeja, sin skeleton infinito', async () => {
    mocks.repo.getTicket.mockResolvedValue(null);
    renderAt('/ti/tickets/no-es-uuid');
    expect(await screen.findByText('No encontramos este ticket.')).toBeInTheDocument();
    expect(screen.getByRole('link', { name: /Volver a Tickets/ })).toHaveAttribute('href', '/ti/tickets');
    expect(screen.queryByRole('status', { name: 'Cargando' })).toBeNull();
  });

  it('cargando muestra skeleton; error muestra Reintentar', async () => {
    mocks.repo.getTicket.mockImplementationOnce(() => new Promise(() => {}));
    const { unmount } = renderAt();
    expect(await screen.findByRole('status', { name: 'Cargando' })).toBeInTheDocument();
    unmount();
    mocks.repo.getTicket.mockRejectedValueOnce(new Error('permission denied')).mockResolvedValueOnce(ticket());
    renderAt();
    expect(await screen.findByRole('alert')).toHaveTextContent(/permission denied/);
    fireEvent.click(screen.getByRole('button', { name: 'Reintentar' }));
    expect(await screen.findByRole('heading', { level: 1, name: 'No abre el menú' })).toBeInTheDocument();
  });

  it('si fallan solo los comentarios, el ticket se ve y se avisa', async () => {
    mocks.repo.listComments.mockRejectedValue(new Error('no se pudieron cargar'));
    renderAt();
    expect(await screen.findByRole('heading', { level: 1, name: 'No abre el menú' })).toBeInTheDocument();
    expect(await screen.findByText(/No se pudieron cargar los comentarios/)).toBeInTheDocument();
  });
});
