import { describe, it, expect } from 'vitest';
import { ROLE_KEYS } from '@/lib/permissions/catalog';
// Permisos validados de cada rol (la misma lista que la base entrega con my_permissions())
import { permissionsFor } from '../../docker/local-db/modelo/permisos_por_rol.mjs';
import { getVisibleHubs } from './navigation';

const hubsFor = (roleKey, registryIds = []) => getVisibleHubs({ permissions: permissionsFor(roleKey), roleKey, registryIds });
const hubIds = (roleKey, registryIds) => hubsFor(roleKey, registryIds).map((h) => h.id);
const itemTos = (roleKey, registryIds) => hubsFor(roleKey, registryIds).flatMap((h) => h.items.map((i) => i.to));
const opsTos = (ctx) => (getVisibleHubs(ctx).find((h) => h.id === 'ops')?.items ?? []).map((i) => i.to);

describe('getVisibleHubs', () => {
  it('sin permisos ni rol: solo Progreso General y Portal de Reportes (abiertos a toda cuenta con sesión)', () => {
    const hubs = getVisibleHubs({ permissions: [], roleKey: null, registryIds: [] });
    expect(hubs.map((h) => h.id)).toEqual(['ops']);
    expect(hubs[0].items.map((i) => i.to)).toEqual(['/progress', '/reports-portal']);
  });

  it('cliente ve solo Operaciones (reparaciones publicadas, progreso y portal de reportes)', () => {
    expect(hubIds('client')).toEqual(['ops']);
    expect(itemTos('client')).toEqual(['/operaciones/revision', '/progress', '/reports-portal']);
  });

  it('hse ve Operaciones y HSE, no Comercial ni TI', () => {
    const ids = hubIds('hse');
    expect(ids).toContain('ops');
    expect(ids).toContain('hse');
    expect(ids).not.toContain('com');
    expect(ids).not.toContain('ti');
  });

  it('ti_lead ve los 7 hubs en el orden del spec (Tickets y Auditoría viven en el menú del usuario, ya no hay hub TI)', () => {
    const registryIds = ['fabricantes', 'componentes', 'cliente', 'materiales', 'rh', 'servicios'];
    expect(hubIds('ti_lead', registryIds)).toEqual(['ops', 'com', 'doc', 'cal', 'hse', 'rh', 'cat']);
  });

  it('un hub sin ítems permitidos no aparece (Catálogos sin registros)', () => {
    expect(hubIds('ti_lead', [])).not.toContain('cat');
  });

  it('Catálogos = registros permitidos ∩ permiso del rol (supervisor no ve materiales)', () => {
    const registryIds = ['fabricantes', 'materiales', 'cliente'];
    const cat = hubsFor('supervisor', registryIds).find((h) => h.id === 'cat');
    expect(cat.items.map((i) => i.to)).toEqual(['/centro-admin/fabricantes', '/centro-admin/cliente']);
  });

  it('Parques Eólicos (pe) aparece en Catálogos para quien tiene el permiso de parques', () => {
    const tos = (role) => (hubsFor(role, ['pe']).find((h) => h.id === 'cat')?.items ?? []).map((i) => i.to);
    ['ti_lead', 'planner_palas', 'planner_mtto', 'supervisor', 'coord_palas'].forEach((r) => expect(tos(r)).toEqual(['/centro-admin/pe']));
    ['comercial', 'hse', 'client', 'quality'].forEach((r) => expect(tos(r)).toEqual([]));
  });

  it('Recursos Humanos ya no está en Catálogos: vive en su propio hub', () => {
    const registryIds = ['fabricantes', 'componentes', 'cliente', 'materiales', 'rh', 'servicios'];
    const cat = hubsFor('ti_lead', registryIds).find((h) => h.id === 'cat');
    expect(cat.items.map((i) => i.to)).not.toContain('/centro-admin/rh');
    const rh = hubsFor('ti_lead', registryIds).find((h) => h.id === 'rh');
    expect(rh.items[0]).toMatchObject({ label: 'Colaboradores', to: '/centro-admin/rh' });
  });

  it('RH → Colaboradores solo aparece si la base le da acceso al registro de RH', () => {
    const rhTos = (registryIds) => (hubsFor('hr_admin', registryIds).find((h) => h.id === 'rh')?.items ?? []).map((i) => i.to);
    expect(rhTos(['rh'])).toContain('/centro-admin/rh');
    expect(rhTos([])).not.toContain('/centro-admin/rh');
    expect(rhTos([])).toContain('/rh/capacitaciones');
  });

  it('hr_admin no tiene hub Catálogos', () => {
    expect(hubIds('hr_admin', ['rh', 'cliente', 'vehiculos'])).not.toContain('cat');
  });

  it('ya no hay hub TI: nadie ve /ti/tickets, /ti/aprobaciones ni /dev/auditoria en el menú lateral', () => {
    for (const role of ['ti_lead', 'ti_dev']) {
      for (const to of ['/ti/tickets', '/ti/aprobaciones', '/dev/auditoria']) expect(itemTos(role)).not.toContain(to);
    }
  });

  it('cliente ve «Reparaciones publicadas»; el reparador ve «Mis informes de reparación»', () => {
    const labelOf = (roleKey, to) => hubsFor(roleKey).flatMap((h) => h.items).find((i) => i.to === to)?.label;
    expect(labelOf('repairer', '/campo/reparaciones')).toBe('Mis informes de reparación');
    expect(labelOf('coord_palas', '/campo/reparaciones')).toBe('Informes de reparación');
    expect(labelOf('client', '/operaciones/revision')).toBe('Reparaciones publicadas');
    expect(labelOf('coord_palas', '/operaciones/revision')).toBe('Revisión de reparaciones');
  });

  it('todo rol conocido produce hubs con ítems (ninguno queda vacío)', () => {
    for (const k of ROLE_KEYS) hubsFor(k, ['rh']).forEach((h) => expect(h.items.length).toBeGreaterThan(0));
  });
});

describe('getVisibleHubs: inspecciones con dron, LPS y generador por permiso (ya no por rol heredado)', () => {
  it('Inspecciones de Palas e Inspecciones LPS: personal con inspections:read', () => {
    const tos = opsTos({ permissions: ['inspections:read'], roleKey: 'direccion' });
    expect(tos).toEqual(expect.arrayContaining(['/projects', '/capture']));
    expect(tos).not.toContain('/wtg-generator'); // solo consulta: sin generador
  });

  it('el cliente no ve Inspecciones de Palas ni LPS aunque tenga inspections:read (solo personal)', () => {
    const tos = opsTos({ permissions: ['inspections:read', 'inspections:write'], roleKey: 'client' });
    expect(tos).not.toContain('/projects');
    expect(tos).not.toContain('/capture');
  });

  it('sin inspections:read, el personal no las ve', () => {
    const tos = opsTos({ permissions: ['projects:read'], roleKey: 'repairer' });
    expect(tos).not.toContain('/projects');
    expect(tos).not.toContain('/capture');
  });

  it('Generador WTG: inspections:write', () => {
    expect(opsTos({ permissions: ['inspections:write'], roleKey: 'supervisor' })).toContain('/wtg-generator');
    expect(opsTos({ permissions: ['inspections:read'], roleKey: 'supervisor' })).not.toContain('/wtg-generator');
  });

  it('Progreso General y Portal de Reportes: toda cuenta con sesión, con o sin permisos', () => {
    for (const ctx of [
      { permissions: [], roleKey: 'repairer' },
      { permissions: [], roleKey: 'client' },
      { permissions: ['hse:read'], roleKey: 'hse' },
    ]) {
      expect(opsTos(ctx)).toEqual(expect.arrayContaining(['/progress', '/reports-portal']));
    }
  });

  it('con los permisos validados: planner ve inspecciones, LPS y generador; el reparador solo progreso y portal', () => {
    expect(itemTos('planner_palas')).toEqual(expect.arrayContaining(['/projects', '/capture', '/wtg-generator']));
    expect(itemTos('repairer')).not.toEqual(expect.arrayContaining(['/projects']));
    expect(itemTos('repairer')).not.toContain('/capture');
    expect(itemTos('repairer')).toEqual(expect.arrayContaining(['/progress', '/reports-portal']));
  });
});
