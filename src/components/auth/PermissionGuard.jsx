import React from 'react';
import { usePermissions } from '@/contexts/PermissionsContext';
import Skeleton from '@/components/feedback/Skeleton';
import ForbiddenPage from './ForbiddenPage';

/**
 * Protege una pantalla por permiso `modulo:accion` (o lista: basta uno). Mientras se resuelve el rol muestra un
 * esqueleto; sin permiso, la página 403.
 * @param {{ permission: string|string[], children: React.ReactNode }} props
 */
const PermissionGuard = ({ permission, children }) => {
  const { loading, can } = usePermissions();
  if (loading) return <Skeleton lines={4} className="p-8" />;
  if (!can(permission)) return <ForbiddenPage />;
  return children;
};

export default PermissionGuard;
