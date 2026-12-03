import React, { useEffect, useMemo, useRef, useState } from 'react';
import Map, { Marker, NavigationControl } from 'react-map-gl/maplibre';
import { Wind, MapPinOff, ExternalLink, Pencil, X } from 'lucide-react';
import maplibregl from '@/lib/maplibre';
import 'maplibre-gl/dist/maplibre-gl.css';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { getMapStyle, DEFAULT_MAP_STYLE } from '@/lib/mapStyles';
import { googleMapsUrl, formatCoords, placeLabel, formatMw } from './windFarmFormat';
import { BTN_SECONDARY, FOCUS, OVERLINE } from '@/components/projects/formKit';
import EmptyState from '@/components/ui/EmptyState';

const FIT_OPTIONS = { padding: 60, maxZoom: 12, duration: 400 };

/** Caja que contiene todos los puntos: [[minLon, minLat], [maxLon, maxLat]]. */
const boundsOf = (points) => {
  const lons = points.map((p) => p.lon);
  const lats = points.map((p) => p.lat);
  return [
    [Math.min(...lons), Math.min(...lats)],
    [Math.max(...lons), Math.max(...lats)],
  ];
};

/**
 * Mapa de parques eólicos.
 * - Al pasar el mouse sobre un parque aparece su nombre.
 * - Al hacer clic se fija la tarjeta del parque (ciudad, estado, coordenadas y «Editar parque»)
 *   en una capa encima del mapa, hasta cerrarla con la X o con Escape.
 * Dibuja solo los parques con coordenadas y reencuadra cuando cambia el conjunto visible.
 * @param {{ farms: Array<object>, onEdit: (farm: object) => void, styleKey?: string }} props
 */
const WindFarmsMap = ({ farms, onEdit, styleKey = DEFAULT_MAP_STYLE }) => {
  useTranslation(); // re-renderiza al cambiar de idioma (tx lee el idioma activo)
  const mapRef = useRef(null);
  const [selectedId, setSelectedId] = useState(null);
  const positioned = useMemo(
    () => farms.filter((f) => f.lat != null && f.lon != null),
    [farms],
  );
  const selected = positioned.find((f) => f.id === selectedId) || null;
  const unlocated = farms.length - positioned.length;

  // Si el parque fijado ya no está en el conjunto visible, se cierra la tarjeta
  useEffect(() => {
    if (selectedId && !positioned.some((f) => f.id === selectedId)) setSelectedId(null);
  }, [positioned, selectedId]);

  // Escape cierra la tarjeta fijada
  useEffect(() => {
    if (!selected) return undefined;
    const onKeyDown = (e) => {
      if (e.key === 'Escape') setSelectedId(null);
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [selected]);

  // Reencuadra cuando cambia el conjunto visible
  const fitKey = positioned.map((f) => f.id).join('|');
  useEffect(() => {
    const map = mapRef.current;
    if (!map || positioned.length === 0) return;
    const [[minLon, minLat], [maxLon, maxLat]] = boundsOf(positioned);
    if (minLon === maxLon && minLat === maxLat) {
      map.easeTo({ center: [minLon, minLat], zoom: 13, duration: 400 });
    } else {
      map.fitBounds([[minLon, minLat], [maxLon, maxLat]], FIT_OPTIONS);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [fitKey]);

  const select = (farm) => {
    setSelectedId(farm.id);
    mapRef.current?.easeTo({ center: [farm.lon, farm.lat], duration: 400 });
  };

  const initialBounds = positioned.length ? boundsOf(positioned) : null;

  return (
    <div className="space-y-3">
      <p className="text-xs tabular-nums text-ink-muted">
        {positioned.length} {tx('en mapa')}
        {unlocated > 0 && ` · ${unlocated} ${tx('sin ubicación')}`}
      </p>

      {positioned.length === 0 ? (
        <EmptyState icon={MapPinOff}>{tx('Ningún parque con ubicación coincide con la búsqueda')}</EmptyState>
      ) : (
        <div className="force-dark relative h-[480px] overflow-hidden rounded-md border border-line-subtle">
          <Map
            ref={mapRef}
            mapLib={maplibregl}
            initialViewState={{ bounds: initialBounds, fitBoundsOptions: FIT_OPTIONS }}
            mapStyle={getMapStyle(styleKey).url}
            style={{ width: '100%', height: '100%' }}
            aria-label={tx('Mapa de parques eólicos')}
          >
            <NavigationControl position="top-right" showCompass />
            {positioned.map((farm) => (
              <Marker key={farm.id} longitude={farm.lon} latitude={farm.lat} anchor="center">
                <button
                  type="button"
                  onClick={() => select(farm)}
                  aria-label={farm.name}
                  aria-pressed={selectedId === farm.id}
                  className={`group relative flex h-9 w-9 items-center justify-center rounded-full border-[1.5px] border-status-done bg-surface-panel text-status-done shadow-md ${FOCUS}`}
                >
                  <Wind size={18} aria-hidden="true" />
                  <span
                    aria-hidden="true"
                    className="pointer-events-none absolute bottom-full left-1/2 mb-2 hidden -translate-x-1/2 whitespace-nowrap rounded-md border border-line-subtle bg-surface-panel px-2 py-1 text-xs font-medium text-ink shadow-md group-hover:block group-focus-visible:block"
                  >
                    {farm.name}
                  </span>
                </button>
              </Marker>
            ))}
          </Map>

          {selected && (
            <div
              role="dialog"
              aria-label={selected.name}
              className="absolute left-3 top-3 z-10 max-h-[calc(100%-1.5rem)] w-[260px] space-y-3 overflow-y-auto rounded-md border border-line-subtle bg-surface-panel p-4 text-sm text-ink shadow-lg"
            >
              <button
                type="button"
                onClick={() => setSelectedId(null)}
                aria-label={tx('Cerrar')}
                className={`absolute right-2 top-2 flex h-7 w-7 items-center justify-center rounded-md text-ink-muted hover:text-ink ${FOCUS}`}
              >
                <X size={15} aria-hidden="true" />
              </button>
              <div className="min-w-0 pr-8">
                <p className="truncate text-base font-semibold">{selected.name}</p>
                <p className="truncate text-xs text-ink-muted">{selected.manufacturer || tx('Fabricante sin definir')}</p>
              </div>
              <dl className="grid grid-cols-2 gap-x-3 gap-y-2 text-xs">
                <div>
                  <dt className={OVERLINE}>{tx('WTGs')}</dt>
                  <dd className="tabular-nums">{selected.turbine_count ?? '—'}</dd>
                </div>
                <div>
                  <dt className={OVERLINE}>{tx('Capacidad total')}</dt>
                  <dd className="tabular-nums">{formatMw(selected.total_capacity_mw)}</dd>
                </div>
              </dl>
              <div className="flex items-end justify-between gap-2 border-t border-line-subtle pt-2">
                <div className="min-w-0">
                  <span className={OVERLINE}>{tx('Ubicación')}</span>
                  <p className="truncate text-xs text-ink">{placeLabel(selected)}</p>
                </div>
                <a
                  href={googleMapsUrl(selected.lat, selected.lon)}
                  target="_blank"
                  rel="noopener noreferrer"
                  className={`inline-flex shrink-0 items-center gap-1 rounded-sm text-xs tabular-nums text-brand underline-offset-2 hover:underline ${FOCUS}`}
                >
                  {formatCoords(selected.lat, selected.lon)}
                  <ExternalLink size={12} aria-hidden="true" />
                  <span className="sr-only">{tx('(abre Google Maps)')}</span>
                </a>
              </div>
              <button type="button" onClick={() => onEdit(selected)} className={`${BTN_SECONDARY} w-full`}>
                <Pencil size={15} aria-hidden="true" />
                {tx('Editar parque')}
              </button>
            </div>
          )}
        </div>
      )}
    </div>
  );
};

export default WindFarmsMap;
