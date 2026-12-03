import { useTranslation } from "react-i18next";
import { tx } from "@/i18n/tx";
import React from 'react';
import { ImageIcon, Loader, AlertCircle } from 'lucide-react';

const ImagePlaceholder = ({ 
  state = 'loading', // 'loading', 'error', 'empty'
  className = '',
  message = '',
  showRetry = false,
  onRetry = null,
  ...props 
}) => {
  useTranslation();
  const baseClasses = `flex flex-col items-center justify-center ${className}`;

  if (state === 'loading') {
    return (
      <div className={`${baseClasses} bg-surface-card animate-pulse`} {...props}>
        <Loader className="w-6 h-6 text-ink-muted animate-spin mb-2" />
        <span className="text-xs text-ink-muted">{tx("Cargando imagen...")}</span>
      </div>
    );
  }

  if (state === 'error') {
    return (
      <div className={`${baseClasses} bg-error-bg border-2 border-dashed border-error-border`} {...props}>
        <AlertCircle className="w-6 h-6 text-error-text mb-2" />
        <span className="text-xs text-error-text mb-2 text-center">
          {message || tx("Error al cargar imagen")}
        </span>
        {showRetry && onRetry && (
          <button
            onClick={onRetry}
            className="text-xs border border-error-border bg-error-bg text-error-text px-2 py-1 rounded hover:bg-error-border/40 transition-colors"
          >
            {tx("Reintentar")}
          </button>
        )}
      </div>
    );
  }

  // state === 'empty'
  return (
    <div className={`${baseClasses} bg-surface-card border-2 border-dashed border-line-subtle`} {...props}>
      <ImageIcon className="w-6 h-6 text-ink-muted mb-2" />
      <span className="text-xs text-ink-muted text-center">
        {message || tx("Sin imágenes disponibles")}
      </span>
    </div>
  );
};

export default ImagePlaceholder;

