import React, { useState } from 'react';
import { describe, it, expect } from 'vitest';
import { render, screen, fireEvent, within } from '@testing-library/react';
import '@/i18n/i18n';
import AttachmentPicker from './AttachmentPicker';

const Host = ({ disabled = false }) => {
  const [files, setFiles] = useState([]);
  return (
    <>
      <textarea aria-label="descripcion" />
      <AttachmentPicker files={files} onChange={setFiles} disabled={disabled} />
    </>
  );
};

/** Dispara un evento paste con los elementos del portapapeles indicados. */
const paste = (target, items) => {
  const event = new Event('paste', { bubbles: true, cancelable: true });
  event.clipboardData = { items };
  fireEvent(target, event);
  return event;
};
const imageItem = (type = 'image/png', size = 5) => ({ kind: 'file', type, getAsFile: () => new File([new Uint8Array(size)], 'image.png', { type }) });

describe('AttachmentPicker: pegar una captura (Ctrl+V)', () => {
  it('una imagen pegada se agrega con nombre de captura con fecha y hora, aunque se pegue dentro de un campo de texto', () => {
    render(<Host />);
    const event = paste(screen.getByLabelText('descripcion'), [imageItem()]);
    expect(event.defaultPrevented).toBe(true);
    const list = screen.getByRole('list', { name: 'Archivos por adjuntar' });
    expect(within(list).getByText(/captura-\d{8}-\d{6}\.png/)).toBeInTheDocument();
  });

  it('el tipo de la imagen decide la extensión (JPEG → .jpg)', () => {
    render(<Host />);
    paste(document.body, [imageItem('image/jpeg')]);
    expect(screen.getByText(/captura-\d{8}-\d{6}\.jpg/)).toBeInTheDocument();
  });

  it('pegar texto no se toca: se pega normal en el campo y no se agrega nada', () => {
    render(<Host />);
    const event = paste(screen.getByLabelText('descripcion'), [{ kind: 'string', type: 'text/plain', getAsFile: () => null }]);
    expect(event.defaultPrevented).toBe(false);
    expect(screen.queryByRole('list', { name: 'Archivos por adjuntar' })).toBeNull();
  });

  it('una imagen pegada también pasa por las reglas: demasiado grande se rechaza con aviso', () => {
    render(<Host />);
    paste(document.body, [imageItem('image/png', 3 * 1024 * 1024)]);
    expect(screen.getByRole('alert')).toHaveTextContent(/hasta 2 MB/);
    expect(screen.queryByRole('list', { name: 'Archivos por adjuntar' })).toBeNull();
  });

  it('pegar varias veces suma hasta 5 y la sexta se rechaza', () => {
    render(<Host />);
    for (let i = 0; i < 5; i += 1) paste(document.body, [imageItem()]);
    expect(within(screen.getByRole('list', { name: 'Archivos por adjuntar' })).getAllByRole('listitem')).toHaveLength(5);
    paste(document.body, [imageItem()]);
    expect(screen.getByRole('alert')).toHaveTextContent(/Máximo 5/);
  });

  it('con el selector deshabilitado (enviando) no se agrega nada al pegar', () => {
    render(<Host disabled />);
    paste(document.body, [imageItem()]);
    expect(screen.queryByRole('list', { name: 'Archivos por adjuntar' })).toBeNull();
  });

  it('la ayuda avisa que se puede pegar con Ctrl+V', () => {
    render(<Host />);
    expect(screen.getByText(/pegar una captura con Ctrl\+V/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', { name: /Adjuntar/ }));
  });
});
