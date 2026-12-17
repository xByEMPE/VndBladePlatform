// Compara lo que quedó en la base (JSON que imprime la prueba entre SPEC_DB_JSON y FIN_SPEC_DB_JSON) contra el spec del
// diagrama: columnas, tipo, NOT NULL, PK y FK. Uso: node spec_vs_db.mjs <salida_psql.txt> <tablas,separadas> [tabla.col,...]
import fs from 'node:fs';
import { TABLES, NEW_COLUMNS } from './final_spec.mjs';

const [, , OUT, TABS, EXTRA = ''] = process.argv;
const txt = fs.readFileSync(OUT, 'utf8');
const m = txt.match(/SPEC_DB_JSON\s*\n([\s\S]*?)\n\s*FIN_SPEC_DB_JSON/);
if (!m) throw new Error('No encontré el JSON de la prueba');
const db = JSON.parse(m[1].trim());
const TYPE = { uuid: 'uuid', text: 'text', timestamptz: 'timestamptz', bigint: 'int8', numeric: 'numeric', boolean: 'bool',
  date: 'date', smallint: 'int2', integer: 'int4', jsonb: 'jsonb', float8: 'float8', 'smallint[]': '_int2', time: 'time', 'text[]': '_text' };
const parse = (s) => {
  const [name, type, flags = ''] = s.split(':');
  return { name, type, pk: /\bPK\b/.test(flags), nn: /\bNN\b/.test(flags), fk: (flags.match(/FK>(\S+)/) || [])[1] };
};
const errs = [];
const dbCol = (t, c) => db.cols.find((x) => x.t === t && x.c === c);
const fkOf = (t, c) => db.cons.filter((k) => k.type === 'f' && k.t === t && k.cols.includes(c));
const norm = (t) => (t.includes('.') ? t : `public.${t}`).replace(/^public\./, '');
const check = (table, col) => {
  const d = dbCol(table, col.name);
  if (!d) return errs.push(`${table}.${col.name}: no existe en la base`);
  if (d.type !== TYPE[col.type]) errs.push(`${table}.${col.name}: tipo ${d.type}, el diagrama dice ${col.type}`);
  if (d.nn !== (col.nn || col.pk)) errs.push(`${table}.${col.name}: NOT NULL ${d.nn}, el diagrama dice ${col.nn || col.pk}`);
  if (col.fk) {
    const i = col.fk.lastIndexOf('.');
    const [rt, rc] = [norm(col.fk.slice(0, i)), col.fk.slice(i + 1)];
    const ok = fkOf(table, col.name).some((k) => norm(k.ref) === rt && k.refcols[k.cols.indexOf(col.name)] === rc);
    if (!ok) errs.push(`${table}.${col.name}: falta la FK a ${col.fk}`);
  }
};
let n = 0;
for (const name of TABS.split(',').filter(Boolean)) {
  const t = TABLES.find((x) => x.name === name);
  const cols = t.cols.map(parse);
  cols.forEach((c) => { check(name, c); n++; });
  const extra = db.cols.filter((x) => x.t === name && !cols.some((c) => c.name === x.c));
  extra.forEach((x) => errs.push(`${name}.${x.c}: está en la base pero no en el diagrama`));
  const pk = db.cons.find((k) => k.type === 'p' && k.t === name);
  const want = cols.filter((c) => c.pk).map((c) => c.name);
  if (!pk || pk.cols.join() !== want.join()) errs.push(`${name}: PK ${pk?.cols} y el diagrama dice ${want}`);
}
for (const tc of EXTRA.split(',').filter(Boolean)) {
  const [t, c] = tc.split('.');
  const col = (NEW_COLUMNS[t] || []).map(parse).find((x) => x.name === c);
  check(t, col); n++; // NOT NULL tal como lo dice el spec (spec2sql lo pone solo si la columna trae DEFAULT)
}
// FK existentes que el spec pasa a FK (ALTER_COLUMNS) se revisan aparte en la prueba (T9).
console.log(`columnas revisadas contra el diagrama: ${n}`);
console.log(errs.length ? `DIFERENCIAS:\n${errs.join('\n')}` : 'OK: la base coincide con el diagrama');
process.exit(errs.length ? 1 : 0);
