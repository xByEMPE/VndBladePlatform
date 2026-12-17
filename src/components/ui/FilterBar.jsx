import React from 'react';
import SearchField from '@/components/ui/SearchField';
import { FOCUS_RING } from '@/lib/classes';
import { cn } from '@/lib/utils';

/**
 * Barra de filtros: búsqueda + segmentos (grupos de botones con `aria-pressed`) + extras (children).
 * Una opción con `disabled` no se puede elegir (p. ej. línea fija por rol).
 * @param {{
 *   search?: { value: string, onChange: (v: string) => void, label: string, placeholder?: string },
 *   segments?: Array<{ label: string, value: string, onChange: (v: string) => void, options: {value: string, label: string, disabled?: boolean}[] }>,
 *   className?: string, children?: React.ReactNode
 * }} props
 */
const FilterBar = ({ search, segments = [], className, children }) => (
  <div className={cn('flex flex-wrap items-center gap-3', className)}>
    {search ? (
      <SearchField
        value={search.value}
        onChange={search.onChange}
        label={search.label}
        placeholder={search.placeholder ?? search.label}
        className="min-w-[14rem] flex-1 sm:max-w-sm"
      />
    ) : null}
    {segments.map((seg) => (
      <div key={seg.label} role="group" aria-label={seg.label} className="inline-flex rounded-lg border border-line-subtle bg-surface-card p-0.5">
        {seg.options.map((opt) => {
          const on = opt.value === seg.value;
          return (
            <button
              key={opt.value}
              type="button"
              aria-pressed={on}
              disabled={opt.disabled}
              onClick={() => !opt.disabled && seg.onChange(opt.value)}
              className={cn(
                'rounded-md px-3 py-1.5 text-sm transition-colors disabled:cursor-not-allowed disabled:opacity-50',
                on ? 'bg-line-subtle font-semibold text-ink' : 'text-ink-muted hover:text-ink',
                FOCUS_RING,
              )}
            >
              {opt.label}
            </button>
          );
        })}
      </div>
    ))}
    {children}
  </div>
);

export default FilterBar;
