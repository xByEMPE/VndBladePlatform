import React, { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import {
  Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle,
} from '@/components/ui/dialog';
import { BTN_DANGER, BTN_SECONDARY, FOCUS_RING } from '@/lib/classes';
import { cn } from '@/lib/utils';

const MIN_REASON = 5;

/**
 * Diálogo para rechazar con motivo obligatorio (mínimo 5 caracteres). `Esc` cierra; el foco queda atrapado.
 * @param {{ open: boolean, onOpenChange: (open: boolean) => void, onConfirm: (reason: string) => void, title?: string }} props
 */
const RejectReasonDialog = ({ open, onOpenChange, onConfirm, title }) => {
  useTranslation();
  const [reason, setReason] = useState('');
  const [error, setError] = useState('');

  const close = (next) => {
    if (!next) {
      setReason('');
      setError('');
    }
    onOpenChange(next);
  };

  const confirm = () => {
    const text = reason.trim();
    if (text.length < MIN_REASON) {
      setError(tx('Escribe el motivo del rechazo (mínimo 5 caracteres).'));
      return;
    }
    onConfirm(text);
    close(false);
  };

  return (
    <Dialog open={open} onOpenChange={close}>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>{title ?? tx('Rechazar con motivo')}</DialogTitle>
          <DialogDescription>{tx('El motivo queda visible para quien lo revisa después.')}</DialogDescription>
        </DialogHeader>
        <label htmlFor="reject-reason" className="sr-only">
          {tx('Motivo del rechazo')}
        </label>
        <textarea
          id="reject-reason"
          rows={4}
          value={reason}
          onChange={(e) => {
            setReason(e.target.value);
            if (error) setError('');
          }}
          aria-invalid={error ? 'true' : undefined}
          className={cn('w-full rounded-md border border-line-subtle bg-surface-card px-3 py-2 text-sm text-ink', FOCUS_RING)}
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
          <button type="button" onClick={confirm} className={BTN_DANGER}>
            {tx('Rechazar')}
          </button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
};

export default RejectReasonDialog;
