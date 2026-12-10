import React, { createContext, useCallback, useContext, useEffect, useMemo, useState } from 'react';
import { getCurrentUserRole, getCurrentSubRole, getCurrentRoleKey, onRoleChange } from '@/utils/userManagement';
import { ROLE_KEYS, roleKeyFor, permissionsFor, legacyRoleFor, can as canPerm } from '@/lib/permissions/catalog';

const PermissionsContext = createContext(null);

/**
 * Rol y permisos de la UI. El rol sale de la base (`staff_members.role_key`); si ahí no existe, se deriva de rol + sub-rol.
 * `effectiveRoleKey` es el rol con el que se muestra la app (hoy el mismo que `realRoleKey`).
 */
export const PermissionsProvider = ({ children, userId = null }) => {
  const [loading, setLoading] = useState(true);
  const [realRoleKey, setRealRoleKey] = useState(null);

  const load = useCallback(async () => {
    if (!userId) {
      // Sin sesión no hay rol que consultar
      setRealRoleKey(null);
      setLoading(false);
      return;
    }
    setLoading(true);
    try {
      // El rol fino sale de la base (staff_members.role_key); si ahí no existe o falla, se deriva de rol + sub-rol.
      let key = null;
      try {
        key = await getCurrentRoleKey();
      } catch {
        key = null;
      }
      if (!ROLE_KEYS.includes(key)) {
        const role = await getCurrentUserRole();
        const subRole = role === 'management' ? await getCurrentSubRole() : null;
        key = roleKeyFor(role, subRole);
      }
      setRealRoleKey(key);
    } catch {
      setRealRoleKey(null);
    } finally {
      setLoading(false);
    }
  }, [userId]);

  useEffect(() => {
    load();
    return onRoleChange(() => load());
  }, [load]);

  const permissions = useMemo(() => permissionsFor(realRoleKey), [realRoleKey]);

  const value = useMemo(
    () => ({
      loading,
      realRoleKey,
      effectiveRoleKey: realRoleKey,
      permissions,
      legacyRole: legacyRoleFor(realRoleKey),
      can: (permission) => canPerm(permissions, permission),
    }),
    [loading, realRoleKey, permissions],
  );

  return <PermissionsContext.Provider value={value}>{children}</PermissionsContext.Provider>;
};

export const usePermissions = () => {
  const ctx = useContext(PermissionsContext);
  if (!ctx) throw new Error('usePermissions debe usarse dentro de <PermissionsProvider>');
  return ctx;
};
