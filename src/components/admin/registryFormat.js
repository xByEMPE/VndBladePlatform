import { tx, dateLocale } from '@/i18n/tx';

const isEmpty = (v) => v === null || v === undefined || v === '';

/** Texto visible de una celda según el tipo de columna (los datos del proyecto no pasan por tx; solo las etiquetas de enum). */
export const cellText = (col, value) => {
  if (isEmpty(value)) return '—';
  if (col.type === 'enum') return col.options?.[value] ? tx(col.options[value]) : String(value);
  if (col.type === 'date') {
    const d = new Date(value);
    return Number.isNaN(d.getTime()) ? String(value) : d.toLocaleDateString(dateLocale());
  }
  if (col.type === 'number') return Number(value).toLocaleString(dateLocale());
  return String(value);
};

export { isEmpty };
