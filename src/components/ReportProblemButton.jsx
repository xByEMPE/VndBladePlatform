import React, { useEffect, useState } from 'react';
import { useLocation } from 'react-router-dom';
import { LifeBuoy } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { usePermissions } from '@/contexts/PermissionsContext';
import { flushProblemReports, queueProblemReport } from '@/lib/problemReports';
import { toast } from '@/components/ui/use-toast';
import {
  Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle,
} from '@/components/ui/dialog';
import { BTN_PRIMARY, BTN_SECONDARY, FOCUS_RING } from '@/lib/classes';
import { cn } from '@/lib/utils';

const MIN_CHARS = 3;

// El cliente de datos se carga solo al enviar: el menú y la página 403 no lo arrastran al importarse.
const createTicket = async (report) => (await import('@/data/repositories/ticketsRepository')).getTicketsRepository().createTicket(report);

/**
 * Botón «Reportar problema»: abre un diálogo y crea un ticket para TI con la ruta y el rol actuales. Si no se puede
 * enviar (sin red), el reporte se guarda en este equipo y se reenvía al volver la conexión. Solo lo ve quien tiene
 * `tickets:report` (todo el personal; no el cliente). `variant="menu"` es la fila del pie del menú lateral.
 * @param {{ variant?: 'button'|'menu', className?: string }} props
 */
const ReportProblemButton = ({ variant = 'button', className }) => {
  useTranslation();
  const { pathname } = useLocation();
  const { effectiveRoleKey, can } = usePermissions();
  const allowed = can('tickets:report');
  const [open, setOpen] = useState(false);
  const [message, setMessage] = useState('');
  const [error, setError] = useState('');
  const [sending, setSending] = useState(false);

  // Reenvía los reportes que quedaron guardados: al montar (si hay conexión) y cada vez que vuelve la red.
  useEffect(() => {
    if (!allowed) return undefined;
    const flush = () => flushProblemReports(createTicket).catch(() => {});
    if (typeof navigator === 'undefined' || navigator.onLine !== false) flush();
    window.addEventListener('online', flush);
    return () => window.removeEventListener('online', flush);
  }, [allowed]);

  if (!allowed) return null;

  const close = (next) => {
    setOpen(next);
    if (!next) {
      setMessage('');
      setError('');
    }
  };

  const submit = async () => {
    const text = message.trim();
    if (!text) {
      setError(tx('Describe el problema antes de enviar.'));
      return;
    }
    if (text.length < MIN_CHARS) {
      setError(tx('Escribe al menos 3 caracteres.'));
      return;
    }
    setSending(true);
    const report = { message: text, route: pathname, role: effectiveRoleKey };
    try {
      await createTicket(report);
      toast({ title: tx('Reporte enviado'), description: tx('El equipo de TI lo revisará.') });
    } catch {
      const saved = queueProblemReport({ ...report, createdAt: new Date().toISOString() });
      toast({
        title: saved ? tx('Guardado en este equipo') : tx('No se pudo guardar el reporte'),
        description: saved ? tx('Se enviará al equipo de TI cuando haya conexión.') : undefined,
        variant: saved ? undefined : 'destructive',
      });
    } finally {
      setSending(false);
      close(false);
    }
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
            <button type="button" onClick={submit} disabled={sending} className={BTN_PRIMARY}>
              {tx('Enviar')}
            </button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </>
  );
};

export default ReportProblemButton;
