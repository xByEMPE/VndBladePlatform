import React, { useMemo, useState } from 'react';
import { motion, MotionConfig } from 'framer-motion';
import { ArrowDown, ArrowUp, ArrowUpDown, LayoutGrid, List, Plus } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import PageHeader from '@/components/layout/PageHeader';
import BentoCard from '@/components/ui/BentoCard';
import EmptyState from '@/components/ui/EmptyState';
import Reveal from '@/components/ui/Reveal';
import SearchField from '@/components/ui/SearchField';
import LoadingSpinner from '@/components/LoadingSpinner';
import { FOCUS, OVERLINE } from '@/components/projects/formKit';
import { BTN_INFO, FOCUS_RING } from '@/lib/classes';
import { cn } from '@/lib/utils';
import RegistryCards from './RegistryCards';
import { cellText, compareBy } from './registryFormat';

const ACTIVE = 'Activo';
const PENDING = 'Pendiente';

/**
 * Plantilla de registro administrativo, con la misma estructura que Parques Eólicos: encabezado de página, tarjeta de
 * «existentes» con contador, selector de vista (Tarjetas / Lista) y búsqueda. La lista admite orden por columna.
 * @param {{
 *   title: string, description?: string, icon?: React.ElementType,
 *   columns: Array<import('@/config/adminRegistries').RegistryColumn>,
 *   card?: import('@/config/adminRegistries').RegistryCard,
 *   rows: Array<Record<string, unknown>>, newLabel?: string, onNew?: () => void,
 *   readOnly?: boolean, loading?: boolean, error?: Error | null, onRetry?: () => void
 * }} props
 */
const AdminRegistryTemplate = ({
  title, description, icon: Icon, columns, card, rows, newLabel, onNew,
  readOnly = false, loading = false, error = null, onRetry,
}) => {
  useTranslation(); // re-renderiza al cambiar de idioma (tx lee el idioma activo)
  const [query, setQuery] = useState('');
  const [view, setView] = useState(card ? 'cards' : 'list');
  const [sort, setSort] = useState(null); // { key, dir } | null (sin orden propio: se respeta el de la consulta)

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    const base = !q
      ? rows
      : rows.filter((row) => columns.some((col) => cellText(col, row[col.key]).toLowerCase().includes(q)));
    const col = sort && columns.find((c) => c.key === sort.key);
    return col ? [...base].sort(compareBy(col, sort.dir)) : base;
  }, [rows, columns, query, sort]);

  const hasStatus = columns.some((c) => c.key === 'status');
  const activeCount = rows.filter((r) => r.status === ACTIVE).length;
  const pendingCount = rows.filter((r) => r.status === PENDING).length;
  const showCards = view === 'cards' && card;

  const toggleSort = (key) =>
    setSort((s) => (s?.key !== key ? { key, dir: 'asc' } : s.dir === 'asc' ? { key, dir: 'desc' } : null));

  const counter = hasStatus ? (
    <>
      <span className="font-semibold text-info">{activeCount}</span> {tx('Activos')} ·{' '}
      <span className="font-semibold text-status-alert">{pendingCount}</span> {tx('Pendientes')}
    </>
  ) : (
    <>
      <span className="font-semibold text-info">{loading ? '…' : query.trim() ? `${filtered.length} / ${rows.length}` : rows.length}</span>{' '}
      {tx('Registros')}
      {readOnly && <> · {tx('Solo lectura')}</>}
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
                !readOnly ? (
                  <button
                    type="button"
                    onClick={onNew}
                    disabled={!onNew}
                    className={cn(
                      'inline-flex items-center gap-2 rounded-md bg-info px-4 py-2 text-sm font-semibold text-surface-panel transition-opacity hover:opacity-90 disabled:opacity-50',
                      FOCUS_RING,
                    )}
                  >
                    <Plus size={16} aria-hidden="true" />
                    {newLabel ?? tx('+ Nuevo registro')}
                  </button>
                ) : undefined
              }
            />
          </Reveal>

          <BentoCard
            as={motion.section}
            flat
            initial={{ opacity: 0, y: 6 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ duration: 0.2, ease: 'easeOut', delay: 0.05 }}
            aria-busy={loading}
            aria-labelledby="registry-existing-title"
          >
            <div className="space-y-3 border-b border-line-subtle px-4 py-4 sm:px-5">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div className="min-w-0">
                  <h2 id="registry-existing-title" className={OVERLINE}>
                    {tx('Registros existentes')}
                  </h2>
                  <p className="mt-1 text-xs tabular-nums text-ink-muted">{counter}</p>
                </div>
                {card && (
                  <div role="group" aria-label={tx('Vista')} className="inline-flex rounded-md border border-line-subtle p-0.5">
                    {[
                      { key: 'cards', label: tx('Tarjetas'), icon: LayoutGrid },
                      { key: 'list', label: tx('Lista'), icon: List },
                    ].map((opt) => (
                      <button
                        key={opt.key}
                        type="button"
                        aria-pressed={view === opt.key}
                        onClick={() => setView(opt.key)}
                        className={cn(
                          'inline-flex items-center gap-1.5 rounded-sm px-3 py-1.5 text-xs font-medium transition-colors',
                          FOCUS,
                          view === opt.key ? 'bg-brand/10 text-brand' : 'text-ink-muted hover:text-ink',
                        )}
                      >
                        <opt.icon size={14} aria-hidden="true" />
                        {opt.label}
                      </button>
                    ))}
                  </div>
                )}
              </div>
              <SearchField value={query} onChange={setQuery} label={tx('Buscar')} placeholder={tx('Buscar...')} />
            </div>

            <div className={cn(showCards ? 'p-4 sm:p-5' : '')}>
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
              ) : showCards ? (
                <RegistryCards card={card} columns={columns} rows={filtered} />
              ) : (
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-sm">
                    <thead className="border-b border-line-subtle text-xs uppercase tracking-wider text-ink-muted">
                      <tr>
                        {columns.map((col) => {
                          const dir = sort?.key === col.key ? sort.dir : null;
                          const SortIcon = dir === 'asc' ? ArrowUp : dir === 'desc' ? ArrowDown : ArrowUpDown;
                          return (
                            <th
                              key={col.key}
                              scope="col"
                              aria-sort={dir === 'asc' ? 'ascending' : dir === 'desc' ? 'descending' : 'none'}
                              className={cn('px-5 py-3 font-semibold', col.type === 'number' && 'text-right')}
                            >
                              <button
                                type="button"
                                onClick={() => toggleSort(col.key)}
                                className={cn('inline-flex items-center gap-1.5 uppercase tracking-wider hover:text-ink', FOCUS_RING)}
                              >
                                {tx(col.label)}
                                <SortIcon size={12} aria-hidden="true" className={dir ? 'text-info' : 'opacity-50'} />
                              </button>
                            </th>
                          );
                        })}
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-line-subtle">
                      {filtered.map((row, i) => (
                        <tr key={row.id ?? i} className="hover:bg-line-subtle/40">
                          {columns.map((col) => (
                            <td key={col.key} className={cn('px-5 py-3', col.type === 'number' && 'text-right tabular-nums')}>
                              {cellText(col, row[col.key])}
                            </td>
                          ))}
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </div>
          </BentoCard>
        </div>
      </div>
    </MotionConfig>
  );
};

export default AdminRegistryTemplate;
