import React, { useCallback, useEffect, useMemo, useState } from 'react';
import { motion } from 'framer-motion';
import { ArrowLeft, Layers, Plus, Save, X } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import EmptyState from '@/components/ui/EmptyState';
import LoadingSpinner from '@/components/LoadingSpinner';
import { BTN_INFO } from '@/lib/classes';
import { BTN_PRIMARY, BTN_SECONDARY, FADE, FOCUS, OVERLINE } from '@/components/projects/formKit';
import { useRegistryRows } from '@/hooks/useRegistryRows';
import { useRegistryMutations } from '@/hooks/useRegistryMutations';
import RegistryCards from './RegistryCards';
import RegistryForm, { formValues } from './RegistryForm';

/**
 * Hoja modal con los hijos de un registro (p. ej. los modelos de un fabricante): lista de mini-tarjetas, alta y
 * edición en la misma hoja (la lista y el formulario se alternan; no hay modales anidados).
 * @param {{
 *   parent: Record<string, unknown>, parentTitle: string,
 *   spec: import('@/config/adminRegistries').RegistryChildren,
 *   onClose: () => void, onChanged: () => void
 * }} props `onChanged` avisa al padre para refrescar sus contadores
 */
const RegistryChildrenSheet = ({ parent, parentTitle, spec, onClose, onChanged }) => {
  useTranslation(); // re-renderiza al cambiar de idioma
  const { form, columns, card } = spec;
  const scope = useMemo(() => ({ column: spec.linkColumn, value: parent.id }), [spec.linkColumn, parent.id]);
  const { rows, loading, error, reload } = useRegistryRows(spec.source, scope);
  const reloadAll = useCallback(() => {
    reload();
    onChanged();
  }, [reload, onChanged]);
  const extra = useMemo(() => ({ [spec.linkColumn]: parent.id }), [spec.linkColumn, parent.id]);
  const { create, update } = useRegistryMutations({ form, source: spec.source }, reloadAll, extra);

  const [mode, setMode] = useState({ kind: 'list' }); // list | new | { kind: 'edit', row }
  const [values, setValues] = useState({});
  const [saving, setSaving] = useState(false);

  // Escape: del formulario vuelve a la lista; desde la lista cierra la hoja
  useEffect(() => {
    const onKeyDown = (e) => {
      if (e.key !== 'Escape') return;
      if (mode.kind === 'list') onClose();
      else setMode({ kind: 'list' });
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [mode.kind, onClose]);

  const openNew = () => {
    setValues(formValues(form));
    setMode({ kind: 'new' });
  };
  const openEdit = (row) => {
    setValues(formValues(form, row));
    setMode({ kind: 'edit', row });
  };
  const submit = async (e) => {
    e.preventDefault();
    setSaving(true);
    const ok = mode.kind === 'edit' ? await update(mode.row.id, values) : await create(values);
    setSaving(false);
    if (ok) setMode({ kind: 'list' });
  };

  const inForm = mode.kind !== 'list';
  const heading = inForm ? tx(mode.kind === 'edit' ? form.texts.edit : form.texts.new) : tx(spec.title, { name: parentTitle });

  return (
    <motion.div
      initial={{ opacity: 0 }}
      animate={{ opacity: 1 }}
      exit={{ opacity: 0 }}
      transition={FADE}
      className="fixed inset-0 z-50 flex items-stretch justify-center bg-surface-base/70 sm:items-center sm:p-4"
      onClick={onClose}
    >
      <motion.div
        role="dialog"
        aria-modal="true"
        aria-labelledby="registry-children-title"
        initial={{ opacity: 0, y: 12 }}
        animate={{ opacity: 1, y: 0 }}
        exit={{ opacity: 0, y: 12 }}
        transition={FADE}
        className="flex h-full w-full flex-col overflow-hidden bg-surface-panel sm:h-auto sm:max-h-[92vh] sm:max-w-4xl sm:rounded-md sm:border sm:border-line-subtle"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex shrink-0 items-start justify-between gap-4 border-b border-line-subtle px-4 py-4 sm:px-6">
          <div className="flex min-w-0 items-start gap-3">
            <span aria-hidden="true" className="flex h-10 w-10 shrink-0 items-center justify-center rounded-md border border-brand/30 bg-brand/10 text-brand">
              {inForm ? <Plus size={18} /> : <Layers size={18} />}
            </span>
            <div className="min-w-0">
              <p className={OVERLINE}>{inForm ? parentTitle : tx('Registros relacionados')}</p>
              <h2 id="registry-children-title" className="truncate text-lg font-semibold text-ink sm:text-xl">{heading}</h2>
              {inForm && mode.kind === 'new' && <p className="mt-0.5 text-xs text-ink-muted">{tx(form.texts.newHint)}</p>}
            </div>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label={tx('Cerrar')}
            className={`flex h-10 w-10 shrink-0 items-center justify-center rounded-md border border-line-subtle text-ink-muted transition-colors hover:border-line-medium hover:text-ink ${FOCUS}`}
          >
            <X size={18} aria-hidden="true" />
          </button>
        </div>

        {inForm ? (
          <>
            <form id="registry-children-form" onSubmit={submit} className="flex-1 space-y-4 overflow-y-auto p-4 sm:p-6">
              <RegistryForm idPrefix="child" form={form} columns={columns} values={values} onChange={(k, v) => setValues((p) => ({ ...p, [k]: v }))} />
            </form>
            <div className="flex shrink-0 flex-col-reverse gap-3 border-t border-line-subtle bg-surface-panel px-4 py-3 sm:flex-row sm:justify-end sm:px-6">
              <button type="button" onClick={() => setMode({ kind: 'list' })} className={BTN_SECONDARY}>
                <ArrowLeft size={15} aria-hidden="true" />
                {tx('Volver a la lista')}
              </button>
              <button type="submit" form="registry-children-form" disabled={saving} className={`${BTN_PRIMARY} sm:min-w-[180px]`}>
                <Save size={16} aria-hidden="true" />
                {saving ? tx('Guardando...') : tx(mode.kind === 'edit' ? 'Guardar cambios' : form.texts.save)}
              </button>
            </div>
          </>
        ) : (
          <>
            <div className="flex-1 overflow-y-auto p-4 sm:p-6">
              {error ? (
                <div role="alert" className="flex flex-col items-center gap-3 px-4 py-10 text-center">
                  <p className="text-sm text-error-text">{tx('No se pudieron cargar los registros')}</p>
                  <button type="button" onClick={reload} className={BTN_INFO}>
                    {tx('Reintentar')}
                  </button>
                </div>
              ) : loading ? (
                <div className="flex items-center justify-center py-10">
                  <LoadingSpinner size="md" text={tx('Cargando registros...')} />
                </div>
              ) : rows.length === 0 ? (
                <EmptyState>{tx(spec.empty)}</EmptyState>
              ) : (
                <RegistryCards card={card} columns={columns} rows={rows} onEdit={openEdit} gridClassName="sm:grid-cols-2" />
              )}
            </div>
            <div className="flex shrink-0 flex-col-reverse gap-3 border-t border-line-subtle bg-surface-panel px-4 py-3 sm:flex-row sm:justify-end sm:px-6">
              <button type="button" onClick={onClose} className={BTN_SECONDARY}>
                {tx('Cerrar')}
              </button>
              <button type="button" onClick={openNew} className={`${BTN_PRIMARY} sm:min-w-[180px]`}>
                <Plus size={16} aria-hidden="true" />
                {tx(form.texts.new)}
              </button>
            </div>
          </>
        )}
      </motion.div>
    </motion.div>
  );
};

export default RegistryChildrenSheet;
