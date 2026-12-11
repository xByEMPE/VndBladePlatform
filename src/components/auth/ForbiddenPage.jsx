import React from 'react';
import { Link, useLocation } from 'react-router-dom';
import { ShieldAlert } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { usePermissions } from '@/contexts/PermissionsContext';
import { ROLE_LABELS } from '@/lib/permissions/catalog';
import { BTN_SECONDARY } from '@/lib/classes';
import RoleChip from '@/components/ui/RoleChip';
import { chipKindFor } from '@/lib/roleLabel';

/** Página 403: dice con qué rol se intentó entrar y, si el rol puede reportar, lleva al Portal de soporte con esta pantalla. */
const ForbiddenPage = () => {
  useTranslation();
  const { pathname } = useLocation();
  const { effectiveRoleKey, legacyRole, can } = usePermissions();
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
          <RoleChip role={chipKindFor(effectiveRoleKey, legacyRole)}label={tx(ROLE_LABELS[effectiveRoleKey])} />
        </p>
      ) : null}
      {can?.('tickets:report') ? (
        <Link to="/soporte/nuevo" state={{ from: pathname }} className={BTN_SECONDARY}>
          {tx('Reportar un problema')}
        </Link>
      ) : null}
    </div>
  );
};

export default ForbiddenPage;
