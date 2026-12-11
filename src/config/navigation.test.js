import { describe, it, expect } from 'vitest';
import { ROLE_KEYS, permissionsFor, legacyRoleFor } from '@/lib/permissions/catalog';
import { getVisibleHubs } from './navigation';

const hubsFor = (roleKey, registryIds = []) =>
  getVisibleHubs({ permissions: permissionsFor(roleKey), legacyRole: legacyRoleFor(roleKey), roleKey, registryIds });
const hubIds = (roleKey, registryIds) => hubsFor(roleKey, registryIds).map((h) => h.id);
const itemTos = (roleKey, registryIds) => hubsFor(roleKey, registryIds).flatMap((h) => h.items.map((i) => i.to));

describe('getVisibleHubs', () => {
  it('sin permisos ni rol heredado no devuelve hubs', () => {
    expect(getVisibleHubs({ permissions: [], legacyRole: null, roleKey: null, registryIds: [] })).toEqual([]);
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

  it('inspecciones y generador siguen siendo solo de gerencia y dev (rol heredado)', () => {
    expect(itemTos('planner_palas')).toEqual(expect.arrayContaining(['/projects', '/capture', '/wtg-generator']));
    expect(itemTos('repairer')).not.toEqual(expect.arrayContaining(['/projects']));
    expect(itemTos('repairer')).toEqual(expect.arrayContaining(['/progress', '/reports-portal']));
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
