import { describe, it, expect } from 'vitest';
import { EMPTY_FORM, LEGACY, NEW_MANUFACTURER, farmToForm, formToDb, modelsOf, totalCapacityMw } from './windFarmForm';

const MFRS = [
  { id: 'm1', name: 'VESTAS', manufacturer_models: [{ id: 'v1', model: 'V117/3300', capacity_mw: 3.3 }, { id: 'v2', model: 'V90', capacity_mw: null }] },
  { id: 'm2', name: 'GE VERNOVA', manufacturer_models: [] },
];
const FARM = {
  name: 'LA MESA', city: 'Ciudad Victoria', state_code: 'TAM', state: 'Tamaulipas', manufacturer: 'VESTAS', manufacturer_id: 'm1',
  wtg_model: 'V117/3300', wtg_model_id: 'v1', turbine_count: 100, wtg_capacity_mw: 2, operational_status: 'operacion',
  construction_year: 2015, lat: 25.5, lon: -98.2, developer: 'Vestas Wind', market_scheme: 'Autoabastecimiento',
};

describe('totalCapacityMw', () => {
  it('multiplica cantidad por capacidad con 2 decimales y evita errores de coma flotante', () => {
    expect(totalCapacityMw(100, 2)).toBe(200);
    expect(totalCapacityMw('19', '3.3')).toBe(62.7);
    expect(totalCapacityMw(26, 3.3)).toBe(85.8);
  });
  it('sin alguno de los datos no hay total', () => {
    expect(totalCapacityMw('', 2)).toBeNull();
    expect(totalCapacityMw(10, '')).toBeNull();
    expect(totalCapacityMw(null, null)).toBeNull();
    expect(totalCapacityMw('abc', 2)).toBeNull();
  });
  it('0 turbinas es un dato válido (total 0)', () => {
    expect(totalCapacityMw(0, 2)).toBe(0);
  });
});

describe('modelsOf', () => {
  it('devuelve los modelos del fabricante y vacío si no hay fabricante, es nuevo o sin enlazar', () => {
    expect(modelsOf(MFRS, 'm1').map((m) => m.model)).toEqual(['V117/3300', 'V90']);
    expect(modelsOf(MFRS, 'm2')).toEqual([]);
    expect(modelsOf(MFRS, '')).toEqual([]);
    expect(modelsOf(MFRS, NEW_MANUFACTURER)).toEqual([]);
    expect(modelsOf(MFRS, LEGACY)).toEqual([]);
  });
});

describe('farmToForm', () => {
  it('lee fabricante y modelo por id, y ciudad, clave del estado y estado operativo', () => {
    const f = farmToForm(FARM, MFRS);
    expect(f).toMatchObject({
      manufacturer_id: 'm1', wtg_model_id: 'v1', city: 'Ciudad Victoria', state_code: 'TAM', operational_status: 'operacion',
      wtg_count: 100, wtg_capacity_mw: 2, construction_date: '2015-01-01',
    });
    expect(f).not.toHaveProperty('state'); // el nombre del estado solo se muestra; el formulario trabaja con la clave
  });

  it('el id manda sobre el nombre: un parque con texto viejo pero id vigente apunta al fabricante actual', () => {
    const f = farmToForm({ ...FARM, manufacturer: 'NORDEX ACCIONA', manufacturer_id: 'm2' }, MFRS);
    expect(f.manufacturer_id).toBe('m2');
  });

  it('sin id, busca por nombre; si tampoco coincide, queda «sin enlazar» (nunca vacío)', () => {
    expect(farmToForm({ ...FARM, manufacturer_id: null }, MFRS).manufacturer_id).toBe('m1');
    const legacy = farmToForm({ ...FARM, manufacturer: 'XYZ', manufacturer_id: null, wtg_model_id: null, wtg_model: 'ABC' }, MFRS);
    expect(legacy).toMatchObject({ manufacturer_id: LEGACY, legacy_manufacturer: 'XYZ', wtg_model_id: LEGACY, legacy_model: 'ABC' });
  });

  it('un parque sin fabricante ni modelo queda vacío', () => {
    expect(farmToForm({ name: 'X' }, MFRS)).toMatchObject({ manufacturer_id: '', wtg_model_id: '', operational_status: '', city: '', state_code: '' });
  });
});

describe('formToDb: guardar sin perder datos', () => {
  const base = () => farmToForm(FARM, MFRS);

  it('guarda ciudad, clave del estado, estado operativo y la capacidad total calculada', () => {
    const out = formToDb({ ...base(), city: ' Llera ', state_code: 'OAX', wtg_count: '19', wtg_capacity_mw: '3.3', operational_status: 'no_operativo' }, MFRS);
    expect(out).toMatchObject({
      city: 'Llera', state_code: 'OAX', turbine_count: 19, wtg_capacity_mw: 3.3, total_capacity_mw: 62.7, operational_status: 'no_operativo',
    });
    expect(out).not.toHaveProperty('state'); // la columna de texto ya no existe
  });

  it('fabricante y modelo por id, con el texto sincronizado al nombre del catálogo', () => {
    const out = formToDb({ ...base(), manufacturer_id: 'm1', wtg_model_id: 'v2' }, MFRS);
    expect(out).toMatchObject({ manufacturer_id: 'm1', manufacturer: 'VESTAS', wtg_model_id: 'v2', wtg_model: 'V90' });
  });

  it('un parque con texto viejo y id vigente se corrige al nombre del catálogo (no se pierde)', () => {
    const f = farmToForm({ ...FARM, manufacturer: 'NORDEX ACCIONA', manufacturer_id: 'm2', wtg_model_id: null, wtg_model: null }, MFRS);
    expect(formToDb(f, MFRS)).toMatchObject({ manufacturer_id: 'm2', manufacturer: 'GE VERNOVA' });
  });

  it('fabricante o modelo «sin enlazar» NO se tocan: las columnas ni aparecen (el bug de borrar el fabricante)', () => {
    const f = farmToForm({ ...FARM, manufacturer: 'XYZ', manufacturer_id: null, wtg_model_id: null, wtg_model: 'ABC' }, MFRS);
    const out = formToDb({ ...f, wtg_count: '5' }, MFRS);
    for (const k of ['manufacturer', 'manufacturer_id', 'wtg_model', 'wtg_model_id']) expect(out, k).not.toHaveProperty(k);
    expect(out.turbine_count).toBe(5);
  });

  it('un id que no está en la lista cargada (p. ej. falló la carga del catálogo) tampoco se toca', () => {
    const out = formToDb(base(), []);
    for (const k of ['manufacturer', 'manufacturer_id', 'wtg_model', 'wtg_model_id']) expect(out, k).not.toHaveProperty(k);
  });

  it('elegir «Seleccione un fabricante» limpia fabricante y modelo (decisión explícita del usuario)', () => {
    const out = formToDb({ ...base(), manufacturer_id: '', wtg_model_id: '' }, MFRS);
    expect(out).toMatchObject({ manufacturer_id: null, manufacturer: null, wtg_model_id: null, wtg_model: null });
  });

  it('un modelo que no es del fabricante elegido no se escribe', () => {
    const out = formToDb({ ...base(), manufacturer_id: 'm2', wtg_model_id: 'v1' }, MFRS);
    expect(out).toMatchObject({ manufacturer_id: 'm2', manufacturer: 'GE VERNOVA' });
    expect(out).not.toHaveProperty('wtg_model_id');
  });

  it('sin cantidad o sin capacidad, la capacidad total no se escribe (no se borra la que ya hubiera)', () => {
    const out = formToDb({ ...base(), wtg_count: '', wtg_capacity_mw: '3' }, MFRS);
    expect(out).not.toHaveProperty('total_capacity_mw');
    expect(out.turbine_count).toBeNull();
  });

  it('vacíos como NULL y el año de la fecha de construcción', () => {
    const out = formToDb({ ...EMPTY_FORM, name: ' Nuevo ', construction_date: '2024-03-05' }, MFRS);
    expect(out).toMatchObject({ name: 'Nuevo', city: null, state_code: null, lat: null, lon: null, operational_status: null, construction_year: 2024 });
  });
});

describe('desarrollador y esquema de mercado', () => {
  it('se leen del parque y se guardan recortados', () => {
    const f = farmToForm(FARM, MFRS);
    expect(f).toMatchObject({ developer: 'Vestas Wind', market_scheme: 'Autoabastecimiento' });
    const out = formToDb({ ...f, developer: '  Enel Green Power ', market_scheme: ' LIE (1ra SLP) ' }, MFRS);
    expect(out).toMatchObject({ developer: 'Enel Green Power', market_scheme: 'LIE (1ra SLP)' });
  });

  it('vacíos se guardan como NULL y un parque sin ellos abre con campos vacíos', () => {
    expect(farmToForm({ name: 'X' }, MFRS)).toMatchObject({ developer: '', market_scheme: '' });
    expect(formToDb({ ...farmToForm(FARM, MFRS), developer: '', market_scheme: '  ' }, MFRS)).toMatchObject({ developer: null, market_scheme: null });
  });
});
