import React, { useEffect, useMemo, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { KeyRound } from 'lucide-react';
import { tx } from '@/i18n/tx';
import { usePermissions } from '@/contexts/PermissionsContext';
import { ROLE_KEYS, ROLE_LABELS } from '@/lib/permissions/catalog';
import { Field } from '@/components/projects/formKit';
import { INPUT } from '@/lib/classes';

/** Roles que se pueden dar al crear un acceso: todos menos cliente y DEV master; «DEV» solo lo da el DEV master. */
export const grantableRoles = (isMaster) => ROLE_KEYS.filter((k) => k !== 'client' && k !== 'ti_lead' && (k !== 'ti_dev' || isMaster));

/**
 * «Crear acceso al sistema» en el alta de un colaborador (solo Recursos Humanos, DEV master y DEV). Marca la casilla y elige el rol; por
 * defecto sale el que le toca por su puesto (tabla puesto → rol). La contraseña temporal se genera al guardar.
 * `value` = { enabled, roleKey, touched } (se guarda dentro de los valores del formulario como `__access`).
 */
const AccessOptions = ({ value, onChange, positionId, email }) => {
  useTranslation(); // re-renderiza al cambiar de idioma
  const { realRoleKey } = usePermissions();
  const [map, setMap] = useState({});
  const access = value ?? { enabled: false, roleKey: '', touched: false };
  const allowed = ['ti_lead', 'ti_dev', 'hr_admin'].includes(realRoleKey); // RH y TI dan de alta

  useEffect(() => {
    if (!allowed) return undefined;
    let cancelled = false;
    import('@/data/repositories/collaboratorRolesRepository')
      .then((m) => m.getCollaboratorRolesRepository().listPositionRoleMap())
      .then((m) => !cancelled && setMap(m))
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [allowed]);

  const options = useMemo(() => grantableRoles(realRoleKey === 'ti_lead'), [realRoleKey]);
  const suggested = positionId ? map[positionId] ?? '' : '';

  // Mientras la persona no elija a mano, el rol sigue al puesto
  useEffect(() => {
    if (access.enabled && !access.touched && access.roleKey !== suggested) onChange({ ...access, roleKey: suggested });
  }, [access, suggested, onChange]);

  if (!allowed) return null;
  const noEmail = !String(email ?? '').trim();

  return (
    <fieldset className="space-y-3 rounded-lg border border-line-subtle bg-surface-card/40 p-4">
      <legend className="flex items-center gap-2 px-1 text-xs font-semibold uppercase tracking-wider text-ink-muted">
        <KeyRound size={14} aria-hidden="true" />
        {tx('Acceso al sistema')}
      </legend>
      <label className="flex cursor-pointer items-start gap-3 text-sm text-ink">
        <input
          type="checkbox"
          checked={access.enabled}
          onChange={(e) => onChange({ ...access, enabled: e.target.checked })}
          className="mt-1 h-4 w-4 accent-brand"
        />
        <span>
          {tx('Crear acceso al sistema')}
          <span className="block text-xs text-ink-muted">
            {tx('Se crea con una contraseña temporal que se muestra una sola vez; la persona puede cambiarla cuando quiera.')}
          </span>
        </span>
      </label>
      {access.enabled ? (
        <>
          <Field id="access-role" label={tx('Rol en la plataforma')} required>
            <select
              id="access-role"
              value={access.roleKey}
              onChange={(e) => onChange({ ...access, roleKey: e.target.value, touched: true })}
              className={INPUT}
            >
              <option value="">{tx('Elige un rol')}</option>
              {options.map((k) => (
                <option key={k} value={k}>
                  {tx(ROLE_LABELS[k] ?? k)}
                </option>
              ))}
            </select>
          </Field>
          {noEmail ? (
            <p role="status" className="text-xs text-status-alert">
              {tx('Captura el correo de trabajo: es el que usará para iniciar sesión.')}
            </p>
          ) : null}
        </>
      ) : null}
    </fieldset>
  );
};

export default AccessOptions;
