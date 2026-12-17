import { describe, it, expect } from 'vitest';
import { generateTempPassword } from './tempPassword';

// Misma política que register_staff_member: 8+ caracteres, mayúscula, minúscula y un carácter especial
const strong = (p) => p.length >= 8 && /[A-Z]/.test(p) && /[a-z]/.test(p) && /[^A-Za-z0-9]/.test(p);

describe('generateTempPassword', () => {
  it('siempre cumple la política de la base y trae un dígito', () => {
    for (let i = 0; i < 300; i += 1) {
      const p = generateTempPassword();
      expect(strong(p), p).toBe(true);
      expect(p).toMatch(/[0-9]/);
      expect(p).toHaveLength(14);
    }
  });

  it('nunca usa caracteres que se confunden al dictarla (0 O 1 l I)', () => {
    for (let i = 0; i < 300; i += 1) expect(generateTempPassword()).not.toMatch(/[0OlI1]/);
  });

  it('es distinta cada vez', () => {
    const all = new Set(Array.from({ length: 200 }, () => generateTempPassword()));
    expect(all.size).toBe(200);
  });

  it('el largo mínimo es 12 aunque se pida menos', () => {
    expect(generateTempPassword(4)).toHaveLength(12);
    expect(generateTempPassword(20)).toHaveLength(20);
  });

  it('usa la fuente aleatoria indicada (determinista con una semilla fija)', () => {
    const seq = () => {
      let n = 7;
      return (a) => {
        a[0] = (n = (n * 1664525 + 1013904223) >>> 0);
        return a;
      };
    };
    expect(generateTempPassword(14, seq())).toBe(generateTempPassword(14, seq()));
  });
});
