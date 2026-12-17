import React from 'react';
import { tx } from '@/i18n/tx';
import { Field, TextField } from '@/components/projects/formKit';
import { INPUT } from '@/lib/classes';
import { cn } from '@/lib/utils';
import TechnicianRolesField from './TechnicianRolesField';

/**
 * Valores iniciales del formulario: los `defaults` del registro, o los de una fila existente (NULL como texto vacío).
 * Los campos `virtual` no son columnas de la tabla (p. ej. roles técnicos en su tabla hija): su valor sale de `fromRow`.
 */
export const formValues = (form, row) =>
  Object.fromEntries(
    form.fields.map((f) => [
      f.key,
      f.virtual ? (f.fromRow?.(row) ?? {}) : row ? String(row[f.key] ?? '') : (form.defaults?.[f.key] ?? ''),
    ]),
  );

/**
 * Campos del formulario de un registro (alta y edición comparten el mismo). Las etiquetas salen de las columnas.
 * Tipos de campo: texto (por defecto), 'email', 'tel', 'date', 'textarea', 'number', 'integer', 'select' y 'boolean' (ambos con las
 * `options` de la columna), 'relation' (elige una fila de otra tabla: sus opciones llegan en `relations`) y
 * 'technicianRoles' (roles técnicos de un colaborador; depende del puesto elegido en el campo `positionKey`).
 * `wide` ocupa las dos columnas (el nombre y los textarea siempre la ocupan).
 * @param {{
 *   idPrefix: string, form: import('@/config/adminRegistries').RegistryForm,
 *   columns: Array<import('@/config/adminRegistries').RegistryColumn>,
 *   values: Record<string, string>, onChange: (key: string, value: string) => void,
 *   relations?: Record<string, Array<{ id: string, label: string }>>, excludeId?: string,
 *   suggestions?: Record<string, string[]>
 * }} props
 * `suggestions` (clave de campo -> valores) alimenta una lista de sugerencias en los campos de texto con `suggest`.
 * `excludeId` quita esa fila de las opciones de 'relation' (una fila no puede ser su propio jefe directo).
 */
const RegistryForm = ({ idPrefix, form, columns, values, onChange, relations = {}, excludeId, suggestions = {} }) => {
  const visible = form.fields.filter((f) => !f.hidden);
  // Con `groups` los campos se agrupan bajo un título; sin ellos, una sola cuadrícula como siempre.
  const groups = form.groups
    ? form.groups.map((g) => ({ title: g.title, fields: g.fields.map((k) => visible.find((f) => f.key === k)).filter(Boolean) }))
    : [{ title: null, fields: visible }];
  return (
    <div className="space-y-6">
      {groups.map((g) => (
        <fieldset key={g.title ?? 'all'} className="min-w-0 space-y-3 border-0 p-0">
          {g.title ? <legend className="mb-3 text-xs font-semibold uppercase tracking-wider text-ink-muted">{tx(g.title)}</legend> : null}
          <FieldsGrid fields={g.fields} {...{ idPrefix, columns, values, onChange, relations, excludeId, suggestions }} />
        </fieldset>
      ))}
    </div>
  );
};

const FieldsGrid = ({ fields, idPrefix, columns, values, onChange, relations, excludeId, suggestions }) => (
  <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
    {fields.map(({ key, input = 'text', required, wide, relation, suggest, positionKey }) => {
      if (input === 'technicianRoles') {
        return (
          <TechnicianRolesField key={key} idPrefix={idPrefix} value={values[key]} onChange={(v) => onChange(key, v)} positionId={values[positionKey]} />
        );
      }
      const col = columns.find((c) => c.key === key);
      const id = `${idPrefix}-${key}`;
      const label = tx(col.label);
      const span = wide || input === 'textarea' || key === 'name' ? 'sm:col-span-2' : undefined;
      const set = (e) => onChange(key, e.target.value);
      if (input === 'textarea') {
        return (
          <Field key={key} id={id} label={label} required={required} className={span}>
            <textarea id={id} rows={3} value={values[key] ?? ''} onChange={set} required={required} className={cn(INPUT, 'h-auto min-h-[5rem] py-2')} />
          </Field>
        );
      }
      if (input === 'select' || input === 'boolean') {
        return (
          <Field key={key} id={id} label={label} required={required} className={span}>
            <select id={id} value={values[key] ?? ''} onChange={set} required={required} className={INPUT}>
              {Object.entries(col.options ?? {}).map(([value, text]) => (
                <option key={value} value={value}>
                  {tx(text)}
                </option>
              ))}
            </select>
          </Field>
        );
      }
      if (input === 'relation') {
        return (
          <Field key={key} id={id} label={label} required={required} className={span}>
            <select id={id} value={values[key] ?? ''} onChange={set} required={required} className={INPUT}>
              <option value="">{tx(relation.empty)}</option>
              {(relations[key] ?? []).filter((o) => o.id !== excludeId).map((o) => (
                <option key={o.id} value={o.id}>
                  {o.label}
                </option>
              ))}
            </select>
          </Field>
        );
      }
      if (input === 'number' || input === 'integer') {
        const whole = input === 'integer';
        return (
          <Field key={key} id={id} label={label} required={required} className={span}>
            <input
              id={id}
              type="number"
              inputMode={whole ? 'numeric' : 'decimal'}
              step={whole ? '1' : 'any'}
              min="0"
              value={values[key] ?? ''}
              onChange={set}
              required={required}
              className={INPUT}
            />
          </Field>
        );
      }
      const type = input === 'email' || input === 'tel' || input === 'date' ? input : 'text';
      const options = suggest ? (suggestions[key] ?? []) : [];
      return (
        <React.Fragment key={key}>
          <TextField id={id} label={label} type={type} value={values[key]} onChange={(v) => onChange(key, v)} required={required} className={span} list={options.length ? `${id}-list` : undefined} />
          {options.length > 0 && (
            <datalist id={`${id}-list`}>
              {options.map((o) => (
                <option key={o} value={o} />
              ))}
            </datalist>
          )}
        </React.Fragment>
      );
    })}
  </div>
);

export default RegistryForm;
