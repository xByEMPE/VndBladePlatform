import React from 'react';
import { ChevronRight } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { cn } from '@/lib/utils';

/**
 * Plantilla de árbol navegable: árbol (izquierda) · migas de la ruta · contenido del nodo.
 * `breadcrumbs` es la lista de nombres; el último es la ubicación actual.
 * @param {{ tree: React.ReactNode, breadcrumbs?: string[], className?: string, children?: React.ReactNode }} props
 */
const TreeBrowserTemplate = ({ tree, breadcrumbs = [], className, children }) => {
  useTranslation();
  return (
    <div className={cn('grid gap-5 lg:grid-cols-[minmax(0,280px)_minmax(0,1fr)]', className)}>
      <div className="min-w-0">{tree}</div>
      <div className="flex min-w-0 flex-col gap-4">
        {breadcrumbs.length > 0 ? (
          <nav aria-label={tx('Ruta')}>
            <ol className="flex flex-wrap items-center gap-1 text-sm text-ink-muted">
              {breadcrumbs.map((crumb, i) => {
                const last = i === breadcrumbs.length - 1;
                return (
                  <li key={`${crumb}-${i}`} className="flex items-center gap-1">
                    {i > 0 ? <ChevronRight size={14} aria-hidden="true" /> : null}
                    <span aria-current={last ? 'page' : undefined} className={last ? 'font-semibold text-ink' : undefined}>
                      {crumb}
                    </span>
                  </li>
                );
              })}
            </ol>
          </nav>
        ) : null}
        {children}
      </div>
    </div>
  );
};

export default TreeBrowserTemplate;
