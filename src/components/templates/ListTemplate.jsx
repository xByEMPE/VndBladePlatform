import React from 'react';
import PageHeader from '@/components/layout/PageHeader';
import { cn } from '@/lib/utils';

/**
 * Plantilla de lista: encabezado con acción primaria · banner · barra de filtros · contenido (grupos/tabla/paginación).
 * @param {{ header: React.ComponentProps<typeof PageHeader>, banner?: React.ReactNode, filters?: React.ReactNode, className?: string, children?: React.ReactNode }} props
 */
const ListTemplate = ({ header, banner, filters, className, children }) => (
  <div className={cn('flex flex-col gap-5 p-4 sm:p-6 lg:p-8', className)}>
    <PageHeader {...header} />
    {banner}
    {filters}
    {children}
  </div>
);

export default ListTemplate;
