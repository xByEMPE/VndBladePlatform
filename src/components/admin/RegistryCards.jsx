import React from 'react';
import { Layers, Pencil } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import BentoCard from '@/components/ui/BentoCard';
import StatusPill from '@/components/ui/StatusPill';
import { OVERLINE } from '@/components/projects/formKit';
import { BTN_SECONDARY } from '@/lib/classes';
import { cn } from '@/lib/utils';
import { cellText, isEmpty } from './registryFormat';

/** Lista de filas de otra tabla dentro de la tarjeta (p. ej. fabricante, modelo y longitud de pala); valores vacíos como «—». */
const RelatedList = ({ label, columns, rows = [] }) => {
  const sorted = [...rows].sort(
    (a, b) => String(a.manufacturer ?? '').localeCompare(String(b.manufacturer ?? ''), 'es', { sensitivity: 'base' })
      || String(a.model ?? '').localeCompare(String(b.model ?? ''), 'es', { sensitivity: 'base', numeric: true }),
  );
  return (
    <div className="col-span-2 min-w-0">
      <dt className={OVERLINE}>{tx(label)}</dt>
      <dd className="mt-1">
        {sorted.length === 0 ? (
          <span className="text-sm text-ink-muted">{tx('Sin modelos registrados')}</span>
        ) : (
          <div className="max-h-48 overflow-y-auto rounded-md border border-line-subtle">
            <table className="w-full text-left text-xs">
              <thead className="sticky top-0 bg-surface-panel">
                <tr>
                  {columns.map((c) => <th key={c.key} scope="col" className={cn(OVERLINE, 'px-2 py-1.5 font-medium')}>{tx(c.label)}</th>)}
                </tr>
              </thead>
              <tbody>
                {sorted.map((r) => (
                  <tr key={r.id} className="border-t border-line-subtle">
                    {columns.map((c) => (
                      <td key={c.key} className={cn('px-2 py-1.5', isEmpty(r[c.key]) ? 'text-ink-muted' : 'text-ink')}>
                        {isEmpty(r[c.key]) ? '—' : String(r[c.key])}
                      </td>
                    ))}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </dd>
    </div>
  );
};

/** Tarjeta de un registro, con el mismo patrón que las tarjetas de Parques Eólicos (WindFarmCard). */
const RegistryCard = ({ card, columns, row, relatedRows, onEdit, onOpenChildren, childrenLabel }) => {
  const col = (key) => columns.find((c) => c.key === key);
  const badge = card.badge ? col(card.badge) : null;
  const badgeValue = badge ? row[badge.key] : null;
  const sub = card.subtitle;
  const SubIcon = sub?.icon;
  // Subtítulo numérico (con unidad en singular/plural) o de texto (sin `unit`: p. ej. el puesto de un colaborador)
  const subValue = sub?.unit ? Number(row[sub.key] ?? 0) : null;
  const subText = sub && !sub.unit && !isEmpty(row[sub.key]) ? String(row[sub.key]) : null;
  // `when` limita un campo a ciertas filas y lo muestra siempre (aunque esté vacío) para que se vea qué falta capturar
  const fields = card.fields.filter(({ key, when }) => (when ? when(row) : !card.hideEmpty || !isEmpty(row[key])));
  const tagsCol = card.tags ? col(card.tags) : null;
  const tagValues = tagsCol && !isEmpty(row[tagsCol.key]) ? [].concat(row[tagsCol.key]) : [];
  const hasActions = Boolean(onEdit || onOpenChildren);

  return (
    <li className="flex">
      <BentoCard className="flex w-full flex-col">
        <div className={cn('flex items-start justify-between gap-3 px-4', card.compact ? 'py-3' : 'border-b border-line-subtle py-3.5')}>
          <div className="min-w-0">
            <h3 className="line-clamp-2 break-words text-base font-semibold text-ink" title={String(row[card.title] ?? '')}>
              {row[card.title] ?? '—'}
            </h3>
            {sub && (sub.unit || subText) && (
              <p className="mt-0.5 flex items-center gap-1.5 text-sm text-ink-muted">
                <SubIcon size={14} className="shrink-0 text-status-progress" aria-hidden="true" />
                {sub.unit ? (
                  <span className="truncate">
                    <span className="tabular-nums">{subValue}</span> {tx(subValue === 1 ? sub.unit[0] : sub.unit[1])}
                  </span>
                ) : (
                  <span className="line-clamp-2 break-words" title={subText}>{subText}</span>
                )}
              </p>
            )}
          </div>
          {badge && !isEmpty(badgeValue) && (
            <StatusPill status={badge.tones?.[badgeValue] ?? 'pending'} label={cellText(badge, badgeValue)} className="shrink-0" />
          )}
        </div>

        {tagValues.length > 0 && (
          <ul aria-label={tx(tagsCol.label)} className="flex flex-wrap gap-1.5 px-4 pb-3">
            {tagValues.map((v) => (
              <li key={v}>
                <StatusPill status={tagsCol.tones?.[v] ?? 'pending'} label={tagsCol.options?.[v] ? tx(tagsCol.options[v]) : String(v)} />
              </li>
            ))}
          </ul>
        )}

        {fields.length > 0 && (
          <dl className={cn('grid flex-1 grid-cols-2 gap-x-4 gap-y-3 px-4', card.compact ? 'pb-3' : 'py-4')}>
            {fields.map(({ key, span = 1, related }) => {
              const c = col(key);
              if (related) return <RelatedList key={key} label={c.label} columns={related} rows={relatedRows} />;
              const empty = isEmpty(row[key]);
              return (
                <div key={key} className={cn('min-w-0', span === 2 && 'col-span-2')}>
                  <dt className={OVERLINE}>{tx(c.label)}</dt>
                  <dd className={cn('mt-0.5 line-clamp-2 break-words text-sm', empty ? 'text-ink-muted' : 'text-ink')}>
                    {cellText(c, row[key])}
                  </dd>
                </div>
              );
            })}
          </dl>
        )}

        {hasActions && (
          <div className="mt-auto flex gap-2 border-t border-line-subtle p-3">
            {onEdit && (
              <button type="button" onClick={() => onEdit(row)} className={`${BTN_SECONDARY} min-w-0 flex-1`}>
                <Pencil size={15} aria-hidden="true" />
                {tx('Editar')}
                <span className="sr-only"> {row[card.title]}</span>
              </button>
            )}
            {onOpenChildren && (
              <button type="button" onClick={() => onOpenChildren(row)} className={`${BTN_SECONDARY} min-w-0 flex-1`}>
                <Layers size={15} aria-hidden="true" />
                {tx(childrenLabel)}
                <span className="sr-only"> {row[card.title]}</span>
              </button>
            )}
          </div>
        )}
      </BentoCard>
    </li>
  );
};

/**
 * Rejilla de tarjetas de un registro. Las tarjetas compactas (catálogos largos) usan más columnas.
 * @param {{
 *   card: import('@/config/adminRegistries').RegistryCard,
 *   columns: Array<import('@/config/adminRegistries').RegistryColumn>,
 *   rows: Array<Record<string, unknown>>,
 *   onEdit?: (row: Record<string, unknown>) => void,
 *   onOpenChildren?: (row: Record<string, unknown>) => void, childrenLabel?: string,
 *   gridClassName?: string
 * }} props
 */
const RegistryCards = ({ card, columns, rows, relatedRows, onEdit, onOpenChildren, childrenLabel, gridClassName }) => {
  useTranslation(); // re-renderiza al cambiar de idioma
  return (
    <ul
      className={cn(
        'grid grid-cols-1 gap-4',
        gridClassName ?? (card.compact ? 'sm:grid-cols-2 xl:grid-cols-3' : 'md:grid-cols-2 xl:grid-cols-3'),
      )}
    >
      {rows.map((row, i) => (
        <RegistryCard
          key={row.id ?? i}
          card={card}
          columns={columns}
          row={row}
          relatedRows={relatedRows}
          onEdit={onEdit}
          onOpenChildren={onOpenChildren}
          childrenLabel={childrenLabel}
        />
      ))}
    </ul>
  );
};

export default RegistryCards;
