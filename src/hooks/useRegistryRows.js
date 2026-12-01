import { useCallback, useEffect, useState } from 'react';
import { supabase } from '@/lib/supabase';

/**
 * Lee las filas (solo lectura) de un registro administrativo según su `source` (ver adminRegistries.js).
 * Sin `source` no consulta nada y devuelve filas vacías. RLS decide qué filas se ven.
 * @param {import('@/config/adminRegistries').RegistrySource | undefined} source
 * @returns {{ rows: Array<Record<string, unknown>>, loading: boolean, error: Error | null, reload: () => void }}
 */
export const useRegistryRows = (source) => {
  const [state, setState] = useState({ rows: [], loading: Boolean(source), error: null });
  const [nonce, setNonce] = useState(0);
  const reload = useCallback(() => setNonce((n) => n + 1), []);

  useEffect(() => {
    if (!source) {
      setState({ rows: [], loading: false, error: null });
      return undefined;
    }
    let cancelled = false;
    setState((s) => ({ ...s, rows: [], loading: true, error: null }));
    supabase
      .from(source.table)
      .select(source.select)
      .order(source.order)
      .then(({ data, error }) => {
        if (cancelled) return;
        if (error) {
          setState({ rows: [], loading: false, error });
          return;
        }
        const rows = (data ?? []).map((row) => (source.map ? source.map(row) : row));
        setState({ rows, loading: false, error: null });
      });
    return () => {
      cancelled = true;
    };
  }, [source, nonce]);

  return { ...state, reload };
};
