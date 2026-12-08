import React from 'react';
import { ExternalLink, Pencil, X } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { cn } from '@/lib/utils';
import { googleMapsUrl, formatCoords, placeLabel, formatMw } from './windFarmFormat';
import { BTN_SECONDARY, FOCUS, OVERLINE } from '@/components/projects/formKit';

/**
 * Tarjeta de información de un parque eólico que flota encima de un mapa (esquina superior izquierda).
 * Muestra nombre, fabricante, WTGs, capacidad total, ciudad/estado y coordenadas (enlace a Google Maps).
 * - `onClose`: si se pasa, aparece la X para cerrarla (tarjeta fijada con clic).
 * - `onEdit`: si se pasa, aparece «Editar parque»; sin él la tarjeta es solo de consulta.
 * - `children`: filas extra al final (p. ej. el proyecto en el panel principal).
 * @param {{
 *   farm: { name: string, manufacturer?: string, turbine_count?: number, total_capacity_mw?: number,
 *           city?: string, state?: string, lat: number, lon: number },
 *   onClose?: () => void, onEdit?: (farm: object) => void, children?: React.ReactNode, className?: string,
 * }} props
 */
const WindFarmInfoCard = ({ farm, onClose, onEdit, children, className }) => {
  useTranslation(); // re-renderiza al cambiar de idioma (tx lee el idioma activo)
  return (
    <div
      role="dialog"
      aria-label={farm.name}
      className={cn(
        'absolute left-3 top-3 z-10 max-h-[calc(100%-1.5rem)] w-[260px] space-y-3 overflow-y-auto rounded-md border border-line-subtle bg-surface-panel p-4 text-sm text-ink shadow-lg',
        className,
      )}
    >
      {onClose && (
        <button
          type="button"
          onClick={onClose}
          aria-label={tx('Cerrar')}
          className={`absolute right-2 top-2 flex h-7 w-7 items-center justify-center rounded-md text-ink-muted hover:text-ink ${FOCUS}`}
        >
          <X size={15} aria-hidden="true" />
        </button>
      )}
      <div className={cn('min-w-0', onClose && 'pr-8')}>
        <p className="truncate text-base font-semibold">{farm.name}</p>
        <p className="truncate text-xs text-ink-muted">{farm.manufacturer || tx('Fabricante sin definir')}</p>
      </div>
      <dl className="grid grid-cols-2 gap-x-3 gap-y-2 text-xs">
        <div>
          <dt className={OVERLINE}>{tx('WTGs')}</dt>
          <dd className="tabular-nums">{farm.turbine_count ?? '—'}</dd>
        </div>
        <div>
          <dt className={OVERLINE}>{tx('Capacidad total')}</dt>
          <dd className="tabular-nums">{formatMw(farm.total_capacity_mw)}</dd>
        </div>
      </dl>
      <div className="flex items-end justify-between gap-2 border-t border-line-subtle pt-2">
        <div className="min-w-0">
          <span className={OVERLINE}>{tx('Ubicación')}</span>
          <p className="truncate text-xs text-ink">{placeLabel(farm)}</p>
        </div>
        <a
          href={googleMapsUrl(farm.lat, farm.lon)}
          target="_blank"
          rel="noopener noreferrer"
          className={`inline-flex shrink-0 items-center gap-1 rounded-sm text-xs tabular-nums text-brand underline-offset-2 hover:underline ${FOCUS}`}
        >
          {formatCoords(farm.lat, farm.lon)}
          <ExternalLink size={12} aria-hidden="true" />
          <span className="sr-only">{tx('(abre Google Maps)')}</span>
        </a>
      </div>
      {children}
      {onEdit && (
        <button type="button" onClick={() => onEdit(farm)} className={`${BTN_SECONDARY} w-full`}>
          <Pencil size={15} aria-hidden="true" />
          {tx('Editar parque')}
        </button>
      )}
    </div>
  );
};

export default WindFarmInfoCard;
