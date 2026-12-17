import React from 'react';
import { Check, X } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { BTN_DANGER, BTN_SUCCESS } from '@/lib/classes';
import { cn } from '@/lib/utils';

/**
 * Barra Aprobar / Rechazar. El rechazo normalmente abre RejectReasonDialog para pedir el motivo.
 * @param {{ onApprove: () => void, onReject: () => void, disabled?: boolean, approveLabel?: string, rejectLabel?: string, className?: string }} props
 */
const ApprovalBar = ({ onApprove, onReject, disabled = false, approveLabel, rejectLabel, className }) => {
  useTranslation();
  return (
    <div className={cn('flex flex-wrap items-center gap-2', className)}>
      <button type="button" onClick={onApprove} disabled={disabled} className={BTN_SUCCESS}>
        <Check size={16} aria-hidden="true" />
        {approveLabel ?? tx('Aprobar')}
      </button>
      <button type="button" onClick={onReject} disabled={disabled} className={BTN_DANGER}>
        <X size={16} aria-hidden="true" />
        {rejectLabel ?? tx('Rechazar')}
      </button>
    </div>
  );
};

export default ApprovalBar;
