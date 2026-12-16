import React, { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from 'react';
import { getCurrentUserRole, getCurrentSubRole, getCurrentRoleKey, getMyPermissions, onRoleChange } from '@/utils/userManagement';
import { ROLE_KEYS, roleKeyFor, permissionsFor, legacyRoleFor, can as canPerm } from '@/lib/permissions/catalog';

const ROLE_RETRIES = 4;
const ROLE_RETRY_MS = 500;

/**
 * Rol fino de quien está conectado. `known` es false solo cuando todavía no se conoce el usuario (sin sesión lista):
 * un management sin sub-rol, por ejemplo, sí es «conocido» (y no tiene rol efectivo).
 */
const resolveRoleKey = async () => {
  let key = null;
  try {
    key = await getCurrentRoleKey();
  } catch {
    key = null;
  }
  if (ROLE_KEYS.includes(key)) return { key, known: true };
  const role = await getCurrentUserRole();
  if (role == null) return { key: null, known: false };
  const subRole = role === 'management' ? await getCurrentSubRole() : null;
  // «client» también es lo que devuelve getCurrentUserRole cuando aún no encuentra a la persona (sesión recién iniciada):
  // no se da por definitivo hasta reintentar; un cliente real solo espera unos segundos más.
  // (getCurrentSubRole también devuelve null cuando la consulta falla: un management sin sub-rol se reintenta igual)
  const derived = roleKeyFor(role, subRole);
  return { key: derived, known: role !== 'client' && derived !== null };
};

/**
 * Permisos de quien está conectado. Salen de la base (my_permissions(), §1.4 paso 2): la misma lista que usa la RLS.
 * Si esa base aún no tiene la función, se usa el respaldo de catalog.js para su rol. Cualquier otro error deja la cuenta
 * sin permisos (falla cerrado, RN-CTA-11).
 */
const resolvePermissions = async (roleKey) => {
  try {
    const fromDb = await getMyPermissions();
    return fromDb === null ? permissionsFor(roleKey) : fromDb;
  } catch {
    return [];
  }
};

const PermissionsContext = createContext(null);

/**
 * Rol y permisos de la UI. El rol sale de la base (`get_current_role_key`, que lee `user_roles`); si no llega, se deriva
 * de rol + sub-rol. Los permisos también salen de la base (`my_permissions`), con catalog.js solo como respaldo.
 * `effectiveRoleKey` es el rol con el que se muestra la app (hoy el mismo que `realRoleKey`).
 */
export const PermissionsProvider = ({ children, userId = null }) => {
  const [loading, setLoading] = useState(true);
  const [realRoleKey, setRealRoleKey] = useState(null);
  const [permissions, setPermissions] = useState([]);

  // Cada carga lleva un número: si otra empieza mientras una reintenta, la vieja ya no pisa el resultado de la nueva
  const loadSeq = useRef(0);

  const load = useCallback(async () => {
    const seq = ++loadSeq.current;    const isCurrent = () => seq === loadSeq.current;
    if (!userId) {
      // Sin sesión no hay rol ni permisos que consultar
      setRealRoleKey(null);
      setPermissions([]);
      setLoading(false);
      return;
    }
    setLoading(true);
    try {
      // Justo después de iniciar sesión la consulta puede llegar antes de que la sesión esté lista: el rol viene vacío y el
      // menú se quedaba solo con «Mi panel». Si no se conoce el rol, se reintenta unas veces antes de darlo por vacío.
      let key = null;
      for (let i = 0; i < ROLE_RETRIES; i += 1) {
        const result = await resolveRoleKey();        if (!isCurrent()) return;
        key = result.key;
        if (result.known || i === ROLE_RETRIES - 1) break;
        await new Promise((resolve) => setTimeout(resolve, ROLE_RETRY_MS));
        if (!isCurrent()) return;
      }
      // Con el rol ya conocido (la sesión está lista), los permisos se piden una vez
      const perms = await resolvePermissions(key);
      if (!isCurrent()) return;
      setRealRoleKey(key);
      setPermissions(perms);
    } catch {
      if (isCurrent()) {
        setRealRoleKey(null);
        setPermissions([]);
      }
    } finally {
      if (isCurrent()) setLoading(false);
    }
  }, [userId]);

  useEffect(() => {
    load();
    return onRoleChange(() => load());
  }, [load]);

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

/** Igual que usePermissions, pero devuelve null fuera del proveedor (componentes que también se usan sin él). */
export const useOptionalPermissions = () => useContext(PermissionsContext);

export const usePermissions = () => {
  const ctx = useContext(PermissionsContext);
  if (!ctx) throw new Error('usePermissions debe usarse dentro de <PermissionsProvider>');
  return ctx;
};
