import { tx } from '@/i18n/tx';
import { isEmpty } from './registryFormat';

/** Valor especial de un filtro: filas sin dato en esa columna (p. ej. colaboradores sin puesto). */
export const EMPTY_FILTER_VALUE = '__empty__';

/**
 * Opciones de cada filtro de una lista. Columna 'enum': sus `options` (en el orden definido); cualquier otra: los
 * valores distintos que hay en las filas (orden alfabético). Si alguna fila no tiene dato, se añade «Sin dato».
 * @param {Array<Record<string, unknown>>} rows
 * @param {Array<import('@/config/adminRegistries').RegistryColumn>} columns
 * @param {Array<{ key: string }>} filters
 * @returns {Array<{ key: string, label: string, options: Array<{ value: string, label: string }> }>}
 */
export const buildFilters = (rows, columns, filters = []) =>
  filters.map(({ key }) => {
    const col = columns.find((c) => c.key === key);
    const present = new Set(rows.flatMap((r) => [].concat(r[key] ?? []).filter((v) => !isEmpty(v)).map(String)));
    const base =
      col?.type === 'enum' || col?.type === 'tags'
        ? Object.entries(col.options ?? {})
            .filter(([value]) => present.has(value))
            .map(([value, label]) => ({ value, label: tx(label) }))
        : [...present].sort((a, b) => a.localeCompare(b, 'es', { sensitivity: 'base', numeric: true })).map((v) => ({ value: v, label: v }));
    const options = rows.some((r) => isEmpty(r[key])) ? [...base, { value: EMPTY_FILTER_VALUE, label: tx('Sin dato') }] : base;
    return { key, label: tx(col?.label ?? key), options };
  });

/** Filas que cumplen todos los filtros activos (los vacíos «Todos» no filtran). */
export const applyFilters = (rows, values) => {
  const active = Object.entries(values).filter(([, v]) => v !== '');
  if (active.length === 0) return rows;
  return rows.filter((row) =>
    active.every(([key, v]) => {
      if (v === EMPTY_FILTER_VALUE) return isEmpty(row[key]);
      return [].concat(row[key] ?? []).map(String).includes(v);
    }),
  );
};
