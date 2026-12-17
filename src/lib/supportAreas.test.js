import { describe, it, expect } from 'vitest';
import { getVisibleHubs } from '@/config/navigation';
import { USERS_PERMISSIONS, can } from '@/lib/permissions/catalog';
// Permisos validados de cada rol (la misma lista que la base entrega con my_permissions())
import { permissionsFor } from '../../docker/local-db/modelo/permisos_por_rol.mjs';
import { areaForRoute, areaValues, buildAreaOptions } from './supportAreas';

// Igual que SupportNewTicketPage: las secciones del menú del rol y «Gestión de usuarios» si tiene algún permiso de usuarios
const optionsFor = (roleKey, registryIds = []) =>
  buildAreaOptions(
    getVisibleHubs({ permissions: permissionsFor(roleKey), roleKey, registryIds }),
    { canManageUsers: can(permissionsFor(roleKey), USERS_PERMISSIONS) },
  );

describe('buildAreaOptions: solo lo que cada rol ve en su menú', () => {
  it('siempre ofrece Panel principal, Notificaciones y Otra', () => {
    for (const role of ['hse', 'repairer', 'comercial', 'ti_lead']) {
      const values = areaValues(optionsFor(role));
      expect(values).toEqual(expect.arrayContaining(['Panel principal', 'Notificaciones', 'Otra']));
    }
  });

  it('HSE ve las secciones de HSE y no las de Calidad ni Recursos Humanos', () => {
    const values = areaValues(optionsFor('hse'));
    expect(values).toContain('HSE · Extintores');
    expect(values.some((v) => v.startsWith('Calidad ·'))).toBe(false);
    expect(values.some((v) => v.startsWith('Recursos Humanos ·'))).toBe(false);
  });

  it('un técnico (reparador) no ve secciones de HSE, Calidad ni Catálogos', () => {
    const groups = optionsFor('repairer').groups.map((g) => g.label);
    for (const no of ['HSE', 'Calidad', 'Catálogos']) expect(groups).not.toContain(no);
  });

  it('el DEV master ve más grupos que un técnico', () => {
    expect(optionsFor('ti_lead').groups.length).toBeGreaterThan(optionsFor('repairer').groups.length);
  });

  it('«Gestión de usuarios» solo para quien tiene permisos de usuarios: RH y TI (RN-PER-04), no HSE, Calidad ni supervisor', () => {
    expect(areaValues(optionsFor('hr_admin'))).toContain('Gestión de usuarios');
    expect(areaValues(optionsFor('supervisor'))).not.toContain('Gestión de usuarios');
    expect(areaValues(optionsFor('hse'))).not.toContain('Gestión de usuarios');
    expect(areaValues(optionsFor('quality'))).not.toContain('Gestión de usuarios');
    expect(areaValues(optionsFor('ti_lead'))).toContain('Gestión de usuarios');
    expect(areaValues(optionsFor('repairer'))).not.toContain('Gestión de usuarios');
  });

  it('los valores no se repiten (hub · sección) y caben en la columna (≤ 80 caracteres)', () => {
    const values = areaValues(optionsFor('ti_lead', ['fabricantes', 'rh', 'cliente']));
    expect(new Set(values).size).toBe(values.length);
    for (const v of values) expect(v.length).toBeLessThanOrEqual(80);
  });

  it('traduce las etiquetas pero guarda el valor en español', () => {
    const options = buildAreaOptions([{ label: 'HSE', items: [{ label: 'Extintores', to: '/hse/extintores' }] }], { translate: (s) => `EN:${s}` });
    expect(options.groups[0].label).toBe('EN:HSE');
    expect(options.groups[0].items[0]).toMatchObject({ value: 'HSE · Extintores', label: 'EN:Extintores' });
  });
});

describe('areaForRoute', () => {
  const options = buildAreaOptions(
    [{ label: 'Operaciones', items: [{ label: 'Proyectos', to: '/operaciones/proyectos' }, { label: 'Planeación', to: '/operaciones/planeacion' }] }],
    { canManageUsers: true },
  );

  it('«/» es el Panel principal', () => {
    expect(areaForRoute('/', options)).toBe('Panel principal');
  });
  it('usa la sección permitida cuya ruta es el prefijo más largo', () => {
    expect(areaForRoute('/operaciones/proyectos/abc/reportes', options)).toBe('Operaciones · Proyectos');
    expect(areaForRoute('/operaciones/planeacion', options)).toBe('Operaciones · Planeación');
    expect(areaForRoute('/settings', options)).toBe('Gestión de usuarios');
  });
  it('un prefijo parcial no cuenta (/operaciones/proyectosX) y lo que el rol no ve no se propone', () => {
    expect(areaForRoute('/operaciones/proyectosX', options)).toBe('');
    expect(areaForRoute('/hse/extintores', options)).toBe('');
    expect(areaForRoute('', options)).toBe('');
    expect(areaForRoute(null, options)).toBe('');
  });
});
