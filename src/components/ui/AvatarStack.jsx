import React from 'react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { cn } from '@/lib/utils';

// Iniciales de las dos primeras palabras del nombre; sin nombre, «?».
const initialsOf = (name) => {
  const words = String(name ?? '').trim().split(/\s+/).filter(Boolean);
  if (words.length === 0) return '?';
  return words.slice(0, 2).map((w) => w[0].toUpperCase()).join('');
};

/**
 * Pila de avatares con iniciales (técnicos asignados). Muestra hasta `max` y «+N» con el resto; el grupo
 * anuncia el total completo. Sin personas: «Sin asignar».
 * @param {{ people: {id: string|number, name: string}[], max?: number, className?: string }} props
 */
const AvatarStack = ({ people = [], max = 4, className }) => {
  useTranslation();
  if (people.length === 0) return <span className="text-sm text-ink-muted">{tx('Sin asignar')}</span>;
  const shown = people.slice(0, max);
  const extra = people.length - shown.length;
  return (
    <div role="group" aria-label={tx('{{n}} técnicos asignados', { n: people.length })} className={cn('flex items-center', className)}>
      {shown.map((p, i) => (
        <span
          key={p.id}
          title={p.name}
          className={cn(
            'inline-flex h-7 w-7 items-center justify-center rounded-full border-2 border-surface-panel bg-surface-card text-[11px] font-bold text-ink',
            i > 0 && '-ml-2',
          )}
        >
          {initialsOf(p.name)}
        </span>
      ))}
      {extra > 0 ? (
        <span className="-ml-2 inline-flex h-7 min-w-7 items-center justify-center rounded-full border-2 border-surface-panel bg-line-subtle px-1 text-[11px] font-bold text-ink-muted">
          +{extra}
        </span>
      ) : null}
    </div>
  );
};

export default AvatarStack;
