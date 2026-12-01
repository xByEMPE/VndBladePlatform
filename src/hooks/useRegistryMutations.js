import { useCallback } from 'react';
import { supabase } from '@/lib/supabase';
import { toast } from '@/components/ui/use-toast';
import { tx } from '@/i18n/tx';

/** Valores del formulario -> columnas de la tabla: texto recortado y vacío como NULL. */
const toPayload = (fields, values) =>
  Object.fromEntries(
    fields.map(({ key }) => {
      const v = String(values[key] ?? '').trim();
      return [key, v === '' ? null : v];
    }),
  );

/**
 * Alta y edición de un registro administrativo (la base decide con RLS quién puede escribir).
 * Cada función devuelve true si se guardó; si no, muestra un aviso genérico (el detalle técnico solo va a la consola).
 * @param {import('@/config/adminRegistries').AdminRegistry} registry
 * @param {() => void} reload vuelve a leer las filas tras guardar
 */
export const useRegistryMutations = (registry, reload) => {
  const { form, source } = registry;

  const run = useCallback(
    async (values, write, doneText) => {
      const payload = toPayload(form.fields, values);
      const missing = form.fields.filter((f) => f.required && payload[f.key] === null);
      if (missing.length) {
        toast({ title: tx('Revisa el formulario'), description: tx('Completa los campos obligatorios.'), variant: 'destructive' });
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
    (values) => run(values, (payload) => supabase.from(source.table).insert(payload).select('id'), form.texts.created),
    [run, source.table, form.texts.created],
  );
  const update = useCallback(
    (id, values) =>
      run(values, (payload) => supabase.from(source.table).update(payload).eq('id', id).select('id'), form.texts.updated),
    [run, source.table, form.texts.updated],
  );

  return { create, update };
};
