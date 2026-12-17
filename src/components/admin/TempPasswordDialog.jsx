import React, { useState } from 'react';
import { Copy, Check } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { ROLE_LABELS } from '@/lib/permissions/catalog';
import { BTN_PRIMARY, BTN_SECONDARY } from '@/lib/classes';
import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
} from '@/components/ui/alert-dialog';

/**
 * Se muestra UNA vez al crear un acceso: correo, rol y contraseña temporal para pasársela a la persona. Al cerrarlo la
 * contraseña ya no se puede volver a ver (solo existe en esta pantalla).
 * @param {{ access: { name: string, email: string, password: string, roleKey: string } | null, onClose: () => void }} props
 */
const TempPasswordDialog = ({ access, onClose }) => {
  useTranslation(); // re-renderiza al cambiar de idioma
  const [copied, setCopied] = useState(false);
  if (!access) return null;

  const copy = async () => {
    try {
      await navigator.clipboard.writeText(access.password);
      setCopied(true);
    } catch {
      setCopied(false); // sin portapapeles: la persona la copia a mano del recuadro
    }
  };

  return (
    <AlertDialog open onOpenChange={(open) => !open && onClose()}>
      <AlertDialogContent>
        <AlertDialogHeader>
          <AlertDialogTitle>{tx('Acceso creado')}</AlertDialogTitle>
          <AlertDialogDescription>
            {tx('Pásale estos datos a {{name}}. La contraseña no se vuelve a mostrar; puede cambiarla desde su perfil.', { name: access.name })}
          </AlertDialogDescription>
        </AlertDialogHeader>
        <dl className="space-y-3 text-sm">
          <div>
            <dt className="text-xs font-semibold uppercase tracking-wider text-ink-muted">{tx('Correo')}</dt>
            <dd className="break-all text-ink">{access.email}</dd>
          </div>
          <div>
            <dt className="text-xs font-semibold uppercase tracking-wider text-ink-muted">{tx('Rol')}</dt>
            <dd className="text-ink">{tx(ROLE_LABELS[access.roleKey] ?? access.roleKey)}</dd>
          </div>
          <div>
            <dt className="text-xs font-semibold uppercase tracking-wider text-ink-muted">{tx('Contraseña temporal')}</dt>
            <dd className="flex items-center gap-2">
              <code data-testid="temp-password" className="select-all rounded-md border border-line-subtle bg-surface-card px-3 py-2 font-mono text-base text-ink">
                {access.password}
              </code>
              <button type="button" onClick={copy} className={BTN_SECONDARY}>
                {copied ? <Check size={15} aria-hidden="true" /> : <Copy size={15} aria-hidden="true" />}
                {copied ? tx('Copiada') : tx('Copiar')}
              </button>
            </dd>
          </div>
        </dl>
        <AlertDialogFooter>
          <AlertDialogAction onClick={onClose} className={BTN_PRIMARY}>
            {tx('Listo, ya la copié')}
          </AlertDialogAction>
        </AlertDialogFooter>
      </AlertDialogContent>
    </AlertDialog>
  );
};

export default TempPasswordDialog;
