import { useCallback, useEffect, useState } from 'react';
import { getProjectsRepository } from '@/data/repositories/projectsRepository';

/**
 * Carga una página de proyectos de un grupo. Ante un error conserva las filas previas (el banner ofrece Reintentar).
 * @param {Parameters<ReturnType<typeof getProjectsRepository>['listProjects']>[0]} params
 * @param {boolean} [enabled]
 * @returns {{ status: 'loading'|'ready'|'error', rows: object[], total: number, error: string, reload: () => void }}
 */
export const useProjectList = (params, enabled = true) => {
  const [state, setState] = useState({ status: 'loading', rows: [], total: 0, error: '' });
  const [nonce, setNonce] = useState(0);
  const key = JSON.stringify(params);

  useEffect(() => {
    if (!enabled) return undefined;
    let cancelled = false;
    setState((s) => ({ ...s, status: 'loading', error: '' }));
    getProjectsRepository()
      .listProjects(JSON.parse(key))
      .then(({ rows, total }) => {
        if (!cancelled) setState({ status: 'ready', rows, total, error: '' });
      })
      .catch((e) => {
        if (!cancelled) setState((s) => ({ ...s, status: 'error', error: e?.message || '' }));
      });
    return () => {
      cancelled = true;
    };
  }, [key, enabled, nonce]);

  const reload = useCallback(() => setNonce((n) => n + 1), []);
  return { ...state, reload };
};
