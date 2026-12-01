import React from 'react';
import { useParams } from 'react-router-dom';
import { Construction } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import AdminRegistryTemplate from '@/components/admin/AdminRegistryTemplate';
import { findAdminRegistry } from '@/config/adminRegistries';
import EmptyState from '@/components/ui/EmptyState';
import BentoCard from '@/components/ui/BentoCard';
import WindFarmsPage from '@/pages/WindFarmsPage';
import { useRegistryRows } from '@/hooks/useRegistryRows';
import { useRegistryMutations } from '@/hooks/useRegistryMutations';

/**
 * Vista de un registro administrativo. Los registros con `source` (fabricantes, materiales, servicios) leen sus filas
 * de la base y permiten alta y edición; «Reg. P.E» muestra la gestión de parques eólicos; el resto sigue en estado vacío.
 */
const AdminRegistryPage = () => {
  useTranslation(); // re-renderiza al cambiar de idioma (tx lee el idioma activo)
  const { registryId } = useParams();
  const registry = findAdminRegistry(registryId);

  if (registry?.id === 'pe') {
    return <WindFarmsPage />;
  }

  if (!registry) {
    return (
      <div className="p-4 sm:p-8">
        <BentoCard flat>
          <EmptyState>{tx('Registro no encontrado')}</EmptyState>
        </BentoCard>
      </div>
    );
  }

  if (registry.source) {
    return <DataRegistry registry={registry} />;
  }

  return (
    <>
      <div className="mx-auto max-w-7xl px-4 pt-4 sm:px-8 sm:pt-8">
        <BentoCard flat role="status" className="flex items-center gap-3 border-status-alert/40 p-4">
          <Construction size={20} className="shrink-0 text-status-alert" aria-hidden="true" />
          <p className="text-sm text-ink">
            {tx('Esta sección está en desarrollo por el equipo. Pronto podrás gestionar sus registros aquí.')}
          </p>
        </BentoCard>
      </div>
      <AdminRegistryTemplate
        title={registry.label}
        icon={registry.icon}
        columns={registry.columns}
        rows={[]}
      />
    </>
  );
};

/** Registro con fuente de datos: tarjetas con alta y edición (RLS decide quién puede escribir). */
const DataRegistry = ({ registry }) => {
  const { rows, loading, error, reload } = useRegistryRows(registry.source);
  const { create, update } = useRegistryMutations(registry, reload);
  return (
    <AdminRegistryTemplate
      title={registry.label}
      description={registry.description}
      icon={registry.icon}
      columns={registry.columns}
      card={registry.card}
      rows={rows}
      loading={loading}
      error={error}
      onRetry={reload}
      form={registry.form}
      onCreate={create}
      onUpdate={update}
      childSpec={registry.children}
      onChildrenChanged={reload}
    />
  );
};

export default AdminRegistryPage;
