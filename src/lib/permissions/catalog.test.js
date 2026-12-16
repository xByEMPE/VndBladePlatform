import { describe, it, expect } from 'vitest';
import {
  ROLE_KEYS,
  ROLE_LABELS,
  SECTION_PERMISSIONS,
  roleKeyFor,
  permissionsFor,
  legacyRoleFor,
  can,
} from './catalog';

// Matriz `A` de docs/mockups/2026-12-10/SideNav.dc.html (ids de rol del mockup), con los permisos validados por
// Operaciones y Enrique (per_01, 16-dic-2026): revisión (+reparador, −ti_dev), Documentación (+rh), Capacitación
// (+gestor_doc, −reparador, −auxiliar), Servicios (+coord_palas) y Materiales (+planner_mtto).
const all = ['ti_lider', 'ti_dev'];
const opsRead = [...all, 'planner_palas', 'planner_mtto', 'supervisor', 'coord_palas', 'comercial', 'gestor_doc', 'calidad', 'hse', 'rh', 'reparador', 'auxiliar',
  'direccion', 'almacen', 'hse_aux'];
// Roles de base_03 (no están en el mockup): Dirección consulta casi todo; Auxiliar de seguridad ve lo de HSE; Almacén, materiales
const dir = 'direccion';
const hseRoles = ['hse', 'hse_aux', dir];
const catOps = [...all, 'planner_palas', 'planner_mtto', 'supervisor', 'coord_palas'];
const A = {
  proyectos: opsRead,
  gantt: [...all, 'planner_palas', 'planner_mtto', 'supervisor', 'coord_palas', 'comercial', dir],
  reportes: [...all, 'planner_palas', 'planner_mtto', dir],
  revision: ['ti_lider', 'planner_palas', 'coord_palas', 'calidad', 'reparador', 'cliente', 'hse', 'hse_aux'], // HSE: lo liberado (per_07)
  insp: [...all, 'planner_palas', 'supervisor', 'coord_palas', 'cliente', dir],
  campo: [...all, 'coord_palas', 'calidad', 'reparador', 'auxiliar'],
  aprob: [...all, 'comercial'],
  docpend: [...all, 'gestor_doc', 'rh', dir], docveh: [...all, 'gestor_doc', 'hse', 'rh', 'hse_aux', dir], doccol: [...all, 'gestor_doc', 'rh', dir],
  drive: [...all, 'gestor_doc', 'rh', dir],
  calrep: [...all, 'calidad', dir], calkpi: [...all, 'calidad', dir], calctrl: [...all, 'calidad', dir], caldoc: [...all, 'calidad', dir],
  calenc: [...all, 'calidad', dir],
  hsecum: [...all, ...hseRoles], hsecal: [...all, ...hseRoles], hseveh: [...all, ...hseRoles], hseext: [...all, ...hseRoles],
  hsekit: [...all, ...hseRoles], hsecan: [...all, ...hseRoles], hsedoc: [...all, ...hseRoles],
  rhcol: [...all, 'rh', dir], rhcap: [...all, 'rh', 'gestor_doc', dir], rhveh: [...all, 'rh', dir],
  parques: catOps, fabricantes: catOps, componentes: catOps,
  clientes: [...all, 'planner_palas', 'planner_mtto', 'supervisor'],
  servicios: [...all, 'planner_palas', 'planner_mtto', 'supervisor', 'coord_palas'],
  materiales: [...all, 'planner_palas', 'planner_mtto', 'coord_palas', 'calidad', 'almacen'],
  tickets: all, aprobaciones: ['ti_lider'], auditoria: all,
};
// ids de rol del mockup → claves del spec
const MOCK_TO_KEY = { ti_lider: 'ti_lead', calidad: 'quality', rh: 'hr_admin', reparador: 'repairer', cliente: 'client' };
const keyOf = (mockRole) => MOCK_TO_KEY[mockRole] ?? mockRole;

describe('catálogo de permisos', () => {
  it('hay 17 roles (los 14 de base_01 y los 3 de base_03), cada uno con su etiqueta', () => {
    expect(ROLE_KEYS).toHaveLength(17);
    ROLE_KEYS.forEach((k) => expect(ROLE_LABELS[k]).toBeTruthy());
  });

  it('matriz: para cada uno de los 17 roles, las secciones visibles son exactamente las de la constante A de SideNav.dc.html', () => {
    for (const roleKey of ROLE_KEYS) {
      const perms = permissionsFor(roleKey);
      const expected = Object.keys(A).filter((id) => A[id].map(keyOf).includes(roleKey)).sort();
      const actual = Object.keys(SECTION_PERMISSIONS).filter((id) => can(perms, SECTION_PERMISSIONS[id])).sort();
      expect({ roleKey, sections: actual }).toEqual({ roleKey, sections: expected });
    }
  });

  it('roleKeyFor: mapeo del spec', () => {
    expect(roleKeyFor('dev', null)).toBe('ti_lead');
    expect(roleKeyFor('management', 'administrative')).toBe('supervisor');
    expect(roleKeyFor('management', 'hr')).toBe('hr_admin');
    expect(roleKeyFor('management', 'quality')).toBe('quality');
    expect(roleKeyFor('technician', null)).toBe('repairer');
    expect(roleKeyFor('client', null)).toBe('client');
  });

  it('roleKeyFor: management sin sub-rol, rol vacío o desconocido → null', () => {
    expect(roleKeyFor('management', null)).toBeNull();
    expect(roleKeyFor('management', 'otro')).toBeNull();
    expect(roleKeyFor(null, null)).toBeNull();
    expect(roleKeyFor('admin', null)).toBeNull();
  });

  it('permissionsFor(null) → []', () => {
    expect(permissionsFor(null)).toEqual([]);
    expect(permissionsFor('no_existe')).toEqual([]);
  });

  it('ti_dev tiene los mismos permisos que ti_lead salvo aprobar cambios, la revisión de reparaciones (per_01) y eliminar usuarios (per_05)', () => {
    const lead = permissionsFor('ti_lead');
    const dev = permissionsFor('ti_dev');
    expect(lead.filter((p) => !dev.includes(p))).toEqual(['repair_reviews:approve', 'repair_reviews:read_published', 'changes:approve', 'users:delete']);
    expect(dev.filter((p) => !lead.includes(p))).toEqual([]);
  });

  it('todos los permisos tienen formato modulo:accion', () => {
    ROLE_KEYS.flatMap(permissionsFor).forEach((p) => expect(p).toMatch(/^[a-z_]+(:[a-z_]+)+$/));
  });

  it('todos reportan problemas (tickets:report) menos el cliente; solo TI atiende (tickets:manage)', () => {
    ROLE_KEYS.forEach((r) => {
      expect(can(permissionsFor(r), 'tickets:report')).toBe(r !== 'client');
      expect(can(permissionsFor(r), 'tickets:manage')).toBe(r === 'ti_lead' || r === 'ti_dev');
    });
  });

  it('can acepta una lista (cualquiera) y rechaza vacíos', () => {
    expect(can(['a:b'], ['x:y', 'a:b'])).toBe(true);
    expect(can(['a:b'], 'x:y')).toBe(false);
    expect(can([], 'a:b')).toBe(false);
    expect(can(['a:b'], undefined)).toBe(false);
  });

  it('legacyRoleFor: rol heredado que conserva la visibilidad actual del menú', () => {
    expect(legacyRoleFor('ti_lead')).toBe('dev');
    expect(legacyRoleFor('ti_dev')).toBe('dev');
    expect(legacyRoleFor('planner_palas')).toBe('management');
    expect(legacyRoleFor('hr_admin')).toBe('management');
    expect(legacyRoleFor('repairer')).toBe('technician');
    expect(legacyRoleFor('auxiliar')).toBe('technician');
    expect(legacyRoleFor('client')).toBe('client');
    expect(legacyRoleFor(null)).toBeNull();
  });
});
