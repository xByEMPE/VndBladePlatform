import React, { useState } from 'react';
import { useLocation } from 'react-router-dom';
import { LifeBuoy } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { usePermissions } from '@/contexts/PermissionsContext';
import { toast } from '@/components/ui/use-toast';
import {
  Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle,
} from '@/components/ui/dialog';
import { BTN_PRIMARY, BTN_SECONDARY, FOCUS_RING } from '@/lib/classes';
import { cn } from '@/lib/utils';

const STORAGE_KEY = 'vnd-problem-reports';

// Guarda el reporte en este equipo (cola local) hasta que exista la tabla de tickets. Nunca lanza.
const queueReport = (report) => {
  try {
    const current = JSON.parse(localStorage.getItem(STORAGE_KEY) || '[]');
    const list = Array.isArray(current) ? current : [];
    localStorage.setItem(STORAGE_KEY, JSON.stringify([...list, report]));
    return true;
  } catch {
    return false;
  }
};

/**
 * Botón «Reportar problema»: abre un diálogo y captura la ruta y el rol actuales.
 * `variant="menu"` es la versión de fila para el pie del menú lateral.
 * @param {{ variant?: 'button'|'menu', className?: string }} props
 */
const ReportProblemButton = ({ variant = 'button', className }) => {
  useTranslation();
  const { pathname } = useLocation();
  const { effectiveRoleKey } = usePermissions();
  const [open, setOpen] = useState(false);
  const [message, setMessage] = useState('');
  const [error, setError] = useState('');

  const close = (next) => {
    setOpen(next);
    if (!next) {
      setMessage('');
      setError('');
    }
  };

  const submit = () => {
    const text = message.trim();
    if (!text) {
      setError(tx('Describe el problema antes de enviar.'));
      return;
    }
    const saved = queueReport({ route: pathname, role: effectiveRoleKey, message: text, createdAt: new Date().toISOString() });
    toast({
      title: saved ? tx('Guardado en este equipo') : tx('No se pudo guardar el reporte'),
      description: saved ? tx('Se enviará al equipo de TI cuando los tickets estén disponibles.') : undefined,
      variant: saved ? undefined : 'destructive',
    });
    close(false);
  };

  const trigger =
    variant === 'menu' ? (
      <button
        type="button"
        onClick={() => setOpen(true)}
        className={cn(
          'flex w-full cursor-pointer items-center gap-3 rounded-lg border border-transparent px-3 py-2 text-sm text-ink-muted transition-colors hover:border-line-medium hover:text-ink',
          FOCUS_RING,
          className,
        )}
      >
        <LifeBuoy size={16} aria-hidden="true" />
        {tx('Reportar problema')}
      </button>
    ) : (
      <button type="button" onClick={() => setOpen(true)} className={cn(BTN_SECONDARY, className)}>
        <LifeBuoy size={16} aria-hidden="true" />
        {tx('Reportar problema')}
      </button>
    );

  return (
    <>
      {trigger}
      <Dialog open={open} onOpenChange={close}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>{tx('Reportar problema')}</DialogTitle>
            <DialogDescription>
              {tx('Cuéntanos qué pasó. Guardamos la pantalla y tu rol para ayudarte más rápido.')}
            </DialogDescription>
          </DialogHeader>
          <label htmlFor="report-problem-text" className="sr-only">
            {tx('Descripción del problema')}
          </label>
          <textarea
            id="report-problem-text"
            value={message}
            onChange={(e) => {
              setMessage(e.target.value);
              if (error) setError('');
            }}
            rows={5}
            aria-invalid={error ? 'true' : undefined}
            className={cn(
              'w-full rounded-md border border-line-subtle bg-surface-card px-3 py-2 text-sm text-ink placeholder:text-ink-muted',
              FOCUS_RING,
            )}
          />
          {error ? (
            <p role="alert" className="text-sm text-error-text">
              {error}
            </p>
          ) : null}
          <DialogFooter>
            <button type="button" onClick={() => close(false)} className={BTN_SECONDARY}>
              {tx('Cancelar')}
            </button>
            <button type="button" onClick={submit} className={BTN_PRIMARY}>
              {tx('Enviar')}
            </button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </>
  );
};

export default ReportProblemButton;
