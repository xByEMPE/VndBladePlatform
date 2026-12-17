// Contraseña temporal para un acceso nuevo: aleatoria (crypto), distinta cada vez y que cumple la política de la base
// (8+ caracteres, mayúscula, minúscula y un carácter especial). Sin caracteres que se confunden al dictarla (0/O, 1/l/I).
const UPPER = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
const LOWER = 'abcdefghijkmnpqrstuvwxyz';
const DIGITS = '23456789';
const SPECIAL = '!@#$%*?-+';

/** Entero uniforme en [0, max) sin sesgo de módulo. */
const randomBelow = (max, getRandom) => {
  const limit = Math.floor(0x100000000 / max) * max;
  for (;;) {
    const n = getRandom(new Uint32Array(1))[0];
    if (n < limit) return n % max;
  }
};

/**
 * @param {number} [length] largo total (mínimo 12)
 * @param {(a: Uint32Array) => Uint32Array} [getRandom] fuente aleatoria (por defecto crypto.getRandomValues)
 */
export const generateTempPassword = (length = 14, getRandom = (a) => globalThis.crypto.getRandomValues(a)) => {
  const size = Math.max(12, length);
  const pick = (set) => set[randomBelow(set.length, getRandom)];
  const all = UPPER + LOWER + DIGITS + SPECIAL;
  const chars = [pick(UPPER), pick(LOWER), pick(DIGITS), pick(SPECIAL)];
  while (chars.length < size) chars.push(pick(all));
  // Fisher-Yates para que los obligatorios no queden siempre al inicio
  for (let i = chars.length - 1; i > 0; i -= 1) {
    const j = randomBelow(i + 1, getRandom);
    [chars[i], chars[j]] = [chars[j], chars[i]];
  }
  return chars.join('');
};
