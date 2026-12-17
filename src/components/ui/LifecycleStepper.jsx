import React from 'react';
import { Check } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import StatusPill from '@/components/ui/StatusPill';
import { cn } from '@/lib/utils';

export const LIFECYCLE_STEPS = Object.freeze(['planeacion', 'aprobado', 'documental', 'movilizacion', 'ejecucion', 'concluido']);

const LABELS = Object.freeze({
  planeacion: 'Planeación',
  aprobado: 'Aprobado comercial',
  documental: 'Carga documental',
  movilizacion: 'Movilización ≤15 días',
  ejecucion: 'En ejecución',
  concluido: 'Concluido',
});

const ASIDE = Object.freeze({
  pausado: { label: 'Pausado', status: 'pending' },
  rechazado: { label: 'Rechazado', status: 'cancelled' },
  cancelado: { label: 'Cancelado', status: 'cancelled' },
});

/**
 * Ciclo de vida del proyecto: Planeación → Aprobado comercial → Carga documental → Movilización ≤15 días →
 * En ejecución → Concluido. Cada paso dice su estado con texto (Completado / Actual / Pendiente), no solo color.
 * Pausado, Rechazado y Cancelado van como estado lateral y no alteran el paso actual. Un `current` fuera de la
 * lista (p. ej. proyecto legado) deja todos los pasos pendientes.
 * @param {{ current?: string, dates?: Record<string,string>, aside?: 'pausado'|'rechazado'|'cancelado', className?: string }} props
 */
const LifecycleStepper = ({ current, dates = {}, aside, className }) => {
  useTranslation();
  const currentIndex = LIFECYCLE_STEPS.indexOf(current);
  const side = ASIDE[aside];
  return (
    <nav aria-label={tx('Ciclo de vida')} className={cn('flex flex-wrap items-start gap-4', className)}>
      <ol className="grid min-w-0 flex-1 grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-6">
        {LIFECYCLE_STEPS.map((id, i) => {
          const state = currentIndex < 0 ? 'todo' : i < currentIndex || (id === 'concluido' && i === currentIndex) ? 'done' : i === currentIndex ? 'current' : 'todo';
          const stateText = state === 'done' ? 'Completado' : state === 'current' ? 'Actual' : 'Pendiente';
          return (
            <li key={id} aria-current={state === 'current' ? 'step' : undefined} className="min-w-0">
              <div
                aria-hidden="true"
                className={cn('mb-2 h-1 rounded-full', state === 'done' ? 'bg-status-done' : state === 'current' ? 'bg-info' : 'bg-line-subtle')}
              />
              <p
                className={cn(
                  'flex items-center gap-1.5 text-sm',
                  state === 'done' ? 'text-status-done' : state === 'current' ? 'font-semibold text-info' : 'text-ink-muted',
                )}
              >
                <span aria-hidden="true" className="inline-flex w-4 justify-center">
                  {state === 'done' ? <Check size={14} /> : state === 'current' ? '●' : '○'}
                </span>
                <span className="min-w-0 truncate">{tx(LABELS[id])}</span>
              </p>
              <p className="pl-[1.375rem] text-xs text-ink-muted">
                {dates[id] ? <>{dates[id]} · </> : null}
                {tx(stateText)}
              </p>
            </li>
          );
        })}
      </ol>
      {side ? <StatusPill status={side.status} label={tx(side.label)} /> : null}
    </nav>
  );
};

export default LifecycleStepper;
