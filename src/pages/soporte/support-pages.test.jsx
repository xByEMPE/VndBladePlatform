import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, fireEvent, within, waitFor } from '@testing-library/react';
import { MemoryRouter, Routes, Route, useLocation } from 'react-router-dom';
import '@/i18n/i18n';
import SupportPortalPage from './SupportPortalPage';
import SupportNewTicketPage from './SupportNewTicketPage';
import SupportTicketPage from './SupportTicketPage';
import { can as canPerm } from '@/lib/permissions/catalog';
// Permisos validados de cada rol (la misma lista que la base entrega con my_permissions())
import { permissionsFor } from '../../../docker/local-db/modelo/permisos_por_rol.mjs';

const ME = '22222222-2222-4222-8222-222222222222';
const ID = '11111111-1111-4111-8111-111111111111';
const mocks = vi.hoisted(() => ({
  repo: {
    listMyTickets: vi.fn(), countAwaitingMine: vi.fn(), createTicket: vi.fn(), getTicket: vi.fn(), listComments: vi.fn(),
    listAttachments: vi.fn(), addComment: vi.fn(), getAttachmentUrl: vi.fn(),
  },
  role: 'ti_lead',
  toast: vi.fn(),
}));
vi.mock('@/data/repositories/ticketsRepository', () => ({
  getTicketsRepository: () => mocks.repo,
  folioLabel: (n) => (n ? `TCK-${String(n).padStart(4, '0')}` : '—'),
}));
vi.mock('@/lib/supabase', () => ({ supabase: { auth: { getUser: async () => ({ data: { user: { id: '22222222-2222-4222-8222-222222222222' } } }) } } }));
vi.mock('@/contexts/PermissionsContext', () => ({
  usePermissions: () => ({
    effectiveRoleKey: mocks.role, isClient: mocks.role === 'client', permissions: permissionsFor(mocks.role),
    can: (p) => canPerm(permissionsFor(mocks.role), p),
    registries: ['fabricantes', 'rh'], registriesLoading: false,
  }),
}));
vi.mock('@/components/ui/use-toast', () => ({ toast: mocks.toast }));

const ticket = (over = {}) => ({
  id: ID, folio: 12, title: 'No carga el mapa', description: 'Se queda en blanco', module: 'Panel principal', route: '/', reporterRole: 'hse',
  severity: 'media', status: 'abierto', reporterId: ME, reporterEmail: 'yo@x.com', assignedTo: null,
  createdAt: '2026-12-08T10:00:00Z', updatedAt: '2026-12-08T10:00:00Z', resolvedAt: null, ...over,
});
const Where = () => <p data-testid="where">{useLocation().pathname}</p>;
const at = (path, element, routePath = path) =>
  render(
    <MemoryRouter initialEntries={[path]}>
      <Routes>
        <Route path={routePath} element={element} />
        <Route path="/soporte/:id" element={<p>detalle abierto</p>} />
        <Route path="/soporte" element={<p>portal abierto</p>} />
      </Routes>
      <Where />
    </MemoryRouter>,
  );

beforeEach(() => {
  mocks.role = 'ti_lead';
  mocks.toast.mockReset();
  mocks.repo.listMyTickets.mockReset().mockResolvedValue({
    rows: [ticket(), ticket({ id: 't2', folio: 11, title: 'Error al guardar', status: 'esperando_usuario', module: 'Proyectos' }), ticket({ id: 't3', folio: 3, title: 'Antiguo', status: 'cerrado' })],
    total: 3,
  });
  mocks.repo.countAwaitingMine.mockReset().mockResolvedValue(1);
  mocks.repo.createTicket.mockReset().mockResolvedValue({ id: ID, folio: 12, attachmentError: '' });
  mocks.repo.getTicket.mockReset().mockResolvedValue(ticket());
  mocks.repo.listComments.mockReset().mockResolvedValue([]);
  mocks.repo.listAttachments.mockReset().mockResolvedValue([]);
  mocks.repo.addComment.mockReset().mockResolvedValue('c1');
  mocks.repo.getAttachmentUrl.mockReset().mockResolvedValue('data:image/png;base64,AAA=');
});

describe('Portal de soporte: Mis tickets', () => {
  it('muestra el título, el botón «Reportar un problema» y la tabla con folio, asunto, parte del sistema, estado y fecha', async () => {
    at('/soporte', <SupportPortalPage />);
    expect(await screen.findByRole('heading', { level: 1, name: 'Portal de soporte' })).toBeInTheDocument();
    expect(screen.getByRole('link', { name: /Reportar un problema/ })).toHaveAttribute('href', '/soporte/nuevo');
    await screen.findByText('No carga el mapa');
    expect(screen.getAllByRole('columnheader').map((h) => h.textContent)).toEqual(['Folio', 'Asunto', 'Parte del sistema', 'Estado', 'Fecha', 'Abrir']);
    const row = (await screen.findByText('No carga el mapa')).closest('tr');
    expect(within(row).getByText('TCK-0012')).toBeInTheDocument();
    expect(within(row).getByText('Recibido')).toBeInTheDocument();
    expect(within(row).getByRole('link', { name: 'No carga el mapa' })).toHaveAttribute('href', `/soporte/${ID}`);
  });

  it('los estados salen con el nombre del usuario: Recibido, Esperando tu respuesta y Cerrado', async () => {
    at('/soporte', <SupportPortalPage />);
    const table = (await screen.findByRole('table')).closest('div');
    expect(within(table).getByText('Esperando tu respuesta')).toBeInTheDocument();
    expect(within(table).getByText('Cerrado')).toBeInTheDocument();
  });

  it('pide solo los tickets del usuario y cambia de grupo con los segmentos', async () => {
    at('/soporte', <SupportPortalPage />);
    await screen.findByText('No carga el mapa');
    expect(mocks.repo.listMyTickets).toHaveBeenCalledWith(expect.objectContaining({ userId: ME, group: 'todos', page: 1 }));
    fireEvent.click(screen.getByRole('button', { name: 'Resueltos' }));
    await waitFor(() => expect(mocks.repo.listMyTickets).toHaveBeenCalledWith(expect.objectContaining({ userId: ME, group: 'resueltos' })));
    expect(screen.getByRole('button', { name: 'Resueltos' })).toHaveAttribute('aria-pressed', 'true');
  });

  it('avisa cuando hay tickets esperando su respuesta y «Verlos» filtra ese grupo', async () => {
    at('/soporte', <SupportPortalPage />);
    expect(await screen.findByText(/Tienes 1 ticket esperando tu respuesta/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', { name: 'Verlos' }));
    await waitFor(() => expect(mocks.repo.listMyTickets).toHaveBeenCalledWith(expect.objectContaining({ group: 'esperando' })));
  });

  it('sin tickets esperando no hay aviso; en plural concuerda', async () => {
    mocks.repo.countAwaitingMine.mockResolvedValue(0);
    const { unmount } = at('/soporte', <SupportPortalPage />);
    await screen.findByText('No carga el mapa');
    expect(screen.queryByText(/esperando tu respuesta\./)).toBeNull();
    unmount();
    mocks.repo.countAwaitingMine.mockResolvedValue(3);
    at('/soporte', <SupportPortalPage />);
    expect(await screen.findByText(/Tienes 3 tickets esperando tu respuesta/)).toBeInTheDocument();
  });

  it('sin reportes muestra un estado vacío con el botón para reportar', async () => {
    mocks.repo.listMyTickets.mockResolvedValue({ rows: [], total: 0 });
    at('/soporte', <SupportPortalPage />);
    expect(await screen.findByText('Aún no has reportado ningún problema.')).toBeInTheDocument();
    expect(screen.getAllByRole('link', { name: 'Reportar un problema' })).toHaveLength(2);
  });

  it('si falla la carga ofrece Reintentar', async () => {
    mocks.repo.listMyTickets.mockRejectedValueOnce(new Error('permission denied')).mockResolvedValue({ rows: [ticket()], total: 1 });
    at('/soporte', <SupportPortalPage />);
    expect(await screen.findByRole('alert')).toHaveTextContent(/permission denied/);
    fireEvent.click(screen.getByRole('button', { name: 'Reintentar' }));
    expect(await screen.findByText('No carga el mapa')).toBeInTheDocument();
  });
});

describe('Portal de soporte: Reportar un problema', () => {
  const fill = ({ title = 'No carga el mapa', description = 'Se queda en blanco', area = 'Panel principal' } = {}) => {
    fireEvent.change(screen.getByLabelText(/^Título/), { target: { value: title } });
    if (area) fireEvent.change(screen.getByLabelText(/¿En qué parte del sistema ocurrió\?/), { target: { value: area } });
    fireEvent.change(screen.getByLabelText(/¿Qué pasó\?/), { target: { value: description } });
  };
  const send = () => fireEvent.click(screen.getByRole('button', { name: 'Enviar reporte' }));

  it('tiene título, parte del sistema, qué pasó y adjuntos', () => {
    at('/soporte/nuevo', <SupportNewTicketPage />);
    expect(screen.getByRole('heading', { level: 1, name: 'Reportar un problema' })).toBeInTheDocument();
    expect(screen.getByLabelText(/^Título/)).toBeRequired();
    expect(screen.getByRole('button', { name: /Adjuntar capturas o archivos/ })).toBeInTheDocument();
    const options = within(screen.getByLabelText(/¿En qué parte del sistema ocurrió\?/)).getAllByRole('option').map((o) => o.textContent);
    expect(options).toEqual(expect.arrayContaining(['Panel principal', 'Extintores', 'Gestión de usuarios', 'Notificaciones', 'Otra']));
  });

  it('valida título, parte del sistema y descripción sin crear nada', () => {
    at('/soporte/nuevo', <SupportNewTicketPage />);
    send();
    expect(screen.getByRole('alert')).toHaveTextContent(/título de al menos 3/);
    fill({ area: '', description: 'algo' });
    send();
    expect(screen.getByRole('alert')).toHaveTextContent(/parte del sistema/);
    fill({ description: ' ' });
    send();
    expect(screen.getByRole('alert')).toHaveTextContent(/qué pasó/);
    expect(mocks.repo.createTicket).not.toHaveBeenCalled();
  });

  it('crea el ticket con el rol actual y la parte del sistema, avisa el folio y abre el detalle', async () => {
    at('/soporte/nuevo', <SupportNewTicketPage />);
    fill();
    send();
    await waitFor(() => expect(mocks.repo.createTicket).toHaveBeenCalledWith({
      title: 'No carga el mapa', description: 'Se queda en blanco', module: 'Panel principal', route: null, role: 'ti_lead', attachments: [],
    }));
    expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ title: 'Recibimos tu reporte', description: 'Tu folio es TCK-0012.' }));
    expect(await screen.findByText('detalle abierto')).toBeInTheDocument();
  });

  it('lee los archivos a base64 y los manda con el reporte', async () => {
    at('/soporte/nuevo', <SupportNewTicketPage />);
    fill();
    const png = new File(['hola'], 'captura.png', { type: 'image/png' });
    fireEvent.change(document.getElementById('support-files'), { target: { files: [png] } });
    expect(screen.getByText(/captura\.png/)).toBeInTheDocument();
    send();
    await waitFor(() => expect(mocks.repo.createTicket).toHaveBeenCalled());
    expect(mocks.repo.createTicket.mock.calls[0][0].attachments).toEqual([
      { file_name: 'captura.png', mime_type: 'image/png', size_bytes: 4, content: 'aG9sYQ==' },
    ]);
  });

  it('desde otra pantalla propone esa parte del sistema y manda la ruta (state.from)', async () => {
    render(
      <MemoryRouter initialEntries={[{ pathname: '/soporte/nuevo', state: { from: '/hse/extintores/detalle' } }]}>
        <Routes><Route path="/soporte/nuevo" element={<SupportNewTicketPage />} /><Route path="/soporte/:id" element={<p>detalle abierto</p>} /></Routes>
      </MemoryRouter>,
    );
    expect(screen.getByLabelText(/¿En qué parte del sistema ocurrió\?/)).toHaveValue('HSE · Extintores');
    fireEvent.change(screen.getByLabelText(/^Título/), { target: { value: 'Falla en KPI' } });
    fireEvent.change(screen.getByLabelText(/¿Qué pasó\?/), { target: { value: 'No suma' } });
    send();
    await waitFor(() => expect(mocks.repo.createTicket).toHaveBeenCalledWith(expect.objectContaining({ module: 'HSE · Extintores', route: '/hse/extintores/detalle' })));
  });

  it('si el ticket se crea pero los adjuntos fallan, avisa y aun así abre el detalle', async () => {
    mocks.repo.createTicket.mockResolvedValue({ id: ID, folio: 13, attachmentError: 'check constraint' });
    at('/soporte/nuevo', <SupportNewTicketPage />);
    fill();
    send();
    expect(await screen.findByText('detalle abierto')).toBeInTheDocument();
    expect(mocks.toast).toHaveBeenCalledWith(expect.objectContaining({ variant: 'destructive' }));
  });

  it('si falla la creación muestra el error y conserva lo escrito', async () => {
    mocks.repo.createTicket.mockRejectedValue(new Error('new row violates row-level security policy'));
    at('/soporte/nuevo', <SupportNewTicketPage />);
    fill();
    send();
    expect(await screen.findByRole('alert')).toHaveTextContent(/row-level security/);
    expect(screen.getByLabelText(/^Título/)).toHaveValue('No carga el mapa');
    expect(screen.getByRole('button', { name: 'Enviar reporte' })).toBeEnabled();
  });
});

describe('Portal de soporte: detalle y seguimiento', () => {
  const open = () => at(`/soporte/${ID}`, <SupportTicketPage />, '/soporte/:id');

  it('muestra folio, título, estado, progreso y el reporte original', async () => {
    open();
    expect(await screen.findByRole('heading', { level: 1, name: 'No carga el mapa' })).toBeInTheDocument();
    expect(screen.getAllByText('TCK-0012').length).toBeGreaterThan(0);
    expect(screen.getAllByText('Recibido').length).toBeGreaterThan(0);
    expect(screen.getByRole('list', { name: 'Progreso del ticket' })).toBeInTheDocument();
    expect(screen.getByText('Se queda en blanco')).toBeInTheDocument();
    expect(screen.getByText('Panel principal')).toBeInTheDocument();
  });

  it('el hilo muestra «Tú» y «Soporte de TI» y los archivos de cada comentario', async () => {
    mocks.repo.listComments.mockResolvedValue([
      { id: 'c1', body: 'Me pasa en Chrome', authorId: ME, authorName: '—', isInternal: false, createdAt: '2026-12-08T11:00:00Z' },
      { id: 'c2', body: '¿Qué versión?', authorId: 'ti-1', authorName: 'Ana Dev', isInternal: false, createdAt: '2026-12-08T12:00:00Z' },
    ]);
    mocks.repo.listAttachments.mockResolvedValue([
      { id: 'a1', commentId: null, fileName: 'reporte.png', mimeType: 'image/png', sizeBytes: 100, createdAt: 'x' },
      { id: 'a2', commentId: 'c1', fileName: 'chrome.png', mimeType: 'image/png', sizeBytes: 100, createdAt: 'y' },
    ]);
    open();
    const thread = await screen.findByRole('list', { name: 'Comentarios' });
    expect(within(thread).getByText('Tú')).toBeInTheDocument();
    expect(within(thread).getByText('Soporte de TI')).toBeInTheDocument();
    expect(within(thread).queryByText('Ana Dev')).toBeNull(); // el reportante no ve nombres de TI
    expect(within(thread).getByText('chrome.png')).toBeInTheDocument();
    expect(screen.getByText('reporte.png')).toBeInTheDocument();
  });

  it('en «Tu reporte», la foto (adjunto) va ANTES que la descripción', async () => {
    mocks.repo.listAttachments.mockResolvedValue([{ id: 'a1', commentId: null, fileName: 'reporte.png', mimeType: 'image/png', sizeBytes: 100, createdAt: 'x' }]);
    open();
    const attachment = await screen.findByText('reporte.png');
    const description = screen.getByText('Se queda en blanco');
    expect(attachment.compareDocumentPosition(description) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
  });

  it('«Esperando tu respuesta» resalta el aviso y el progreso', async () => {
    mocks.repo.getTicket.mockResolvedValue(ticket({ status: 'esperando_usuario' }));
    open();
    expect(await screen.findByText(/TI necesita más información/)).toBeInTheDocument();
    expect(screen.getAllByText('Esperando tu respuesta').length).toBeGreaterThan(1);
    expect(screen.getByLabelText('Tu respuesta')).toBeInTheDocument();
  });

  it('responder envía el comentario público con sus archivos, limpia la caja y vuelve a leer el ticket', async () => {
    open();
    await screen.findByRole('heading', { level: 1 });
    fireEvent.change(screen.getByLabelText('Agregar un comentario o más evidencias'), { target: { value: '  Chrome 131  ' } });
    fireEvent.change(document.getElementById('support-reply-files'), { target: { files: [new File(['hola'], 'log.txt', { type: 'text/plain' })] } });
    fireEvent.click(screen.getByRole('button', { name: 'Enviar respuesta' }));
    await waitFor(() => expect(mocks.repo.addComment).toHaveBeenCalledWith(ID, '  Chrome 131  ', {
      attachments: [{ file_name: 'log.txt', mime_type: 'text/plain', size_bytes: 4, content: 'aG9sYQ==' }],
    }));
    await waitFor(() => expect(mocks.repo.getTicket).toHaveBeenCalledTimes(2));
    expect(screen.getByLabelText('Agregar un comentario o más evidencias')).toHaveValue('');
  });

  it('una respuesta vacía no se envía y avisa', async () => {
    open();
    await screen.findByRole('heading', { level: 1 });
    fireEvent.click(screen.getByRole('button', { name: 'Enviar respuesta' }));
    expect(screen.getByRole('alert')).toHaveTextContent(/Escribe tu respuesta/);
    expect(mocks.repo.addComment).not.toHaveBeenCalled();
  });

  it('en un ticket cerrado ya no se puede responder', async () => {
    mocks.repo.getTicket.mockResolvedValue(ticket({ status: 'cerrado' }));
    open();
    expect(await screen.findByText(/Este ticket está cerrado/)).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'Enviar respuesta' })).toBeNull();
  });

  it('un ticket que no existe (o es de otra persona) dice que no se encontró', async () => {
    mocks.repo.getTicket.mockResolvedValue(null);
    open();
    expect(await screen.findByText('No encontramos este ticket.')).toBeInTheDocument();
    expect(screen.getByRole('link', { name: 'Volver al Portal de soporte' })).toHaveAttribute('href', '/soporte');
  });

  it('si falla el envío muestra el error y conserva el texto', async () => {
    mocks.repo.addComment.mockRejectedValue(new Error('violates row-level security'));
    open();
    await screen.findByRole('heading', { level: 1 });
    fireEvent.change(screen.getByLabelText('Agregar un comentario o más evidencias'), { target: { value: 'respuesta' } });
    fireEvent.click(screen.getByRole('button', { name: 'Enviar respuesta' }));
    expect(await screen.findByRole('alert')).toHaveTextContent(/row-level security/);
    expect(screen.getByLabelText('Agregar un comentario o más evidencias')).toHaveValue('respuesta');
  });
});
