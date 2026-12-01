import { describe, it, expect } from 'vitest';
import { ROLE_ACCESS, USER_ROLES, canAccessPath, getAllowedDashboardCards, isAdminRole } from '@/lib/utils';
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
    expect(USER_ROLES.CLIENT).toBe('client');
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

describe('paridad: management conserva exactamente los derechos operativos del antiguo admin', () => {
  // Rutas que tenía el rol admin antes del cambio (ADMIN_OPERATIONAL_ROUTES + SETTINGS_ROUTES).
  const RUTAS_ADMIN_ANTES = [
    '/', '/profile', '/projects', '/progress', '/avances', '/centro-admin', '/capture', '/reports-portal',
    '/report-viewer', '/report-editor', '/damage-editor', '/damage-editor-test', '/image-viewer', '/wtg-generator',
    '/settings', '/admin',
  ];

  it('mismas rutas, ni más ni menos', () => {
    expect([...ROLE_ACCESS.management].sort()).toEqual([...RUTAS_ADMIN_ANTES].sort());
  });

  it('el rol admin retirado ya no concede nada', () => {
    expect(ROLE_ACCESS.admin).toBeUndefined();
    expect(canAccessPath('admin', '/projects')).toBe(false);
    expect(isAdminRole('admin')).toBe(false);
  });

  it('management y dev son administradores; technician y client no', () => {
    expect(isAdminRole('management')).toBe(true);
    expect(isAdminRole('dev')).toBe(true);
    expect(isAdminRole('technician')).toBe(false);
    expect(isAdminRole('client')).toBe(false);
    expect(isAdminRole(null)).toBe(false);
  });

  it('mismas tarjetas de dashboard que dev', () => {
    expect(getAllowedDashboardCards('management')).toEqual(getAllowedDashboardCards('dev'));
  });

  it('technician y client siguen sin /centro-admin ni /settings', () => {
    for (const rol of ['technician', 'client']) {
      expect(canAccessPath(rol, '/centro-admin/rh')).toBe(false);
      expect(canAccessPath(rol, '/settings')).toBe(false);
    }
    expect(canAccessPath('management', '/centro-admin/rh')).toBe(true);
  });
});
