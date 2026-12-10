import React from 'react';
import { Eye } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { usePermissions } from '@/contexts/PermissionsContext';
import { ROLE_LABELS } from '@/lib/permissions/catalog';
import { FOCUS_RING } from '@/lib/classes';
import { cn } from '@/lib/utils';

/** Franja fija «Viendo como: <rol> · Salir» (solo con «Ver como rol» activo). Vive en AppShell, no en el header. */
const ViewAsBar = () => {
  useTranslation();
  const { previewRoleKey, stopPreview } = usePermissions();
  if (!previewRoleKey) return null;
  return (
    <div
      role="status"
      className="sticky top-16 z-30 flex flex-wrap items-center gap-3 border-b border-brand/30 bg-surface-panel px-4 py-2 text-sm text-ink"
    >
      <span className="inline-flex items-center gap-2">
        <Eye size={16} aria-hidden="true" className="text-brand" />
        {tx('Viendo como:')} <strong className="font-semibold text-brand">{tx(ROLE_LABELS[previewRoleKey])}</strong>
      </span>
      <button
        type="button"
        onClick={stopPreview}
        className={cn('rounded-md border border-line-subtle px-2.5 py-1 text-xs font-semibold text-ink hover:border-line-medium', FOCUS_RING)}
      >
        {tx('Salir')}
      </button>
    </div>
  );
};

export default ViewAsBar;
