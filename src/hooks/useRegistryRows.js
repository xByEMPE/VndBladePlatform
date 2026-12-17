import { useCallback, useEffect, useState } from 'react';
import { supabase } from '@/lib/supabase';

/**
 * Lee las filas de un registro administrativo según su `source` (ver adminRegistries.js).
 * Sin `source` no consulta nada y devuelve filas vacías. RLS decide qué filas se ven.
 * `scope` ({ column, value }) limita las filas a las de un padre (p. ej. los modelos de un fabricante); si se pasa
 * `column` pero aún no hay `value`, no consulta.
 * `reload` vuelve a consultar SIN vaciar la lista (las tarjetas no parpadean tras guardar); la carga inicial y el
 * reintento tras un error sí muestran el estado «cargando».
 * @param {import('@/config/adminRegistries').RegistrySource | undefined} source
 * @param {{ column: string, value: string | undefined } | undefined} [scope]
 * @returns {{ rows: Array<Record<string, unknown>>, loading: boolean, error: Error | null, reload: () => void }}
 */
export const useRegistryRows = (source, scope) => {
  const scopeColumn = scope?.column;
  const scopeValue = scope?.value;
  const idle = !source || Boolean(scopeColumn && !scopeValue);
  const [state, setState] = useState({ rows: [], loading: !idle, error: null });
  const [nonce, setNonce] = useState(0);
  const reload = useCallback(() => setNonce((n) => n + 1), []);

  useEffect(() => {
    if (idle) {
      setState({ rows: [], loading: false, error: null });
      return undefined;
    }
    let cancelled = false;
    setState((s) => ({ rows: s.error ? [] : s.rows, loading: s.rows.length === 0 || Boolean(s.error), error: null }));
    const base = supabase.from(source.table).select(source.select);
    const scoped = scopeColumn ? base.eq(scopeColumn, scopeValue) : source.isNull ? base.is(source.isNull, null) : base;
    const filtered = source.match ? scoped.match(source.match) : scoped;
    // `source.order`: una columna o varias (la segunda desempata: orden manual y luego nombre)
    [].concat(source.order)
      .reduce((query, column) => query.order(column), filtered)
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
  }, [idle, source, scopeColumn, scopeValue, nonce]);

  return { ...state, reload };
};
