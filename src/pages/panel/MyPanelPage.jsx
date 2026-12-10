import React, { Suspense, lazy, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { tx, dateLocale } from '@/i18n/tx';
import { usePermissions } from '@/contexts/PermissionsContext';
import { ROLE_LABELS } from '@/lib/permissions/catalog';
import DashboardTemplate from '@/components/templates/DashboardTemplate';
import RoleChip from '@/components/ui/RoleChip';
import ServiceLineBadge from '@/components/ui/ServiceLineBadge';
import { Tabs, TabsList, TabsTrigger, TabsContent } from '@/components/ui/tabs';
import OfflineBanner from '@/components/feedback/OfflineBanner';
import Skeleton from '@/components/feedback/Skeleton';
import { PANEL_BY_ROLE, isMonday } from './panelSections';
import { SECTIONS } from './sectionRegistry';
import { useToday } from './useToday';

// El panel de siempre (mapa de parques y resumen de proyectos): solo se carga al abrir su pestaña.
const MapDashboard = lazy(() => import('@/pages/DashboardPage'));

const TAB_TRIGGER =
  'rounded-none border-b-2 border-transparent bg-transparent px-3 py-2.5 text-sm font-medium text-ink-muted shadow-none data-[state=active]:border-brand data-[state=active]:bg-transparent data-[state=active]:font-semibold data-[state=active]:text-ink data-[state=active]:shadow-none hover:text-ink';

const longDate = (date) => {
  const text = date.toLocaleDateString(dateLocale(), { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' });
  return text.charAt(0).toUpperCase() + text.slice(1);
};

const MapFallback = () => <Skeleton lines={8} className="p-8" />;

const TI_ROLES = ['ti_lead', 'ti_dev'];

/**
 * Mi panel (`/`): el contenido definido para el rol, con «Requiere tu atención» primero y después el seguimiento.
 * Solo TI tiene además una pestaña con el panel de siempre (mapa de proyectos). Un rol sin panel definido ve ese panel.
 */
const MyPanelPage = () => {
  useTranslation();
  const { loading, effectiveRoleKey, legacyRole } = usePermissions();
  const today = useToday();
  const [tab, setTab] = useState('panel');

  if (loading) {
    return (
      <div role="status" aria-label={tx('Cargando')}>
        <Skeleton lines={8} className="p-8" />
      </div>
    );
  }

  const config = PANEL_BY_ROLE[effectiveRoleKey];
  if (!config) {
    return (
      <Suspense fallback={<MapFallback />}>
        <MapDashboard />
      </Suspense>
    );
  }

  const visible = (ids) => ids.filter((id) => id !== 'planner_weekly_monday' || isMonday(today));
  const render = (id) => {
    const Section = SECTIONS[id];
    return <Section key={id} roleKey={effectiveRoleKey} line={config.line} />;
  };
  const attention = visible(config.attention);
  const follow = visible(config.follow);

  const panel = (
    <DashboardTemplate
      header={{
        title: tx('Mi panel'),
        subtitle: longDate(today),
        actions: (
          <>
            <RoleChip role={legacyRole ?? ''} label={tx(ROLE_LABELS[effectiveRoleKey])} />
            {config.line ? <ServiceLineBadge line={config.line} /> : null}
          </>
        ),
      }}
      attention={attention.length > 0 ? <div className="grid gap-4">{attention.map(render)}</div> : null}
    >
      <OfflineBanner />
      {follow.length > 0 ? <div className="grid gap-4">{follow.map(render)}</div> : null}
      {config.map ? (
        <Suspense fallback={<MapFallback />}>
          <MapDashboard embedded />
        </Suspense>
      ) : null}
    </DashboardTemplate>
  );

  // Un solo panel por rol. TI conserva además el mapa de proyectos de siempre, en su propia pestaña.
  if (!TI_ROLES.includes(effectiveRoleKey)) return panel;

  return (
    <Tabs value={tab} onValueChange={setTab}>
      <div className="px-4 pt-4 sm:px-6 lg:px-8">
        <TabsList className="h-auto justify-start gap-1 rounded-none border-b border-line-subtle bg-transparent p-0">
          <TabsTrigger value="panel" className={TAB_TRIGGER}>
            {tx('Mi panel')}
          </TabsTrigger>
          <TabsTrigger value="map" className={TAB_TRIGGER}>
            {tx('Mapa de proyectos')}
          </TabsTrigger>
        </TabsList>
      </div>
      <TabsContent value="panel" className="mt-0">
        {panel}
      </TabsContent>
      <TabsContent value="map" className="mt-0">
        <Suspense fallback={<MapFallback />}>
          <MapDashboard />
        </Suspense>
      </TabsContent>
    </Tabs>
  );
};

export default MyPanelPage;
