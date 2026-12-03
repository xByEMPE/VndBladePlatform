import React, { useEffect, useMemo, useRef, useState } from 'react';
import Map, { Marker, NavigationControl } from 'react-map-gl/maplibre';
import { Wind, MapPinOff } from 'lucide-react';
import maplibregl from '@/lib/maplibre';
import 'maplibre-gl/dist/maplibre-gl.css';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { cn } from '@/lib/utils';
import { getInitialViewState } from '@/lib/coordinates';
import { getMapStyle, DEFAULT_MAP_STYLE } from '@/lib/mapStyles';
import { FOCUS, OVERLINE } from '@/components/projects/formKit';
import BentoCard from '@/components/ui/BentoCard';
import Overline from '@/components/ui/Overline';
import EmptyState from '@/components/ui/EmptyState';
import WindFarmInfoCard from '@/components/windFarms/WindFarmInfoCard';

const FIT_OPTIONS = { padding: 60, maxZoom: 12 };

/**
 * Mapa de los parques eólicos (proyectos activos). Cada proyecto se ubica en su parque o en el centro de sus turbinas.
 * - Al pasar el mouse (o enfocar con teclado) un punto aparece la tarjeta del parque, solo de consulta.
 * - Al hacer clic la tarjeta queda fija hasta cerrarla con la X o con Escape.
 * @param {{
 *   items: Array<{ id: string, name: string, statusLabel: string,
 *                  position: { lat: number, lon: number } | null, farm?: object | null }>,
 *   styleKey?: string,
 * }} props
 */
const ActiveProjectsMap = ({ items, styleKey = DEFAULT_MAP_STYLE }) => {
  useTranslation(); // re-renderiza al cambiar de idioma (tx lee el idioma activo)
  const mapRef = useRef(null);
  const [pinnedId, setPinnedId] = useState(null);
  const [hoveredId, setHoveredId] = useState(null);
  const positioned = useMemo(() => items.filter((i) => i.position), [items]);
  const unlocated = items.length - positioned.length;
  const viewState = useMemo(
    () => getInitialViewState(positioned.map((i) => i.position), FIT_OPTIONS),
    [positioned],
  );

  // El punto bajo el mouse tiene prioridad (vista previa); si no hay, se muestra el fijado.
  const shownId = hoveredId ?? pinnedId;
  const shown = positioned.find((i) => i.id === shownId) || null;
  const isPinned = shown != null && shown.id === pinnedId;

  // Escape cierra la tarjeta fijada
  useEffect(() => {
    if (!pinnedId) return undefined;
    const onKeyDown = (e) => {
      if (e.key === 'Escape') setPinnedId(null);
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [pinnedId]);

  return (
    <BentoCard as="section" flat aria-labelledby="active-projects-map-title" className="flex flex-col">
      <div className="flex items-center justify-between border-b border-line-subtle px-5 py-4">
        <Overline as="h2" id="active-projects-map-title">{tx('Parques eólicos')}</Overline>
        <span className="text-xs text-ink-muted tabular-nums">
          {positioned.length} {tx('en mapa')}
          {unlocated > 0 && ` · ${unlocated} ${tx('sin ubicación')}`}
        </span>
      </div>

      {positioned.length === 0 ? (
        <EmptyState icon={MapPinOff}>{tx('Ningún proyecto tiene ubicación')}</EmptyState>
      ) : (
        <div className="force-dark relative h-[320px] overflow-hidden rounded-b-lg">
          <Map
            ref={mapRef}
            mapLib={maplibregl}
            initialViewState={viewState}
            mapStyle={getMapStyle(styleKey).url}
            style={{ width: '100%', height: '100%' }}
            aria-label={tx('Mapa de parques eólicos')}
          >
            <NavigationControl position="top-right" showCompass />
            {positioned.map((item) => (
              <Marker key={item.id} longitude={item.position.lon} latitude={item.position.lat} anchor="center">
                <button
                  type="button"
                  onClick={() => setPinnedId(item.id)}
                  onMouseEnter={() => setHoveredId(item.id)}
                  onMouseLeave={() => setHoveredId(null)}
                  onFocus={() => setHoveredId(item.id)}
                  onBlur={() => setHoveredId(null)}
                  aria-label={`${item.farm?.name || item.name} · ${item.statusLabel}`}
                  aria-pressed={pinnedId === item.id}
                  className={cn(
                    'flex h-9 w-9 items-center justify-center rounded-full border-[1.5px] border-status-done bg-surface-panel text-status-done shadow-md',
                    FOCUS,
                  )}
                >
                  <Wind size={18} aria-hidden="true" />
                </button>
              </Marker>
            ))}
          </Map>

          {shown && (
            <WindFarmInfoCard
              farm={shown.farm || { name: shown.name, ...shown.position }}
              onClose={isPinned ? () => setPinnedId(null) : undefined}
              className={isPinned ? undefined : 'pointer-events-none'}
            >
              <div className="min-w-0 border-t border-line-subtle pt-2">
                <span className={OVERLINE}>{tx('Proyecto')}</span>
                <p className="truncate text-xs text-ink">
                  {shown.name} <span className="text-ink-muted">· {shown.statusLabel}</span>
                </p>
              </div>
            </WindFarmInfoCard>
          )}
        </div>
      )}
    </BentoCard>
  );
};

export default ActiveProjectsMap;
