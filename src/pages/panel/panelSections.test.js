import { describe, it, expect } from 'vitest';
import { ROLE_KEYS } from '@/lib/permissions/catalog';
import { PANEL_BY_ROLE, SECTION_IDS, isMonday } from './panelSections';

const ids = (role) => [...PANEL_BY_ROLE[role].attention, ...PANEL_BY_ROLE[role].follow].sort();
// Roles de base_03 sin panel propio todavía: Mi panel les muestra el mapa (MyPanelPage), como a cualquier rol sin panel
const SIN_PANEL = ['direccion', 'almacen', 'hse_aux'];
const CON_PANEL = ROLE_KEYS.filter((r) => !SIN_PANEL.includes(r));

describe('PANEL_BY_ROLE: solo el contenido definido por el usuario', () => {
  it('hay un panel para cada rol, salvo los 3 de base_03 que aún usan el mapa', () => {
    expect(Object.keys(PANEL_BY_ROLE).sort()).toEqual([...CON_PANEL].sort());
  });

  it('todas las secciones usadas existen en SECTION_IDS', () => {
    CON_PANEL.forEach((r) => ids(r).forEach((id) => expect(SECTION_IDS).toContain(id)));
  });

  it('planners: avance + diarios pendientes + semanales (lunes) de su línea', () => {
    expect(ids('planner_palas')).toEqual(['planner_daily', 'planner_weekly_monday', 'projects_progress'].sort());
    expect(PANEL_BY_ROLE.planner_palas.line).toBe('Palas');
    expect(PANEL_BY_ROLE.planner_mtto.line).toBe('Mantenimiento');
    expect(ids('planner_mtto')).toEqual(ids('planner_palas'));
  });

  it('supervisor: avance y rendimiento por equipo, sin diarios ni semanales', () => {
    expect(ids('supervisor')).toEqual(['projects_progress', 'team_performance']);
  });

  it('coordinador de palas: reparaciones por revisar, avance y rendimiento por equipo', () => {
    expect(PANEL_BY_ROLE.coord_palas.attention).toEqual(['repair_reviews']);
    expect(ids('coord_palas')).toEqual(['projects_progress', 'repair_reviews', 'team_performance']);
  });

  it('un panel por rol con su contenido', () => {
    expect(ids('comercial')).toEqual(['commercial_queue']);
    expect(ids('gestor_doc')).toEqual(['doc_evidence', 'doc_reminders']);
    expect(ids('hse')).toEqual(['hse_month']);
    expect(ids('hr_admin')).toEqual(['rh_expiring', 'rh_week']);
    expect(ids('quality')).toEqual(['quality_tree']);
    expect(ids('repairer')).toEqual(['repairer_wtg']);
    expect(ids('auxiliar')).toEqual(['repairer_wtg']);
    expect(ids('client')).toEqual(['client_published']);
    expect(ids('ti_lead')).toEqual(['ti_tickets']);
    expect(ids('ti_dev')).toEqual(['ti_tickets']);
  });

  it('solo el cliente lleva además el mapa de sus proyectos', () => {
    expect(PANEL_BY_ROLE.client.map).toBe(true);
    CON_PANEL.filter((r) => r !== 'client').forEach((r) => expect(PANEL_BY_ROLE[r].map).toBeFalsy());
  });

  it('no existen las tarjetas KPI de "Propuestas opcionales" del spec', () => {
    const all = CON_PANEL.flatMap(ids);
    ['kpi_planner', 'kpi_coord', 'kpi_comercial', 'kpi_hse', 'doc_expiry_colors'].forEach((id) => expect(all).not.toContain(id));
    expect(SECTION_IDS.some((id) => id.startsWith('kpi'))).toBe(false);
  });
});

describe('isMonday', () => {
  it('lunes 7 dic 2026 sí; jueves 10 dic 2026 no', () => {
    expect(isMonday(new Date('2026-12-07T12:00:00'))).toBe(true);
    expect(isMonday(new Date('2026-12-10T12:00:00'))).toBe(false);
  });
});
