import fs from 'node:fs';
import path from 'node:path';
import React from 'react';
import { describe, it, expect, beforeEach } from 'vitest';
import { render, screen, fireEvent } from '@testing-library/react';
import { ThemeProvider, useTheme, THEME_STORAGE_KEY } from '@/contexts/ThemeContext';
import ThemeToggle from '@/components/ThemeToggle';

const css = fs.readFileSync(path.resolve(__dirname, '../index.css'), 'utf8');
const lightBlock = css.match(/:root\.light\s*\{([\s\S]*?)\n\}/)[1];

const hslToRgb = (h, s, l) => {
  s /= 100;
  l /= 100;
  const k = (n) => (n + h / 30) % 12;
  const a = s * Math.min(l, 1 - l);
  return [0, 8, 4].map((n) => l - a * Math.max(-1, Math.min(k(n) - 3, Math.min(9 - k(n), 1))));
};
const luminance = (rgb) => {
  const [r, g, b] = rgb.map((v) => (v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4));
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
};
const contrast = (a, b) => {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
};
const light = (name) => {
  const m = lightBlock.match(new RegExp(`--${name}:\\s*([\\d.]+) ([\\d.]+)% ([\\d.]+)%`));
  return hslToRgb(Number(m[1]), Number(m[2]), Number(m[3]));
};

describe('paleta clara — contraste WCAG AA', () => {
  const surfaces = ['surface-base', 'surface-panel', 'surface-card'];
  const texts = ['ink', 'ink-muted', 'brand', 'info', 'status-done', 'status-alert', 'role-dev', 'sev-2', 'sev-4', 'sev-5'];
  for (const t of texts) {
    it(`${t} ≥ 4.5:1 sobre las superficies`, () => {
      for (const s of surfaces) expect(contrast(light(t), light(s))).toBeGreaterThanOrEqual(4.5);
    });
  }
  it('error-text ≥ 4.5:1 sobre error-bg', () => {
    expect(contrast(light('error-text'), light('error-bg'))).toBeGreaterThanOrEqual(4.5);
  });
  it('texto blanco sobre relleno brand ≥ 4.5:1', () => {
    expect(contrast([1, 1, 1], light('brand'))).toBeGreaterThanOrEqual(4.5);
  });
});

const Probe = () => {
  const { theme, toggleTheme } = useTheme();
  return <ThemeToggle mode={theme} onToggle={toggleTheme} />;
};

describe('ThemeProvider + ThemeToggle', () => {
  beforeEach(() => {
    window.localStorage.clear();
    document.documentElement.classList.remove('light');
  });

  it('inicia en oscuro, sin clase light, y el botón ofrece el modo claro', () => {
    render(<ThemeProvider><Probe /></ThemeProvider>);
    expect(document.documentElement.classList.contains('light')).toBe(false);
    expect(screen.getByRole('button').getAttribute('aria-label')).toMatch(/claro|light/i);
  });

  it('alterna a claro, aplica la clase y persiste', () => {
    render(<ThemeProvider><Probe /></ThemeProvider>);
    fireEvent.click(screen.getByRole('button'));
    expect(document.documentElement.classList.contains('light')).toBe(true);
    expect(window.localStorage.getItem(THEME_STORAGE_KEY)).toBe('light');
    expect(screen.getByRole('button').getAttribute('aria-label')).toMatch(/oscuro|dark/i);
    fireEvent.click(screen.getByRole('button'));
    expect(document.documentElement.classList.contains('light')).toBe(false);
  });

  it('restaura el tema claro guardado', () => {
    window.localStorage.setItem(THEME_STORAGE_KEY, 'light');
    render(<ThemeProvider><Probe /></ThemeProvider>);
    expect(document.documentElement.classList.contains('light')).toBe(true);
  });
});
