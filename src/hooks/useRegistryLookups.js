import { useEffect, useState } from 'react';
import { supabase } from '@/lib/supabase';

/**
 * Opciones de los campos de formulario 'relation' (elegir una fila de otra tabla, p. ej. el cliente de un contacto).
 * Devuelve `{ [clave del campo]: [{ id, label }] }`; sin campos 'relation' no consulta. Si la lectura falla la lista
 * queda vacía y el formulario sigue funcionando con la opción vacía. `relation.value` es la columna que se guarda
 * (por omisión `id`; los catálogos con llave de texto, como departments, usan `code`).
 * @param {import('@/config/adminRegistries').RegistryForm | undefined} form
 * @returns {Record<string, Array<{ id: string, label: string }>>}
 */
export const useRelationOptions = (form) => {
  const [options, setOptions] = useState({});
  const relationFields = form ? form.fields.filter((f) => f.input === 'relation') : [];
  const signature = relationFields.map((f) => `${f.key}:${f.relation.table}`).join('|');

  useEffect(() => {
    if (!signature) return undefined;
    let cancelled = false;
    Promise.all(
      relationFields.map(async ({ key, relation }) => {
        const labels = [].concat(relation.label); // una columna, o varias que se unen con « · » (puesto · empresa)
        const value = relation.value ?? 'id';
        const { data, error } = await supabase.from(relation.table).select(`${value}, ${labels.join(', ')}`).order(relation.order);
        if (error) console.error(`Error cargando opciones de ${relation.table}:`, error);
        return [key, (data ?? []).map((r) => ({ id: r[value], label: labels.map((l) => r[l]).filter(Boolean).join(' · ') }))];
      }),
    ).then((entries) => {
      if (!cancelled) setOptions(Object.fromEntries(entries));
    });
    return () => {
      cancelled = true;
    };
    // `signature` resume la forma de los campos; relationFields se recalcula con él
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [signature]);

  return options;
};

/**
 * Cuántas filas tiene una lista (para mostrarlo en su pestaña sin abrirla). Respeta `source.isNull` y `source.match`.
 * @param {import('@/config/adminRegistries').RegistrySource | undefined} source
 * @param {boolean} enabled
 * @returns {[number | null, (n: number) => void]} [conteo, fijarConteo]; el conteo es null mientras carga o si falla,
 *   y `fijarConteo` lo corrige cuando la lista abierta ya conoce su número real
 */
export const useRowCount = (source, enabled) => {
  const [count, setCount] = useState(null);

  useEffect(() => {
    if (!enabled || !source) return undefined;
    let cancelled = false;
    const base = supabase.from(source.table).select('id', { count: 'exact', head: true });
    const scoped = source.isNull ? base.is(source.isNull, null) : base;
    (source.match ? scoped.match(source.match) : scoped).then(({ count: n, error }) => {
      if (!cancelled && !error && typeof n === 'number') setCount(n);
    });
    return () => {
      cancelled = true;
    };
  }, [enabled, source]);

  return [count, setCount];
};
