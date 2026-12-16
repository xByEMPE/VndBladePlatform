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
const opsRead = [...all, 'planner_palas', 'planner_mtto', 'supervisor', 'coord_palas', 'comercial', 'gestor_doc', 'calidad', 'hse', 'rh', 'reparador', 'auxiliar'];
const catOps = [...all, 'planner_palas', 'planner_mtto', 'supervisor', 'coord_palas'];
const A = {
  proyectos: opsRead,
  gantt: [...all, 'planner_palas', 'planner_mtto', 'supervisor', 'coord_palas', 'comercial'],
  reportes: [...all, 'planner_palas', 'planner_mtto'],
  revision: ['ti_lider', 'planner_palas', 'coord_palas', 'calidad', 'reparador', 'cliente'],
  insp: [...all, 'planner_palas', 'supervisor', 'coord_palas', 'cliente'],
  campo: [...all, 'coord_palas', 'calidad', 'reparador', 'auxiliar'],
  aprob: [...all, 'comercial'],
  docpend: [...all, 'gestor_doc', 'rh'], docveh: [...all, 'gestor_doc', 'hse', 'rh'], doccol: [...all, 'gestor_doc', 'rh'],
  drive: [...all, 'gestor_doc', 'rh'],
  calrep: [...all, 'calidad'], calkpi: [...all, 'calidad'], calctrl: [...all, 'calidad'], caldoc: [...all, 'calidad'], calenc: [...all, 'calidad'],
  hsecum: [...all, 'hse'], hsecal: [...all, 'hse'], hseveh: [...all, 'hse'], hseext: [...all, 'hse'], hsekit: [...all, 'hse'], hsecan: [...all, 'hse'], hsedoc: [...all, 'hse'],
  rhcol: [...all, 'rh'], rhcap: [...all, 'rh', 'gestor_doc'], rhveh: [...all, 'rh'],
  parques: catOps, fabricantes: catOps, componentes: catOps,
  clientes: [...all, 'planner_palas', 'planner_mtto', 'supervisor'],
  servicios: [...all, 'planner_palas', 'planner_mtto', 'supervisor', 'coord_palas'],
  materiales: [...all, 'planner_palas', 'planner_mtto', 'coord_palas', 'calidad'],
  tickets: all, aprobaciones: ['ti_lider'], auditoria: all,
};
// ids de rol del mockup → claves del spec
const MOCK_TO_KEY = { ti_lider: 'ti_lead', calidad: 'quality', rh: 'hr_admin', reparador: 'repairer', cliente: 'client' };
const keyOf = (mockRole) => MOCK_TO_KEY[mockRole] ?? mockRole;

describe('catálogo de permisos', () => {
  it('hay 14 roles, cada uno con su etiqueta', () => {
    expect(ROLE_KEYS).toHaveLength(14);
    ROLE_KEYS.forEach((k) => expect(ROLE_LABELS[k]).toBeTruthy());
  });

  it('matriz: para cada uno de los 14 roles, las secciones visibles son exactamente las de la constante A de SideNav.dc.html', () => {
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

  it('ti_dev tiene los mismos permisos que ti_lead salvo aprobar cambios y la revisión de reparaciones (per_01)', () => {
    const lead = permissionsFor('ti_lead');
    const dev = permissionsFor('ti_dev');
    expect(lead.filter((p) => !dev.includes(p))).toEqual(['repair_reviews:approve', 'repair_reviews:read_published', 'changes:approve']);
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
