import React, { useCallback, useEffect, useMemo, useState } from 'react';
import { AnimatePresence, motion, MotionConfig } from 'framer-motion';
import { ChevronDown, Pencil, Plus, RotateCcw, Save, X } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import PageHeader from '@/components/layout/PageHeader';
import BentoCard from '@/components/ui/BentoCard';
import EmptyState from '@/components/ui/EmptyState';
import Reveal from '@/components/ui/Reveal';
import SearchField from '@/components/ui/SearchField';
import LoadingSpinner from '@/components/LoadingSpinner';
import { BTN_PRIMARY, BTN_SECONDARY, FADE, FOCUS, INPUT, OVERLINE } from '@/components/projects/formKit';
import { BTN_INFO, FOCUS_RING } from '@/lib/classes';
import { cn } from '@/lib/utils';
import RegistryCards from './RegistryCards';
import RegistryChildrenSheet from './RegistryChildrenSheet';
import RegistryForm, { formValues } from './RegistryForm';
import AccessOptions from './AccessOptions';
import { cellText } from './registryFormat';
import { applyFilters, buildFilters } from './registryFilters';

const ACTIVE = 'Activo';
const PENDING = 'Pendiente';

/** Título de una fila (la columna que la tarjeta usa como título). */
const rowTitle = (card, row) => String(row?.[card?.title ?? 'name'] ?? '');

/**
 * Plantilla de registro administrativo, con la misma estructura que Parques Eólicos: encabezado de página, panel
 * «Nuevo …» (alta), tarjeta de «existentes» con contador y búsqueda, tarjetas con «Editar» y hoja de edición.
 * Sin `form` (registros aún sin tabla) no hay alta ni edición y el botón de alta queda deshabilitado.
 * @param {{
 *   title: string, description?: string, icon?: React.ElementType,
 *   columns: Array<import('@/config/adminRegistries').RegistryColumn>,
 *   card?: import('@/config/adminRegistries').RegistryCard,
 *   form?: import('@/config/adminRegistries').RegistryForm,
 *   rows: Array<Record<string, unknown>>, loading?: boolean, error?: Error | null, onRetry?: () => void,
 *   onCreate?: (values: Record<string, string>) => Promise<boolean>,
 *   onUpdate?: (id: string, values: Record<string, string>) => Promise<boolean>,
 *   childSpec?: import('@/config/adminRegistries').RegistryChildren, onChildrenChanged?: () => void,
 *   tabs?: { items: Array<{ id: string, label: string, count?: number | null }>, active: string, onChange: (id: string) => void },
 *   relations?: Record<string, Array<{ id: string, label: string }>>,
 *   filters?: Array<{ key: string }>
 * }} props
 * Con `filters` (claves de columna), la lista ofrece un selector por filtro (con «Todos» y, si hace falta, «Sin dato»).
 * Con `tabs`, el registro tiene varias listas (secciones) y se muestran como pestañas bajo el encabezado.
 * Con `childSpec`, cada tarjeta ofrece abrir sus hijos (hoja con mini-tarjetas); `onChildrenChanged` refresca los
 * contadores del padre tras guardar un hijo.
 */
const AdminRegistryTemplate = ({
  title, description, icon: Icon, columns, card, form, rows, loading = false, error = null, onRetry, onCreate, onUpdate,
  childSpec, onChildrenChanged, tabs, relations, filters, readOnly = false, relatedRows,
}) => {
  useTranslation(); // re-renderiza al cambiar de idioma (tx lee el idioma activo)
  const [query, setQuery] = useState('');
  const [createOpen, setCreateOpen] = useState(false);
  const [createValues, setCreateValues] = useState(() => (form ? formValues(form) : {}));
  const [editing, setEditing] = useState(null); // fila en edición
  const [editValues, setEditValues] = useState({});
  const [saving, setSaving] = useState(false);
  const [childOf, setChildOf] = useState(null); // fila padre cuya hoja de hijos está abierta

  // Filtros (listas largas: estado, técnico, empresa…): se combinan entre sí y con la búsqueda
  const [filterValues, setFilterValues] = useState({});
  const filterDefs = useMemo(() => buildFilters(rows, columns, filters), [rows, columns, filters]);
  // Sugerencias de los campos de texto con `suggest`: los valores distintos que ya existen (evita variantes por error de captura)
  const suggestions = useMemo(
    () =>
      Object.fromEntries(
        (form?.fields ?? [])
          .filter((f) => f.suggest)
          .map((f) => [f.key, [...new Set(rows.map((r) => r[f.key]).filter((v) => v !== null && v !== undefined && v !== ''))].sort((a, b) => String(a).localeCompare(String(b), 'es', { sensitivity: 'base' }))]),
      ),
    [form, rows],
  );
  const filtersActive = Object.values(filterValues).some((v) => v !== '');

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    const searchable = columns.filter((col) => col.searchable !== false); // los ids de relación no se buscan
    const byFilters = applyFilters(rows, filterValues);
    return !q ? byFilters : byFilters.filter((row) => searchable.some((col) => cellText(col, row[col.key]).toLowerCase().includes(q)));
  }, [rows, columns, query, filterValues]);

  const hasStatus = columns.some((c) => c.key === 'status');
  const activeCount = rows.filter((r) => r.status === ACTIVE).length;
  const pendingCount = rows.filter((r) => r.status === PENDING).length;
  const editable = Boolean(form && onUpdate);

  const closeEdit = useCallback(() => {
    setEditing(null);
    setEditValues({});
  }, []);

  // Escape cierra la hoja de edición
  useEffect(() => {
    if (!editing) return undefined;
    const onKeyDown = (e) => e.key === 'Escape' && closeEdit();
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [editing, closeEdit]);

  const openEdit = (row) => {
    setEditing(row);
    setEditValues(formValues(form, row));
  };

  const submitCreate = async (e) => {
    e.preventDefault();
    setSaving(true);
    const ok = await onCreate(createValues);
    setSaving(false);
    if (ok) {
      setCreateValues(formValues(form));
      setCreateOpen(false);
    }
  };

  const submitEdit = async (e) => {
    e.preventDefault();
    setSaving(true);
    const ok = await onUpdate(editing.id, editValues);
    setSaving(false);
    if (ok) closeEdit();
  };

  const counter = hasStatus ? (
    <>
      <span className="font-semibold text-info">{activeCount}</span> {tx('Activos')} ·{' '}
      <span className="font-semibold text-status-alert">{pendingCount}</span> {tx('Pendientes')}
    </>
  ) : (
    <>
      <span className="font-semibold text-info">{loading ? '…' : query.trim() || filtersActive ? `${filtered.length} / ${rows.length}` : rows.length}</span>{' '}
      {tx('Registros')}
    </>
  );

  return (
    <MotionConfig reducedMotion="user">
      <div className="min-h-[calc(100vh-4rem)] w-full bg-background p-4 text-ink sm:p-8">
        <div className="mx-auto max-w-7xl space-y-6">
          <Reveal>
            <PageHeader
              icon={Icon ? <Icon size={24} /> : undefined}
              overline={tx('Centro Administrativo')}
              title={tx(title)}
              description={description ? tx(description) : undefined}
              actions={
                !form && !readOnly ? (
                  <button
                    type="button"
                    disabled
                    className={cn(
                      'inline-flex items-center gap-2 rounded-md bg-info px-4 py-2 text-sm font-semibold text-surface-panel transition-opacity disabled:opacity-50',
                      FOCUS_RING,
                    )}
                  >
                    <Plus size={16} aria-hidden="true" />
                    {tx('+ Nuevo registro')}
                  </button>
                ) : undefined
              }
            />
          </Reveal>

          {tabs && (
            <div role="tablist" aria-label={tx('Secciones')} className="inline-flex flex-wrap rounded-md border border-line-subtle p-0.5">
              {tabs.items.map((t) => (
                <button
                  key={t.id}
                  type="button"
                  role="tab"
                  aria-selected={tabs.active === t.id}
                  onClick={() => tabs.onChange(t.id)}
                  className={cn(
                    'inline-flex items-center gap-2 rounded-sm px-4 py-2 text-sm font-medium transition-colors',
                    FOCUS,
                    tabs.active === t.id ? 'bg-brand/10 text-brand' : 'text-ink-muted hover:text-ink',
                  )}
                >
                  {tx(t.label)}
                  {typeof t.count === 'number' && <span className="text-xs tabular-nums opacity-80">{t.count}</span>}
                </button>
              ))}
            </div>
          )}

          {form && onCreate && (
            <BentoCard
              as={motion.section}
              flat
              initial={{ opacity: 0, y: 6 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ ...FADE, delay: 0.05 }}
              aria-labelledby="registry-create-title"
            >
              <button
                type="button"
                onClick={() => setCreateOpen((o) => !o)}
                aria-expanded={createOpen}
                aria-controls="registry-create-panel"
                className={`flex w-full items-center justify-between gap-3 px-4 py-4 text-left sm:px-5 ${FOCUS} focus-visible:ring-inset focus-visible:ring-offset-0`}
              >
                <span className="flex min-w-0 items-center gap-3">
                  <span aria-hidden="true" className="flex h-10 w-10 shrink-0 items-center justify-center rounded-md border border-brand/30 bg-brand/10 text-brand">
                    <Plus size={20} />
                  </span>
                  <span className="min-w-0">
                    <span id="registry-create-title" className="block text-base font-semibold text-ink">{tx(form.texts.new)}</span>
                    <span className="block text-xs text-ink-muted">{tx(form.texts.newHint)}</span>
                  </span>
                </span>
                <ChevronDown size={20} aria-hidden="true" className={cn('shrink-0 text-ink-muted transition-transform', createOpen && 'rotate-180')} />
              </button>

              {createOpen && (
                <form id="registry-create-panel" onSubmit={submitCreate} className="space-y-4 border-t border-line-subtle p-4 sm:p-5">
                  <RegistryForm idPrefix="create" form={form} columns={columns} values={createValues} relations={relations} suggestions={suggestions} onChange={(k, v) => setCreateValues((p) => ({ ...p, [k]: v }))} />
                  {form.access ? (
                    <AccessOptions
                      value={createValues.__access}
                      onChange={(a) => setCreateValues((p) => ({ ...p, __access: a }))}
                      positionId={createValues.job_position_id}
                      email={createValues.work_email}
                    />
                  ) : null}
                  <div className="flex flex-col-reverse gap-3 border-t border-line-subtle pt-4 sm:flex-row sm:justify-end">
                    <button type="button" onClick={() => setCreateValues(formValues(form))} className={BTN_SECONDARY}>
                      <RotateCcw size={15} aria-hidden="true" />
                      {tx('Limpiar formulario')}
                    </button>
                    <button type="submit" disabled={saving} className={`${BTN_PRIMARY} sm:min-w-[220px]`}>
                      <Save size={16} aria-hidden="true" />
                      {saving ? tx('Guardando...') : tx(form.texts.save)}
                    </button>
                  </div>
                </form>
              )}
            </BentoCard>
          )}

          <BentoCard
            as={motion.section}
            flat
            initial={{ opacity: 0, y: 6 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ ...FADE, delay: 0.1 }}
            aria-busy={loading}
            aria-labelledby="registry-existing-title"
          >
            <div className="space-y-3 border-b border-line-subtle px-4 py-4 sm:px-5">
              <div className="min-w-0">
                <h2 id="registry-existing-title" className={OVERLINE}>
                  {tx('Registros existentes')}
                </h2>
                <p className="mt-1 text-xs tabular-nums text-ink-muted">{counter}</p>
              </div>
              <SearchField value={query} onChange={setQuery} label={tx('Buscar')} placeholder={tx('Buscar...')} />
              {filterDefs.length > 0 && !loading && !error && (
                <div role="group" aria-label={tx('Filtros')} className="flex flex-wrap items-end gap-3">
                  {filterDefs.map((f) => (
                    <label key={f.key} className="block min-w-[10rem] flex-1 sm:max-w-[16rem]">
                      <span className={OVERLINE}>{f.label}</span>
                      <select
                        value={filterValues[f.key] ?? ''}
                        onChange={(e) => setFilterValues((p) => ({ ...p, [f.key]: e.target.value }))}
                        className={cn(INPUT, 'mt-1')}
                      >
                        <option value="">{tx('Todos')}</option>
                        {f.options.map((o) => (
                          <option key={o.value} value={o.value}>
                            {o.label}
                          </option>
                        ))}
                      </select>
                    </label>
                  ))}
                  {filtersActive && (
                    <button type="button" onClick={() => setFilterValues({})} className={BTN_SECONDARY}>
                      <X size={15} aria-hidden="true" />
                      {tx('Limpiar filtros')}
                    </button>
                  )}
                </div>
              )}
            </div>

            <div className="p-4 sm:p-5">
              {error ? (
                <div role="alert" className="flex flex-col items-center gap-3 px-4 py-12 text-center">
                  <p className="text-sm text-error-text">{tx('No se pudieron cargar los registros')}</p>
                  {onRetry && (
                    <button type="button" onClick={onRetry} className={BTN_INFO}>
                      {tx('Reintentar')}
                    </button>
                  )}
                </div>
              ) : loading ? (
                <div className="flex items-center justify-center py-12">
                  <LoadingSpinner size="md" text={tx('Cargando registros...')} />
                </div>
              ) : filtered.length === 0 ? (
                <EmptyState>{tx('No hay registros para mostrar')}</EmptyState>
              ) : (
                <RegistryCards
                  card={card}
                  columns={columns}
                  rows={filtered}
                  relatedRows={relatedRows}
                  onEdit={editable ? openEdit : undefined}
                  onOpenChildren={childSpec ? setChildOf : undefined}
                  childrenLabel={childSpec?.openLabel}
                />
              )}
            </div>
          </BentoCard>
        </div>
      </div>

      {/* Hoja de hijos (p. ej. modelos de un fabricante) */}
      <AnimatePresence>
        {childOf && childSpec && (
          <RegistryChildrenSheet
            key={childOf.id}
            parent={childOf}
            parentTitle={rowTitle(card, childOf)}
            spec={childSpec}
            onClose={() => setChildOf(null)}
            onChanged={onChildrenChanged ?? (() => {})}
          />
        )}
      </AnimatePresence>

      {/* Hoja de edición */}
      <AnimatePresence>
        {editing && editable && (
          <motion.div
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={FADE}
            className="fixed inset-0 z-50 flex items-stretch justify-center bg-surface-base/70 sm:items-center sm:p-4"
            onClick={closeEdit}
          >
            <motion.div
              role="dialog"
              aria-modal="true"
              aria-labelledby="registry-edit-title"
              initial={{ opacity: 0, y: 12 }}
              animate={{ opacity: 1, y: 0 }}
              exit={{ opacity: 0, y: 12 }}
              transition={FADE}
              className="flex h-full w-full flex-col overflow-hidden bg-surface-panel sm:h-auto sm:max-h-[92vh] sm:max-w-2xl sm:rounded-md sm:border sm:border-line-subtle"
              onClick={(e) => e.stopPropagation()}
            >
              <div className="flex shrink-0 items-start justify-between gap-4 border-b border-line-subtle px-4 py-4 sm:px-6">
                <div className="flex min-w-0 items-start gap-3">
                  <span aria-hidden="true" className="flex h-10 w-10 shrink-0 items-center justify-center rounded-md border border-brand/30 bg-brand/10 text-brand">
                    <Pencil size={18} />
                  </span>
                  <div className="min-w-0">
                    <p className={OVERLINE}>{tx(form.texts.edit)}</p>
                    <h2 id="registry-edit-title" className="truncate text-lg font-semibold text-ink sm:text-xl">{rowTitle(card, editing)}</h2>
                  </div>
                </div>
                <button
                  type="button"
                  onClick={closeEdit}
                  aria-label={tx('Cerrar')}
                  className={`flex h-10 w-10 shrink-0 items-center justify-center rounded-md border border-line-subtle text-ink-muted transition-colors hover:border-line-medium hover:text-ink ${FOCUS}`}
                >
                  <X size={18} aria-hidden="true" />
                </button>
              </div>

              <form id="registry-edit-form" onSubmit={submitEdit} className="flex-1 space-y-4 overflow-y-auto p-4 sm:p-6">
                <RegistryForm idPrefix="edit" form={form} columns={columns} values={editValues} relations={relations} suggestions={suggestions} excludeId={editing.id} onChange={(k, v) => setEditValues((p) => ({ ...p, [k]: v }))} />
              </form>

              <div className="flex shrink-0 flex-col-reverse gap-3 border-t border-line-subtle bg-surface-panel px-4 py-3 sm:flex-row sm:justify-end sm:px-6">
                <button type="button" onClick={closeEdit} className={BTN_SECONDARY}>
                  {tx('Cancelar')}
                </button>
                <button type="submit" form="registry-edit-form" disabled={saving} className={`${BTN_PRIMARY} sm:min-w-[180px]`}>
                  <Save size={16} aria-hidden="true" />
                  {saving ? tx('Guardando...') : tx('Guardar cambios')}
                </button>
              </div>
            </motion.div>
          </motion.div>
        )}
      </AnimatePresence>
    </MotionConfig>
  );
};

export default AdminRegistryTemplate;
