import fs from 'node:fs';
import path from 'node:path';
import { describe, it, expect } from 'vitest';
import literalsEn from './literals.en.json';
import esCommon from '../locales/es/common.json';
import enCommon from '../locales/en/common.json';
import { ADMIN_REGISTRIES } from '../config/adminRegistries';

// Módulos de Auditoría, Configuración/roles y Perfil: todo texto fijo que pasa por tx() debe tener
// su traducción al inglés en literals.en.json (si falta, en inglés se vería en español).
// Un registro puede traer sus listas en `sections` y cada lista puede traer `children`.
const registryTexts = () =>
  ADMIN_REGISTRIES.flatMap((r) => {
    const parts = [r, ...(r.sections ?? [])];
    return parts.flatMap((p) => [
      p.description,
      ...(p.sections ? [] : [p.label]),
      ...(p.id !== r.id ? [p.label] : []),
      ...(p.columns ?? []).flatMap((c) => [c.label, ...Object.values(c.options ?? {})]),
      ...(p.card?.subtitle?.unit ?? []),
      ...Object.values(p.form?.texts ?? {}),
      ...(p.form?.fields ?? []).map((f) => f.relation?.empty),
      ...(p.form?.deleteNote ? [p.form.deleteNote.text] : []),
      ...(p.children
        ? [p.children.openLabel, p.children.title, p.children.empty, ...Object.values(p.children.form.texts), ...p.children.columns.map((c) => c.label)]
        : []),
    ]);
  }).filter(Boolean);

const FILES = [
  'src/pages/AuditLogsPage.jsx',
  'src/pages/audit/AuditFilters.jsx',
  'src/pages/audit/AuditPeriodSelector.jsx',
  'src/pages/audit/ExportMenu.jsx',
  'src/pages/audit/JsonDiffModal.jsx',
  'src/pages/audit/auditExport.js',
  'src/pages/ProfilePage.jsx',
  'src/pages/profile/ChangePasswordCard.jsx',
  'src/pages/profile/ProfileDataView.jsx',
  'src/pages/admin/UsersSection.jsx',
  'src/pages/admin/ChangeEmailDialog.jsx',
  'src/pages/admin/RegisterStaffPanel.jsx',
  'src/pages/admin/DeleteUserDialog.jsx',
  'src/components/layout/UserProfile.jsx',
  'src/lib/roleLabel.js',
  'src/components/RegistryGuard.jsx',
  'src/components/layout/SideNav.jsx',
  'src/components/admin/AdminRegistryTemplate.jsx',
  'src/components/admin/RegistryCards.jsx',
  'src/components/admin/registryFilters.js',
  'src/components/admin/RegistryChildrenSheet.jsx',
  'src/hooks/useRegistryMutations.js',
  'src/pages/admin/AdminRegistryPage.jsx',
  'src/components/windFarms/WindFarmsMap.jsx',
  'src/components/windFarms/WindFarmInfoCard.jsx',
  'src/components/windFarms/windFarmFormat.js',
  'src/components/dashboard/ActiveProjectsMap.jsx',
  'src/pages/operations/ProjectProgressPage.jsx',
  'src/pages/WindFarmsPage.jsx',
  'src/pages/DashboardPage.jsx',
  'src/components/Header.jsx',
];

// Etiquetas que se pasan a tx() desde constantes (no como literal directo).
const FROM_CONSTANTS = [
  'Hoy', 'General',
  'INICIO DE SESIÓN', 'CIERRE DE SESIÓN', 'CAMBIO DE CONTRASEÑA',
  'CORREO: SOLICITADO', 'CAMBIO DE CORREO', 'CORREO: FALLÓ',
  'DESARROLLADOR', 'GERENCIA', 'TÉCNICO', 'CLIENTE',
  'Desarrollador', 'Gerencia', 'Técnico', 'Cliente',
  'Administrativo', 'RH', 'Calidad',
  // Menú lateral (SideNav): bloque de operaciones y columnas de los registros
  'Panel principal', 'Progreso General', 'Portal de Reportes', 'Inspecciones de Palas',
  'Inspecciones LPS', 'Generador WTG', 'Nombre', 'Estado', 'Actualizado',
  // Etiquetas de los componentes del formulario de parques
  'Palas', 'LV', 'Inspecciones',
  // Etiquetas de los registros del Centro Administrativo
  ...ADMIN_REGISTRIES.map((r) => r.label),
  // Textos de los registros que la plantilla pasa por tx: columnas, etiquetas de enum, descripciones, unidades de las
  // tarjetas, textos de formularios, secciones (pestañas) y los hijos (hojas de contactos, modelos…)
  ...registryTexts(),
];

const TX_CALL = /\btx\(\s*(?:"((?:[^"\\]|\\.)*)"|'((?:[^'\\]|\\.)*)')/g;

const literalsUsed = () => {
  const used = new Set(FROM_CONSTANTS);
  for (const file of FILES) {
    const src = fs.readFileSync(path.resolve(process.cwd(), file), 'utf8');
    for (const m of src.matchAll(TX_CALL)) {
      const raw = m[1] ?? m[2];
      used.add(JSON.parse(`"${raw.replace(/"/g, '\\"').replace(/\\'/g, "'")}"`));
    }
  }
  return [...used];
};

describe('i18n de los módulos nuevos', () => {
  it('cada texto fijo tiene traducción al inglés', () => {
    const missing = literalsUsed().filter((k) => literalsEn[k] === undefined);
    expect(missing).toEqual([]);
  });

  it('las traducciones conservan las variables {{...}} del texto original', () => {
    const vars = (s) => (s.match(/\{\{\s*\w+\s*\}\}/g) || []).map((v) => v.replace(/\s/g, '')).sort();
    const broken = literalsUsed()
      .filter((k) => literalsEn[k] !== undefined)
      .filter((k) => JSON.stringify(vars(k)) !== JSON.stringify(vars(literalsEn[k])));
    expect(broken).toEqual([]);
  });

  it('los roles existen en es y en (incluido dev) para los textos con claves t()', () => {
    for (const role of ['dev', 'management', 'technician', 'client']) {
      expect(esCommon.roles[role], `es roles.${role}`).toBeTruthy();
      expect(enCommon.roles[role], `en roles.${role}`).toBeTruthy();
    }
    expect(enCommon.roles.dev).toBe('Developer');
  });
});
