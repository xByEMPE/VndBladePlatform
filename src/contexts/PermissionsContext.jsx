import React, { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from 'react';
import { getCurrentRoleKey, getMyPermissions, getMyRegistryAccess, onRoleChange } from '@/utils/userManagement';
import { ROLE_KEYS, can as canPerm } from '@/lib/permissions/catalog';

const ROLE_RETRIES = 4;
const ROLE_RETRY_MS = 500;

/**
 * Rol fino de quien está conectado (`get_current_role_key`, que lee `user_roles`). null si la consulta falla, no hay
 * fila o la clave no es una de ROLE_KEYS: quien lo pide reintenta (justo después de iniciar sesión la sesión puede no
 * estar lista todavía).
 */
const resolveRoleKey = async () => {
  try {
    const key = await getCurrentRoleKey();
    return ROLE_KEYS.includes(key) ? key : null;
  } catch {
    return null;
  }
};

/**
 * Permisos de quien está conectado. Salen solo de la base (my_permissions(), §1.4 paso 2): la misma lista que usa la
 * RLS. Si la base no tiene la función (null) o la consulta falla, la cuenta queda sin permisos (falla cerrado, RN-CTA-11).
 */
const resolvePermissions = async () => {
  try {
    const fromDb = await getMyPermissions();
    return Array.isArray(fromDb) ? fromDb : [];
  } catch {
    return [];
  }
};

/**
 * Registros del Centro Administrativo que la base deja ver (my_registry_access). El cliente no tiene ninguno: no se le
 * consulta. getMyRegistryAccess ya falla cerrado (ante un error, []).
 */
const resolveRegistries = async (roleKey) => (roleKey === 'client' ? [] : getMyRegistryAccess());

const PermissionsContext = createContext(null);

/**
 * Rol, permisos y registros de la UI. Todo sale de la base: el rol de `get_current_role_key` (tabla `user_roles`), los
 * permisos de `my_permissions` y los registros del Centro Administrativo de `my_registry_access`.
 * `effectiveRoleKey` es el rol con el que se muestra la app (hoy el mismo que `realRoleKey`); `isClient` = cuenta de
 * cliente.
 */
export const PermissionsProvider = ({ children, userId = null }) => {
  const [loading, setLoading] = useState(true);
  const [realRoleKey, setRealRoleKey] = useState(null);
  const [permissions, setPermissions] = useState([]);
  // `registriesLoading` evita que el menú parpadee o que el guard redirija antes de saber la respuesta.
  const [registries, setRegistries] = useState([]);
  const [registriesLoading, setRegistriesLoading] = useState(true);

  // Cada carga lleva un número: si otra empieza mientras una reintenta, la vieja ya no pisa el resultado de la nueva
  const loadSeq = useRef(0);

  const load = useCallback(async () => {
    const seq = ++loadSeq.current;
    const isCurrent = () => seq === loadSeq.current;
    if (!userId) {
      // Sin sesión no hay rol, permisos ni registros que consultar
      setRealRoleKey(null);
      setPermissions([]);
      setRegistries([]);
      setRegistriesLoading(false);
      setLoading(false);
      return;
    }
    setLoading(true);
    setRegistriesLoading(true);
    try {
      // Justo después de iniciar sesión la consulta puede llegar antes de que la sesión esté lista: el rol viene vacío y el
      // menú se quedaba solo con «Mi panel». Si no se conoce el rol, se reintenta unas veces antes de darlo por vacío.
      let key = null;
      for (let i = 0; i < ROLE_RETRIES; i += 1) {
        key = await resolveRoleKey();
        if (!isCurrent()) return;
        if (key || i === ROLE_RETRIES - 1) break;
        await new Promise((resolve) => setTimeout(resolve, ROLE_RETRY_MS));
        if (!isCurrent()) return;
      }
      // Con el rol ya conocido (la sesión está lista), los permisos y los registros se piden una vez
      const [perms, regs] = await Promise.all([resolvePermissions(), resolveRegistries(key)]);
      if (!isCurrent()) return;
      setRealRoleKey(key);
      setPermissions(perms);
      setRegistries(Array.isArray(regs) ? regs : []);
    } catch {
      if (isCurrent()) {
        setRealRoleKey(null);
        setPermissions([]);
        setRegistries([]);
      }
    } finally {
      if (isCurrent()) {
        setRegistriesLoading(false);
        setLoading(false);
      }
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
      isClient: realRoleKey === 'client',
      permissions,
      registries,
      registriesLoading,
      can: (permission) => canPerm(permissions, permission),
    }),
    [loading, realRoleKey, permissions, registries, registriesLoading],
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
