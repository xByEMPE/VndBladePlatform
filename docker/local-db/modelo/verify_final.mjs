// Verificación del diagrama del portal: node verify_final.mjs <entrada.drawio> <salida.drawio>
// Revisa cada FK del spec (tablas nuevas, columnas nuevas y columnas que pasan a FK), lo que debe desaparecer y el acomodo.
import fs from 'node:fs';
import { TABLES, NEW_COLUMNS, ALTER_COLUMNS, DROP_COLUMNS, DROPPED_TABLES, APP_TABLES, ZONES } from './final_spec.mjs';
const [, , ORIG, OUT] = process.argv;
const a = fs.readFileSync(ORIG, 'utf8'), b = fs.readFileSync(OUT, 'utf8');
const errs = [];
const p2 = (s) => s.slice(s.indexOf('<diagram id="g12s9'));
if (p2(a) !== p2(b)) errs.push('Página-2 cambió');
const opens = (b.match(/<mxCell [^>]*[^/]>/g) || []).length, closes = (b.match(/<\/mxCell>/g) || []).length;
if (opens !== closes) errs.push(`mxCell abiertos ${opens} ≠ cerrados ${closes}`);
const page = b.slice(0, b.indexOf('<diagram id="g12s9'));
const dec = (s) => s.replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&amp;/g, '&');
const strip = (s) => dec(dec(s ?? '')).replace(/<[^>]+>/g, ' ').replace(/&nbsp;/g, ' ').replace(/\s+/g, ' ').trim();
const cells = [...page.matchAll(/<mxCell ([^>]*?)(?:\/>|>([\s\S]*?)<\/mxCell>)/g)].map((m) => {
  const o = {}; for (const k of m[1].matchAll(/(\w+)="([^"]*)"/g)) o[k[1]] = k[2];
  const g = (m[2] || '').match(/<mxGeometry ([^>]*?)\/?>/); o.g = {};
  if (g) for (const k of g[1].matchAll(/(\w+)="([^"]*)"/g)) o.g[k[1]] = +k[2] || 0;
  return o;
});
const ids = new Set(cells.map((c) => c.id));
if (cells.length !== ids.size) errs.push(`${cells.length - ids.size} ids duplicados`);
const edges = cells.filter((c) => c.edge === '1');
for (const e of edges) for (const k of ['source', 'target']) if (!ids.has(e[k])) errs.push(`arista ${e.id}: ${k} ${e[k]} no existe`);
const swim = cells.filter((c) => (c.style || '').startsWith('swimlane'));
const tName = (t) => strip(t.value).replace(/ \(.*\)$/, '');
const names = swim.map(tName);
if (new Set(names).size !== names.length) errs.push('tablas repetidas');
const rowsOf = (t) => cells.filter((c) => c.parent === t.id);
const colName = (r) => strip(r.value).replace(/^(PK, FK|FK, UQ|PK|FK|UQ)\s+/, '').split(' ')[0];
for (const t of swim) {
  const rows = rowsOf(t);
  rows.forEach((r, i) => { if (r.g.y !== 30 + i * 26) errs.push(`${tName(t)}: fila ${i} y=${r.g.y}`); });
  if (t.g.height !== 30 + rows.length * 26) errs.push(`${tName(t)}: altura ${t.g.height} con ${rows.length} filas`);
  if (/dashed=1/.test(t.style) && tName(t) !== 'auth.users') errs.push(`${tName(t)}: punteada`);
}
const byName = (n) => swim.find((t) => tName(t) === n);
const colsOf = (n) => rowsOf(byName(n)).map(colName);
// tablas que deben estar y las que no
for (const p of TABLES) if (!names.includes(p.name)) errs.push(`falta ${p.name}`);
for (const n of [...DROPPED_TABLES, ...APP_TABLES]) if (names.includes(n)) errs.push(`sobra ${n}`);
// collaborators: las 13 de rh_06 más las columnas nuevas del spec (user_id para la app)
const collabCols = 13 + (NEW_COLUMNS.collaborators?.length ?? 0);
if (colsOf('collaborators').length !== collabCols) errs.push(`collaborators sin ${collabCols} columnas`);
for (const [t, cs] of Object.entries(DROP_COLUMNS)) for (const c of cs) if (colsOf(t).includes(c)) errs.push(`sigue ${t}.${c}`);
// cada FK del spec tiene su relación desde su fila hacia la fila destino
const rowKey = new Map();
for (const t of swim) for (const r of rowsOf(t)) rowKey.set(r.id, `${tName(t)}.${colName(r)}`);
const got = new Set(edges.map((e) => `${rowKey.get(e.source)}→${rowKey.get(e.target)}`));
const fk = (s) => (s.split(':')[2] || '').split(' ').find((f) => f.startsWith('FK>'))?.slice(3);
const expected = [];
for (const p of TABLES) for (const c of p.cols) if (fk(c)) expected.push(`${p.name}.${c.split(':')[0]}→${fk(c)}`);
for (const [t, cs] of Object.entries(NEW_COLUMNS)) for (const c of cs) if (fk(c)) expected.push(`${t}.${c.split(':')[0]}→${fk(c)}`);
for (const [t, m] of Object.entries(ALTER_COLUMNS)) for (const [c, f] of Object.entries(m)) expected.push(`${t}.${c}→${fk(`x:x:${f}`)}`);
for (const e of expected) if (!got.has(e)) errs.push(`falta relación ${e}`);
// acomodo
const zones = cells.filter((c) => c.parent === '1' && /arcSize=2;.*dashed=1/.test(c.style || ''));
const boxes = cells.filter((c) => c.parent === '1' && c.vertex === '1' && c.g.y >= 300 && !zones.includes(c) && ((c.style || '').startsWith('swimlane') || (c.style || '').startsWith('shape=note')));
const ov = (p, q) => p.g.x < q.g.x + q.g.width && q.g.x < p.g.x + p.g.width && p.g.y < q.g.y + q.g.height && q.g.y < p.g.y + p.g.height;
for (let i = 0; i < boxes.length; i++) for (let j = i + 1; j < boxes.length; j++) if (ov(boxes[i], boxes[j])) errs.push(`encimados: ${strip(boxes[i].value).slice(0, 30)} / ${strip(boxes[j].value).slice(0, 30)}`);
for (const bx of boxes) {
  const z = zones.find((z) => bx.g.x >= z.g.x && bx.g.x < z.g.x + z.g.width && bx.g.y >= z.g.y && bx.g.y < z.g.y + z.g.height);
  if (!z) errs.push(`fuera de zona: ${strip(bx.value).slice(0, 40)}`);
  else if (bx.g.y + bx.g.height > z.g.y + z.g.height || bx.g.x + bx.g.width > z.g.x + z.g.width) errs.push(`se sale de su zona: ${strip(bx.value).slice(0, 40)}`);
}
for (let i = 0; i < zones.length; i++) for (let j = i + 1; j < zones.length; j++) if (ov(zones[i], zones[j])) errs.push(`zonas encimadas: ${strip(zones[i].value).slice(0, 25)} / ${strip(zones[j].value).slice(0, 25)}`);
for (const z of ZONES.filter((x) => !['base', 'rh'].includes(x.id))) {
  const zc = zones.find((c) => c.id === `z_${z.id}`); if (!zc) { errs.push(`no está la zona ${z.title}`); continue; }
  for (const p of TABLES.filter((t) => t.zone === z.id)) {
    const t = byName(p.name);
    if (!(t.g.x >= zc.g.x && t.g.x + t.g.width <= zc.g.x + zc.g.width && t.g.y >= zc.g.y && t.g.y + t.g.height <= zc.g.y + zc.g.height)) errs.push(`${p.name} fuera de ${z.title}`);
  }
}
console.log(strip(cells.find((c) => c.id === 'v1').value));
console.log(`tablas=${swim.length} (con auth.users) zonas=${zones.length} filas=${cells.filter((c) => swim.some((t) => t.id === c.parent)).length} relaciones=${edges.length} · FK del spec revisadas: ${expected.length}`);
console.log(errs.length ? errs.join('\n') : 'OK: sin errores');
