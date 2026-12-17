import { useMemo } from 'react';

/**
 * «Hoy» para el panel. En desarrollo se puede forzar con `?today=AAAA-MM-DD` (para ver el panel de un lunes);
 * en producción siempre es la fecha real.
 */
export const useToday = () =>
  useMemo(() => {
    if (import.meta.env.DEV && typeof window !== 'undefined') {
      const forced = new URLSearchParams(window.location.search).get('today');
      if (forced && /^\d{4}-\d{2}-\d{2}$/.test(forced)) {
        const date = new Date(`${forced}T12:00:00`);
        if (!Number.isNaN(date.getTime())) return date;
      }
    }
    return new Date();
  }, []);
