import React from 'react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import PageHeader from '@/components/layout/PageHeader';
import { cn } from '@/lib/utils';

/**
 * Plantilla de panel: encabezado · «Requiere tu atención» (primero, si hay) · seguimiento (children).
 * @param {{ header: React.ComponentProps<typeof PageHeader>, attention?: React.ReactNode, className?: string, children?: React.ReactNode }} props
 */
const DashboardTemplate = ({ header, attention, className, children }) => {
  useTranslation();
  return (
    <div className={cn('flex flex-col gap-6 p-4 sm:p-6 lg:p-8', className)}>
      <PageHeader {...header} />
      {attention ? (
        <section aria-labelledby="attention-title" className="flex flex-col gap-3">
          <h2 id="attention-title" className="text-sm font-semibold uppercase tracking-wider text-brand">
            {tx('Requiere tu atención')}
          </h2>
          {attention}
        </section>
      ) : null}
      {children}
    </div>
  );
};

export default DashboardTemplate;
