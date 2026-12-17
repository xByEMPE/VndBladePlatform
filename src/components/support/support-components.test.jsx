import React, { useState } from 'react';
import { describe, it, expect, vi } from 'vitest';
import { render, screen, fireEvent, within, waitFor } from '@testing-library/react';
import '@/i18n/i18n';
import AttachmentPicker from './AttachmentPicker';
import AttachmentList from './AttachmentList';
import SupportProgress from './SupportProgress';
import TicketThread from './TicketThread';

const file = (name, type = 'image/png', size = 1000) => new File([new Uint8Array(Math.min(size, 10))], name, { type, lastModified: 1 }) && Object.defineProperty(new File(['x'], name, { type }), 'size', { value: size });

const Host = ({ initial = [] }) => {
  const [files, setFiles] = useState(initial);
  return <AttachmentPicker files={files} onChange={setFiles} />;
};
const choose = (files) => fireEvent.change(document.getElementById('attachments'), { target: { files } });

describe('AttachmentPicker', () => {
  it('lista los archivos elegidos con su tamaño y los quita uno por uno', () => {
    render(<Host />);
    choose([file('captura.png', 'image/png', 2048), file('informe.pdf', 'application/pdf', 1024 * 1024)]);
    const list = screen.getByRole('list', { name: 'Archivos por adjuntar' });
    expect(within(list).getByText(/captura\.png/)).toHaveTextContent('2 KB');
    expect(within(list).getByText(/informe\.pdf/)).toHaveTextContent('1.0 MB');
    fireEvent.click(screen.getByRole('button', { name: 'Quitar: captura.png' }));
    expect(within(list).queryByText(/captura\.png/)).toBeNull();
  });

  it('avisa si un archivo es demasiado grande, de un tipo no permitido o ejecutable, y no lo agrega', () => {
    render(<Host />);
    choose([file('enorme.png', 'image/png', 3 * 1024 * 1024)]);
    expect(screen.getByRole('alert')).toHaveTextContent(/hasta 2 MB/);
    choose([file('a.zip', 'application/zip')]);
    expect(screen.getByRole('alert')).toHaveTextContent(/no se puede adjuntar/);
    choose([file('virus.exe', 'application/pdf')]);
    expect(screen.getByRole('alert')).toHaveTextContent(/ejecutables/);
    expect(screen.queryByRole('list', { name: 'Archivos por adjuntar' })).toBeNull();
  });

  it('máximo 5 archivos: el botón se deshabilita y un sexto se rechaza', () => {
    render(<Host initial={Array.from({ length: 5 }, (_, i) => file(`${i}.png`))} />);
    expect(screen.getByRole('button', { name: /Adjuntar/ })).toBeDisabled();
    choose([file('sexto.png')]);
    expect(screen.getByRole('alert')).toHaveTextContent(/Máximo 5/);
  });

  it('el error se limpia al quitar un archivo', () => {
    render(<Host initial={Array.from({ length: 5 }, (_, i) => file(`${i}.png`))} />);
    choose([file('sexto.png')]);
    expect(screen.getByRole('alert')).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', { name: 'Quitar: 0.png' }));
    expect(screen.queryByRole('alert')).toBeNull();
  });
});

describe('AttachmentList', () => {
  const ATT = [
    { id: 'a1', fileName: 'captura.png', mimeType: 'image/png', sizeBytes: 2048 },
    { id: 'a2', fileName: 'informe.pdf', mimeType: 'application/pdf', sizeBytes: 4096 },
  ];

  it('sin archivos no pinta nada', () => {
    const { container } = render(<AttachmentList attachments={[]} loadUrl={vi.fn()} />);
    expect(container).toBeEmptyDOMElement();
  });

  it('las imágenes se pueden ver y ocultar (el contenido se pide solo al verlas); el PDF solo se descarga', async () => {
    const loadUrl = vi.fn().mockResolvedValue('data:image/png;base64,AAA=');
    render(<AttachmentList attachments={ATT} loadUrl={loadUrl} />);
    expect(loadUrl).not.toHaveBeenCalled();
    expect(screen.queryByRole('button', { name: /^Ver: informe/ })).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Ver: captura.png' }));
    expect(await screen.findByRole('img', { name: 'captura.png' })).toHaveAttribute('src', 'data:image/png;base64,AAA=');
    expect(loadUrl).toHaveBeenCalledWith('a1');
    fireEvent.click(screen.getByRole('button', { name: 'Ocultar: captura.png' }));
    expect(screen.queryByRole('img')).toBeNull();
  });

  it('si no se puede abrir el archivo muestra el motivo', async () => {
    render(<AttachmentList attachments={ATT} loadUrl={vi.fn().mockRejectedValue(new Error('El archivo está en Storage'))} />);
    fireEvent.click(screen.getByRole('button', { name: 'Ver: captura.png' }));
    expect(await screen.findByRole('alert')).toHaveTextContent('Storage');
  });
});

describe('SupportProgress', () => {
  const steps = () => screen.getAllByRole('listitem').map((li) => li.textContent);
  const current = () => screen.getAllByRole('listitem').find((li) => li.getAttribute('aria-current') === 'step');

  it('Recibido es el paso actual de un ticket nuevo', () => {
    render(<SupportProgress status="abierto" />);
    expect(steps()).toEqual(['Recibido', 'En revisión', 'Resuelto']);
    expect(current()).toHaveTextContent('Recibido');
  });
  it('«Esperando tu respuesta» sustituye al segundo paso', () => {
    render(<SupportProgress status="esperando_usuario" />);
    expect(steps()).toEqual(['Recibido', 'Esperando tu respuesta', 'Resuelto']);
    expect(current()).toHaveTextContent('Esperando tu respuesta');
  });
  it('en revisión: el primer paso queda completado', () => {
    render(<SupportProgress status="en_proceso" />);
    expect(current()).toHaveTextContent('En revisión');
  });
  it('resuelto y cerrado completan el progreso; cerrado lo dice con texto', () => {
    const { unmount } = render(<SupportProgress status="resuelto" />);
    expect(steps()).toEqual(['Recibido', 'En revisión', 'Resuelto']);
    unmount();
    render(<SupportProgress status="cerrado" />);
    expect(steps()).toEqual(['Recibido', 'En revisión', 'Cerrado']);
  });
});

describe('TicketThread', () => {
  const comments = [
    { id: 'c1', body: 'Hola, me pasa en Chrome', authorId: 'me', isInternal: false, createdAt: '2026-12-10T10:00:00Z' },
    { id: 'c2', body: 'Revisando', authorId: 'ti', isInternal: false, createdAt: '2026-12-10T11:00:00Z' },
    { id: 'c3', body: 'Revisar la clave', authorId: 'ti', isInternal: true, createdAt: '2026-12-10T12:00:00Z' },
  ];
  const atts = [{ id: 'a1', commentId: 'c1', fileName: 'captura.png', mimeType: 'image/png', sizeBytes: 10 }];

  it('muestra autor, texto y archivos de cada comentario; las notas internas salen marcadas', () => {
    render(<TicketThread comments={comments} attachments={atts} labelFor={(c) => (c.authorId === 'me' ? 'Tú' : 'Soporte de TI')} loadUrl={vi.fn()} />);
    const items = within(screen.getByRole('list', { name: 'Comentarios' })).getAllByRole('listitem', { name: '' });
    expect(screen.getByText('Tú')).toBeInTheDocument();
    expect(screen.getAllByText('Soporte de TI')).toHaveLength(2);
    expect(screen.getAllByText('Nota interna')).toHaveLength(1);
    expect(screen.getByText('captura.png')).toBeInTheDocument();
    expect(items.length).toBeGreaterThan(0);
  });

  it('sin comentarios dice el texto indicado', async () => {
    render(<TicketThread comments={[]} attachments={[]} labelFor={() => ''} loadUrl={vi.fn()} emptyText="Aún no hay respuestas. TI te escribirá aquí." />);
    await waitFor(() => expect(screen.getByText('Aún no hay respuestas. TI te escribirá aquí.')).toBeInTheDocument());
  });
});
