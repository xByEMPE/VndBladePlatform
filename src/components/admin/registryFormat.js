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

/** Comparador por tipo; los vacíos van siempre al final. */
export const compareBy = (col, dir) => (a, b) => {
  const va = a[col.key];
  const vb = b[col.key];
  if (isEmpty(va) || isEmpty(vb)) return isEmpty(va) === isEmpty(vb) ? 0 : isEmpty(va) ? 1 : -1;
  let r;
  if (col.type === 'number') r = Number(va) - Number(vb);
  else if (col.type === 'date') r = new Date(va).getTime() - new Date(vb).getTime();
  else r = cellText(col, va).localeCompare(cellText(col, vb), dateLocale(), { sensitivity: 'base', numeric: true });
  return dir === 'asc' ? r : -r;
};

export { isEmpty };
