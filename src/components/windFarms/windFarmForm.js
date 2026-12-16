/**
 * Formulario de parques eólicos <-> columnas de `wind_farms` (funciones puras, sin React, para poder probarlas).
 *
 * Reglas para no perder datos al editar (la base ya enlaza fabricante y modelo por id, y conserva además el texto):
 *  - El fabricante y el modelo se leen y se guardan por `manufacturer_id` / `wtg_model_id`; el texto (`manufacturer`,
 *    `wtg_model`) se mantiene sincronizado con el nombre del catálogo.
 *  - Si un parque solo trae el texto (sin id o con un nombre que ya no está en el catálogo), el formulario lo muestra como
 *    opción «sin enlazar» y, mientras no se cambie, NO se toca en la base (jamás se escribe NULL por no encontrarlo).
 *  - La capacidad total se calcula (cantidad × capacidad por WTG) y solo se escribe cuando ambos datos existen.
 *  - El estado se guarda por clave del catálogo (`state_code` → `mx_states`); el texto `state` ya no existe en la base.
 *
 * Pendiente de backend, deliberadamente fuera de aquí (no hay columnas): RFC, dirección fiscal estructurada (calle, CP,
 * país; solo existe `fiscal_location` como texto), Componentes y la fecha completa de construcción (solo `construction_year`).
 */

/** Valor del selector para un fabricante/modelo que solo existe como texto en el parque. */
export const LEGACY = '__legacy__';
/** Valor del selector para dar de alta un fabricante nuevo (el alta de parques aún es solo vista previa). */
export const NEW_MANUFACTURER = '__new__';

export const OPERATIONAL_STATUS = Object.freeze({ operacion: 'Operativo', no_operativo: 'No operativo' });

export const EMPTY_FORM = {
  name: '',
  rfc: '',
  city: '',
  state_code: '',
  developer: '',
  market_scheme: '',
  manufacturer_id: '',
  legacy_manufacturer: '',
  new_manufacturer_name: '',
  new_manufacturer_location: '',
  new_manufacturer_contact: '',
  wtg_model_id: '',
  legacy_model: '',
  wtg_count: '',
  wtg_capacity_mw: '',
  operational_status: '',
  construction_date: '',
  latitude: '',
  longitude: '',
  fiscal_street: '',
  fiscal_postal_code: '',
  fiscal_country: 'México',
  components: [],
};

const hasValue = (v) => v !== '' && v !== null && v !== undefined;

/** Capacidad total del parque en MW (cantidad × capacidad por WTG, 2 decimales), o null si falta alguno de los datos. */
export const totalCapacityMw = (count, capacityPerWtg) => {
  if (!hasValue(count) || !hasValue(capacityPerWtg)) return null;
  const total = Number(count) * Number(capacityPerWtg);
  return Number.isFinite(total) ? Number(total.toFixed(2)) : null;
};

/** Modelos del catálogo del fabricante elegido (vacío si no hay fabricante o es nuevo/sin enlazar). */
export const modelsOf = (manufacturers, manufacturerId) =>
  manufacturers.find((m) => m.id === manufacturerId)?.manufacturer_models ?? [];

/** Valores del formulario a partir de un parque existente (para editar). */
export const farmToForm = (farm, manufacturers) => {
  const byName = manufacturers.find((m) => m.name === farm.manufacturer);
  return {
    ...EMPTY_FORM,
    name: farm.name || '',
    city: farm.city || '',
    state_code: farm.state_code || '',
    developer: farm.developer || '',
    market_scheme: farm.market_scheme || '',
    manufacturer_id: farm.manufacturer_id || byName?.id || (farm.manufacturer ? LEGACY : ''),
    legacy_manufacturer: farm.manufacturer || '',
    wtg_model_id: farm.wtg_model_id || (farm.wtg_model ? LEGACY : ''),
    legacy_model: farm.wtg_model || '',
    wtg_count: farm.turbine_count ?? '',
    wtg_capacity_mw: farm.wtg_capacity_mw ?? '',
    operational_status: farm.operational_status || '',
    // la base solo guarda el año de construcción
    construction_date: farm.construction_year ? `${farm.construction_year}-01-01` : '',
    latitude: farm.lat ?? '',
    longitude: farm.lon ?? '',
  };
};

/**
 * Valores del formulario a columnas de `wind_farms` (solo las que existen hoy). Las columnas que no deben tocarse
 * (fabricante o modelo sin enlazar, capacidad total sin datos) simplemente no aparecen en el resultado.
 * @param {typeof EMPTY_FORM} v
 * @param {Array<{ id: string, name: string, manufacturer_models?: Array<{ id: string, model: string }> }>} manufacturers
 */
export const formToDb = (v, manufacturers) => {
  const out = {
    name: v.name.trim(),
    city: v.city.trim() || null,
    state_code: v.state_code || null,
    developer: v.developer.trim() || null,
    market_scheme: v.market_scheme.trim() || null,
    turbine_count: hasValue(v.wtg_count) ? Number(v.wtg_count) : null,
    wtg_capacity_mw: hasValue(v.wtg_capacity_mw) ? Number(v.wtg_capacity_mw) : null,
    operational_status: v.operational_status || null,
    construction_year: v.construction_date ? Number(v.construction_date.slice(0, 4)) : null,
    lat: hasValue(v.latitude) ? Number(v.latitude) : null,
    lon: hasValue(v.longitude) ? Number(v.longitude) : null,
  };

  // Fabricante: por id; el texto se sincroniza con el nombre del catálogo
  const mfr = manufacturers.find((m) => m.id === v.manufacturer_id);
  if (!v.manufacturer_id) {
    out.manufacturer_id = null;
    out.manufacturer = null;
  } else if (mfr) {
    out.manufacturer_id = mfr.id;
    out.manufacturer = mfr.name;
  } // LEGACY, «nuevo» o un id que no está en la lista cargada: no se toca

  // Modelo: por id dentro de los modelos del fabricante elegido
  const model = mfr?.manufacturer_models?.find((m) => m.id === v.wtg_model_id);
  if (!v.wtg_model_id) {
    out.wtg_model_id = null;
    out.wtg_model = null;
  } else if (model) {
    out.wtg_model_id = model.id;
    out.wtg_model = model.model;
  }

  const total = totalCapacityMw(v.wtg_count, v.wtg_capacity_mw);
  if (total !== null) out.total_capacity_mw = total;
  return out;
};
