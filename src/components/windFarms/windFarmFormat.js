import { tx, dateLocale } from '@/i18n/tx';

/** Utilidades puras del módulo de parques eólicos (sin React, para poder probarlas). */

/** Enlace a Google Maps centrado en las coordenadas (no requiere API key). */
export const googleMapsUrl = (lat, lon) =>
  `https://www.google.com/maps?q=${encodeURIComponent(`${lat},${lon}`)}`;

/** Coordenadas con 4 decimales, p. ej. "25.7969, -98.2331". */
export const formatCoords = (lat, lon) =>
  lat == null || lon == null ? '' : `${Number(lat).toFixed(4)}, ${Number(lon).toFixed(4)}`;

/** Ciudad y estado separados por coma; si falta uno se muestra «Sin dato». */
export const placeLabel = (farm) => `${farm.city || tx('Sin dato')}, ${farm.state || tx('Sin dato')}`;

/** Megawatts con dos decimales como máximo; vacío si no hay dato. */
export const formatMw = (v) =>
  v == null || v === '' ? '—' : `${Number(v).toLocaleString(dateLocale(), { maximumFractionDigits: 2 })} MW`;

/**
 * Filtra parques por texto libre (sin distinguir mayúsculas ni acentos).
 * Por defecto busca en nombre, ciudad y estado; `fields` limita los campos buscados.
 * @param {Array<{ name?: string, city?: string, state?: string }>} farms
 * @param {string} query
 * @param {Array<'name' | 'city' | 'state'>} [fields]
 */
export const filterFarms = (farms, query, fields = ['name', 'city', 'state']) => {
  const q = normalize(query);
  if (!q) return farms;
  return farms.filter((f) => fields.some((k) => normalize(f[k]).includes(q)));
};

const normalize = (v) =>
  (v || '')
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .toLowerCase()
    .trim();
