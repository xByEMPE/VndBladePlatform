import React from 'react';
import { Check } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { cn } from '@/lib/utils';
import { PROGRESS_STEPS, USER_STATUS_LABEL, progressIndex } from '@/pages/ti/ticketView';

/**
 * Progreso de un ticket para quien lo reportó: Recibido → En revisión → Resuelto. «Esperando tu respuesta» es una pausa en el
 * segundo paso (se resalta) y «Cerrado» ocupa el último. El paso actual lleva aria-current y el estado siempre va con texto.
 * @param {{ status: string }} props
 */
const SupportProgress = ({ status }) => {
  useTranslation(); // re-renderiza al cambiar de idioma
  const current = progressIndex(status);
  const waiting = status === 'esperando_usuario';
  const done = status === 'resuelto' || status === 'cerrado';
  const labelOf = (step, i) => {
    if (i === 1 && waiting) return USER_STATUS_LABEL.esperando_usuario;
    if (i === 2 && status === 'cerrado') return USER_STATUS_LABEL.cerrado;
    return USER_STATUS_LABEL[step];
  };

  return (
    <ol aria-label={tx('Progreso del ticket')} className="flex w-full items-center gap-2">
      {PROGRESS_STEPS.map((step, i) => {
        const reached = i < current || (i === current && done);
        const active = i === current && !done;
        return (
          <li key={step} aria-current={i === current ? 'step' : undefined} className="flex flex-1 flex-col gap-2">
            <span
              aria-hidden="true"
              className={cn(
                'h-1.5 rounded-full',
                reached ? 'bg-status-done' : active ? (waiting ? 'bg-status-alert' : 'bg-info') : 'bg-line-subtle',
              )}
            />
            <span
              className={cn(
                'flex items-center gap-1.5 text-xs',
                reached ? 'font-semibold text-status-done' : active ? (waiting ? 'font-semibold text-status-alert' : 'font-semibold text-info') : 'text-ink-muted',
              )}
            >
              {reached ? <Check size={12} aria-hidden="true" /> : null}
              {tx(labelOf(step, i))}
            </span>
          </li>
        );
      })}
    </ol>
  );
};

export default SupportProgress;
