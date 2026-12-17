import { describe, it, expect } from 'vitest';
import * as utils from '@/lib/utils';
import { ADMIN_REGISTRIES, findAdminRegistry, getLandingRegistry, getVisibleRegistries } from '@/config/adminRegistries';

// Los 11 registros que conoce la base (private.admin_registries en rbac_02). Si se añade uno, se añade en los dos lados.
const DB_REGISTRY_IDS = [
  'pe', 'fabricantes', 'componentes', 'cliente', 'materiales', 'rh',
  'proyectos', 'servicios', 'vehiculos', 'procedimientos', 'indicadores',
];

// Lo que devolvería my_registry_access() a cada perfil (matriz aprobada). En el frontend no se decide: se ordena.
const ACCESS = {
  administrative: ['procedimientos', 'servicios', 'proyectos', 'pe', 'fabricantes', 'componentes', 'materiales'],
  hr: ['cliente', 'rh', 'vehiculos'],
  quality: ['indicadores', 'procedimientos', 'materiales'],
  dev: DB_REGISTRY_IDS,
};

describe('catálogo de registros del Centro Administrativo', () => {
  it('coincide con los ids que conoce la base', () => {
    expect([...ADMIN_REGISTRIES.map((r) => r.id)].sort()).toEqual([...DB_REGISTRY_IDS].sort());
  });

  it('«componentes» existe y va después de «fabricantes»', () => {
    const ids = ADMIN_REGISTRIES.map((r) => r.id);
    expect(findAdminRegistry('componentes')).toBeTruthy();
    expect(ids.indexOf('componentes')).toBe(ids.indexOf('fabricantes') + 1);
  });

  it('«cliente» (registro) no se confunde con el rol client', () => {
    expect(findAdminRegistry('cliente')?.label).toBe('Cliente');
    expect(findAdminRegistry('client')).toBeFalsy();
  });
});

describe('registros visibles y registro de aterrizaje por perfil', () => {
  it.each([
    ['administrative', ['pe', 'fabricantes', 'componentes', 'materiales', 'proyectos', 'servicios', 'procedimientos'], 'pe'],
    ['hr', ['cliente', 'rh', 'vehiculos'], 'cliente'],
    ['quality', ['materiales', 'procedimientos', 'indicadores'], 'materiales'],
    ['dev', DB_REGISTRY_IDS.length ? ['pe', 'fabricantes', 'componentes', 'cliente', 'materiales', 'rh', 'proyectos', 'servicios', 'vehiculos', 'procedimientos', 'indicadores'] : [], 'pe'],
  ])('%s: orden del menú y aterrizaje', (perfil, esperado, aterrizaje) => {
    expect(getVisibleRegistries(ACCESS[perfil]).map((r) => r.id)).toEqual(esperado);
    expect(getLandingRegistry(ACCESS[perfil])?.id).toBe(aterrizaje);
  });

  it('sin registros (technician, client o management sin acceso): lista vacía y sin aterrizaje', () => {
    expect(getVisibleRegistries([])).toEqual([]);
    expect(getLandingRegistry([])).toBeNull();
    expect(getLandingRegistry(undefined)).toBeNull();
  });

  it('ignora ids que la app no conoce (no inventa pantallas)', () => {
    expect(getVisibleRegistries(['no_existe', 'rh']).map((r) => r.id)).toEqual(['rh']);
  });

  it('cada registro lo ve al menos un sub-rol', () => {
    const cubiertos = new Set([...ACCESS.administrative, ...ACCESS.hr, ...ACCESS.quality]);
    expect([...cubiertos].sort()).toEqual([...DB_REGISTRY_IDS].sort());
  });
});

describe('sin rol grueso en el front', () => {
  // Las rutas ya no se deciden por rol (dev/management/technician/client): cada una pasa por PermissionGuard (permiso de
  // la base y/o «solo personal») o por RegistryGuard (my_registry_access).
  it('lib/utils ya no trae el mapa de rutas por rol ni sus ayudantes', () => {
    for (const gone of ['USER_ROLES', 'ROLE_ACCESS', 'isAdminRole', 'canAccessPath', 'getHomePathForRole', 'getAllowedDashboardCards']) {
      expect(utils).not.toHaveProperty(gone);
    }
    expect(typeof utils.cn).toBe('function');
  });
});
