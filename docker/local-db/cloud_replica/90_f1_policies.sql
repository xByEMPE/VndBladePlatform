-- Políticas de wind_farm_clients (réplica de la nube). Se aplican AL FINAL, cuando ya existe
-- private.can_access_registry (migración 20261127181000). Idempotente. SOLO base local.
DROP POLICY IF EXISTS wfc_select ON public.wind_farm_clients;
CREATE POLICY wfc_select ON public.wind_farm_clients AS PERMISSIVE FOR SELECT TO authenticated
  USING (private.is_staff() OR EXISTS (
    SELECT 1 FROM public.project_farms pf
    WHERE pf.farm_id = wind_farm_clients.wind_farm_id AND private.can_read_project(pf.project_id)));

DROP POLICY IF EXISTS wfc_admin_write ON public.wind_farm_clients;
CREATE POLICY wfc_admin_write ON public.wind_farm_clients AS PERMISSIVE FOR ALL TO authenticated
  USING ((SELECT private.can_access_registry('pe'::text)))
  WITH CHECK ((SELECT private.can_access_registry('pe'::text)));

-- PostgREST (API local) debe recargar su caché de esquema para ver las columnas y tablas nuevas
NOTIFY pgrst, 'reload schema';
