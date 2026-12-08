// src/components/RegistryGuard.jsx
import React, { useEffect } from 'react';
import { Navigate } from 'react-router-dom';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { toast } from '@/components/ui/use-toast';
import { useRolePermissions } from '@/hooks/useRolePermissions';
import { findAdminRegistry, getLandingRegistry } from '@/config/adminRegistries';
import LoadingSpinner from './LoadingSpinner';

/**
 * Protege un registro del Centro Administrativo. La decisión sale de la base (my_registry_access), la misma regla
 * que aplica la RLS: esto solo evita mostrar pantallas a las que la base ya no dejaría leer nada.
 *
 * - Mientras no se conoce el rol o la lista de registros: spinner (nunca redirige a ciegas).
 * - Registro permitido: muestra la vista.
 * - Registro prohibido o inexistente: aviso discreto y redirección al primer registro permitido
 *   (o a «/» si no tiene ninguno).
 */
const RegistryGuard = ({ registryId, children }) => {
  useTranslation();
  const { loading, registriesLoading, registries } = useRolePermissions();

  const ready = !loading && !registriesLoading;
  const allowed = ready && !!findAdminRegistry(registryId) && registries.includes(registryId);
  const denied = ready && !allowed;

  useEffect(() => {
    if (denied) {
      toast({ title: tx('No tienes acceso a ese módulo') });
    }
  }, [denied]);

  if (!ready) {
    return (
      <div className="flex min-h-[50vh] items-center justify-center">
        <LoadingSpinner size="lg" text={tx('Verificando permisos...')} />
      </div>
    );
  }

  if (denied) {
    const landing = getLandingRegistry(registries);
    return <Navigate to={landing ? `/centro-admin/${landing.id}` : '/'} replace />;
  }

  return children;
};

export default RegistryGuard;
