import { describe, it, expect } from 'vitest';
import { MAX_FILES, MAX_FILE_BYTES, formatBytes, isImage, readFileAsAttachment, toDataUrl, validateFiles } from './ticketFiles';

const file = (name, type, size = 1000) => ({ name, type, size });

describe('validateFiles', () => {
  it('acepta capturas, PDF y documentos permitidos', () => {
    expect(validateFiles([], [file('a.png', 'image/png'), file('b.pdf', 'application/pdf'), file('c.csv', 'text/csv')])).toBe('');
  });
  it(`rechaza más de ${MAX_FILES} archivos contando los que ya estaban`, () => {
    const five = Array.from({ length: MAX_FILES }, (_, i) => file(`${i}.png`, 'image/png'));
    expect(validateFiles(five, [file('x.png', 'image/png')])).toBe('too_many');
    expect(validateFiles(five.slice(0, 4), [file('x.png', 'image/png')])).toBe('');
  });
  it('rechaza archivos de más de 2 MB y vacíos', () => {
    expect(validateFiles([], [file('g.png', 'image/png', MAX_FILE_BYTES + 1)])).toBe('too_big');
    expect(validateFiles([], [file('v.png', 'image/png', 0)])).toBe('too_big');
    expect(validateFiles([], [file('justo.png', 'image/png', MAX_FILE_BYTES)])).toBe('');
  });
  it('rechaza tipos no permitidos y ejecutables (aunque finjan ser PDF)', () => {
    expect(validateFiles([], [file('a.zip', 'application/zip')])).toBe('bad_type');
    expect(validateFiles([], [file('virus.exe', 'application/pdf')])).toBe('blocked');
    expect(validateFiles([], [file('SCRIPT.PS1', 'text/plain')])).toBe('blocked');
  });
});

describe('utilidades', () => {
  it('formatBytes', () => {
    expect(formatBytes(500)).toBe('500 B');
    expect(formatBytes(2048)).toBe('2 KB');
    expect(formatBytes(1.5 * 1024 * 1024)).toBe('1.5 MB');
    expect(formatBytes(undefined)).toBe('0 B');
  });
  it('isImage y toDataUrl', () => {
    expect(isImage('image/png')).toBe(true);
    expect(isImage('application/pdf')).toBe(false);
    expect(isImage(null)).toBe(false);
    expect(toDataUrl('image/png', 'AAA=')).toBe('data:image/png;base64,AAA=');
  });
  it('readFileAsAttachment devuelve nombre, tipo, tamaño y el contenido en base64 sin prefijo', async () => {
    const f = new File(['hola'], 'nota.txt', { type: 'text/plain' });
    expect(await readFileAsAttachment(f)).toEqual({ file_name: 'nota.txt', mime_type: 'text/plain', size_bytes: 4, content: 'aG9sYQ==' });
  });
});
