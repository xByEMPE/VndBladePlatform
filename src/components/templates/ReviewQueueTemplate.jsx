import React from 'react';
import { cn } from '@/lib/utils';

/**
 * Plantilla de cola de revisión: lista priorizada (izquierda) · vista previa y barra de acciones (derecha).
 * Sin selección (`preview` nulo) muestra `empty`.
 * @param {{ queue: React.ReactNode, preview?: React.ReactNode, actions?: React.ReactNode, empty?: React.ReactNode, className?: string }} props
 */
const ReviewQueueTemplate = ({ queue, preview, actions, empty, className }) => (
  <div className={cn('grid gap-5 lg:grid-cols-[minmax(0,360px)_minmax(0,1fr)]', className)}>
    <div className="min-w-0">{queue}</div>
    <div className="flex min-w-0 flex-col gap-4">
      {preview ? (
        <>
          {preview}
          {actions}
        </>
      ) : (
        <p className="rounded-lg border border-dashed border-line-subtle p-6 text-center text-sm text-ink-muted">{empty}</p>
      )}
    </div>
  </div>
);

export default ReviewQueueTemplate;
