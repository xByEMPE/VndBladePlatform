import React from 'react';
import { Construction } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import BentoCard from '@/components/ui/BentoCard';
import { cn } from '@/lib/utils';

/**
 * Aviso para las secciones que aún no tienen pantalla o datos: «Esta sección se está desarrollando».
 * `title` y `description` ya llegan traducidos (describen qué mostrará la sección).
 * @param {{ title?: string, description?: string, compact?: boolean, className?: string }} props
 */
const InDevelopment = ({ title, description, compact = false, className }) => {
  useTranslation();
  return (
    <BentoCard flat role="status" className={cn('flex items-start gap-3', compact ? 'p-4' : 'p-6', className)}>
      <span className="mt-0.5 inline-flex shrink-0 text-brand" aria-hidden="true">
        <Construction size={compact ? 18 : 22} />
      </span>
      <div className="min-w-0">
        {title ? <p className="text-sm font-semibold text-ink">{title}</p> : null}
        <p className={cn('text-sm text-ink-muted', title && 'mt-0.5')}>{tx('Esta sección se está desarrollando.')}</p>
        {description ? <p className="mt-1 text-sm text-ink-muted">{description}</p> : null}
      </div>
    </BentoCard>
  );
};

export default InDevelopment;
