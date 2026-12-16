import { tx } from "@/i18n/tx";
import { useTranslation } from "react-i18next";
import React, { useState, useEffect, useMemo } from "react";
import { MotionConfig } from "framer-motion";
import { LayoutDashboard } from "lucide-react";
import { supabase } from "@/lib/supabase";
import { useRolePermissions } from "@/hooks/useRolePermissions";
import { fetchFilteredProjects } from "@/utils/projectFiltering";
import LoadingSpinner from "@/components/LoadingSpinner";
import PageHeader from "@/components/layout/PageHeader";
import BentoCard from "@/components/ui/BentoCard";
import Reveal from "@/components/ui/Reveal";
import ActiveProjectsMap from "@/components/dashboard/ActiveProjectsMap";
import { parseCoordinates } from "@/lib/coordinates";
import ProjectSummaryPanel from "@/components/dashboard/ProjectSummaryPanel";

/**
 * Posición de cada proyecto: centro (promedio) de las coordenadas válidas de sus turbinas.
 * Los proyectos sin ninguna coordenada quedan con `position: null` (no se dibujan).
 */
const ROMAN = { 1: 'i', 2: 'ii', 3: 'iii', 4: 'iv', 5: 'v', 6: 'vi', 7: 'vii', 8: 'viii', 9: 'ix', 10: 'x' };
// Sin acentos/mayúsculas y con números arábigos finales como romanos ("OAXACA 2" = "OAXACA II").
const normalizeName = (s) =>
  (s || '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().replace(/\s+/g, ' ').trim()
    .replace(/\b(\d{1,2})$/, (m, n) => ROMAN[Number(n)] || m);

const buildProjectPositions = (projects, turbines, farms = []) => {
  // Fuente principal: lat/lon del parque en wind_farms (se une por nombre: projects.wind_farm).
  const farmByName = new Map();
  farms.forEach(f => {
    if (Number.isFinite(f.lat) && Number.isFinite(f.lon)) farmByName.set(normalizeName(f.name), f);
  });
  const byProject = new Map();
  turbines.forEach(t => {
    const pos = parseCoordinates(t.coordinates);
    if (!pos) return;
    const list = byProject.get(t.project_id) || [];
    list.push(pos);
    byProject.set(t.project_id, list);
  });
  return projects.map(p => {
    const pts = byProject.get(p.id) || [];
    const farm = farmByName.get(normalizeName(p.wind_farm));
    const position = (farm && { lat: farm.lat, lon: farm.lon })
      || (pts.length
        ? {
            lat: pts.reduce((s, q) => s + q.lat, 0) / pts.length,
            lon: pts.reduce((s, q) => s + q.lon, 0) / pts.length,
          }
        : null);
    // Datos del parque para la tarjeta del mapa; sin registro en wind_farms se arma con lo que trae el proyecto.
    const farmInfo = position && (farm || { name: p.wind_farm || p.name, turbine_count: p.turbine_count, ...position });
    return { id: p.id, name: p.name, statusLabel: tx(p.status || 'Planeación'), position, farm: farmInfo };
  });
};

// `embedded`: se incrusta dentro de «Mi panel» (sin su propio encabezado ni altura de página completa).
const DashboardPage = ({ role: propRole, embedded = false }) => {
  useTranslation(); // re-renderiza al cambiar de idioma (tx lee el idioma activo)
  const { role: hookRole, isAdmin } = useRolePermissions();

  const effectiveRole = propRole || hookRole;
  const isUserAdmin = effectiveRole === "management" || (typeof isAdmin === "function" ? isAdmin() : false);

  const [loading, setLoading] = useState(true);
  const [allProjects, setAllProjects] = useState([]);
  const [mapItems, setMapItems] = useState([]);

  // Filtro de años
  const [selectedYear, setSelectedYear] = useState(new Date().getFullYear().toString());
  const [availableYears, setAvailableYears] = useState([]);

  useEffect(() => {
    const initDashboard = async () => {
      try {
        setLoading(true);
        const { data: { user } } = await supabase.auth.getUser();

        if (user && effectiveRole) {
          const filteredProjects = await fetchFilteredProjects(user, effectiveRole);
          setAllProjects(filteredProjects);

          // Extraer años únicos para el filtro
          const years = new Set();
          filteredProjects.forEach(p => {
            const dateStr = p.start_date || p.created_at;
            if (dateStr) {
              years.add(new Date(dateStr).getFullYear().toString());
            }
          });

          const sortedYears = Array.from(years).sort((a, b) => b - a);
          setAvailableYears(sortedYears);

          // Si el año actual no está en los datos, por defecto mostrar "Todos" o el más reciente
          if (!sortedYears.includes(new Date().getFullYear().toString()) && sortedYears.length > 0) {
            setSelectedYear(sortedYears[0]);
          }

          // Mapa: cada proyecto activo se ubica en el centro de sus turbinas con coordenadas válidas.
          // Todos los parques asignados al usuario (ya filtrados por permisos), sin importar el estado.
          const active = filteredProjects;
          let turbines = [];
          let farms = [];
          if (active.length > 0) {
            const [turbinesRes, farmsRes] = await Promise.all([
              supabase.from("turbines").select("project_id, coordinates").in("project_id", active.map(p => p.id)),
              supabase.from("wind_farms").select("name, manufacturer, turbine_count, total_capacity_mw, city, ...mx_states(state:name), lat, lon").not("lat", "is", null),
            ]);
            turbines = turbinesRes.data || [];
            farms = farmsRes.data || [];
          }
          setMapItems(buildProjectPositions(active, turbines, farms));
        }
      } catch (error) {
        console.error("Dashboard init error:", error);
      } finally {
        setLoading(false);
      }
    };

    initDashboard();
  }, [effectiveRole]);

  // Cálculos reactivos basados en el filtro de año
  const dashboardData = useMemo(() => {
    const filtered = selectedYear === "Todos"
      ? allProjects
      : allProjects.filter(p => {
          const dateStr = p.start_date || p.created_at;
          return dateStr && new Date(dateStr).getFullYear().toString() === selectedYear;
        });

    const active = filtered.filter(p => p.status !== 'Completado' && p.status !== 'Cancelado');
    const completed = filtered.filter(p => p.status === 'Completado');
    const totalWTG = filtered.reduce((sum, p) => sum + (p.turbine_count || 0), 0);

    return {
      projectStats: {
        total: filtered.length,
        active: active.length,
        completed: completed.length
      },
      turbineStats: {
        total: totalWTG,
        completed: Math.floor(totalWTG * 0.4), // Placeholder para tu RPC
        inProgress: Math.floor(totalWTG * 0.2) // Placeholder
      }
    };
  }, [allProjects, selectedYear]);

  if (loading) {
    return (
      <div className={embedded ? "flex h-64 items-center justify-center" : "flex min-h-[calc(100vh-4rem)] items-center justify-center bg-background"}>
        <LoadingSpinner size="lg" text={tx("Iniciando centro de operaciones...")} />
      </div>
    );
  }

  const { projectStats, turbineStats } = dashboardData;

  return (
    <MotionConfig reducedMotion="user">
      <div className={embedded ? "w-full text-ink" : "min-h-[calc(100vh-4rem)] w-full bg-background p-4 text-ink sm:p-8"}>
        <div className={embedded ? "space-y-6" : "mx-auto max-w-7xl space-y-6"}>

          {/* Encabezado */}
          {embedded ? null : (
          <Reveal>
            {/* El encabezado va dentro de un recuadro (tarjeta bento plana), como en el diseño de referencia */}
            <BentoCard flat className="p-5 sm:p-6">
              <PageHeader
                className="border-b-0 pb-0"
                icon={<LayoutDashboard size={24} />}
                overline={tx("Gestión de activos eólicos")}
                title={isUserAdmin ? tx("Panel principal") : tx("Panel de Cliente")}
                description={isUserAdmin
                  ? tx("Monitorea el progreso de las inspecciones, gestiona equipos y visualiza reportes globales.")
                  : tx("Monitorea el progreso en tiempo real y descarga los reportes de inspección de tus activos.")}
              />
            </BentoCard>
          </Reveal>
          )}

          {/* Resumen de proyectos (Panel principal) */}
          <ProjectSummaryPanel
            isUserAdmin={isUserAdmin}
            selectedYear={selectedYear}
            onYearChange={setSelectedYear}
            availableYears={availableYears}
            projectStats={projectStats}
            turbineStats={turbineStats}
          />

          {/* Mapa de parques eólicos activos */}
          <Reveal delay={0.15}>
            <ActiveProjectsMap items={mapItems} />
          </Reveal>

        </div>
      </div>
    </MotionConfig>
  );
};

export default DashboardPage;
