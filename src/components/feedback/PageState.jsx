import React from 'react';
import { AlertTriangle } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { BTN_DANGER } from '@/lib/classes';

/**
 * Elige qué mostrar según el estado de la pantalla: cargando (skeleton), vacío, error (banner con
 * Reintentar; con `keepPrevious` conserva el contenido) o listo (children). «Sin permiso» y «sin conexión»
 * viven en PermissionGuard y OfflineBanner.
 * @param {{
 *   status: 'loading'|'empty'|'error'|'ready', skeleton: React.ReactNode, empty: React.ReactNode,
 *   error?: string, onRetry?: () => void, keepPrevious?: boolean, children?: React.ReactNode
 * }} props
 */
const PageState = ({ status, skeleton, empty, error, onRetry, keepPrevious = false, children }) => {
  useTranslation(); // re-renderiza al cambiar de idioma
  if (status === 'loading') return <div role="status" aria-label={tx('Cargando')}>{skeleton}</div>;
  if (status === 'empty') return <>{empty}</>;
  if (status === 'error') {
    return (
      <>
        <div
          role="alert"
          className="mb-4 flex flex-wrap items-center gap-3 rounded-lg border border-error-border bg-error-bg px-4 py-3 text-sm text-error-text"
        >
          <AlertTriangle size={16} aria-hidden="true" className="shrink-0" />
          <span className="min-w-0 flex-1">{error || tx('No se pudo cargar la información.')}</span>
          {onRetry && (
            <button type="button" onClick={onRetry} className={`${BTN_DANGER} h-9 px-3 text-xs sm:h-9`}>
              {tx('Reintentar')}
            </button>
          )}
        </div>
        {keepPrevious ? children : null}
      </>
    );
  }
  return <>{children}</>;
};

export default PageState;
