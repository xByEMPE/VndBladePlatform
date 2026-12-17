import React from 'react';
import { usePermissions } from '@/contexts/PermissionsContext';
import Skeleton from '@/components/feedback/Skeleton';
import ForbiddenPage from './ForbiddenPage';

/**
 * Protege una pantalla con lo que decide la base: el permiso `modulo:accion` (o lista: basta uno) y, con `staff`, que la
 * cuenta sea de personal (no cliente). Sin `permission` ni `staff` basta con tener sesión (quien lo usa ya la exige).
 * Mientras se resuelve el rol muestra un esqueleto; sin acceso, la página 403.
 * @param {{ permission?: string|string[], staff?: boolean, children: React.ReactNode }} props
 */
const PermissionGuard = ({ permission, staff = false, children }) => {
  const { loading, can, isClient, realRoleKey } = usePermissions();
  if (loading) return <Skeleton lines={4} className="p-8" />;
  if (permission && !can(permission)) return <ForbiddenPage />;
  // «Personal» = rol conocido que no es cliente: una cuenta sin rol no pasa (falla cerrado, RN-CTA-11)
  if (staff && (!realRoleKey || isClient)) return <ForbiddenPage />;
  return children;
};

export default PermissionGuard;
