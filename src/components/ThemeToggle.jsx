import React from 'react';
import { Sun, Moon } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { cn } from '@/lib/utils';

/**
 * Botón de modo claro / oscuro del encabezado (solo presentación).
 * La lógica del tema se implementa por aparte: por ahora solo avisa con `onToggle`.
 * `mode` es el modo ACTUAL; el ícono muestra el modo al que se cambiaría.
 * @param {{ mode?: 'dark' | 'light', onToggle?: () => void, className?: string }} props
 */
const ThemeToggle = ({ mode = 'dark', onToggle, className }) => {
  useTranslation(); // re-renderiza al cambiar de idioma
  const toDark = mode === 'light';
  const label = toDark ? tx('Cambiar a modo oscuro') : tx('Cambiar a modo claro');
  const Icon = toDark ? Moon : Sun;
  return (
    <button
      type="button"
      onClick={onToggle}
      aria-label={label}
      title={label}
      className={cn(
        'inline-flex h-8 w-8 shrink-0 cursor-pointer items-center justify-center rounded-lg border border-line-subtle bg-surface-card/50 text-ink transition-colors duration-150',
        'hover:border-brand/40 hover:bg-brand/10 hover:text-brand focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand/60',
        className,
      )}
    >
      <Icon className="h-4 w-4" aria-hidden="true" />
    </button>
  );
};

export default ThemeToggle;
