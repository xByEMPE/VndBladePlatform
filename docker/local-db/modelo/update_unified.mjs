// Diagrama v3: rh_05/rh_06 aplicados, tablas reales que faltaban y propuesta por áreas (todas las columnas).
// Uso: node update_v3.mjs <entrada.drawio> <db_tables.json> <salida.drawio>
import fs from 'node:fs';

// 4.º argumento opcional `--almacen`: agrega la zona Almacén (almacen_spec.mjs). Sin él sale igual que antes.
const [, , IN, DBJSON, OUT, FLAG] = process.argv;
const WITH_ALM = FLAG === '--almacen';
const FINAL = FLAG === '--final'; // modelo del portal con requisitos finales (final_spec.mjs)
const SPEC = FINAL ? await import('./final_spec.mjs') : WITH_ALM ? await import('./almacen_spec.mjs') : await import('./proposal_spec.mjs');
const { ZONES, TABLES, NEW_COLUMNS } = SPEC;
const DROP_COLUMNS = SPEC.DROP_COLUMNS ?? {};
const ALTER_COLUMNS = SPEC.ALTER_COLUMNS ?? {};
const src = fs.readFileSync(IN, 'utf8');
const db = JSON.parse(fs.readFileSync(DBJSON, 'utf8'));
const pageStart = src.indexOf('<diagram id="relacional"');
const pageEnd = src.indexOf('</diagram>', pageStart) + '</diagram>'.length;
const page = src.slice(pageStart, pageEnd);
const rootOpen = page.indexOf('<root>') + '<root>'.length;
const rootClose = page.indexOf('</root>');

const dec = (s) => s.replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&amp;/g, '&');
const enc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const strip = (s) => dec(dec(s ?? '')).replace(/<[^>]+>/g, ' ').replace(/&nbsp;/g, ' ').replace(/\s+/g, ' ').trim();
const setGeo = (xml, k, v) => (new RegExp(`<mxGeometry [^>]*\\b${k}="`).test(xml)
  ? xml.replace(new RegExp(`(<mxGeometry [^>]*?)\\b${k}="[^"]*"`), `$1${k}="${v}"`)
  : xml.replace('<mxGeometry ', `<mxGeometry ${k}="${v}" `));

// ---------------------------------------------------------------- parseo
const cells = [];
for (const m of page.slice(rootOpen, rootClose).matchAll(/[ \t]*<mxCell ([^>]*?)(?:\/>|>([\s\S]*?)<\/mxCell>)\n?/g)) {
  const a = {}; for (const k of m[1].matchAll(/(\w+)="([^"]*)"/g)) a[k[1]] = k[2];
  const g = (m[2] || '').match(/<mxGeometry ([^>]*?)\/?>/); const geo = {};
  if (g) for (const k of g[1].matchAll(/(\w+)="([^"]*)"/g)) geo[k[1]] = +k[2] || 0;
  cells.push({ ...a, geo, xml: m[0] });
}
const byId = new Map(cells.map((c) => [c.id, c]));
const isTable = (c) => (c.style || '').startsWith('swimlane');
const isZone = (c) => c.parent === '1' && /arcSize=2;.*dashed=1/.test(c.style || '');
const isNote = (c) => (c.style || '').startsWith('shape=note');
const tableName = (c) => strip(c.value).replace(/ \(.*\)$/, '');
const rowName = (c) => strip(c.value).replace(/^(PK, FK|FK, UQ|PK|FK|UQ)\s+/, '').split(' ')[0];

// ---------------------------------------------------------------- estilos
const ROW = 'text;strokeColor=none;fillColor=none;align=left;verticalAlign=middle;spacingLeft=4;spacingRight=4;overflow=hidden;points=[[0,0.5],[1,0.5]];portConstraint=eastwest;rotatable=0;whiteSpace=wrap;html=1;fontFamily=Arial;';
const SWIM = (fill, stroke, dashed) => `swimlane;fontStyle=1;childLayout=stackLayout;horizontal=1;startSize=30;horizontalStack=0;resizeParent=1;resizeParentMax=0;resizeLast=0;collapsible=1;marginBottom=0;html=1;fillColor=${fill};strokeColor=${stroke};fontFamily=Arial;fontSize=13;rounded=1;arcSize=6;${dashed ? 'dashed=1;' : ''}`;
const ZONE = (fill, stroke) => `rounded=1;arcSize=2;whiteSpace=wrap;html=1;fillColor=${fill};strokeColor=${stroke};dashed=1;fontFamily=Arial;align=left;verticalAlign=top;spacingLeft=14;spacingTop=8;`;
const EDGE = (start, end, exitX, entryX, dashed) => `edgeStyle=orthogonalEdgeStyle;rounded=1;orthogonalLoop=1;html=1;jettySize=auto;startArrow=${start};startFill=0;endArrow=${end};endFill=0;strokeColor=${dashed ? '#7F7F7F' : '#555555'};strokeWidth=1.2;exitX=${exitX};exitY=0.5;exitDx=0;exitDy=0;entryX=${entryX};entryY=0.5;entryDx=0;entryDy=0;${dashed ? 'dashed=1;' : ''}`;
const NEW_COL_FILL = '#DDEBF7';

let seq = 0;
const nid = (p) => `${p}${++seq}`;
const rowHtml = (c) => {
  const key = c.pk && c.fk ? 'PK, FK' : c.pk ? 'PK' : c.fk && c.uq ? 'FK, UQ' : c.fk ? 'FK' : c.uq ? 'UQ' : '';
  const name = (c.pk ? `<u>${c.name}</u>` : c.name) + (c.isNew ? ' <font color="#2F5597"><b>✚</b></font>' : '');
  return `<table style="width:100%;font-size:11px"><tr><td style="width:44px"><b>${key}</b></td><td>${name}</td>` +
    `<td style="text-align:right;color:#666666">${c.type}${c.nn ? ' <font color="#B85450">NN</font>' : ''}</td></tr></table>`;
};
const rowXml = (id, parent, c, width, y) => {
  const fill = c.isNew ? `fillColor=${NEW_COL_FILL};` : c.pk ? 'fillColor=#FFF2CC;' : '';
  return `        <mxCell id="${id}" parent="${parent}" style="${ROW}${fill}" value="${enc(rowHtml(c))}" vertex="1">\n` +
    `          <mxGeometry height="26" width="${width}" y="${y}" as="geometry" />\n        </mxCell>\n`;
};
const parseCol = (s) => {
  const [name, type, flags = ''] = s.split(':');
  const f = flags.split(' ').filter(Boolean);
  const fkT = f.find((x) => x.startsWith('FK>'));
  return { name, type, pk: f.includes('PK'), nn: f.includes('NN') || f.includes('PK'), uq: f.includes('UQ'), fk: Boolean(fkT), ref: fkT ? fkT.slice(3) : null };
};
const SHORT = { 'timestamp with time zone': 'timestamptz', 'character varying': 'varchar', 'access_role_enum': 'access_role_enum' };
const dbCol = (c) => ({
  name: c.name, type: SHORT[c.type] ?? c.type, pk: c.pk, nn: c.nn, uq: c.uq, fk: Boolean(c.fk),
  ref: c.fk ? `${c.fk[0].table === 'users' ? 'auth.users' : c.fk[0].table}.${c.fk[0].col}` : null,
});

// ---------------------------------------------------------------- modelo de trabajo
// tablas: name -> { cell (swimlane), rows: [{cell?, col, id}], zone, width, x, y, isNewTable, style }
const tables = new Map();
for (const c of cells.filter(isTable)) {
  tables.set(tableName(c), { name: tableName(c), cell: c, id: c.id, x: c.geo.x, y: c.geo.y, width: c.geo.width,
    rows: cells.filter((r) => r.parent === c.id).map((r) => ({ cell: r, id: r.id, name: rowName(r) })) });
}
const zones = cells.filter(isZone).map((z) => ({ cell: z, id: z.id, x: z.geo.x, y: z.geo.y, w: z.geo.width, h: z.geo.height }));
const notes = cells.filter((c) => isNote(c) && c.parent === '1' && c.geo.y >= 300);
const zoneOf = (x, y) => zones.find((z) => x >= z.x && x < z.x + z.w && y >= z.y && y < z.y + z.h);
for (const t of tables.values()) t.zone = zoneOf(t.x, t.y)?.id;
const noteZone = new Map(notes.map((n) => [n.id, zoneOf(n.geo.x, n.geo.y)?.id]));
const report = [];

// 1) rh_05/rh_06: tablas y notas que ya no existen
const REMOVED_TABLES = ['collaborator_phones', 'collaborator_emails', 'collaborator_emergency_contacts', 'emergency_contacts',
  'collaborator_health_restrictions', 'collaborator_specialties', 'specialties', 'relationships', 'marital_statuses', 'education_levels',
  'contract_types', 'shift_types', 'employer_registrations'];
// VISTA UNIFICADA: todo como si estuviera aprobado. Se quitan también las notas de pendientes (v3, v173, v183, v216, v220).
const removedIds = new Set(['v375', 'v413', 'v3', 'v173', 'v183', 'v216', 'v220']);
const UNIFIED_ZONE = { rh: 'v10', base: 'v11' }; // RH se integra a Recursos humanos; la base compartida a Sistema
const UNIFIED_TABLE_ZONE = { role_module_access: 'v11' };
const UNIFIED_SUB = FINAL ? SPEC.UNIFIED_SUB : {
  ops: 'Reporte diario (horas, tiempos muertos, evidencias de HSE, asistencia de técnicos), requisiciones y archivos de proyecto. Calculado: horas, total de requisición, avance por máquina.',
  calidad: 'Informes con versiones, control documental (Calidad y HSE), no conformidades e indicadores. Calculado: versión vigente, mes del informe, fecha original de una acción.',
  hse: 'Accesos por cliente, reemplazos, evidencias, checklists, llamadas de atención e incidentes. Calculado: apto / no apto, pendientes del día, equipo no conforme.',
};
for (const n of REMOVED_TABLES) {
  const t = tables.get(n); if (!t) throw new Error(`No está en el diagrama: ${n}`);
  removedIds.add(t.id); t.rows.forEach((r) => removedIds.add(r.id)); tables.delete(n);
}

// 2) collaborators = estructura real (13 columnas)
{
  const t = tables.get('collaborators');
  const keep = new Map(t.rows.map((r) => [r.name, r]));
  const wanted = db.collaborators.map(dbCol);
  for (const r of t.rows) if (!wanted.some((w) => w.name === r.name)) removedIds.add(r.id);
  t.rows = wanted.map((w) => keep.get(w.name) ? { ...keep.get(w.name), col: w, rebuild: true } : { col: w, id: nid('c3_') });
  report.push(`collaborators: ${t.rows.length} columnas`);
}

// 3) tablas reales que faltaban (rh_06, cuentas, notificaciones, tickets…)
const DB_PLACEMENT = {
  technician_roles: 'v10', collaborator_technician_roles: 'v10', job_position_roles: 'v10',
  staff_members: 'v11', staff_invitations: 'v11', notifications: 'v11', tickets: 'v11', ticket_comments: 'v11', ticket_attachments: 'v11',
  turbine_section_aliases: 'v8', material_usage_merge_log: 'v6',
};
const zoneStyleOf = (zid) => {
  const any = [...tables.values()].find((t) => t.zone === zid && t.cell);
  const m = (any.cell.style || '').match(/fillColor=([^;]+);strokeColor=([^;]+);/);
  return { fill: m[1], stroke: m[2] };
};
for (const [name, zid] of Object.entries(DB_PLACEMENT)) {
  const cols = db[name].map(dbCol)
    .filter((c) => !(DROP_COLUMNS[name] ?? []).includes(c.name))
    .map((c) => (ALTER_COLUMNS[name]?.[c.name] ? parseCol(`${c.name}:${c.type}:${ALTER_COLUMNS[name][c.name]}`) : c));
  for (const extra of NEW_COLUMNS[name] ?? []) cols.push(parseCol(extra));
  const st = zoneStyleOf(zid);
  tables.set(name, { name, id: nid('t3_'), zone: zid, width: 300, isNewTable: true, style: SWIM(st.fill, st.stroke, false),
    rows: cols.map((c) => ({ col: c, id: nid('c3_') })) });
}
// columnas propuestas en tablas que ya estaban
for (const [name, extras] of Object.entries(NEW_COLUMNS)) {
  const t = tables.get(name); if (!t || t.isNewTable) continue;
  for (const e of extras) t.rows.push({ col: parseCol(e), id: nid('c3_') });
}
// columnas que se quitan o que pasan a FK en tablas que ya estaban dibujadas
const rowCol = (r) => r.col?.name ?? r.name;
for (const [name, gone] of Object.entries(DROP_COLUMNS)) {
  const t = tables.get(name); if (!t || t.isNewTable) continue;
  for (const r of t.rows) if (gone.includes(rowCol(r))) removedIds.add(r.id);
  t.rows = t.rows.filter((r) => !gone.includes(rowCol(r)));
  report.push(`${name}: sin ${gone.join(', ')}`);
}
for (const [name, alters] of Object.entries(ALTER_COLUMNS)) {
  const t = tables.get(name); if (!t || t.isNewTable) continue;
  t.rows = t.rows.map((r) => {
    const flags = alters[rowCol(r)]; if (!flags || !r.cell) return r;
    const words = strip(r.cell.value).split(' ');
    const type = words[words.indexOf(r.name) + 1];
    removedIds.add(r.id);
    return { col: parseCol(`${r.name}:${type}:${flags}`), id: nid('c3_') };
  });
  report.push(`${name}: FK en ${Object.keys(alters).join(', ')}`);
}

// 4) propuesta por áreas
for (const p of TABLES) {
  const z = ZONES.find((x) => x.id === p.zone);
  const zone = UNIFIED_TABLE_ZONE[p.name] ?? UNIFIED_ZONE[p.zone] ?? `z_${p.zone}`;
  const st = zone.startsWith('v') ? zoneStyleOf(zone) : { fill: z.head, stroke: z.stroke };
  tables.set(p.name, { name: p.name, id: nid('t3_'), zone, width: 330, isNewTable: true, proposed: true,
    style: SWIM(st.fill, st.stroke, false), rows: p.cols.map((s) => ({ col: parseCol(s), id: nid('c3_') })) });
}

// ---------------------------------------------------------------- acomodo
const H = (t) => 30 + t.rows.length * 26;
const GAP_T = 46, GAP_N = 16, TOP = 70;
// 4a) zonas existentes que cambiaron: se re-apilan por columna
const CHANGED = ['v6', 'v8', 'v9', 'v10', 'v11']; // v9: project_technicians gana 2 columnas propuestas
// toda zona con una tabla existente que gana columnas se re-apila (Almacén: materials.unit_code)
for (const name of new Set([...Object.keys(NEW_COLUMNS), ...Object.keys(DROP_COLUMNS), ...Object.keys(ALTER_COLUMNS)])) {
  const t = tables.get(name);
  if (t && !t.isNewTable && t.zone && !CHANGED.includes(t.zone)) { CHANGED.push(t.zone); report.push(`zona ${t.zone} re-apilada por ${name}`); }
}
const zoneById = new Map(zones.map((z) => [z.id, z]));
for (const zid of CHANGED) {
  const z = zoneById.get(zid);
  const items = [...tables.values()].filter((t) => t.zone === zid);
  const zNotes = notes.filter((n) => noteZone.get(n.id) === zid && !removedIds.has(n.id));
  const colsX = [...new Set(items.filter((t) => !t.isNewTable).map((t) => t.x))].sort((a, b) => a - b);
  // las tablas nuevas de Sistema abren columnas a la derecha (no hay nada después)
  if (zid === 'v11') for (let i = 0; colsX.length < 3; i++) colsX.push(colsX[colsX.length - 1] + 370);
  const columns = colsX.map((x) => ({ x, list: [] }));
  // RH: las tablas de la propuesta abren 3 columnas propias a la derecha de las existentes
  const extraCols = [];
  if (zid === 'v10') for (let i = 1; i <= 3; i++) extraCols.push({ x: colsX[colsX.length - 1] + 370 * i, list: [], extra: true });
  const colIndex = (x) => columns.reduce((b, c, i) => (x >= c.x ? i : b), 0);
  const placed = [...items.filter((t) => !t.isNewTable).map((t) => ({ kind: 't', t, ox: t.x, oy: t.y })),
    ...zNotes.map((n) => ({ kind: 'n', n, ox: n.geo.x, oy: n.geo.y }))].sort((a, b) => a.oy - b.oy);
  for (const it of placed) columns[colIndex(it.ox)].list.push(it);
  const colH = (c) => c.list.reduce((s, it) => s + (it.kind === 't' ? H(it.t) + GAP_T : it.n.geo.height + GAP_N), 0);
  const order = (t) => { const i = TABLES.findIndex((p) => p.name === t.name); return i < 0 ? -1 : i; };
  for (const t of items.filter((x) => x.isNewTable).sort((a, b) => order(a) - order(b))) {
    const pool = t.proposed && extraCols.length ? extraCols : columns;
    const c = pool.reduce((best, c) => (colH(c) < colH(best) ? c : best), pool[0]);
    c.list.push({ kind: 't', t });
  }
  columns.push(...extraCols);
  // apilar cada columna desde arriba: 16 px antes de una nota, 46 px antes de una tabla
  let bottom = 0;
  for (const c of columns) {
    let y = z.y + TOP;
    for (let i = 0; i < c.list.length; i++) {
      const it = c.list[i];
      if (it.kind === 't') { it.t.x = c.x; it.t.y = y; y += H(it.t); }
      else { it.n.newX = c.x + 20; it.n.newY = y; y += it.n.geo.height; }
      bottom = Math.max(bottom, y);
      const next = c.list[i + 1];
      y += next?.kind === 'n' ? GAP_N : GAP_T;
    }
  }
  const right = Math.max(...columns.map((c) => c.x + Math.max(300, ...c.list.filter((i) => i.kind === 't').map((i) => i.t.width))));
  z.h = bottom - z.y + 60;
  z.w = Math.max(z.w, right - z.x + 40);
}
// 4a') Sistema se recorre a la derecha si Recursos humanos creció a lo ancho
{
  const rh = zoneById.get('v10'), sys = zoneById.get('v11');
  const dx = Math.max(0, rh.x + rh.w + 180 - sys.x);
  if (dx) { sys.x += dx; for (const t of tables.values()) if (t.zone === 'v11') t.x += dx; }
  report.push(`Sistema recorrida ${dx}px a la derecha`);
}
// 4b) bandas: la de abajo baja si la de arriba creció
const topZones = zones.filter((z) => z.y < 1000);
const lowZones = zones.filter((z) => z.y >= 1000);
const topBottom = Math.max(...topZones.map((z) => z.y + z.h));
const lowTop = Math.min(...lowZones.map((z) => z.y));
const shift = Math.max(0, topBottom + 112 - lowTop);
if (shift) {
  for (const z of lowZones) z.y += shift;
  for (const t of tables.values()) if (lowZones.some((z) => z.id === t.zone)) t.y += shift;
  for (const n of notes) if (lowZones.some((z) => z.id === noteZone.get(n.id))) n.newY = (n.newY ?? n.geo.y) + shift;
}
report.push(`banda inferior desplazada ${shift}px`);
// 4c) zonas de la propuesta
const lowBottom = Math.max(...lowZones.map((z) => z.y + z.h));
const COLW = 380, PADX = 40, TOPP = 110;
const newZones = [];
const layoutZone = (spec, x, y) => {
  const zTables = TABLES.map((t) => tables.get(t.name)).filter((t) => t.zone === `z_${spec.id}`);
  const columns = Array.from({ length: spec.cols }, (_, i) => ({ x: x + PADX + i * COLW, y: y + TOPP }));
  for (const t of zTables) {
    const c = columns.reduce((b, c) => (c.y < b.y ? c : b), columns[0]);
    t.x = c.x; t.y = c.y; c.y += H(t) + GAP_T;
  }
  const w = PADX * 2 + (spec.cols - 1) * COLW + 330;
  const h = Math.max(...columns.map((c) => c.y)) - GAP_T - y + 60;
  const z = { id: `z_${spec.id}`, spec, x, y, w, h };
  newZones.push(z);
  return z;
};
// Unificada: Operaciones, Calidad y HSE como áreas normales en una banda más (sin título de «propuesta»)
const rowA = lowBottom + 112;
const unifiedSpec = (id, title) => ({ ...ZONES.find((z) => z.id === id), title, sub: UNIFIED_SUB[id] });
if (FINAL) {
  // Operaciones, Vehículos, Almacén, Calidad y HSE en una banda (spec.BAND)
  let bx = 40;
  for (const id of SPEC.BAND) { const z = layoutZone({ ...ZONES.find((s) => s.id === id), sub: UNIFIED_SUB[id] }, bx, rowA); bx = z.x + z.w + 60; }
} else {
  const zOps = layoutZone(unifiedSpec('ops', 'Operaciones'), 40, rowA);
  // Almacén va junto a Operaciones (es parte de su matriz, RF2.5 y RF2.6)
  const zAlm = WITH_ALM ? layoutZone({ ...ZONES.find((z) => z.id === 'alm') }, zOps.x + zOps.w + 60, rowA) : zOps;
  const zCal = layoutZone(unifiedSpec('calidad', 'Calidad'), zAlm.x + zAlm.w + 60, rowA);
  layoutZone(unifiedSpec('hse', 'HSE'), zCal.x + zCal.w + 60, rowA);
}

// ---------------------------------------------------------------- relaciones
const findRow = (tName, col) => tables.get(tName)?.rows.find((r) => (r.col?.name ?? r.name) === col);
const newEdges = [];
const missing = [];
for (const t of tables.values()) {
  for (const r of t.rows) {
    const c = r.col; if (!c?.ref || (r.cell && !r.rebuild)) continue;
    if (r.rebuild && byId.has(r.id) && cells.some((e) => e.edge === '1' && e.source === r.id && !removedIds.has(e.id))) continue; // ya tenía su relación
    const [rt, rc] = [c.ref.slice(0, c.ref.lastIndexOf('.')), c.ref.slice(c.ref.lastIndexOf('.') + 1)];
    const target = findRow(rt === 'auth.users' ? 'auth.users' : rt, rc);
    if (!target) { missing.push(`${t.name}.${c.name} → ${c.ref}`); continue; }
    const tt = tables.get(rt);
    const exitX = tt.x > t.x + 10 ? 1 : 0;
    const entryX = tt.x > t.x + 10 ? 0 : tt.x < t.x - 10 ? 1 : 0;
    const oneToOne = (c.pk && t.rows.filter((x) => x.col?.pk ?? false).length === 1) || c.uq;
    newEdges.push(`        <mxCell id="${nid('e3_')}" edge="1" parent="1" source="${r.id}" target="${target.id}" style="${EDGE(oneToOne ? 'ERzeroToOne' : 'ERzeroToMany', c.nn ? 'ERmandOne' : 'ERzeroToOne', exitX, entryX, false)}" value="">\n          <mxGeometry relative="1" as="geometry" />\n        </mxCell>\n`);
  }
}

// ---------------------------------------------------------------- textos
const editValue = (xml, fn) => xml.replace(/value="([^"]*)"/, (_, v) => `value="${enc(fn(dec(v)))}"`);
const v3Old = '<br>• Registros patronales → empresa (revisión con responsable)';
const v4Old = ' · area + tipo de puesto = staff_category';
const textEdits = {
  v3: (h) => { if (!h.includes(v3Old)) throw new Error('v3 cambió'); return h.replace(v3Old, ''); },
  v4: (h) => { if (!h.includes(v4Old)) throw new Error('v4 cambió'); return h.replace(v4Old, '') + '<br>• RH: collaborators solo con el formulario (rh_05) · roles técnicos por puesto Técnico de mantenimiento (rh_06)'; },
  v2: (h) => {
    const edits = [
      ['<span style="background:#F5F5F5">&nbsp;Sistema&nbsp;</span>',
        '<span style="background:#B2DFDB">&nbsp;Operaciones&nbsp;</span><br>' +
        (FINAL ? '<span style="background:#C5CAE9">&nbsp;Vehículos&nbsp;</span><br>' : '') +
        (WITH_ALM || FINAL ? '<span style="background:#D7CCC8">&nbsp;Almacén&nbsp;</span><br>' : '') + '<span style="background:#E1BEE7">&nbsp;Calidad&nbsp;</span><br>' +
        '<span style="background:#FFE0B2">&nbsp;HSE&nbsp;</span><br><span style="background:#F5F5F5">&nbsp;Sistema&nbsp;</span>'],
      [' · <font color="#C55A11"><b>⚠</b></font> columna pendiente de validar', ''],
      ['Tabla con borde punteado = propuesta pendiente · Nota amarilla = pendiente de validación · Nota verde = ajuste aprobado', 'Nota = regla de diseño aplicada'],
      ['Se muestran TODAS las columnas de cada tabla (Normalización.xlsx: Hojas 1–4 + Catálogos)', 'Se muestran TODAS las columnas de cada tabla'],
    ];
    for (const [a] of edits) if (!h.includes(a)) throw new Error(`v2 cambió: ${a.slice(0, 40)}`);
    return edits.reduce((acc, [a, b]) => acc.replace(a, b), h);
  },
};

// ---------------------------------------------------------------- salida
const tableCount = tables.size - 1; // sin auth.users (de Supabase)
const edgeCount = cells.filter((e) => e.edge === '1' && !removedIds.has(e.id) && !removedIds.has(e.source) && !removedIds.has(e.target)).length + newEdges.length;
textEdits.v1 = () => FINAL
  ? '<b style="font-size:20px">Diagrama Relacional — modelo del portal (requisitos finales)</b><br><span style="font-size:12px">' +
    `${tableCount} tablas · ${edgeCount} relaciones · Supabase esquema public · 3FN + Catálogos + ${SPEC.TITLE_SCOPE} · ` +
    `${SPEC.TITLE_NOTE}</span>`
  : '<b style="font-size:20px">Diagrama Relacional — modelo unificado</b><br><span style="font-size:12px">' +
  `${tableCount} tablas · ${edgeCount} relaciones · Supabase esquema public · 3FN + Catálogos + RH, Calidad, HSE` +
  (WITH_ALM ? ', Operaciones y Almacén (rol nuevo, RF2.5 de Operaciones v2)' : ' y Operaciones') + ' · ' +
  'Vista de simulación (2026-12-14): todo se muestra como si estuviera aprobado; en Docker solo están aplicados rh_05 y rh_06</span>';

const out = [];
const tableXml = (t) => {
  const h = H(t);
  const head = t.cell
    ? setGeo(setGeo(setGeo(t.cell.xml, 'x', t.x), 'y', t.y), 'height', h)
    : `        <mxCell id="${t.id}" parent="1" style="${t.style}" value="${enc(t.name)}" vertex="1">\n          <mxGeometry height="${h}" width="${t.width}" x="${t.x}" y="${t.y}" as="geometry" />\n        </mxCell>\n`;
  const rows = t.rows.map((r, i) => {
    const y = 30 + i * 26;
    if (r.cell && !r.rebuild) return setGeo(r.cell.xml, 'y', y);
    if (r.cell && r.rebuild) return setGeo(r.cell.xml, 'y', y); // fila existente que se conserva igual
    return rowXml(r.id, t.id, r.col, t.width, y);
  });
  return head + rows.join('');
};
const emitted = new Set();
for (const c of cells) {
  if (removedIds.has(c.id)) continue;
  if (c.edge === '1' && (removedIds.has(c.source) || removedIds.has(c.target))) continue;
  if (isTable(c)) { const t = tables.get(tableName(c)); out.push(tableXml(t)); emitted.add(t.name); continue; }
  if (byId.has(c.parent) && isTable(byId.get(c.parent))) continue; // filas: van con su tabla
  let xml = c.xml;
  const z = zoneById.get(c.id);
  if (z) { xml = setGeo(setGeo(setGeo(setGeo(xml, 'x', z.x), 'y', z.y), 'height', z.h), 'width', z.w); }
  const n = notes.find((x) => x.id === c.id);
  if (n && n.newY !== undefined) { xml = setGeo(setGeo(xml, 'y', n.newY), 'x', n.newX ?? n.geo.x); }
  if (textEdits[c.id]) xml = editValue(xml, textEdits[c.id]);
  out.push(xml);
}
// tablas nuevas de zonas existentes (después de su zona en el orden del documento)
for (const t of tables.values()) if (!emitted.has(t.name) && !t.proposed) { out.push(tableXml(t)); emitted.add(t.name); }
// zonas nuevas (antes que sus tablas: quedan detrás)
for (const z of newZones) {
  out.push(`        <mxCell id="${z.id}" parent="1" style="${ZONE(z.spec.fill, z.spec.stroke)}" value="${enc(`<b style="font-size:16px">${z.spec.title}</b><br><span style="font-size:11px;color:#555555">${z.spec.sub}</span>`)}" vertex="1">\n          <mxGeometry height="${z.h}" width="${z.w}" x="${z.x}" y="${z.y}" as="geometry" />\n        </mxCell>\n`);
}
for (const p of TABLES) { out.push(tableXml(tables.get(p.name))); emitted.add(p.name); }
out.push(...newEdges);

// Todo aprobado: sin marcas ⚠ de «pendiente de validar» y sin tablas punteadas (salvo auth.users, que es externa)
let body = out.join('');
const warn = / &lt;font color=&quot;#C55A11&quot;&gt;&lt;b&gt;⚠&lt;\/b&gt;&lt;\/font&gt;/g;
report.push(`marcas ⚠ quitadas: ${(body.match(warn) || []).length}`);
body = body.replace(warn, '');
body = body.replace(/(<mxCell id="([^"]+)" parent="1" style="swimlane[^"]*?)dashed=1;(?:strokeWidth=2;)?/g, (all, pre, id) => (id === 'v231' ? all : pre));
const newPage = page.slice(0, rootOpen) + '\n' + body + '      ' + page.slice(rootClose);
fs.writeFileSync(OUT, src.slice(0, pageStart) + newPage + src.slice(pageEnd));
console.log(report.join('\n'));
console.log(`tablas: ${tableCount} · relaciones: ${edgeCount} (nuevas ${newEdges.length}) · quitadas: ${REMOVED_TABLES.length} tablas`);
if (missing.length) console.log('SIN DESTINO:\n  ' + missing.join('\n  '));
