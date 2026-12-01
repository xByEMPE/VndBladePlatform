import React from 'react';
import { tx } from '@/i18n/tx';
import { Field, TextField } from '@/components/projects/formKit';
import { INPUT } from '@/lib/classes';
import { cn } from '@/lib/utils';

/** Valores iniciales del formulario: los `defaults` del registro, o los de una fila existente (NULL como texto vacío). */
export const formValues = (form, row) =>
  Object.fromEntries(form.fields.map(({ key }) => [key, row ? String(row[key] ?? '') : (form.defaults?.[key] ?? '')]));

/**
 * Campos del formulario de un registro (alta y edición comparten el mismo). Las etiquetas salen de las columnas.
 * @param {{
 *   idPrefix: string, form: import('@/config/adminRegistries').RegistryForm,
 *   columns: Array<import('@/config/adminRegistries').RegistryColumn>,
 *   values: Record<string, string>, onChange: (key: string, value: string) => void
 * }} props
 */
const RegistryForm = ({ idPrefix, form, columns, values, onChange }) => (
  <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
    {form.fields.map(({ key, input = 'text', required }) => {
      const col = columns.find((c) => c.key === key);
      const id = `${idPrefix}-${key}`;
      const label = tx(col.label);
      const wide = input === 'textarea' ? 'sm:col-span-2' : undefined;
      if (input === 'textarea') {
        return (
          <Field key={key} id={id} label={label} required={required} className={wide}>
            <textarea
              id={id}
              rows={3}
              value={values[key] ?? ''}
              onChange={(e) => onChange(key, e.target.value)}
              required={required}
              className={cn(INPUT, 'h-auto min-h-[5rem] py-2')}
            />
          </Field>
        );
      }
      if (input === 'select') {
        return (
          <Field key={key} id={id} label={label} required={required}>
            <select id={id} value={values[key] ?? ''} onChange={(e) => onChange(key, e.target.value)} required={required} className={INPUT}>
              {Object.entries(col.options ?? {}).map(([value, text]) => (
                <option key={value} value={value}>
                  {tx(text)}
                </option>
              ))}
            </select>
          </Field>
        );
      }
      return (
        <TextField key={key} id={id} label={label} value={values[key]} onChange={(v) => onChange(key, v)} required={required} className={key === 'name' ? 'sm:col-span-2' : undefined} />
      );
    })}
  </div>
);

export default RegistryForm;
