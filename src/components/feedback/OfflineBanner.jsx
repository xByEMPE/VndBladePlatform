import React from 'react';
import { WifiOff } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { useOnlineStatus } from '@/hooks/useOnlineStatus';

/** Banner superior sin conexión. Los formularios siguen guardando localmente. */
const OfflineBanner = () => {
  useTranslation();
  const online = useOnlineStatus();
  if (online) return null;
  return (
    <div
      role="status"
      className="mb-4 flex items-center gap-2.5 rounded-lg border border-status-alert/35 bg-status-alert/10 px-3.5 py-2.5 text-sm text-status-alert"
    >
      <WifiOff size={16} aria-hidden="true" className="shrink-0" />
      {tx('Sin conexión. Lo que captures se guarda en este equipo y se envía al reconectar.')}
    </div>
  );
};

export default OfflineBanner;
