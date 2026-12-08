// 01 · PASO 0 — Copia a Docker los datos que solo existen en Supabase de PRUEBAS (solo lectura en la nube).
//   - 8 tablas repair_* (72,504 filas al 2026-12-08)
//   - 5 materiales 'fabric' (el resto ya existe con el mismo id; ON CONFLICT DO NOTHING)
//   - projects_backoffice.legacy_source / legacy_site_name (823 / 121 valores, por id)
// Requiere 00_paridad_f5.sql aplicado en el contenedor destino.
//
// Uso (PowerShell, UN solo comando; la llave se pide oculta y no se guarda en ningún lado):
//   node "C:\Users\Usuario\Documents\AVANCES\docker\local-db\normalizacion\01_cargar_supabase_test.mjs" avances-norm-clone
//   (ya validado en el clon:  ... 01_cargar_supabase_test.mjs avances-local-db)
// También acepta las variables SUPABASE_TEST_SERVICE_ROLE_KEY y TARGET_CONTAINER si ya están definidas.
import { spawn, execFileSync } from 'node:child_process';

const BASE = 'https://tddtfhmkjlpbcqtahcgf.supabase.co/rest/v1';
const TARGET = process.argv[2] || process.env.TARGET_CONTAINER;
if (!['avances-norm-clone', 'avances-local-db'].includes(TARGET)) {
  console.error('Indica el destino al final del comando: avances-norm-clone  (o avances-local-db)');
  process.exit(1);
}

function askHidden(question) {
  if (!process.stdin.isTTY) { console.error('No hay terminal interactiva para pedir la llave.'); process.exit(1); }
  process.stderr.write(question);
  process.stdin.setRawMode(true);
  process.stdin.resume();
  process.stdin.setEncoding('utf8');
  let s = '';
  return new Promise((res) => {
    const on = (chunk) => {
      for (const c of chunk) {
        if (c === '\r' || c === '\n') {
          if (!s.trim()) continue; // ignora Enter vacíos
          process.stdin.setRawMode(false);
          process.stdin.pause();
          process.stdin.off('data', on);
          process.stderr.write(`\n(${s.trim().length} caracteres recibidos)\n`);
          return res(s.trim());
        }
        if (c === '\u0003') { process.stderr.write('\nCancelado.\n'); process.exit(130); }
        if (c === '\u0008' || c === '\u007f') s = s.slice(0, -1);
        else s += c;
      }
    };
    process.stdin.on('data', on);
  });
}

let KEY = (process.env.SUPABASE_TEST_SERVICE_ROLE_KEY || '').trim();
if (!KEY || KEY.startsWith('<')) {
  KEY = await askHidden('Pega la llave service_role del proyecto de PRUEBAS y presiona Enter (no se verá en pantalla): ');
}
KEY = KEY.replace(/^['"]+|['"]+$/g, '').trim();
if (!KEY) { console.error('No se recibió ninguna llave.'); process.exit(1); }

// Comprobaciones previas: contenedor encendido y llave aceptada por Supabase
try {
  execFileSync('docker', ['exec', TARGET, 'pg_isready', '-U', 'postgres'], { stdio: 'ignore' });
} catch {
  console.error(`El contenedor ${TARGET} no está encendido o Docker Desktop no está abierto.`);
  process.exit(1);
}
{
  const r = await fetch(`${BASE}/repair_processes?select=id&limit=1`, { headers: { apikey: KEY, authorization: `Bearer ${KEY}` } });
  if (!r.ok) {
    console.error(`Supabase rechazó la llave (HTTP ${r.status}). Debe ser la service_role del proyecto de pruebas tddtfhmkjlpbcqtahcgf.`);
    process.exit(1);
  }
  console.error(`Llave aceptada por Supabase. Cargando en ${TARGET}...`);
}

// Orden por FK. [tabla, orden estable, conteo esperado en Supabase (2026-12-08) o null]
const TABLES = [
  ['materials', 'id', 73],
  ['repair_processes', 'id', 12],
  ['repair_locations', 'id', 12],
  ['repair_damage_types', 'id', 27],
  ['repair_photo_types', 'id', 10],
  ['repair_damages', 'id', 1208],
  ['repair_process_runs', 'id', 4988],
  ['repair_material_usage', 'id', 19340],
  ['repair_photos', 'id', 46907],
];
const PAGE = 1000;
const lit = (rows) => `$j$${JSON.stringify(rows)}$j$`;
const headers = (from) => ({ apikey: KEY, authorization: `Bearer ${KEY}`, Range: `${from}-${from + PAGE - 1}`, 'Range-Unit': 'items' });

async function* pages(path) {
  for (let from = 0; ; from += PAGE) {
    const r = await fetch(`${BASE}/${path}`, { headers: headers(from) });
    if (!r.ok) throw new Error(`${path}: HTTP ${r.status} ${await r.text()}`);
    const rows = await r.json();
    if (rows.length) yield rows;
    if (rows.length < PAGE) return;
  }
}

const psql = spawn('docker', ['exec', '-i', TARGET, 'psql', '-U', 'postgres', '-d', 'postgres', '-v', 'ON_ERROR_STOP=1', '-q'],
  { stdio: ['pipe', 'inherit', 'inherit'] });
const done = new Promise((res, rej) => { psql.on('exit', (c) => (c === 0 ? res() : rej(new Error(`psql salió con ${c}`)))); });
const write = (s) => new Promise((res) => { if (!psql.stdin.write(s)) psql.stdin.once('drain', res); else res(); });

try {
  await write('BEGIN;\n');
  for (const [t] of TABLES) await write(`ALTER TABLE public.${t} DISABLE TRIGGER USER;\n`);
  for (const [t, order, expected] of TABLES) {
    let total = 0;
    for await (const rows of pages(`${t}?select=*&order=${order}`)) {
      await write(`INSERT INTO public.${t} SELECT * FROM jsonb_populate_recordset(NULL::public.${t}, ${lit(rows)}::jsonb) ON CONFLICT DO NOTHING;\n`);
      total += rows.length;
    }
    console.error(`${t}: ${total} filas leídas de Supabase${expected != null && total !== expected ? `  (OJO: se esperaban ${expected})` : ''}`);
    await write(`DO $$ BEGIN IF (SELECT count(*) FROM public.${t}) < ${total} THEN RAISE EXCEPTION '${t}: faltan filas tras la carga'; END IF; END $$;\n`);
  }
  // legacy_source / legacy_site_name por id (los 823 ids coinciden con Docker)
  let n = 0;
  await write('ALTER TABLE public.projects_backoffice DISABLE TRIGGER USER;\n');
  for await (const rows of pages('projects_backoffice?select=id,legacy_source,legacy_site_name&order=id')) {
    await write(`UPDATE public.projects_backoffice p SET legacy_source = s.legacy_source, legacy_site_name = s.legacy_site_name
      FROM jsonb_to_recordset(${lit(rows)}::jsonb) AS s(id uuid, legacy_source text, legacy_site_name text) WHERE p.id = s.id;\n`);
    n += rows.length;
  }
  await write('ALTER TABLE public.projects_backoffice ENABLE TRIGGER USER;\n');
  console.error(`projects_backoffice: legacy_source/legacy_site_name de ${n} proyectos`);
  for (const [t] of TABLES) await write(`ALTER TABLE public.${t} ENABLE TRIGGER USER;\n`);
  await write('COMMIT;\n');
  psql.stdin.end();
  await done;
  console.error(`Carga terminada en ${TARGET}.`);
} catch (e) {
  console.error('ERROR:', e.message);
  psql.stdin.end('ROLLBACK;\n');
  process.exit(1);
}
