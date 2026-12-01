import { tx, dateLocale } from '@/i18n/tx';

const isEmpty = (v) => v === null || v === undefined || v === '' || (Array.isArray(v) && v.length === 0);

/** Texto visible de una celda según el tipo de columna (los datos del proyecto no pasan por tx; solo las etiquetas de enum). */
export const cellText = (col, value) => {
  if (isEmpty(value)) return '—';
  if (col.type === 'tags') return [].concat(value).map((v) => (col.options?.[v] ? tx(col.options[v]) : String(v))).join(', ');
  if (col.type === 'enum') return col.options?.[value] ? tx(col.options[value]) : String(value);
  if (col.type === 'date') {
    // «2020-01-15» (columna `date`) se lee como fecha local: con new Date() sería UTC y en México mostraría el día anterior
    const day = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(value));
    const d = day ? new Date(Number(day[1]), Number(day[2]) - 1, Number(day[3])) : new Date(value);
    return Number.isNaN(d.getTime()) ? String(value) : d.toLocaleDateString(dateLocale());
  }
  if (col.type === 'number') return Number(value).toLocaleString(dateLocale());
  return String(value);
};

export { isEmpty };
