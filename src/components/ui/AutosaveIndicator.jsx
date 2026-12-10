import React, { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';

/**
 * Indicador del autoguardado local: «Guardado en este equipo · hace 3 s». Se actualiza solo cada 5 s (o usa `now`
 * si se inyecta, para pruebas). El contenedor que lo aloja anuncia los cambios con aria-live.
 * @param {{ savedAt: Date|null, status: 'idle'|'saved'|'unavailable', now?: Date }} props
 */
const AutosaveIndicator = ({ savedAt, status, now }) => {
  useTranslation();
  const [tick, setTick] = useState(() => new Date());
  useEffect(() => {
    if (now) return undefined;
    const id = setInterval(() => setTick(new Date()), 5000);
    return () => clearInterval(id);
  }, [now]);

  if (status === 'unavailable') return <span>{tx('Sin guardar en este equipo')}</span>;
  if (!savedAt) return <span>{tx('Lo que escribas se guarda en este equipo.')}</span>;

  const seconds = Math.max(0, Math.round(((now ?? tick).getTime() - savedAt.getTime()) / 1000));
  return (
    <span>
      {seconds < 60
        ? tx('Guardado en este equipo · hace {{n}} s', { n: seconds })
        : tx('Guardado en este equipo · hace {{n}} min', { n: Math.floor(seconds / 60) })}
    </span>
  );
};

export default AutosaveIndicator;
