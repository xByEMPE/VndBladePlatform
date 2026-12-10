import React from 'react';
import { cn } from '@/lib/utils';

/**
 * Esqueleto de carga con la forma del contenido final (no un spinner de página completa).
 * Es decorativo: los lectores de pantalla lo ignoran (el estado lo anuncia quien lo usa).
 * @param {{ lines?: number, className?: string }} props
 */
const Skeleton = ({ lines = 1, className }) => (
  <div aria-hidden="true" className={cn('space-y-3', className)}>
    {Array.from({ length: lines }, (_, i) => (
      <div
        key={i}
        data-skeleton-line
        className={cn('h-4 animate-pulse rounded-md bg-surface-card', i === lines - 1 && lines > 1 ? 'w-2/3' : 'w-full')}
      />
    ))}
  </div>
);

export default Skeleton;
