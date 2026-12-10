import { describe, it, expect } from 'vitest';
import { lifecycleOf, serviceLine, escapeSearch, isLegacyCode, GROUP_STATUSES } from './projectLifecycle';
import { nextProjectCode } from './projectCode';

describe('lifecycleOf (estado real de Docker → ciclo de vida)', () => {
  const of = (status, extra = {}) => lifecycleOf({ status, code: 'PE-12-26', ...extra });

  it('mapea los 7 estados reales', () => {
    expect(of('planificacion')).toMatchObject({ id: 'planeacion', group: 'planeados', pill: 'planning' });
    expect(of('programado')).toMatchObject({ id: 'aprobado', label: 'Programado', group: 'planeados' });
    expect(of('en_ejecucion')).toMatchObject({ id: 'ejecucion', group: 'activos', pill: 'progress' });
    expect(of('pausado')).toMatchObject({ id: 'ejecucion', aside: 'pausado', group: 'activos', pill: 'pending' });
    expect(of('finalizado')).toMatchObject({ id: 'concluido', group: 'concluidos', pill: 'done' });
    expect(of('cancelado')).toMatchObject({ aside: 'cancelado', group: 'concluidos', pill: 'cancelled' });
    expect(of('rechazado')).toMatchObject({ aside: 'rechazado', group: 'concluidos', pill: 'cancelled' });
  });

  it('planificación con aprobación comercial pasa a "Aprobado comercial"', () => {
    expect(of('planificacion', { commercialApprovedAt: '2026-10-06T00:00:00Z' })).toMatchObject({ id: 'aprobado', label: 'Aprobado comercial' });
  });

  it('finalizado con código legado se muestra como Cerrado (legado)', () => {
    expect(lifecycleOf({ status: 'finalizado', code: 'SLV-2024-117' })).toMatchObject({ id: 'legado', label: 'Cerrado', group: 'concluidos' });
  });

  it('estado nulo o desconocido cae en Concluidos sin lanzar', () => {
    expect(lifecycleOf({ status: null, code: null })).toMatchObject({ group: 'concluidos' });
    expect(lifecycleOf({ status: 'raro', code: 'PE-1-26' })).toMatchObject({ group: 'concluidos' });
    expect(lifecycleOf(undefined)).toMatchObject({ group: 'concluidos' });
  });

  it('GROUP_STATUSES cubre los 7 estados exactamente una vez', () => {
    const all = [...GROUP_STATUSES.activos, ...GROUP_STATUSES.planeados, ...GROUP_STATUSES.concluidos].sort();
    expect(all).toEqual(['cancelado', 'en_ejecucion', 'finalizado', 'pausado', 'planificacion', 'programado', 'rechazado']);
  });
});

describe('serviceLine', () => {
  it('Servicios de palas → Palas', () => {
    expect(serviceLine('Servicios de palas')).toBe('Palas');
  });
  it('null, Mantenimiento, Servicios de verticales y Supervisión → Mantenimiento', () => {
    ['Mantenimiento', 'Servicios de verticales', 'Supervisión', null, undefined, ''].forEach((c) => expect(serviceLine(c)).toBe('Mantenimiento'));
  });
});

describe('isLegacyCode', () => {
  it('PE-N-AA no es legado; otros formatos o vacío sí', () => {
    expect(isLegacyCode('PE-162-26')).toBe(false);
    expect(isLegacyCode('PE-0821-26')).toBe(false);
    expect(isLegacyCode('SLV-2024-117')).toBe(true);
    expect(isLegacyCode('')).toBe(true);
    expect(isLegacyCode(null)).toBe(true);
  });
});

describe('escapeSearch (filtro or() de PostgREST)', () => {
  it('neutraliza , ( ) % * y barras', () => {
    expect(escapeSearch('a,b')).toBe('a b');
    expect(escapeSearch('x)or(y')).toBe('x or y');
    expect(escapeSearch('50%*\\')).toBe('50');
  });
  it('recorta y colapsa espacios; vacío o no-string → ""', () => {
    expect(escapeSearch('  Sierra   Norte ')).toBe('Sierra Norte');
    expect(escapeSearch(null)).toBe('');
    expect(escapeSearch(undefined)).toBe('');
    expect(escapeSearch(42)).toBe('');
  });
});

describe('nextProjectCode', () => {
  it('PE-0163-26 tras PE-162-26 (ignora otros años y formatos libres)', () => {
    expect(nextProjectCode(['PE-162-26', 'PE-160-26', 'PE-999-25', 'SLV-2024-117', null], 2026)).toBe('PE-0163-26');
  });
  it('sin códigos del año empieza en PE-0001-AA', () => {
    expect(nextProjectCode([], 2026)).toBe('PE-0001-26');
    expect(nextProjectCode(['PE-5-25'], 2026)).toBe('PE-0001-26');
  });
  it('año de dos dígitos con cero a la izquierda', () => {
    expect(nextProjectCode([], 2009)).toBe('PE-0001-09');
  });
  it('un número de 4 dígitos ya existente se respeta', () => {
    expect(nextProjectCode(['PE-0821-26'], 2026)).toBe('PE-0822-26');
  });
});
