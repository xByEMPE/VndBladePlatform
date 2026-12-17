import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, fireEvent, within, waitFor } from '@testing-library/react';
import { MemoryRouter, Routes, Route } from 'react-router-dom';
import '@/i18n/i18n';
import TicketDetailPage from './TicketDetailPage';

const mocks = vi.hoisted(() => ({
  repo: { getTicket: vi.fn(), listComments: vi.fn(), addComment: vi.fn(), updateTicket: vi.fn(), listAssignees: vi.fn(), listAttachments: vi.fn(), getAttachmentUrl: vi.fn() },
  me: 'me-user-id',
  role: 'ti_lead',
}));
vi.mock('@/contexts/PermissionsContext', () => ({ usePermissions: () => ({ realRoleKey: mocks.role }) }));
vi.mock('@/data/repositories/ticketsRepository', () => ({
  getTicketsRepository: () => mocks.repo,
  folioLabel: (n) => (n ? `TCK-${String(n).padStart(4, '0')}` : '—'),
}));
vi.mock('@/lib/supabase', () => ({ supabase: { auth: { getUser: async () => ({ data: { user: { id: mocks.me } } }) } } }));

const ID = '11111111-1111-4111-8111-111111111111';
const ticket = (over = {}) => ({
  id: ID, folio: 7, title: 'No abre el menú', description: 'Al hacer clic no pasa nada', module: 'operaciones', route: '/operaciones/proyectos',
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
  mocks.role = 'ti_lead';
  mocks.repo.getTicket.mockReset().mockResolvedValue(ticket());
  mocks.repo.listComments.mockReset().mockResolvedValue(comments);
  mocks.repo.addComment.mockReset().mockResolvedValue('c-new');
  mocks.repo.listAttachments.mockReset().mockResolvedValue([]);
  mocks.repo.getAttachmentUrl.mockReset().mockResolvedValue('data:image/png;base64,AAA=');
  mocks.repo.listAssignees.mockReset().mockResolvedValue([
    { id: 'dev-ana', name: 'Ana Dev' }, { id: 'dev-enrique', name: 'Enrique Dev' }, { id: mocks.me, name: 'Mi Cuenta' },
  ]);
  // El repo recibe columnas de la base (assigned_to) y devuelve el ticket ya mapeado (assignedTo)
  mocks.repo.updateTicket.mockReset().mockImplementation(async (id, patch) =>
    ticket(Object.fromEntries(Object.entries(patch).map(([k, v]) => [k === 'assigned_to' ? 'assignedTo' : k, v]))));
});

describe('TicketDetailPage', () => {
  it('muestra título, descripción, parte del sistema, reportante, rol y severidad/estado actuales', async () => {
    renderAt();
    expect(await screen.findByRole('heading', { level: 1, name: 'No abre el menú' })).toBeInTheDocument();
    expect(screen.getByText('Al hacer clic no pasa nada')).toBeInTheDocument();
    expect(screen.getByText('operaciones')).toBeInTheDocument();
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
    // por defecto el comentario es público y sin archivos
    await waitFor(() => expect(mocks.repo.addComment).toHaveBeenCalledWith(ID, 'Lo reviso hoy', { internal: false, attachments: [] }));
    await waitFor(() => expect(mocks.repo.listComments).toHaveBeenCalledTimes(2));
    expect(screen.getByLabelText('Escribe un comentario')).toHaveValue('');
  });

  it('una nota interna (solo TI) se envía marcada y la casilla se desmarca al enviar', async () => {
    renderAt();
    await screen.findByRole('list', { name: 'Comentarios' });
    fireEvent.change(screen.getByLabelText('Escribe un comentario'), { target: { value: 'Revisar la clave del mapa' } });
    fireEvent.click(screen.getByRole('checkbox', { name: /Nota interna/ }));
    fireEvent.click(screen.getByRole('button', { name: 'Comentar' }));
    await waitFor(() => expect(mocks.repo.addComment).toHaveBeenCalledWith(ID, 'Revisar la clave del mapa', { internal: true, attachments: [] }));
    await waitFor(() => expect(screen.getByRole('checkbox', { name: /Nota interna/ })).not.toBeChecked());
  });

  it('las notas internas salen marcadas y los adjuntos del reporte y de los comentarios se listan', async () => {
    mocks.repo.listComments.mockResolvedValue([
      { id: 'c1', body: 'Pública', authorId: 'u9', authorName: 'Ana', isInternal: false, createdAt: '2026-12-08T11:00:00Z' },
      { id: 'c2', body: 'Solo TI', authorId: 'u9', authorName: 'Ana', isInternal: true, createdAt: '2026-12-08T12:00:00Z' },
    ]);
    mocks.repo.listAttachments.mockResolvedValue([
      { id: 'a1', commentId: null, fileName: 'captura.png', mimeType: 'image/png', sizeBytes: 2048, createdAt: 'x' },
      { id: 'a2', commentId: 'c2', fileName: 'log.txt', mimeType: 'text/plain', sizeBytes: 100, createdAt: 'y' },
    ]);
    renderAt();
    const thread = await screen.findByRole('list', { name: 'Comentarios' });
    expect(within(thread).getByText('Nota interna')).toBeInTheDocument();
    expect(within(thread).getByText('log.txt')).toBeInTheDocument(); // adjunto del comentario, dentro del hilo
    expect(screen.getByText('captura.png')).toBeInTheDocument(); // adjunto del reporte, fuera del hilo
    expect(screen.getByText('TCK-0007')).toBeInTheDocument(); // folio en el encabezado
  });

  it('en el reporte, la foto (adjunto) va ANTES que la descripción', async () => {
    mocks.repo.listAttachments.mockResolvedValue([{ id: 'a1', commentId: null, fileName: 'captura.png', mimeType: 'image/png', sizeBytes: 2048, createdAt: 'x' }]);
    renderAt();
    const attachment = await screen.findByText('captura.png');
    const description = screen.getByText('Al hacer clic no pasa nada');
    expect(attachment.compareDocumentPosition(description) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
  });

  it('el estado «Esperando al usuario» existe en el selector de TI', async () => {
    renderAt();
    await screen.findByRole('heading', { level: 1 });
    expect(within(screen.getByLabelText('Estado')).getByRole('option', { name: 'Esperando al usuario' })).toHaveValue('esperando_usuario');
  });

  it('un comentario vacío no se envía y avisa', async () => {
    renderAt();
    await screen.findByRole('list', { name: 'Comentarios' });
    fireEvent.click(screen.getByRole('button', { name: 'Comentar' }));
    expect(screen.getByRole('alert')).toHaveTextContent(/Escribe un comentario/);
    expect(mocks.repo.addComment).not.toHaveBeenCalled();
  });

  const save = () => fireEvent.click(screen.getByRole('button', { name: 'Guardar' }));
  const ready = async () => {
    renderAt();
    await screen.findByRole('heading', { level: 1 });
    await waitFor(() => expect(within(screen.getByLabelText('Asignado a')).getAllByRole('option').length).toBeGreaterThan(1));
  };

  it('cambiar estado o severidad NO guarda solo: «Guardar» está apagado hasta que hay un cambio', async () => {
    await ready();
    expect(screen.getByRole('button', { name: 'Guardar' })).toBeDisabled();
    fireEvent.change(screen.getByLabelText('Estado'), { target: { value: 'en_proceso' } });
    expect(mocks.repo.updateTicket).not.toHaveBeenCalled();
    expect(screen.getByRole('button', { name: 'Guardar' })).toBeEnabled();
    fireEvent.change(screen.getByLabelText('Estado'), { target: { value: 'abierto' } }); // vuelve al valor guardado
    expect(screen.getByRole('button', { name: 'Guardar' })).toBeDisabled();
  });

  it('Guardar envía en UNA sola llamada solo los campos que cambiaron y deja el botón apagado', async () => {
    await ready();
    fireEvent.change(screen.getByLabelText('Estado'), { target: { value: 'en_proceso' } });
    fireEvent.change(screen.getByLabelText('Severidad'), { target: { value: 'urgente' } });
    save();
    await waitFor(() => expect(mocks.repo.updateTicket).toHaveBeenCalledTimes(1));
    expect(mocks.repo.updateTicket).toHaveBeenCalledWith(ID, { status: 'en_proceso', severity: 'urgente' });
    await waitFor(() => expect(screen.getByRole('button', { name: 'Guardar' })).toBeDisabled());
    expect(screen.getByLabelText('Estado')).toHaveValue('en_proceso');
  });

  it('el Master Dev guarda estado, severidad y asignación juntos con el mismo botón', async () => {
    await ready();
    fireEvent.change(screen.getByLabelText('Estado'), { target: { value: 'esperando_usuario' } });
    fireEvent.change(screen.getByLabelText('Severidad'), { target: { value: 'baja' } });
    fireEvent.change(screen.getByLabelText('Asignado a'), { target: { value: 'dev-enrique' } });
    save();
    await waitFor(() => expect(mocks.repo.updateTicket).toHaveBeenCalledWith(ID, { status: 'esperando_usuario', severity: 'baja', assigned_to: 'dev-enrique' }));
  });

  it('«Asignado a» lista a TODOS los devs activos (y «Sin asignar»), con «tú» en el usuario actual', async () => {
    await ready();
    const select = screen.getByLabelText('Asignado a');
    expect(within(select).getAllByRole('option').map((o) => o.textContent)).toEqual(['Sin asignar', 'Ana Dev', 'Enrique Dev', 'Mi Cuenta (tú)']);
    expect(select).toHaveValue('');
  });

  it('el Master Dev elige a alguien y «Guardar» lo asigna; «Sin asignar» + Guardar lo libera', async () => {
    await ready();
    fireEvent.change(screen.getByLabelText('Asignado a'), { target: { value: 'dev-enrique' } });
    expect(mocks.repo.updateTicket).not.toHaveBeenCalled();
    save();
    await waitFor(() => expect(mocks.repo.updateTicket).toHaveBeenCalledWith(ID, { assigned_to: 'dev-enrique' }));
    await waitFor(() => expect(screen.getByLabelText('Asignado a')).toHaveValue('dev-enrique'));
    fireEvent.change(screen.getByLabelText('Asignado a'), { target: { value: '' } });
    save();
    await waitFor(() => expect(mocks.repo.updateTicket).toHaveBeenLastCalledWith(ID, { assigned_to: null }));
  });

  it('un desarrollador que NO es Master Dev: «Asignado a» bloqueado con el aviso, y Guardar nunca manda assigned_to', async () => {
    mocks.role = 'ti_dev';
    mocks.repo.getTicket.mockResolvedValue(ticket({ assignedTo: 'dev-ana' }));
    await ready();
    expect(screen.getByLabelText('Asignado a')).toBeDisabled();
    expect(screen.getByLabelText('Asignado a')).toHaveValue('dev-ana');
    expect(screen.getByText('Solo el Master Dev asigna tickets.')).toBeInTheDocument();
    // sí cambia estado y severidad, con el mismo botón
    expect(screen.getByLabelText('Estado')).toBeEnabled();
    fireEvent.change(screen.getByLabelText('Estado'), { target: { value: 'en_proceso' } });
    fireEvent.change(screen.getByLabelText('Severidad'), { target: { value: 'urgente' } });
    save();
    await waitFor(() => expect(mocks.repo.updateTicket).toHaveBeenCalledWith(ID, { status: 'en_proceso', severity: 'urgente' }));
    expect(mocks.repo.updateTicket.mock.calls[0][1]).not.toHaveProperty('assigned_to');
  });

  it('si la actualización falla muestra el error y deja lo elegido pendiente para reintentar', async () => {
    mocks.repo.updateTicket.mockRejectedValue(new Error('No tienes permiso para actualizar este ticket'));
    await ready();
    fireEvent.change(screen.getByLabelText('Estado'), { target: { value: 'cerrado' } });
    save();
    expect(await screen.findByRole('alert')).toHaveTextContent(/No tienes permiso/);
    expect(screen.getByLabelText('Estado')).toHaveValue('cerrado');
    expect(screen.getByRole('button', { name: 'Guardar' })).toBeEnabled();
  });

  it('si quien lo atiende ya no es dev activo, sigue visible como «Asignado a otra persona»', async () => {
    mocks.repo.getTicket.mockResolvedValue(ticket({ assignedTo: 'ex-dev' }));
    renderAt();
    await screen.findByRole('heading', { level: 1 });
    expect(await screen.findByRole('option', { name: 'Asignado a otra persona' })).toBeInTheDocument();
    expect(screen.getByLabelText('Asignado a')).toHaveValue('ex-dev');
  });

  it('si la lista de devs no carga, el ticket sigue usable (solo «Sin asignar»)', async () => {
    mocks.repo.listAssignees.mockRejectedValue(new Error('x'));
    renderAt();
    await screen.findByRole('heading', { level: 1 });
    expect(within(screen.getByLabelText('Asignado a')).getAllByRole('option')).toHaveLength(1);
    expect(screen.getByRole('button', { name: 'Guardar' })).toBeDisabled();
  });

  it('ya no existe «Asignármelo» ni «Asignar» ni el dato «Pantalla»; se ve la «Parte del sistema»', async () => {
    renderAt();
    await screen.findByRole('heading', { level: 1 });
    expect(screen.queryByRole('button', { name: 'Asignármelo' })).toBeNull();
    expect(screen.queryByRole('button', { name: 'Asignar' })).toBeNull();
    expect(screen.queryByText('Pantalla')).toBeNull();
    expect(screen.getByText('Parte del sistema')).toBeInTheDocument();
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
