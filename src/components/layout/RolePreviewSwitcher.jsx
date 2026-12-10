import React from 'react';
import { Eye } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { usePermissions } from '@/contexts/PermissionsContext';
import { ROLE_KEYS, ROLE_LABELS } from '@/lib/permissions/catalog';
import { FOCUS_RING } from '@/lib/classes';
import { cn } from '@/lib/utils';

/**
 * «Ver como rol» (solo ti_lead / ti_dev): cambia lo que se muestra en la interfaz para revisar cada rol.
 * No cambia la RLS ni lo que el usuario real puede hacer en la base.
 */
const RolePreviewSwitcher = () => {
  useTranslation();
  const { canPreview, previewRoleKey, startPreview, stopPreview } = usePermissions();
  if (!canPreview) return null;
  return (
    <div className="px-1 pb-1">
      <label htmlFor="view-as-role" className="mb-1 flex items-center gap-1.5 px-2 text-[11px] font-bold uppercase tracking-wider text-ink-muted">
        <Eye size={12} aria-hidden="true" />
        {tx('Ver como rol')}
      </label>
      <select
        id="view-as-role"
        value={previewRoleKey ?? ''}
        onChange={(e) => (e.target.value ? startPreview(e.target.value) : stopPreview())}
        className={cn(
          'h-9 w-full cursor-pointer rounded-lg border border-line-subtle bg-surface-card px-2 text-sm text-ink',
          FOCUS_RING,
        )}
      >
        <option value="">{tx('Mi rol real')}</option>
        {ROLE_KEYS.map((key) => (
          <option key={key} value={key}>
            {tx(ROLE_LABELS[key])}
          </option>
        ))}
      </select>
    </div>
  );
};

export default RolePreviewSwitcher;
