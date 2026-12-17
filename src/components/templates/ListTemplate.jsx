import React from 'react';
import { MotionConfig } from 'framer-motion';
import PageHeader from '@/components/layout/PageHeader';
import Reveal from '@/components/ui/Reveal';
import { cn } from '@/lib/utils';

/**
 * Plantilla de lista: encabezado con acción primaria · banner · barra de filtros · contenido (grupos/tabla/paginación).
 * Centrada (max-w-7xl) y con la misma entrada suave que Progreso General.
 * @param {{ header: React.ComponentProps<typeof PageHeader>, banner?: React.ReactNode, filters?: React.ReactNode, className?: string, children?: React.ReactNode }} props
 */
const ListTemplate = ({ header, banner, filters, className, children }) => (
  <MotionConfig reducedMotion="user">
    <div className={cn('mx-auto flex w-full max-w-7xl flex-col gap-5 p-4 sm:p-8', className)}>
      <Reveal>
        <PageHeader {...header} />
      </Reveal>
      {banner}
      {filters ? <Reveal delay={0.05}>{filters}</Reveal> : null}
      <Reveal delay={0.1} className="flex flex-col gap-5">
        {children}
      </Reveal>
    </div>
  </MotionConfig>
);

export default ListTemplate;
