import React from 'react';
import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { renderHook, act, render, screen } from '@testing-library/react';
import '@/i18n/i18n';
import { useAutosaveDraft } from './useAutosaveDraft';
import AutosaveIndicator from '@/components/ui/AutosaveIndicator';

const KEY = 'vnd-draft:wizard';

beforeEach(() => {
  vi.useFakeTimers();
  localStorage.clear();
});
afterEach(() => {
  vi.useRealTimers();
  vi.restoreAllMocks();
});

describe('useAutosaveDraft', () => {
  it('guarda tras el debounce y recupera al montar de nuevo', () => {
    const first = renderHook(() => useAutosaveDraft('wizard', { name: '' }, { debounceMs: 300 }));
    act(() => first.result.current.setValue({ name: 'PE nuevo' }));
    expect(localStorage.getItem(KEY)).toBeNull();
    act(() => { vi.advanceTimersByTime(300); });
    expect(JSON.parse(localStorage.getItem(KEY)).value).toEqual({ name: 'PE nuevo' });
    expect(first.result.current.status).toBe('saved');
    first.unmount();

    const second = renderHook(() => useAutosaveDraft('wizard', { name: '' }));
    expect(second.result.current.value).toEqual({ name: 'PE nuevo' });
    expect(second.result.current.savedAt).toBeInstanceOf(Date);
  });

  it('acepta una función actualizadora', () => {
    const { result } = renderHook(() => useAutosaveDraft('wizard', { step: 1, n: 0 }));
    act(() => result.current.setValue((prev) => ({ ...prev, n: prev.n + 1 })));
    expect(result.current.value).toEqual({ step: 1, n: 1 });
  });

  it('versión distinta descarta el borrador', () => {
    localStorage.setItem(KEY, JSON.stringify({ version: 1, value: { name: 'viejo' }, savedAt: new Date().toISOString() }));
    const { result } = renderHook(() => useAutosaveDraft('wizard', { name: '' }, { version: 2 }));
    expect(result.current.value).toEqual({ name: '' });
    expect(result.current.savedAt).toBeNull();
  });

  it('JSON corrupto o de forma inesperada → initial, sin lanzar', () => {
    localStorage.setItem(KEY, '{no es json');
    expect(renderHook(() => useAutosaveDraft('wizard', { a: 1 })).result.current.value).toEqual({ a: 1 });
    localStorage.setItem(KEY, JSON.stringify({ version: 1, value: 'texto' }));
    expect(renderHook(() => useAutosaveDraft('wizard', { a: 1 })).result.current.value).toEqual({ a: 1 });
    localStorage.setItem(KEY, JSON.stringify(null));
    expect(renderHook(() => useAutosaveDraft('wizard', { a: 1 })).result.current.value).toEqual({ a: 1 });
  });

  it('localStorage que lanza → status unavailable sin excepción y el valor sigue en memoria', () => {
    vi.spyOn(Storage.prototype, 'getItem').mockImplementation(() => { throw new Error('bloqueado'); });
    vi.spyOn(Storage.prototype, 'setItem').mockImplementation(() => { throw new Error('bloqueado'); });
    const { result } = renderHook(() => useAutosaveDraft('wizard', { a: 1 }, { debounceMs: 10 }));
    act(() => result.current.setValue({ a: 2 }));
    act(() => { vi.advanceTimersByTime(20); });
    expect(result.current.status).toBe('unavailable');
    expect(result.current.value).toEqual({ a: 2 });
  });

  it('clear() borra el borrador y vuelve al valor inicial', () => {
    const { result } = renderHook(() => useAutosaveDraft('wizard', { a: 1 }, { debounceMs: 10 }));
    act(() => result.current.setValue({ a: 9 }));
    act(() => { vi.advanceTimersByTime(20); });
    act(() => result.current.clear());
    expect(localStorage.getItem(KEY)).toBeNull();
    expect(result.current.value).toEqual({ a: 1 });
    expect(result.current.status).toBe('idle');
  });

  it('clear() cancela un guardado pendiente (no revive el borrador)', () => {
    const { result } = renderHook(() => useAutosaveDraft('wizard', { a: 1 }, { debounceMs: 300 }));
    act(() => result.current.setValue({ a: 5 }));
    act(() => result.current.clear());
    act(() => { vi.advanceTimersByTime(500); });
    expect(localStorage.getItem(KEY)).toBeNull();
  });
});

describe('AutosaveIndicator', () => {
  const now = new Date('2026-12-10T12:00:10Z');

  it('formatea hace N s y hace N min', () => {
    const { rerender } = render(<AutosaveIndicator savedAt={new Date('2026-12-10T12:00:07Z')} status="saved" now={now} />);
    expect(screen.getByText('Guardado en este equipo · hace 3 s')).toBeInTheDocument();
    rerender(<AutosaveIndicator savedAt={new Date('2026-12-10T11:56:10Z')} status="saved" now={now} />);
    expect(screen.getByText('Guardado en este equipo · hace 4 min')).toBeInTheDocument();
  });

  it('unavailable avisa que no se guarda', () => {
    render(<AutosaveIndicator savedAt={null} status="unavailable" now={now} />);
    expect(screen.getByText('Sin guardar en este equipo')).toBeInTheDocument();
  });

  it('sin guardado todavía explica que se guardará al escribir', () => {
    render(<AutosaveIndicator savedAt={null} status="idle" now={now} />);
    expect(screen.getByText(/se guarda en este equipo/i)).toBeInTheDocument();
  });
});
