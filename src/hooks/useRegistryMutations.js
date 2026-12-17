import { useCallback, useRef } from 'react';
import { createStaffAccess } from '@/lib/createStaffAccess';
import { supabase } from '@/lib/supabase';
import { toast } from '@/components/ui/use-toast';
import { tx } from '@/i18n/tx';

/**
 * Valores del formulario -> columnas de la tabla: texto recortado y vacío como NULL; los campos 'number' van como
 * número (NaN si no lo es, para que la validación lo rechace) y los 'boolean' ('true'/'false') como booleano.
 * Los campos `virtual` (otra tabla, p. ej. roles técnicos) no van: se guardan aparte con su `save`.
 */
const toPayload = (fields, values) =>
  Object.fromEntries(
    fields.filter((f) => !f.virtual).map(({ key, input }) => {
      const v = String(values[key] ?? '').trim();
      if (v === '') return [key, null];
      if (input === 'boolean') return [key, v === 'true'];
      return [key, input === 'number' || input === 'integer' ? Number(v) : v];
    }),
  );

const EMAIL_RE = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

/**
 * Alta y edición de un registro administrativo (la base decide con RLS quién puede escribir).
 * Cada función devuelve true si se guardó; si no, muestra un aviso genérico (el detalle técnico solo va a la consola).
 * @param {{ form: import('@/config/adminRegistries').RegistryForm, source: { table: string } }} registry
 *   un registro, o la descripción de sus hijos (`{ form, source: { table } }`)
 * @param {() => void} reload vuelve a leer las filas tras guardar
 * @param {Record<string, unknown>} [extra] columnas fijas que se añaden en el ALTA (p. ej. `{ manufacturer_id }` de un modelo)
 */
export const useRegistryMutations = (registry, reload, extra, { onAccess } = {}) => {
  const { form, source } = registry;
  const onAccessRef = useRef(onAccess);
  onAccessRef.current = onAccess;

  // Crea la cuenta de acceso del colaborador recién guardado (contraseña temporal aleatoria, rol fino elegido).
  // El colaborador ya quedó guardado: si el acceso falla se avisa aparte y se puede reintentar desde Gestión de usuarios.
  const createAccess = useCallback(async (payload, access) => {
    const name = form.describe ? form.describe(payload) : payload.full_name;
    const res = await createStaffAccess({ name, email: payload.work_email, roleKey: access.roleKey });
    if (!res.ok) {
      toast({
        title: tx('Colaborador guardado, pero sin acceso'),
        description: res.message || tx('No se pudo crear el acceso. Intenta de nuevo desde Gestión de usuarios.'),
        variant: 'destructive',
      });
      return;
    }
    onAccessRef.current?.(res.access);
  }, [form]);

  const run = useCallback(
    async (values, write, doneText, withAccess = false) => {
      const access = withAccess && form.access && values.__access?.enabled ? values.__access : null
      // `form.derive` completa columnas calculadas (p. ej. el nombre completo a partir de nombre y apellidos)
      const payload = toPayload(form.fields, form.derive ? form.derive(values) : values);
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
      if (access && (!EMAIL_RE.test(String(payload.work_email ?? '').trim()) || !access.roleKey)) {
        toast({
          title: tx('Revisa el formulario'),
          description: tx('Para crear el acceso captura un correo de trabajo válido y elige el rol.'),
          variant: 'destructive',
        });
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
        // `form.describe` arma el texto de la fila (p. ej. nombre y apellidos); si no, el primer campo
        toast({ title: tx(doneText), description: (form.describe ? form.describe(payload) : payload[form.fields[0].key]) || undefined });
        // Campos en otra tabla (p. ej. roles técnicos): la fila ya quedó guardada; si esto falla se avisa aparte
        for (const f of form.fields.filter((x) => x.virtual && x.save)) {
          try {
            await f.save(data[0].id, values[f.key]);
          } catch (virtualError) {
            console.error(`Error guardando ${f.key}:`, virtualError);
            toast({ title: tx(f.saveError ?? 'Guardado, pero faltó una parte'), description: tx('Intenta de nuevo desde Editar.'), variant: 'destructive' });
          }
        }
        if (access) {
          try {
            await createAccess(payload, access);
          } catch (accessError) {
            console.error('Error creando el acceso:', accessError);
            toast({ title: tx('Colaborador guardado, pero sin acceso'), description: tx('No se pudo crear el acceso. Intenta de nuevo desde Gestión de usuarios.'), variant: 'destructive' });
          }
        }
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
    [form, source.table, reload, createAccess],
  );

  const create = useCallback(
    (values) => run(values, (payload) => supabase.from(source.table).insert({ ...payload, ...extra }).select('id'), form?.texts?.created, true),
    [run, source.table, form?.texts?.created, extra],
  );
  const update = useCallback(
    (id, values) =>
      run(values, (payload) => supabase.from(source.table).update(payload).eq('id', id).select('id'), form?.texts?.updated),
    [run, source.table, form?.texts?.updated],
  );

  return { create, update };
};
