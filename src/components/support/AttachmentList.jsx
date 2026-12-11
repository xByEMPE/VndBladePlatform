import React, { useState } from 'react';
import { Download, Eye, FileText, Image as ImageIcon } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { BTN_SECONDARY } from '@/lib/classes';
import { cn } from '@/lib/utils';
import { formatBytes, isImage } from '@/lib/ticketFiles';

/** Un archivo: nombre y tamaño; las imágenes se pueden ver en el sitio y todos se descargan. El contenido se pide al usarlo. */
const AttachmentItem = ({ attachment, loadUrl }) => {
  const [preview, setPreview] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const image = isImage(attachment.mimeType);

  const fetchUrl = async () => {
    setBusy(true);
    setError('');
    try {
      return await loadUrl(attachment.id);
    } catch (e) {
      setError(e?.message || tx('No se pudo abrir el archivo.'));
      return '';
    } finally {
      setBusy(false);
    }
  };

  const togglePreview = async () => {
    if (preview) {
      setPreview('');
      return;
    }
    setPreview(await fetchUrl());
  };

  const download = async () => {
    const url = await fetchUrl();
    if (!url) return;
    const a = document.createElement('a');
    a.href = url;
    a.download = attachment.fileName;
    document.body.appendChild(a);
    a.click();
    a.remove();
  };

  return (
    <li className="flex flex-col gap-2 rounded-lg border border-line-subtle bg-surface-card px-3 py-2">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <span className="flex min-w-0 items-center gap-2 text-sm text-ink">
          {image ? <ImageIcon size={14} aria-hidden="true" className="shrink-0 text-ink-muted" /> : <FileText size={14} aria-hidden="true" className="shrink-0 text-ink-muted" />}
          <span className="truncate">{attachment.fileName}</span>
          <span className="shrink-0 text-xs text-ink-muted">· {formatBytes(attachment.sizeBytes)}</span>
        </span>
        <span className="flex gap-2">
          {image ? (
            <button type="button" onClick={togglePreview} disabled={busy} aria-label={`${preview ? tx('Ocultar') : tx('Ver')}: ${attachment.fileName}`} className={cn(BTN_SECONDARY, '!h-8 gap-1.5 px-3 text-xs')}>
              <Eye size={13} aria-hidden="true" />
              {preview ? tx('Ocultar') : tx('Ver')}
            </button>
          ) : null}
          <button type="button" onClick={download} disabled={busy} aria-label={`${tx('Descargar')}: ${attachment.fileName}`} className={cn(BTN_SECONDARY, '!h-8 gap-1.5 px-3 text-xs')}>
            <Download size={13} aria-hidden="true" />
            {tx('Descargar')}
          </button>
        </span>
      </div>
      {preview ? <img src={preview} alt={attachment.fileName} className="max-h-80 max-w-full rounded-md border border-line-subtle object-contain" /> : null}
      {error ? (
        <p role="alert" className="text-xs text-error-text">
          {error}
        </p>
      ) : null}
    </li>
  );
};

/**
 * Archivos adjuntos de un ticket o de un comentario.
 * @param {{ attachments: Array<{ id: string, fileName: string, mimeType: string, sizeBytes: number }>, loadUrl: (id: string) => Promise<string> }} props
 */
const AttachmentList = ({ attachments, loadUrl }) => {
  useTranslation(); // re-renderiza al cambiar de idioma
  if (!attachments?.length) return null;
  return (
    <ul aria-label={tx('Archivos adjuntos')} className="flex flex-col gap-1.5">
      {attachments.map((a) => (
        <AttachmentItem key={a.id} attachment={a} loadUrl={loadUrl} />
      ))}
    </ul>
  );
};

export default AttachmentList;
