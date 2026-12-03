-- prod_04 · BORRADOR (no aplicado) · políticas RLS de los registros en PRODUCCIÓN (yhmhpxwnxcbpouyoxarr).
-- Fuente: pg_policies de pruebas (tddtfhmkjlpbcqtahcgf), 2026-12-02. Se aplica INMEDIATAMENTE después de prod_03
-- (con RLS activado y sin políticas, nadie accede por la API). Requiere prod_02 (can_access_registry, is_staff).
--
-- Escritura: private.can_access_registry('<registro>') (según el sub-rol; dev ve los 11). Lectura: is_staff().
-- Siguen con is_admin() (sin cambios): instruments, pilots, project_farms, app-releases.
-- Nota: components usa el registro 'servicios' en pruebas (no 'componentes'); se replica tal cual. Con la matriz actual
-- administrative y dev tienen ambos, así que no hay diferencia práctica.

BEGIN;

-- ============================== Tablas nuevas ==============================
-- Escritura (FOR ALL) por registro
CREATE POLICY collaborators_admin_write ON public.collaborators FOR ALL
  USING ((SELECT private.can_access_registry('rh'))) WITH CHECK ((SELECT private.can_access_registry('rh')));
CREATE POLICY job_positions_admin_write ON public.job_positions FOR ALL
  USING ((SELECT private.can_access_registry('rh'))) WITH CHECK ((SELECT private.can_access_registry('rh')));
CREATE POLICY company_contacts_admin_write ON public.company_contacts FOR ALL
  USING ((SELECT private.can_access_registry('cliente'))) WITH CHECK ((SELECT private.can_access_registry('cliente')));
CREATE POLICY components_admin_write ON public.components FOR ALL
  USING ((SELECT private.can_access_registry('servicios'))) WITH CHECK ((SELECT private.can_access_registry('servicios')));
CREATE POLICY services_admin_write ON public.services FOR ALL
  USING ((SELECT private.can_access_registry('servicios'))) WITH CHECK ((SELECT private.can_access_registry('servicios')));
CREATE POLICY manufacturers_admin_write ON public.manufacturers FOR ALL
  USING ((SELECT private.can_access_registry('fabricantes'))) WITH CHECK ((SELECT private.can_access_registry('fabricantes')));
CREATE POLICY manufacturer_models_admin_write ON public.manufacturer_models FOR ALL
  USING ((SELECT private.can_access_registry('fabricantes'))) WITH CHECK ((SELECT private.can_access_registry('fabricantes')));
CREATE POLICY materials_admin_write ON public.materials FOR ALL
  USING ((SELECT private.can_access_registry('materiales'))) WITH CHECK ((SELECT private.can_access_registry('materiales')));
CREATE POLICY vehicles_admin_write ON public.vehicles FOR ALL
  USING ((SELECT private.can_access_registry('vehiculos'))) WITH CHECK ((SELECT private.can_access_registry('vehiculos')));
CREATE POLICY wfc_admin_write ON public.wind_farm_clients FOR ALL
  USING ((SELECT private.can_access_registry('pe'))) WITH CHECK ((SELECT private.can_access_registry('pe')));
CREATE POLICY projects_backoffice_admin_write ON public.projects_backoffice FOR ALL
  USING ((SELECT private.can_access_registry('proyectos'))) WITH CHECK ((SELECT private.can_access_registry('proyectos')));
CREATE POLICY project_role_events_admin_write ON public.project_role_events FOR ALL
  USING ((SELECT private.can_access_registry('proyectos'))) WITH CHECK ((SELECT private.can_access_registry('proyectos')));
CREATE POLICY project_teams_admin_write ON public.project_teams FOR ALL
  USING ((SELECT private.can_access_registry('proyectos'))) WITH CHECK ((SELECT private.can_access_registry('proyectos')));
CREATE POLICY project_technicians_admin_write ON public.project_technicians FOR ALL
  USING ((SELECT private.can_access_registry('proyectos'))) WITH CHECK ((SELECT private.can_access_registry('proyectos')));
CREATE POLICY project_turbines_admin_write ON public.project_turbines FOR ALL
  USING ((SELECT private.can_access_registry('proyectos'))) WITH CHECK ((SELECT private.can_access_registry('proyectos')));
CREATE POLICY project_wind_farms_admin_write ON public.project_wind_farms FOR ALL
  USING ((SELECT private.can_access_registry('proyectos'))) WITH CHECK ((SELECT private.can_access_registry('proyectos')));

-- Lectura: personal (collaborators no tiene política de lectura en pruebas: solo la ve quien puede escribir RH)
CREATE POLICY company_contacts_select ON public.company_contacts FOR SELECT USING (private.is_staff());
CREATE POLICY components_select ON public.components FOR SELECT USING (private.is_staff());
CREATE POLICY job_positions_select ON public.job_positions FOR SELECT USING (private.is_staff());
CREATE POLICY manufacturer_models_select ON public.manufacturer_models FOR SELECT USING (private.is_staff());
CREATE POLICY manufacturers_select ON public.manufacturers FOR SELECT USING (private.is_staff());
CREATE POLICY materials_select ON public.materials FOR SELECT USING (private.is_staff());
CREATE POLICY project_role_events_select ON public.project_role_events FOR SELECT USING (private.is_staff());
CREATE POLICY project_teams_select ON public.project_teams FOR SELECT USING (private.is_staff());
CREATE POLICY project_technicians_select ON public.project_technicians FOR SELECT USING (private.is_staff());
CREATE POLICY project_turbines_select ON public.project_turbines FOR SELECT USING (private.is_staff());
CREATE POLICY project_wind_farms_select ON public.project_wind_farms FOR SELECT USING (private.is_staff());
CREATE POLICY projects_backoffice_select ON public.projects_backoffice FOR SELECT USING (private.is_staff());
CREATE POLICY services_select ON public.services FOR SELECT USING (private.is_staff());
CREATE POLICY vehicles_select ON public.vehicles FOR SELECT USING (private.is_staff());
CREATE POLICY wfc_select ON public.wind_farm_clients FOR SELECT USING (
  private.is_staff() OR EXISTS (
    SELECT 1 FROM public.project_farms pf
    WHERE pf.farm_id = wind_farm_clients.wind_farm_id AND private.can_read_project(pf.project_id)));

-- ============================== Tablas que ya existen en producción ==============================
-- Pasan de is_admin() a por registro (companies -> 'cliente'; wind_farms y wind_turbines -> 'pe').
DROP POLICY IF EXISTS companies_admin_write ON public.companies;
CREATE POLICY companies_admin_write ON public.companies FOR ALL
  USING ((SELECT private.can_access_registry('cliente'))) WITH CHECK ((SELECT private.can_access_registry('cliente')));

DROP POLICY IF EXISTS farms_admin_write ON public.wind_farms;
CREATE POLICY farms_admin_write ON public.wind_farms FOR ALL
  USING ((SELECT private.can_access_registry('pe'))) WITH CHECK ((SELECT private.can_access_registry('pe')));

DROP POLICY IF EXISTS wturb_admin_write ON public.wind_turbines;
CREATE POLICY wturb_admin_write ON public.wind_turbines FOR ALL
  USING ((SELECT private.can_access_registry('pe'))) WITH CHECK ((SELECT private.can_access_registry('pe')));

COMMIT;
