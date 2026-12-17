import React from 'react';
import { Check } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { BTN_PRIMARY, BTN_SECONDARY, FOCUS_RING } from '@/lib/classes';
import { cn } from '@/lib/utils';

/**
 * Plantilla de asistente: pasos numerados · contenido · resumen lateral · autoguardado · Atrás/Siguiente.
 * @param {{
 *   steps: {id:string,label:string}[], current: string, onStep?: (id:string)=>void,
 *   onBack: () => void, onNext: () => void, nextLabel?: string, nextDisabled?: boolean,
 *   summary?: React.ReactNode, autosave?: React.ReactNode, className?: string, children?: React.ReactNode
 * }} props
 */
const WizardTemplate = ({ steps, current, onStep, onBack, onNext, nextLabel, nextDisabled = false, summary, autosave, className, children }) => {
  useTranslation();
  const index = Math.max(0, steps.findIndex((s) => s.id === current));
  return (
    <div className={cn('flex flex-col gap-6 p-4 sm:p-6 lg:p-8', className)}>
      <ol className="flex flex-wrap gap-2" aria-label={tx('Pasos')}>
        {steps.map((step, i) => {
          const done = i < index;
          const isCurrent = i === index;
          return (
            <li key={step.id}>
              <button
                type="button"
                onClick={() => onStep?.(step.id)}
                aria-current={isCurrent ? 'step' : undefined}
                className={cn(
                  'flex items-center gap-2 rounded-lg border px-3 py-2 text-sm',
                  isCurrent ? 'border-brand/50 text-ink' : 'border-line-subtle text-ink-muted hover:text-ink',
                  FOCUS_RING,
                )}
              >
                <span
                  aria-hidden="true"
                  className={cn(
                    'inline-flex h-5 w-5 items-center justify-center rounded-full text-[11px] font-bold',
                    done ? 'bg-status-done/15 text-status-done' : isCurrent ? 'bg-brand text-surface-base' : 'bg-surface-card text-ink-muted',
                  )}
                >
                  {done ? <Check size={12} /> : i + 1}
                </span>
                {step.label}
              </button>
            </li>
          );
        })}
      </ol>
      <div className="grid gap-6 lg:grid-cols-[minmax(0,1fr)_320px]">
        <div className="flex min-w-0 flex-col gap-5">
          {autosave ? <div aria-live="polite" className="text-xs text-ink-muted">{autosave}</div> : null}
          {children}
          <div className="flex items-center justify-between gap-3 border-t border-line-subtle pt-4">
            <button type="button" onClick={onBack} disabled={index === 0} className={BTN_SECONDARY}>
              {tx('Atrás')}
            </button>
            <button type="button" onClick={onNext} disabled={nextDisabled} className={BTN_PRIMARY}>
              {nextLabel ?? tx('Siguiente')}
            </button>
          </div>
        </div>
        {summary ? <aside className="min-w-0">{summary}</aside> : null}
      </div>
    </div>
  );
};

export default WizardTemplate;
