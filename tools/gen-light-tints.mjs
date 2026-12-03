#!/usr/bin/env node
/**
 * Genera el bloque de tintes del MODO CLARO de src/index.css.
 *
 * Qué hace: escanea src/ buscando las clases de color translúcido (bg-<color>/N, border-<color>/N,
 * hover:bg-<color>/N, data-[state=active]:bg-<color>/N) y escribe, entre los marcadores
 * `BEGIN/END generado`, una regla `:root.light` por cada una que usa un tono VIVO propio (--tint-*)
 * con más opacidad que en oscuro, para que los chips y botones se noten sobre blanco. También define
 * los rellenos vivos de severidad (--sev-fill-N) y de estado (barras y puntos).
 *
 * Cuándo correrlo: al agregar o cambiar en un componente clases como `bg-info/10` o `border-brand/40`.
 * Sin regenerar, la clase nueva sigue funcionando pero se vería con el tono oscuro/opaco en claro.
 *
 *   npm run light:tints          escribe src/index.css
 *   npm run light:tints:check    no escribe; sale con código 1 si el bloque está desactualizado
 *   node tools/gen-light-tints.mjs --normal   intensidad x1 (por defecto: "intenso", x1.4, la aprobada)
 *
 * El modo oscuro no se toca: todas las reglas cuelgan de `:root.light` y excluyen `.force-dark *`
 * (mapas y panel del login, que son siempre oscuros).
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SRC = path.join(ROOT, 'src');
const CSS_FILE = path.join(SRC, 'index.css');

const args = new Set(process.argv.slice(2));
const CHECK = args.has('--check');
// Intensidad aprobada: x1.4 sobre las opacidades base (severidad, un 30 % más todavía).
const MULT = args.has('--normal') ? 1 : 1.4;

const BEGIN = '/* ===== BEGIN generado: tools/gen-light-tints.mjs (no editar a mano; npm run light:tints) ===== */';
const END = '/* ===== END generado ===== */';
// Marcadores de la versión anterior del bloque (para migrar la primera vez).
const LEGACY_START = ['/* Modo claro: tintes TRANSLÚCIDOS', '/* Modo claro: tintes LISOS'];
const LEGACY_END = '/* Logos blancos con fondo transparente';

// Tono VIVO de cada color (solo rellenos translúcidos y bordes en modo claro).
// El texto sigue usando el token oscuro de cada color (legible sobre blanco).
const VIVID = {
  brand: '#DEAB47',
  info: '#2493E0',
  'status-done': '#1FB573',
  'status-progress': '#2493E0',
  'status-alert': '#E8912A',
  'role-dev': '#7C5CF0',
  'sev-1': '#1FB573',
  'sev-2': '#7CBF1F',
  'sev-3': '#DEAB47',
  'sev-4': '#F2761C',
  'sev-5': '#E5392B', // rojo franco (un rojo con matiz rosado se leía rosa)
  'ink-muted': '#64748B',
};
const TOKENS = Object.keys(VIVID);
const T = TOKENS.join('|');

const hexToHsl = (h) => {
  const [r, g, b] = [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16) / 255);
  const mx = Math.max(r, g, b);
  const mn = Math.min(r, g, b);
  const l = (mx + mn) / 2;
  const d = mx - mn;
  let H = 0;
  let S = 0;
  if (d) {
    S = d / (1 - Math.abs(2 * l - 1));
    H = mx === r ? ((g - b) / d) % 6 : mx === g ? (b - r) / d + 2 : (r - g) / d + 4;
    H *= 60;
    if (H < 0) H += 360;
  }
  const f = (n) => Math.round(n * 10) / 10;
  return `${f(H)} ${f(S * 100)}% ${f(l * 100)}%`;
};

// 1) Escaneo de clases usadas
const classRe = new RegExp(
  `(?<![\\w-])((?:[\\w-]+(?:\\[[^\\]]+\\])?:)*)(bg|border)-(${T})\\/(\\d+|\\[[\\d.]+\\])`,
  'g',
);
const partsRe = new RegExp(
  `^((?:[\\w-]+(?:\\[[^\\]]+\\])?:)*)(bg|border)-(${T})\\/(\\d+|\\[[\\d.]+\\])$`,
);
const walk = (d) =>
  fs.readdirSync(d, { withFileTypes: true }).flatMap((e) => {
    const p = path.join(d, e.name);
    if (e.isDirectory()) return walk(p);
    return /\.(jsx?|css)$/.test(e.name) && !/\.test\./.test(e.name) ? [p] : [];
  });

const found = new Set();
for (const f of walk(SRC)) {
  if (f === CSS_FILE) continue;
  for (const m of fs.readFileSync(f, 'utf8').matchAll(classRe)) found.add(m[0]);
}

// 2) Reglas de tinte (una por clase)
const pct = (v) => (v.startsWith('[') ? parseFloat(v.slice(1, -1)) * 100 : parseInt(v, 10));
const rules = [];
for (const cls of [...found].sort()) {
  const [, prefix, kind, tok, val] = cls.match(partsRe);
  const p = pct(val);
  let sel;
  if (prefix === '') sel = `[class~="${cls}"]`;
  else if (prefix === 'hover:') sel = `[class~="${cls}"]:hover`;
  else if (prefix === 'data-[state=active]:') sel = `[class~="${cls}"][data-state="active"]`;
  else continue; // focus:, group-*… (anillos de foco y estados especiales) quedan translúcidos
  if (kind === 'bg' && p > 40) continue; // tintes, no rellenos casi sólidos
  if (kind === 'border' && p > 60) continue;
  let a;
  if (kind === 'bg') {
    a = prefix === 'hover:' ? (p <= 25 ? 0.28 : 0.36) : p <= 6 ? 0.1 : p <= 10 ? 0.16 : p <= 15 ? 0.2 : p <= 25 ? 0.26 : 0.34;
  } else {
    a = p <= 30 ? 0.5 : 0.65;
  }
  // Severidad (Cat 1–5): un poco más de cuerpo para que no se pierda sobre blanco.
  const mult = tok.startsWith('sev-') && MULT > 1 ? MULT * 1.3 : MULT;
  a = Math.min(kind === 'bg' ? 0.55 : 0.9, +(a * mult).toFixed(2));
  const prop = kind === 'bg' ? 'background-color' : 'border-color';
  rules.push(`:root.light ${sel}:not(.force-dark *) {\n  ${prop}: hsl(var(--tint-${tok}) / ${a});\n}`);
}

// 3) Rellenos sólidos de severidad (barras, puntos, segmentos): tono vivo en vez del token de texto.
for (const n of [1, 2, 3, 4, 5]) {
  rules.push(`:root.light [class~="bg-sev-${n}"]:not(.force-dark *) {\n  background-color: hsl(var(--tint-sev-${n}));\n}`);
}
// Rellenos sólidos de estado (barras de progreso y puntos). `bg-info` y `bg-brand` NO se tocan
// porque también son fondo de botones con texto encima.
for (const t of ['status-done', 'status-progress', 'status-alert']) {
  rules.push(`:root.light [class~="bg-${t}"]:not(.force-dark *) {\n  background-color: hsl(var(--tint-${t}));\n}`);
}
// Segmentos de ProgressBar (data-segment) cuyo token no se puede tocar globalmente.
for (const [seg, tok] of [['cancelled', 'sev-5'], ['planning', 'brand'], ['pending', 'ink-muted']]) {
  rules.push(`:root.light [data-segment="${seg}"]:not(.force-dark *) {\n  background-color: hsl(var(--tint-${tok}));\n}`);
}

// 4) Variables
const vars =
  TOKENS.map((t) => `  --tint-${t}: ${hexToHsl(VIVID[t])}; /* ${VIVID[t]} */`).join('\n') +
  '\n  /* Rellenos de severidad (barras, recuadros sobre foto): tono vivo; el texto usa --sev-N (oscuro) */\n' +
  [1, 2, 3, 4, 5].map((n) => `  --sev-fill-${n}: ${hexToHsl(VIVID['sev-' + n])}; /* ${VIVID['sev-' + n]} */`).join('\n');

const block = `${BEGIN}
/* Modo claro: tintes TRANSLÚCIDOS pero VIVOS (generado a partir de las clases usadas en src/).
   Los rellenos y bordes translúcidos (bg-<color>/N, border-<color>/N, hover:bg-<color>/N) usan un
   tono vivo propio (--tint-*) con más opacidad que en oscuro, para que se noten sobre blanco; el texto
   conserva el token oscuro (legible). Los anillos de foco no se tocan. Solo afecta al modo claro. */
:root.light {
${vars}
}
${rules.join('\n')}
${END}

`;

// 5) Reemplazo del bloque (por marcadores; migra desde la versión anterior sin marcadores)
const css = fs.readFileSync(CSS_FILE, 'utf8');
let start = css.indexOf(BEGIN);
let end;
if (start >= 0) {
  const endAt = css.indexOf(END, start);
  if (endAt < 0) throw new Error('Falta el marcador END generado en src/index.css');
  end = endAt + END.length;
  // absorbe la línea en blanco que sigue al bloque
  while (css[end] === '\n' || css[end] === '\r') end += 1;
} else {
  const legacy = LEGACY_START.map((x) => css.indexOf(x)).filter((i) => i >= 0);
  start = legacy.length ? Math.min(...legacy) : -1;
  end = css.indexOf(LEGACY_END);
  if (start < 0 || end < 0 || end < start) {
    throw new Error('No se encontró el bloque de tintes (ni marcadores nuevos ni anteriores) en src/index.css');
  }
}
const next = css.slice(0, start) + block + css.slice(end);

if (CHECK) {
  if (next !== css) {
    console.error('src/index.css tiene el bloque de tintes desactualizado. Corre: npm run light:tints');
    process.exit(1);
  }
  console.log(`OK: bloque de tintes al día (${found.size} clases, ${rules.length} reglas).`);
} else {
  if (next !== css) fs.writeFileSync(CSS_FILE, next);
  console.log(`${next !== css ? 'Actualizado' : 'Sin cambios'}: ${found.size} clases, ${rules.length} reglas, intensidad x${MULT}.`);
}
