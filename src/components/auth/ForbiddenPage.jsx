import React from 'react';
import { ShieldAlert } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { usePermissions } from '@/contexts/PermissionsContext';
import { ROLE_LABELS } from '@/lib/permissions/catalog';
import RoleChip from '@/components/ui/RoleChip';
import ReportProblemButton from '@/components/ReportProblemButton';

/** Página 403: dice con qué rol (real o de «Ver como») se intentó entrar y ofrece Reportar problema. */
const ForbiddenPage = () => {
  useTranslation();
  const { effectiveRoleKey, legacyRole } = usePermissions();
  return (
    <div className="mx-auto flex max-w-lg flex-col items-center gap-4 px-6 py-20 text-center">
      <span className="text-error-text" aria-hidden="true">
        <ShieldAlert size={36} />
      </span>
      <h1 className="text-2xl font-semibold text-ink">{tx('No tienes permiso para ver esta sección')}</h1>
      <p className="text-sm text-ink-muted">
        {tx('Tu rol actual no incluye acceso a esta pantalla. Si crees que es un error, repórtalo.')}
      </p>
      {effectiveRoleKey ? (
        <p className="flex items-center gap-2 text-sm text-ink-muted">
          {tx('Rol actual:')}
          <RoleChip role={legacyRole ?? ''} label={tx(ROLE_LABELS[effectiveRoleKey])} />
        </p>
      ) : null}
      <ReportProblemButton />
    </div>
  );
};

export default ForbiddenPage;
