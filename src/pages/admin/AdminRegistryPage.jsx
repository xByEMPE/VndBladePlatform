import React, { useCallback, useEffect, useMemo, useState } from 'react';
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
import { useRelationOptions, useRowCount } from '@/hooks/useRegistryLookups';
import TempPasswordDialog from '@/components/admin/TempPasswordDialog';

/**
 * Vista de un registro administrativo. Los registros con `source` (fabricantes, materiales, servicios) leen sus filas
 * de la base y permiten alta y edición; los que tienen `sections` (Cliente) las muestran como pestañas, cada una con su
 * propia lista y búsqueda; «Reg. P.E» muestra la gestión de parques eólicos; el resto sigue en estado vacío.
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

  if (registry.sections) {
    return <SectionedRegistry registry={registry} />;
  }

  if (registry.source) {
    return <DataRegistry registry={registry} config={registry} />;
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

/**
 * Una lista con fuente de datos: tarjetas con alta y edición (RLS decide quién puede escribir).
 * `config` es el registro mismo o una de sus secciones (source, columns, card, form, children).
 */
const DataRegistry = ({ registry, config, tabs, onCount }) => {
  const { rows, loading, error, reload } = useRegistryRows(config.source);
  const [issued, setIssued] = useState(null); // acceso recién creado (contraseña temporal, se muestra una sola vez)
  const { create, update } = useRegistryMutations(config, reload, undefined, { onAccess: setIssued });
  const relations = useRelationOptions(config.form);
  // Filas de otra tabla que la tarjeta muestra como lista (p. ej. modelos de aerogenerador en la Pala); sin `related` no consulta
  const { rows: relatedRows } = useRegistryRows(config.related);

  // Avisa a la pestaña cuántas filas tiene (p. ej. «Contactos sin asignar» baja al asignarle un cliente a un contacto)
  useEffect(() => {
    if (!loading && !error) onCount?.(rows.length);
  }, [loading, error, rows.length, onCount]);

  return (
    <>
    <TempPasswordDialog access={issued} onClose={() => setIssued(null)} />
    <AdminRegistryTemplate
      title={registry.label}
      description={registry.description}
      icon={registry.icon}
      columns={config.columns}
      card={config.card}
      rows={rows}
      loading={loading}
      error={error}
      onRetry={reload}
      form={config.form}
      readOnly={config.readOnly}
      relatedRows={relatedRows}
      relations={relations}
      filters={config.filters}
      onCreate={create}
      onUpdate={update}
      childSpec={config.children}
      onChildrenChanged={reload}
      tabs={tabs}
    />
    </>
  );
};

/** Registro con varias listas: pestañas bajo el encabezado, cada sección con su propia búsqueda y datos. */
const SectionedRegistry = ({ registry }) => {
  const [activeId, setActiveId] = useState(registry.sections[0].id);
  const active = registry.sections.find((s) => s.id === activeId) ?? registry.sections[0];

  // Conteo de las pestañas con `badgeCount`: se consulta al entrar y lo corrige la lista cuando está abierta
  const counted = registry.sections.find((s) => s.badgeCount);
  const [count, setCount] = useRowCount(counted?.source, Boolean(counted));
  const onCount = useCallback((n) => active.badgeCount && setCount(n), [active.badgeCount, setCount]);

  const tabs = useMemo(
    () => ({
      items: registry.sections.map((s) => ({ id: s.id, label: s.label, count: s.badgeCount ? count : null })),
      active: active.id,
      onChange: setActiveId,
    }),
    [registry.sections, active.id, count],
  );

  // `key`: cada pestaña monta su propia lista (su búsqueda y sus datos empiezan limpios)
  return <DataRegistry key={active.id} registry={registry} config={active} tabs={tabs} onCount={onCount} />;
};

export default AdminRegistryPage;
