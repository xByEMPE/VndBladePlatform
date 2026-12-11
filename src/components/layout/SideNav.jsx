import React, { useMemo, useState } from 'react';
import { NavLink, useLocation } from 'react-router-dom';
import { motion } from 'framer-motion';
import { ChevronDown, LayoutDashboard } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { getVisibleHubs } from '@/config/navigation';
import { useRolePermissions } from '@/hooks/useRolePermissions';
import { usePermissions } from '@/contexts/PermissionsContext';
import { LifeBuoy } from 'lucide-react';
import { FOCUS_RING } from '@/lib/classes';
import { cn } from '@/lib/utils';

// El equipo de TI atiende los tickets: no ve el Portal de soporte (es para quien reporta)
const TI_ROLES = ['ti_lead', 'ti_dev'];

const itemClass =({ isActive }) =>
  cn(
    'flex w-full cursor-pointer items-center gap-3 rounded-lg border px-3 py-2 text-sm transition-all duration-150',
    isActive
      ? 'tint-soft border-info/30 bg-info/15 text-info'
      : 'border-transparent text-ink hover:border-info/30 hover:bg-info/15 hover:text-info',
    FOCUS_RING,
  );

const GroupHeader = ({ icon: Icon, label, open, onToggle, id }) => (
  <button
    type="button"
    onClick={onToggle}
    aria-expanded={open}
    aria-controls={id}
    className={cn(
      'flex w-full items-center justify-between rounded-md px-3 py-2 text-xs font-bold uppercase tracking-wider text-ink hover:bg-line-subtle',
      FOCUS_RING,
    )}
  >
    <span className="flex items-center gap-2">
      <Icon size={14} aria-hidden="true" />
      {label}
    </span>
    <ChevronDown size={14} aria-hidden="true" className={cn('transition-transform', open && 'rotate-180')} />
  </button>
);

const isActivePath = (pathname, to) => (to === '/' ? pathname === '/' : pathname === to || pathname.startsWith(`${to}/`));

const ItemList = ({ items, id }) => (
  <motion.ul
    id={id}
    initial={{ opacity: 0, y: -10, scale: 0.95 }}
    animate={{ opacity: 1, y: 0, scale: 1 }}
    transition={{ duration: 0.15 }}
    className="flex origin-top flex-col gap-1 pl-2"
  >
    {items.map(({ id: itemId, to, label, icon: Icon }) => (
      <li key={itemId}>
        <NavLink to={to} className={itemClass}>
          <Icon size={16} aria-hidden="true" className="shrink-0" />
          {tx(label)}
        </NavLink>
      </li>
    ))}
  </motion.ul>
);

/**
 * Menú lateral por hubs (departamentos): solo aparecen los hubs con al menos una sección permitida; con un solo
  * hub el menú es plano; el hub de la ruta activa abre solo. Al pie, el Portal de soporte.
 */
const SideNav = ({ collapsed = false }) => {
  useTranslation(); // re-renderiza al cambiar de idioma (tx lee el idioma activo)
  const { pathname } = useLocation();
  const { permissions, legacyRole, effectiveRoleKey, can } = usePermissions();
  // Registros del Centro Administrativo permitidos por la base (my_registry_access); mientras se consulta, ninguno.
  const { registries, registriesLoading } = useRolePermissions();
  const [toggled, setToggled] = useState({});

  const hubs = useMemo(
    () =>
      getVisibleHubs({
        permissions,
        legacyRole,
        roleKey: effectiveRoleKey,
        registryIds: registriesLoading ? [] : registries,
      }),
    [permissions, legacyRole, effectiveRoleKey, registries, registriesLoading],
  );
  const flat = hubs.length === 1;
  const activeHubId = hubs.find((hub) => hub.items.some((item) => isActivePath(pathname, item.to)))?.id;
  const isOpen = (hubId) => flat || (toggled[hubId] ?? (hubId === activeHubId || hubs.length <= 3));

  return (
    <aside
      aria-label={tx('Menú principal')}
      aria-hidden={collapsed || undefined}
      className={cn(
        'sticky top-16 flex h-[calc(100vh-4rem)] shrink-0 flex-col gap-2 overflow-y-auto border-r border-line-subtle bg-surface-panel transition-[width,padding] duration-200',
        collapsed ? 'w-0 overflow-hidden border-r-0 p-0' : 'w-64 p-3',
      )}
    >
      <NavLink to="/" end className={itemClass}>
        <LayoutDashboard size={16} aria-hidden="true" className="shrink-0" />
        {tx('Mi panel')}
      </NavLink>

      {hubs.map((hub) => {
        const listId = `nav-hub-${hub.id}`;
        const open = isOpen(hub.id);
        if (flat) return <ItemList key={hub.id} id={listId} items={hub.items} />;
        return (
          <div key={hub.id} className="flex flex-col gap-1">
            <GroupHeader
              id={listId}
              icon={hub.icon}
              label={tx(hub.label)}
              open={open}
              onToggle={() => setToggled((prev) => ({ ...prev, [hub.id]: !open }))}
            />
            {open && <ItemList id={listId} items={hub.items} />}
          </div>
        );
      })}

      {can('tickets:report') && !TI_ROLES.includes(effectiveRoleKey) ? (
        <div className="mt-auto pt-2">
          <NavLink to="/soporte" className={itemClass}>
            <LifeBuoy size={16} aria-hidden="true" className="shrink-0" />
            {tx('Portal de soporte')}
          </NavLink>
        </div>
      ) : null}
    </aside>
  );
};

export default SideNav;
