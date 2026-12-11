// Archivos adjuntos de un ticket (Portal de soporte): validación en el navegador (la base vuelve a validar) y lectura a base64.
// En Docker los archivos viven en la base (`ticket_attachments.content`); en producción irán a Storage.

export const MAX_FILE_BYTES = 2 * 1024 * 1024; // 2 MB por archivo
export const MAX_FILES = 5; // por envío (el reporte o un comentario)

export const ALLOWED_TYPES = Object.freeze({
  'image/png': 'PNG',
  'image/jpeg': 'JPG',
  'image/webp': 'WebP',
  'image/gif': 'GIF',
  'application/pdf': 'PDF',
  'text/plain': 'TXT',
  'text/csv': 'CSV',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document': 'DOCX',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': 'XLSX',
});

const BLOCKED_EXT = /\.(exe|bat|cmd|com|msi|scr|js|vbs|ps1|sh|jar|dll)$/i;

/** Tamaño legible: «850 KB», «1.4 MB». */
export const formatBytes = (bytes) => {
  const n = Number(bytes) || 0;
  if (n < 1024) return `${n} B`;
  if (n < 1024 * 1024) return `${Math.round(n / 1024)} KB`;
  return `${(n / (1024 * 1024)).toFixed(1)} MB`;
};

/**
 * Revisa los archivos elegidos junto con los que ya estaban. Devuelve un código de error o '' si todo está bien:
 * 'too_many' | 'too_big' | 'bad_type' | 'blocked'.
 * @param {File[]} existing
 * @param {File[]} added
 */
export const validateFiles = (existing = [], added = []) => {
  if (existing.length + added.length > MAX_FILES) return 'too_many';
  for (const f of added) {
    if (BLOCKED_EXT.test(f.name ?? '')) return 'blocked';
    if (!ALLOWED_TYPES[f.type]) return 'bad_type';
    if (f.size > MAX_FILE_BYTES || f.size === 0) return 'too_big';
  }
  return '';
};

/** Lee un archivo y devuelve la fila lista para `ticket_attachments` (contenido en base64, sin el prefijo data:). */
export const readFileAsAttachment = (file) =>
  new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onerror = () => reject(new Error('No se pudo leer el archivo'));
    reader.onload = () => {
      const result = String(reader.result ?? '');
      resolve({
        file_name: String(file.name).slice(0, 200),
        mime_type: file.type,
        size_bytes: file.size,
        content: result.slice(result.indexOf(',') + 1),
      });
    };
    reader.readAsDataURL(file);
  });

/** URL de datos de un adjunto guardado (para mostrarlo o descargarlo). */
export const toDataUrl = (mime, base64) => `data:${mime};base64,${base64}`;

export const isImage = (mime) => String(mime ?? '').startsWith('image/');
