import React, { useEffect, useMemo, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { HardHat } from 'lucide-react';
import { tx } from '@/i18n/tx';
import { Field } from '@/components/projects/formKit';
import { INPUT } from '@/lib/classes';
import { getTechnicianRolesRepository, groupRoles, selectedRoleCodes } from '@/data/repositories/technicianRolesRepository';

/** Título de cada grupo del catálogo (los nombres de los roles vienen de la base). */
const GROUP_LABELS = Object.freeze({ verticales: 'Trabajos verticales', palas: 'Reparación de palas' });

/**
 * «Roles técnicos» de un colaborador (rh_06). Solo aplican al puesto Técnico de mantenimiento; con otro puesto (o sin
 * puesto) se muestra N/A y lo marcado se limpia (la base también los borra). Un grupo con varios roles (niveles de
 * verticales) es un selector de uno; un grupo de un solo rol (reparación de palas) es una casilla.
 * `value` = `{ [grupo]: código | '' }`.
 * @param {{ idPrefix: string, value?: Record<string, string>, onChange: (v: Record<string, string>) => void, positionId?: string }} props
 */
const TechnicianRolesField = ({ idPrefix, value, onChange, positionId }) => {
  useTranslation(); // re-renderiza al cambiar de idioma
  const [catalog, setCatalog] = useState([]);
  const [techPositions, setTechPositions] = useState(null); // null mientras carga
  const current = useMemo(() => (value && typeof value === 'object' ? value : {}), [value]);
  const isTech = Boolean(positionId) && Boolean(techPositions?.has(positionId));

  useEffect(() => {
    let cancelled = false;
    const repo = getTechnicianRolesRepository();
    Promise.all([repo.listCatalog(), repo.listTechnicianPositionIds()])
      .then(([roles, positions]) => {
        if (cancelled) return;
        setCatalog(roles);
        setTechPositions(positions);
      })
      .catch((error) => {
        console.error('Error cargando roles técnicos:', error);
        if (!cancelled) setTechPositions(new Set());
      });
    return () => {
      cancelled = true;
    };
  }, []);

  // Si el puesto deja de ser técnico, lo marcado ya no aplica
  useEffect(() => {
    if (techPositions && !isTech && selectedRoleCodes(current).length > 0) onChange({});
  }, [techPositions, isTech, current, onChange]);

  const groups = useMemo(() => groupRoles(catalog), [catalog]);
  const set = (group, code) => onChange({ ...current, [group]: code });

  return (
    <fieldset className="min-w-0 space-y-3 rounded-lg border border-line-subtle bg-surface-card/40 p-4 sm:col-span-2">
      <legend className="flex items-center gap-2 px-1 text-xs font-semibold uppercase tracking-wider text-ink-muted">
        <HardHat size={14} aria-hidden="true" />
        {tx('Roles técnicos')}
      </legend>
      {!isTech ? (
        <p className="text-sm text-ink-muted">{tx('N/A: solo aplica al puesto Técnico de mantenimiento.')}</p>
      ) : (
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          {groups.map(({ group, roles }) => {
            const id = `${idPrefix}-tech-${group}`;
            if (roles.length === 1) {
              const [role] = roles;
              return (
                <label key={group} htmlFor={id} className="flex cursor-pointer items-center gap-3 self-end py-2 text-sm text-ink">
                  <input
                    id={id}
                    type="checkbox"
                    checked={current[group] === role.code}
                    onChange={(e) => set(group, e.target.checked ? role.code : '')}
                    className="h-4 w-4 accent-brand"
                  />
                  {role.name}
                </label>
              );
            }
            return (
              <Field key={group} id={id} label={tx(GROUP_LABELS[group] ?? group)}>
                <select id={id} value={current[group] ?? ''} onChange={(e) => set(group, e.target.value)} className={INPUT}>
                  <option value="">{tx('Ninguno')}</option>
                  {roles.map((r) => (
                    <option key={r.code} value={r.code}>
                      {r.name}
                    </option>
                  ))}
                </select>
              </Field>
            );
          })}
        </div>
      )}
    </fieldset>
  );
};

export default TechnicianRolesField;
