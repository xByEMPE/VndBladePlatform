import { useCallback, useEffect, useRef, useState } from 'react';

const PREFIX = 'vnd-draft:';

// Mismo tipo general que el valor inicial (objeto/arreglo/primitivo): evita restaurar un borrador de otra forma.
const sameShape = (a, b) => (Array.isArray(a) ? Array.isArray(b) : typeof a === typeof b && (a === null) === (b === null));

const readDraft = (key, initial, version) => {
  try {
    const raw = localStorage.getItem(PREFIX + key);
    if (!raw) return null;
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed !== 'object' || parsed.version !== version || !('value' in parsed)) return null;
    if (!sameShape(initial, parsed.value)) return null;
    return { value: parsed.value, savedAt: parsed.savedAt ? new Date(parsed.savedAt) : null };
  } catch {
    return null;
  }
};

/**
 * Autoguardado local de un borrador (p. ej. el asistente de Nuevo proyecto). Guarda en localStorage con debounce
 * y recupera al volver a montar. Nunca lanza: sin localStorage, JSON corrupto, otra versión o forma distinta →
 * usa `initial` (y `status` pasa a 'unavailable' si no se puede escribir).
 * @template T
 * @param {string} key
 * @param {T} initial
 * @param {{ version?: number, debounceMs?: number }} [options]
 * @returns {{ value: T, setValue: (next: T | ((prev: T) => T)) => void, savedAt: Date|null, status: 'idle'|'saved'|'unavailable', clear: () => void }}
 */
export const useAutosaveDraft = (key, initial, { version = 1, debounceMs = 400 } = {}) => {
  const [state, setState] = useState(() => {
    const draft = readDraft(key, initial, version);
    return draft
      ? { value: draft.value, savedAt: draft.savedAt, status: 'saved' }
      : { value: initial, savedAt: null, status: 'idle' };
  });
  const timer = useRef(null);
  const latest = useRef(state.value);
  latest.current = state.value;

  useEffect(() => () => clearTimeout(timer.current), []);

  const persist = useCallback(
    (value) => {
      try {
        const savedAt = new Date();
        localStorage.setItem(PREFIX + key, JSON.stringify({ version, value, savedAt: savedAt.toISOString() }));
        setState((s) => ({ ...s, savedAt, status: 'saved' }));
      } catch {
        setState((s) => ({ ...s, status: 'unavailable' }));
      }
    },
    [key, version],
  );

  const setValue = useCallback(
    (next) => {
      const value = typeof next === 'function' ? next(latest.current) : next;
      latest.current = value;
      setState((s) => ({ ...s, value }));
      clearTimeout(timer.current);
      timer.current = setTimeout(() => persist(value), debounceMs);
    },
    [persist, debounceMs],
  );

  const clear = useCallback(() => {
    clearTimeout(timer.current);
    try {
      localStorage.removeItem(PREFIX + key);
    } catch {
      /* sin storage: no hay nada que borrar */
    }
    latest.current = initial;
    setState({ value: initial, savedAt: null, status: 'idle' });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key]);

  return { value: state.value, setValue, savedAt: state.savedAt, status: state.status, clear };
};
