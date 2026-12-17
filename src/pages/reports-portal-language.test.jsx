import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, act, fireEvent } from '@testing-library/react';
import i18n from '@/i18n/i18n';
import { LanguageProvider, useLanguage } from '@/contexts/LanguageContext';
import ReportsPortalPage from './ReportsPortalPage';

const mocks = vi.hoisted(() => ({ warmUp: vi.fn() }));

vi.mock('@/lib/supabase', () => ({
  supabase: {
    auth: { getUser: () => Promise.resolve({ data: { user: { id: 'u1', email: 'x@x.com' } }, error: null }) },
    from: () => ({
      select: () => ({
        eq: () => ({
          order: () =>
            Promise.resolve({
              data: [{ id: 't1', turbine_name: 'WTG-01', status: 'Aprobado', inspection_date: '2026-03-01' }],
              error: null,
            }),
        }),
      }),
    }),
  },
}));
vi.mock('@/contexts/PermissionsContext', () => ({ usePermissions: () => ({ loading: false, effectiveRoleKey: 'supervisor', isClient: false }) }));
vi.mock('@/utils/projectFiltering', () => ({
  fetchFilteredProjects: () =>
    Promise.resolve([{ id: 'p1', name: 'Parque Prueba', client: 'Cliente', wind_farm: 'PE', project_type: 'DRONE' }]),
}));
vi.mock('@/services/libreTranslationService', () => ({ warmUpTranslationService: mocks.warmUp }));
vi.mock('@/components/ui/use-toast', () => ({ toast: vi.fn() }));
vi.mock('react-helmet', () => ({ Helmet: () => null }));

let changeLang;
const LangProbe = () => {
  changeLang = useLanguage().changeLanguage;
  return null;
};

const renderPortal = async (lang) => {
  localStorage.setItem('language', lang);
  await i18n.changeLanguage(lang);
  render(
    <LanguageProvider>
      <LangProbe />
      <ReportsPortalPage />
    </LanguageProvider>,
  );
  fireEvent.click(await screen.findByText('Parque Prueba'));
  return screen.findByRole('button', { name: /descargar reporte|download report/i });
};

const iframeLang = () => new URL(document.querySelector('iframe').src).searchParams.get('lang');

describe('Portal de Reportes: idioma de descarga', () => {
  beforeEach(() => {
    mocks.warmUp.mockClear();
    window.matchMedia = () => ({
      matches: false,
      addEventListener() {},
      removeEventListener() {},
      addListener() {},
      removeListener() {},
    });
  });

  it('descarga en inglés cuando el idioma activo es inglés y calienta el Space', async () => {
    const btn = await renderPortal('en');
    fireEvent.click(btn);
    expect(iframeLang()).toBe('en');
    expect(mocks.warmUp).toHaveBeenCalled();
    expect(screen.getByText(/Generating report in English/i)).toBeTruthy();
  });

  it('descarga en español y no calienta el Space', async () => {
    const btn = await renderPortal('es');
    fireEvent.click(btn);
    expect(iframeLang()).toBe('es');
    expect(mocks.warmUp).not.toHaveBeenCalled();
  });

  it('al cambiar el idioma, la siguiente descarga usa el nuevo idioma', async () => {
    await renderPortal('es');
    await act(async () => changeLang('en'));
    fireEvent.click(await screen.findByRole('button', { name: /descargar reporte|download report/i }));
    expect(iframeLang()).toBe('en');
    expect(i18n.language.startsWith('en')).toBe(true);
  });
});
