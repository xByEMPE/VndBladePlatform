import React, { useEffect, useRef, useState } from 'react';
import { Paperclip, X } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { BTN_SECONDARY, FOCUS_RING } from '@/lib/classes';
import { cn } from '@/lib/utils';
import { ALLOWED_TYPES, MAX_FILES, MAX_FILE_BYTES, formatBytes, validateFiles } from '@/lib/ticketFiles';

/** Las capturas pegadas llegan sin nombre útil («image.png»): se les pone fecha y hora para distinguirlas. */
const named = (file) => {
  const d = new Date();
  const p = (n) => String(n).padStart(2, '0');
  const ext = (file.type.split('/')[1] || 'png').replace('jpeg', 'jpg');
  return new File([file], `captura-${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}-${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}.${ext}`, { type: file.type });
};

const ERRORS = {
  too_many: 'Máximo {{n}} archivos por envío.',
  too_big: 'Cada archivo debe pesar hasta {{mb}} MB y no estar vacío.',
  bad_type: 'Ese tipo de archivo no se puede adjuntar. Usa imágenes, PDF, TXT, CSV, DOCX o XLSX.',
  blocked: 'Por seguridad no se pueden adjuntar archivos ejecutables.',
};

/**
 * Selector de archivos adjuntos (capturas de pantalla y documentos) con lista y botón para quitar cada uno. Valida al elegir:
 * hasta 5 archivos de 2 MB, solo tipos permitidos. Controlado: `files` es la lista de File elegidos.
 * @param {{ files: File[], onChange: (files: File[]) => void, disabled?: boolean, id?: string }} props
 */
const AttachmentPicker = ({ files, onChange, disabled = false, id = 'attachments' }) => {
  useTranslation(); // re-renderiza al cambiar de idioma
  const inputRef = useRef(null);
  const [error, setError] = useState('');

  const add = (added) => {
    if (added.length === 0) return;
    const code = validateFiles(files, added);
    if (code) {
      setError(code);
      return;
    }
    setError('');
    onChange([...files, ...added]);
  };

  const pick = (e) => {
    const added = Array.from(e.target.files ?? []);
    e.target.value = ''; // permite volver a elegir el mismo archivo
    add(added);
  };

  // Pegar una captura de pantalla (Ctrl+V / Cmd+V) desde cualquier parte de la pantalla: se agrega como imagen. Si lo
  // copiado es texto no se toca (se pega normal en el campo).
  const addRef = useRef(add);
  addRef.current = add;
  useEffect(() => {
    if (disabled) return undefined;
    const onPaste = (e) => {
      const images = Array.from(e.clipboardData?.items ?? [])
        .filter((item) => item.kind === 'file' && item.type.startsWith('image/'))
        .map((item) => item.getAsFile())
        .filter(Boolean);
      if (images.length === 0) return;
      e.preventDefault();
      addRef.current(images.map(named));
    };
    document.addEventListener('paste', onPaste);
    return () => document.removeEventListener('paste', onPaste);
  }, [disabled]);

  const remove = (index) => {
    setError('');
    onChange(files.filter((_, i) => i !== index));
  };

  return (
    <div className="flex flex-col gap-2">
      <div className="flex flex-wrap items-center gap-3">
        <input
          ref={inputRef}
          id={id}
          type="file"
          multiple
          accept={Object.keys(ALLOWED_TYPES).join(',')}
          onChange={pick}
          disabled={disabled}
          className="sr-only"
        />
        <button
          type="button"
          disabled={disabled || files.length >= MAX_FILES}
          onClick={() => inputRef.current?.click()}
          className={cn(BTN_SECONDARY, 'gap-2')}
        >
          <Paperclip size={15} aria-hidden="true" />
          {tx('Adjuntar capturas o archivos')}
        </button>
        <span className="text-xs text-ink-muted">
          {tx('Hasta {{n}} archivos de {{mb}} MB. También puedes pegar una captura con Ctrl+V.', { n: MAX_FILES, mb: MAX_FILE_BYTES / (1024 * 1024) })}
        </span>
      </div>
      {error ? (
        <p role="alert" className="text-sm text-error-text">
          {tx(ERRORS[error], { n: MAX_FILES, mb: MAX_FILE_BYTES / (1024 * 1024) })}
        </p>
      ) : null}
      {files.length > 0 ? (
        <ul aria-label={tx('Archivos por adjuntar')} className="flex flex-col gap-1.5">
          {files.map((f, i) => (
            <li key={`${f.name}-${i}`} className="flex items-center justify-between gap-3 rounded-lg border border-line-subtle bg-surface-card px-3 py-1.5 text-sm">
              <span className="min-w-0 truncate text-ink">
                {f.name} <span className="text-xs text-ink-muted">· {formatBytes(f.size)}</span>
              </span>
              <button
                type="button"
                onClick={() => remove(i)}
                disabled={disabled}
                aria-label={`${tx('Quitar')}: ${f.name}`}
                className={cn('shrink-0 rounded p-1 text-ink-muted hover:text-error-text', FOCUS_RING)}
              >
                <X size={14} aria-hidden="true" />
              </button>
            </li>
          ))}
        </ul>
      ) : null}
    </div>
  );
};

export default AttachmentPicker;
