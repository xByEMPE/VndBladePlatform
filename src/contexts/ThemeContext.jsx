import React, { createContext, useCallback, useContext, useEffect, useMemo, useState } from 'react';

export const THEME_STORAGE_KEY = 'vnd-theme';
const DEFAULT_THEME = 'dark';

const isTheme = (v) => v === 'dark' || v === 'light';

/** Lee el tema guardado; oscuro por defecto (ignora el modo del sistema operativo). */
export const readStoredTheme = () => {
  try {
    const v = window.localStorage.getItem(THEME_STORAGE_KEY);
    return isTheme(v) ? v : DEFAULT_THEME;
  } catch {
    return DEFAULT_THEME;
  }
};

/** Aplica el tema al <html>: clase `light` solo en modo claro. */
export const applyTheme = (theme) => {
  document.documentElement.classList.toggle('light', theme === 'light');
};

const ThemeContext = createContext({ theme: DEFAULT_THEME, toggleTheme: () => {} });

export const ThemeProvider = ({ children }) => {
  const [theme, setTheme] = useState(readStoredTheme);

  useEffect(() => {
    applyTheme(theme);
    try {
      window.localStorage.setItem(THEME_STORAGE_KEY, theme);
    } catch {
      /* almacenamiento no disponible: el tema solo dura la sesión */
    }
  }, [theme]);

  const toggleTheme = useCallback(() => {
    setTheme((t) => (t === 'dark' ? 'light' : 'dark'));
  }, []);

  const value = useMemo(() => ({ theme, toggleTheme }), [theme, toggleTheme]);
  return <ThemeContext.Provider value={value}>{children}</ThemeContext.Provider>;
};

export const useTheme = () => useContext(ThemeContext);
