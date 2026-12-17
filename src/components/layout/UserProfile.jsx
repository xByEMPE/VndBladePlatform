import { tx } from '@/i18n/tx';
import React, { useState, useRef, useEffect } from 'react';
import { useTranslation } from 'react-i18next';
import { useNavigate, useLocation } from 'react-router-dom';
import { User, FileCheck2, ChevronDown, UserPlus, LogOut, Ticket, GitMerge } from 'lucide-react';
import { cn } from '@/lib/utils';
import { GLOW_BUTTON_ACTIVE, GLOW_BUTTON_BASE, GLOW_BUTTON_HOVER } from '@/lib/classes';
import { useOptionalPermissions } from '@/contexts/PermissionsContext';

/**
 * Cápsula interactiva de perfil del navbar con menú desplegable:
 * - Mi perfil: visible para todos los roles autenticados.
 * - Gestión de usuarios (/settings): quien tenga permiso de usuarios (RH y TI) vía `canConfigure`.
 * - «Herramientas de TI» (solo rol 'dev'): Tickets (con el contador de abiertos), Aprobación de cambios (solo el Master Dev),
 *   Gestión de usuarios y Auditoría y registros.
 * - Cerrar sesión: al final, separado; solo si se pasa `onLogout` (abre la confirmación del encabezado).
 * @param {{ email: string, role: string, isDev?: boolean, canConfigure?: boolean, onLogout?: () => void }} props
 */
// Opción del menú: neutra por defecto; azul translúcido solo en hover o cuando la ruta está activa.
const ITEM_BASE =
  'flex w-full cursor-pointer items-center gap-3 rounded-lg border px-3 py-2 text-sm transition-colors';
const itemClass = (active) =>
  `${ITEM_BASE} ${
    active
      ? 'tint-soft border-info/30 bg-info/15 text-info'
      : 'border-transparent text-ink hover:border-info/30 hover:bg-info/15 hover:text-info'
  }`;

/** Contador a la derecha de una opción (p. ej. tickets abiertos). Sin número o en cero no se dibuja. */
const CountBadge = ({ count, label }) =>
  count > 0 ? (
    <span
      aria-label={label}
      className="ml-auto inline-flex h-5 min-w-[1.25rem] items-center justify-center rounded-full bg-brand/20 px-1.5 text-[11px] font-bold leading-none text-brand"
    >
      {count > 99 ? '99+' : count}
    </span>
  ) : null;

const UserProfile = ({ email, role, isDev = false, canConfigure = false, onLogout }) => {
  const { t } = useTranslation('common'); // también re-renderiza al cambiar de idioma
  const [isOpen, setIsOpen] = useState(false);
  const [openTickets, setOpenTickets] = useState(0);
  const menuRef = useRef(null);
  const navigate = useNavigate();
  const { pathname } = useLocation();
  const perms = useOptionalPermissions();
  const canApprove = Boolean(isDev && perms?.can?.('changes:approve'));

  useEffect(() => {
    const handleClickOutside = (event) => {
      if (menuRef.current && !menuRef.current.contains(event.target)) {
        setIsOpen(false);
      }
    };
    const handleEscape = (event) => {
      if (event.key === 'Escape') setIsOpen(false);
    };

    document.addEventListener('mousedown', handleClickOutside);
    document.addEventListener('keydown', handleEscape);
    return () => {
      document.removeEventListener('mousedown', handleClickOutside);
      document.removeEventListener('keydown', handleEscape);
    };
  }, []);

  // Contador de tickets abiertos (solo TI): se vuelve a pedir cada vez que se abre el menú; si falla, no se muestra.
  useEffect(() => {
    if (!isOpen || !isDev) return undefined;
    let cancelled = false;
    import('@/data/repositories/ticketsRepository')
      .then((m) => m.getTicketsRepository().ticketStats())
      .then((s) => !cancelled && setOpenTickets(s.open))
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [isOpen, isDev]);

  const handleNavigate = (path) => {
    setIsOpen(false);
    navigate(path);
  };

  const manageUsers = (
    <button
      type="button"
      role="menuitem"
      onClick={() => handleNavigate('/settings')}
      className={`mt-0.5 ${itemClass(pathname === '/settings')}`}
    >
      <UserPlus className="h-4 w-4" />
      <span>{tx('Gestión de usuarios')}</span>
    </button>
  );

  return (
    <div className="relative" ref={menuRef}>
      <button
        type="button"
        onClick={() => setIsOpen((prev) => !prev)}
        aria-expanded={isOpen}
        aria-haspopup="menu"
        className={cn(
          'flex cursor-pointer items-center gap-2.5 rounded-lg border bg-surface-card px-3 py-1.5',
          GLOW_BUTTON_BASE,
          GLOW_BUTTON_HOVER,
          isOpen && GLOW_BUTTON_ACTIVE,
        )}
      >
        <span
          aria-hidden="true"
          className="flex h-7 w-7 shrink-0 items-center justify-center rounded border border-line-medium bg-surface-panel text-ink-muted"
        >
          <User className="h-3.5 w-3.5" />
        </span>

        <div className="hidden min-w-0 flex-col text-left leading-tight md:flex">
          <span className="truncate text-xs font-semibold tracking-tight text-ink">
            {email}
          </span>
          <span
            data-testid="user-role"
            className="mt-0.5 text-[10px] font-bold uppercase tracking-wider text-info"
          >
            {role}
          </span>
        </div>

        <ChevronDown
          aria-hidden="true"
          className={`h-3.5 w-3.5 shrink-0 text-ink-muted transition-transform duration-150 ${
            isOpen ? 'rotate-180' : ''
          }`}
        />
      </button>

      {isOpen && (
        <div
          role="menu"
          className="absolute right-0 z-50 mt-2 w-64 origin-top-right rounded-xl border border-line-subtle bg-surface-panel p-1.5 shadow-xl"
        >
          {/* Visible para TODOS los usuarios autenticados */}
          <button
            type="button"
            role="menuitem"
            onClick={() => handleNavigate('/profile')}
            className={itemClass(pathname === '/profile')}
          >
            <User className="h-4 w-4" />
            <span>{tx('Mi perfil')}</span>
          </button>

          {/* RH (no dev): Gestión de usuarios va suelta, sin la sección de TI (permiso de usuarios, RN-PER-04) */}
          {canConfigure && !isDev ? manageUsers : null}

          {/* Herramientas de TI: solo rol 'dev' */}
          {isDev && (
            <>
              <div role="separator" className="mx-2 my-1.5 border-t border-line-subtle" />
              <p role="presentation" className="px-3 pb-1 pt-1 text-[10px] font-bold uppercase tracking-wider text-ink-muted">
                {tx('Herramientas de TI')}
              </p>
              <button
                type="button"
                role="menuitem"
                onClick={() => handleNavigate('/ti/tickets')}
                className={itemClass(pathname.startsWith('/ti/tickets'))}
              >
                <Ticket className="h-4 w-4" />
                <span>{tx('Tickets')}</span>
                <CountBadge count={openTickets} label={tx('{{n}} tickets abiertos', { n: openTickets })} />
              </button>
              {canApprove && (
                <button
                  type="button"
                  role="menuitem"
                  onClick={() => handleNavigate('/ti/aprobaciones')}
                  className={`mt-0.5 ${itemClass(pathname.startsWith('/ti/aprobaciones'))}`}
                >
                  <GitMerge className="h-4 w-4" />
                  <span>{tx('Aprobación de cambios')}</span>
                </button>
              )}
              {manageUsers}
              <button
                type="button"
                role="menuitem"
                onClick={() => handleNavigate('/dev/auditoria')}
                className={`mt-0.5 ${itemClass(pathname === '/dev/auditoria')}`}
              >
                <FileCheck2 className="h-4 w-4" />
                <span>{tx('Auditoría y registros')}</span>
              </button>
            </>
          )}

          {/* Cerrar sesión: separado y en rojo sobrio; abre la confirmación del encabezado */}
          {onLogout && (
            <>
              <div role="separator" className="mx-2 my-1.5 border-t border-line-subtle" />
              <button
                type="button"
                role="menuitem"
                onClick={() => {
                  setIsOpen(false);
                  onLogout();
                }}
                className={`${ITEM_BASE} border-transparent text-error-text hover:border-error-border hover:bg-error-bg`}
              >
                <LogOut className="h-4 w-4" />
                <span>{tx('Cerrar sesión')}</span>
              </button>
            </>
          )}
        </div>
      )}
    </div>
  );
};

export default UserProfile;
