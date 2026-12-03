import { describe, it, expect } from 'vitest';
import { pdfLang, pdfDateLocale, formatPdfDate, isNoteUntranslated, untranslatedNotesToast } from './pdfLocale';
import { getLocalizedDamageString } from '../../shared/damage';

const tEn = Object.assign((k) => k, { lng: 'en' });
const tEs = Object.assign((k) => k, { lng: 'es' });

describe('pdfLocale', () => {
  it('detecta el idioma del PDF a partir de t.lng', () => {
    expect(pdfLang(tEn)).toBe('en');
    expect(pdfLang(Object.assign((k) => k, { lng: 'en-US' }))).toBe('en');
    expect(pdfLang(tEs)).toBe('es');
    expect(pdfLang(undefined)).toBe('es');
    expect(pdfDateLocale(tEn)).toBe('en-US');
    expect(pdfDateLocale(tEs)).toBe('es-MX');
  });

  it('formatea las fechas según el idioma del PDF', () => {
    expect(formatPdfDate('2026-03-01', tEs, { utc: true })).toBe('01/03/2026');
    expect(formatPdfDate('2026-03-01', tEn, { utc: true })).toBe('03/01/2026');
  });

  it('el tipo de daño sigue el idioma del PDF y no el de la interfaz', () => {
    expect(getLocalizedDamageString('Categoría 3', { language: pdfLang(tEn) })).toBe('Category 3');
    expect(getLocalizedDamageString('Categoría 3', { language: pdfLang(tEs) })).toBe('Categoría 3');
  });

  it('el aviso de notas sin traducir es solo un título neutro (sin variante de error ni detalle)', () => {
    const toastData = untranslatedNotesToast();
    expect(toastData.variant).toBeUndefined();
    expect(toastData.description).toBeUndefined();
    expect(toastData.title).toMatch(/idioma original|original language/i);
  });

  describe('isNoteUntranslated', () => {
    it('detecta una nota que volvió igual cuando el PDF no es en español', () => {
      expect(isNoteUntranslated('Grieta en borde de ataque', 'Grieta en borde de ataque', 'en')).toBe(true);
      expect(isNoteUntranslated('Grieta  en borde', 'grieta en borde', 'en-US')).toBe(true);
    });
    it('no marca notas traducidas, PDF en español, ni textos sin letras suficientes', () => {
      expect(isNoteUntranslated('Grieta en borde', 'Crack on edge', 'en')).toBe(false);
      expect(isNoteUntranslated('Grieta en borde', 'Grieta en borde', 'es')).toBe(false);
      expect(isNoteUntranslated('12.5 mm', '12.5 mm', 'en')).toBe(false);
      expect(isNoteUntranslated('OK', 'OK', 'en')).toBe(false);
    });
  });
});
