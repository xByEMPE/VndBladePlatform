import { describe, it, expect } from 'vitest';
import { googleMapsUrl, formatCoords, placeLabel, formatMw, filterFarms } from './windFarmFormat';

describe('googleMapsUrl', () => {
  it('apunta a Google Maps con lat,lon', () => {
    expect(googleMapsUrl(25.7968548, -98.233143)).toBe('https://www.google.com/maps?q=25.7968548%2C-98.233143');
  });
});

describe('formatCoords', () => {
  it('muestra 4 decimales', () => {
    expect(formatCoords(25.7968548, -98.233143)).toBe('25.7969, -98.2331');
  });
  it('vacío si falta una coordenada', () => {
    expect(formatCoords(25.1, null)).toBe('');
  });
});

describe('placeLabel', () => {
  it('ciudad y estado', () => {
    expect(placeLabel({ city: 'Reynosa', state: 'Tamaulipas' })).toBe('Reynosa, Tamaulipas');
  });
  it('marca lo que falta como Sin dato', () => {
    expect(placeLabel({ city: null, state: 'Oaxaca' })).toBe('Sin dato, Oaxaca');
    expect(placeLabel({})).toBe('Sin dato, Sin dato');
  });
});

describe('formatMw', () => {
  it('redondea a 2 decimales y maneja vacíos', () => {
    expect(formatMw(201.3)).toBe('201.3 MW');
    expect(formatMw(null)).toBe('—');
  });
});

describe('filterFarms', () => {
  const farms = [
    { name: 'EL CORTIJO', city: 'Reynosa', state: 'Tamaulipas' },
    { name: 'EURUS', city: 'Juchitán', state: 'Oaxaca' },
    { name: 'LA BUFA', city: null, state: 'Zacatecas' },
  ];

  it('sin texto devuelve todos', () => {
    expect(filterFarms(farms, '  ')).toHaveLength(3);
  });
  it('filtra por nombre, ciudad o estado sin importar acentos', () => {
    expect(filterFarms(farms, 'cortijo').map((f) => f.name)).toEqual(['EL CORTIJO']);
    expect(filterFarms(farms, 'juchitan').map((f) => f.name)).toEqual(['EURUS']);
    expect(filterFarms(farms, 'zacatecas').map((f) => f.name)).toEqual(['LA BUFA']);
  });
  it('con fields limitado a nombre solo busca por nombre', () => {
    expect(filterFarms(farms, 'reynosa', ['name'])).toEqual([]);
    expect(filterFarms(farms, 'eurus', ['name']).map((f) => f.name)).toEqual(['EURUS']);
  });
  it('sin coincidencias devuelve lista vacía', () => {
    expect(filterFarms(farms, 'xyz')).toEqual([]);
  });
});
