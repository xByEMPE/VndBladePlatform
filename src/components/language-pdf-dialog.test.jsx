import React from 'react';
import { describe, it, expect, vi } from 'vitest';
import { render, screen, act, fireEvent } from '@testing-library/react';
import i18n from '@/i18n/i18n';
import { LanguageProvider, useLanguage } from '@/contexts/LanguageContext';
import LanguagePdfDialog from './LanguagePdfDialog';

let changeLang;
const Probe = () => {
  changeLang = useLanguage().changeLanguage;
  return null;
};

describe('LanguagePdfDialog', () => {
  it('al abrirse parte del idioma activo aunque haya cambiado después del montaje', async () => {
    localStorage.setItem('language', 'es');
    await i18n.changeLanguage('es');
    const onConfirm = vi.fn();
    const ui = (isOpen) => (
      <LanguageProvider>
        <Probe />
        <LanguagePdfDialog isOpen={isOpen} onClose={() => {}} onConfirm={onConfirm} isGenerating={false} />
      </LanguageProvider>
    );
    const { rerender } = render(ui(false));

    await act(async () => changeLang('en'));
    rerender(ui(true));

    fireEvent.click(await screen.findByRole('button', { name: /export(ar)? pdf/i }));
    expect(onConfirm).toHaveBeenCalledWith('en');
  });
});
