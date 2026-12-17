import React from 'react';
import { Link } from 'react-router-dom';
import { AlertTriangle } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import BentoCard from '@/components/ui/BentoCard';
import { BTN_INFO } from '@/lib/classes';
import { cn } from '@/lib/utils';

const ACTION = `${BTN_INFO} h-9 shrink-0 px-3 text-xs sm:h-9`;

/**
 * Cola de atención: lo que requiere acción, con prioridad, antigüedad y acción directa. Los textos de los
 * elementos (título, subtítulo, antigüedad, acción) llegan ya traducidos.
 * @param {{
 *   title: string, empty?: React.ReactNode, className?: string,
 *   items: Array<{ id: string, title: string, subtitle?: string, age?: string, priority?: 'high'|'normal',
 *                  action?: { label: string, to?: string, onClick?: () => void } }>
 * }} props
 */
const AttentionQueue = ({ title, items = [], empty, className }) => {
  useTranslation();
  return (
    <BentoCard flat className={cn('p-0', className)}>
      <h3 className="flex items-center gap-2 border-b border-line-subtle px-4 py-3 text-sm font-semibold text-ink">
        {title}
        <span className="rounded-full bg-brand/15 px-2 text-xs font-bold text-brand">{items.length}</span>
      </h3>
      {items.length === 0 ? (
        <div className="p-4 text-sm text-ink-muted">{empty}</div>
      ) : (
        <ul className="divide-y divide-line-subtle">
          {items.map((item) => (
            <li key={item.id} className="flex flex-wrap items-center gap-3 px-4 py-3">
              {item.priority === 'high' ? (
                <span className="inline-flex shrink-0 items-center text-error-text">
                  <AlertTriangle size={16} aria-hidden="true" />
                  <span className="sr-only">{tx('Prioridad alta')}</span>
                </span>
              ) : null}
              <div className="min-w-0 flex-1">
                <p className="truncate text-sm font-medium text-ink">{item.title}</p>
                {item.subtitle ? <p className="truncate text-xs text-ink-muted">{item.subtitle}</p> : null}
              </div>
              {item.age ? <span className="shrink-0 text-xs text-ink-muted">{item.age}</span> : null}
              {item.action?.to ? (
                <Link to={item.action.to} className={ACTION}>
                  {item.action.label}
                </Link>
              ) : item.action ? (
                <button type="button" onClick={item.action.onClick} className={ACTION}>
                  {item.action.label}
                </button>
              ) : null}
            </li>
          ))}
        </ul>
      )}
    </BentoCard>
  );
};

export default AttentionQueue;
