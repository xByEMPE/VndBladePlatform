// Copia la geometría (posición y tamaño) de unas celdas de un .drawio a otro: conserva lo que alguien acomodó a mano en
// Drive al publicar una versión nueva. Uso: node copy_geo.mjs <origen.drawio> <destino.drawio> v1,v2,v4
import fs from 'node:fs';

const [, , SRC, DST, IDS] = process.argv;
const geoOf = (xml, id) => {
  const i = xml.indexOf(`<mxCell id="${id}"`);
  if (i < 0) throw new Error(`${id} no está`);
  const g = xml.indexOf('<mxGeometry', i);
  const end = xml.indexOf('>', g) + 1;
  if (xml.indexOf('</mxCell>', i) < g) throw new Error(`${id} no tiene geometría`);
  return { start: g, end, text: xml.slice(g, end) };
};
const src = fs.readFileSync(SRC, 'utf8');
let dst = fs.readFileSync(DST, 'utf8');
for (const id of IDS.split(',')) {
  const from = geoOf(src, id).text;
  const to = geoOf(dst, id);
  // El origen pudo guardarse con «<mxGeometry …>» abierto (con puntos dentro); solo se copian celdas sin puntos
  if (!from.endsWith('/>') || !to.text.endsWith('/>')) throw new Error(`${id}: geometría con hijos, no se copia`);
  dst = dst.slice(0, to.start) + from + dst.slice(to.end);
  console.log(`${id}: ${to.text} → ${from}`);
}
fs.writeFileSync(DST, dst);
