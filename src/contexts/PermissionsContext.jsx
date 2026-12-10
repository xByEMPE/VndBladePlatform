import React, { createContext, useCallback, useContext, useEffect, useMemo, useState } from 'react';
import { getCurrentUserRole, getCurrentSubRole, onRoleChange } from '@/utils/userManagement';
import { ROLE_KEYS, roleKeyFor, permissionsFor, legacyRoleFor, can as canPerm } from '@/lib/permissions/catalog';

const STORAGE_KEY = 'vnd-view-as';
const PREVIEW_ROLES = ['ti_lead', 'ti_dev'];

const readPreview = () => {
  try {
    const stored = sessionStorage.getItem(STORAGE_KEY);
    return ROLE_KEYS.includes(stored) ? stored : null;
  } catch {
    return null;
  }
};
const writePreview = (roleKey) => {
  try {
    if (roleKey) sessionStorage.setItem(STORAGE_KEY, roleKey);
    else sessionStorage.removeItem(STORAGE_KEY);
  } catch {
    /* sin storage: la vista previa vive solo en memoria */
  }
};

const PermissionsContext = createContext(null);

/**
 * Rol efectivo y permisos de la UI. El rol real sale del usuario (rol + sub-rol); «Ver como rol» solo existe
 * para ti_lead/ti_dev, cambia únicamente lo que se MUESTRA y nunca la RLS del usuario real.
 */
export const PermissionsProvider = ({ children, userId = null }) => {
  const [loading, setLoading] = useState(true);
  const [realRoleKey, setRealRoleKey] = useState(null);
  const [rawPreview, setRawPreview] = useState(readPreview);

  const load = useCallback(async () => {
    if (!userId) {
      // Sin sesión no hay rol que consultar
      setRealRoleKey(null);
      setLoading(false);
      return;
    }
    setLoading(true);
    try {
      const role = await getCurrentUserRole();
      const subRole = role === 'management' ? await getCurrentSubRole() : null;
      setRealRoleKey(roleKeyFor(role, subRole));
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

  const canPreview = PREVIEW_ROLES.includes(realRoleKey);
  const previewRoleKey = canPreview && rawPreview ? rawPreview : null;
  const effectiveRoleKey = previewRoleKey ?? realRoleKey;
  const permissions = useMemo(() => permissionsFor(effectiveRoleKey), [effectiveRoleKey]);

  const startPreview = useCallback(
    (roleKey) => {
      if (!canPreview || !ROLE_KEYS.includes(roleKey)) return;
      setRawPreview(roleKey);
      writePreview(roleKey);
    },
    [canPreview],
  );
  const stopPreview = useCallback(() => {
    setRawPreview(null);
    writePreview(null);
  }, []);

  const value = useMemo(
    () => ({
      loading,
      realRoleKey,
      effectiveRoleKey,
      permissions,
      legacyRole: legacyRoleFor(effectiveRoleKey),
      can: (permission) => canPerm(permissions, permission),
      canPreview,
      previewRoleKey,
      startPreview,
      stopPreview,
    }),
    [loading, realRoleKey, effectiveRoleKey, permissions, canPreview, previewRoleKey, startPreview, stopPreview],
  );

  return <PermissionsContext.Provider value={value}>{children}</PermissionsContext.Provider>;
};

export const usePermissions = () => {
  const ctx = useContext(PermissionsContext);
  if (!ctx) throw new Error('usePermissions debe usarse dentro de <PermissionsProvider>');
  return ctx;
};
