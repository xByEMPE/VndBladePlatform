import { useCallback } from 'react';
import { supabase } from '@/lib/supabase';
import { toast } from '@/components/ui/use-toast';
import { tx } from '@/i18n/tx';

/**
 * Valores del formulario -> columnas de la tabla: texto recortado y vacío como NULL; los campos 'number' van como
 * número (NaN si no lo es, para que la validación lo rechace) y los 'boolean' ('true'/'false') como booleano.
 */
const toPayload = (fields, values) =>
  Object.fromEntries(
    fields.map(({ key, input }) => {
      const v = String(values[key] ?? '').trim();
      if (v === '') return [key, null];
      if (input === 'boolean') return [key, v === 'true'];
      return [key, input === 'number' || input === 'integer' ? Number(v) : v];
    }),
  );

/**
 * Alta y edición de un registro administrativo (la base decide con RLS quién puede escribir).
 * Cada función devuelve true si se guardó; si no, muestra un aviso genérico (el detalle técnico solo va a la consola).
 * @param {{ form: import('@/config/adminRegistries').RegistryForm, source: { table: string } }} registry
 *   un registro, o la descripción de sus hijos (`{ form, source: { table } }`)
 * @param {() => void} reload vuelve a leer las filas tras guardar
 * @param {Record<string, unknown>} [extra] columnas fijas que se añaden en el ALTA (p. ej. `{ manufacturer_id }` de un modelo)
 */
export const useRegistryMutations = (registry, reload, extra) => {
  const { form, source } = registry;

  const run = useCallback(
    async (values, write, doneText) => {
      const payload = toPayload(form.fields, values);
      if (form.fields.some((f) => f.required && payload[f.key] === null)) {
        toast({ title: tx('Revisa el formulario'), description: tx('Completa los campos obligatorios.'), variant: 'destructive' });
        return false;
      }
      // Los números son magnitudes o consecutivos (fichas técnicas, no. de empleado): deben ser > 0; los 'integer', enteros.
      const badNumber = (f) => {
        const v = payload[f.key];
        if ((f.input !== 'number' && f.input !== 'integer') || v === null) return false;
        return !(Number.isFinite(v) && v > 0) || (f.input === 'integer' && !Number.isInteger(v));
      };
      if (form.fields.some(badNumber)) {
        toast({ title: tx('Revisa el formulario'), description: tx('Los valores numéricos deben ser mayores que cero.'), variant: 'destructive' });
        return false;
      }
      try {
        const { data, error } = await write(payload);
        if (error) throw error;
        // RLS que niega la escritura no devuelve error: simplemente no afecta filas.
        if (!data || data.length === 0) {
          toast({ title: tx('No se pudo guardar'), description: tx('No tienes permiso para modificar este registro.'), variant: 'destructive' });
          return false;
        }
        toast({ title: tx(doneText), description: payload[form.fields[0].key] ?? undefined });
        reload();
        return true;
      } catch (error) {
        console.error(`Error guardando en ${source.table}:`, error);
        const duplicated = error?.code === '23505';
        toast({
          title: tx('No se pudo guardar'),
          description: duplicated ? tx('Ya existe un registro con ese nombre.') : tx('Intenta de nuevo o avisa al administrador.'),
          variant: 'destructive',
        });
        return false;
      }
    },
    [form, source.table, reload],
  );

  const create = useCallback(
    (values) => run(values, (payload) => supabase.from(source.table).insert({ ...payload, ...extra }).select('id'), form?.texts?.created),
    [run, source.table, form?.texts?.created, extra],
  );
  const update = useCallback(
    (id, values) =>
      run(values, (payload) => supabase.from(source.table).update(payload).eq('id', id).select('id'), form?.texts?.updated),
    [run, source.table, form?.texts?.updated],
  );

  return { create, update };
};
