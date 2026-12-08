-- =====================================================================================
-- 00 · PASO 0 — Paridad de Docker con el proyecto de pruebas de Supabase (tddtfhmkjlpbcqtahcgf)
-- Fuente: migración f5_salvacon_reparaciones_esquema (leída con SELECT de supabase_migrations, 2026-12-08)
--         + diferencias detectadas en la auditoría (H01–H06, H23).
-- Solo estructura. Los datos se cargan con 01_cargar_supabase_test.mjs (lectura de Supabase).
-- Reversa: 99_revertir_todo.sql (sección 00).
-- =====================================================================================
\set ON_ERROR_STOP 1
BEGIN;
SET LOCAL search_path = public;

-- H02 · materials acepta 'fabric'
ALTER TABLE public.materials DROP CONSTRAINT IF EXISTS materials_category_check;
ALTER TABLE public.materials ADD CONSTRAINT materials_category_check
  CHECK (category = ANY (ARRAY['consumable'::text, 'tool'::text, 'substance'::text, 'fabric'::text]));

-- H01 · 8 tablas repair_* (DDL idéntico a f5)
CREATE TABLE IF NOT EXISTS public.repair_processes (
  id smallint PRIMARY KEY,
  code text NOT NULL UNIQUE,
  name text NOT NULL,
  sort_order smallint,
  is_active boolean NOT NULL DEFAULT true);
CREATE TABLE IF NOT EXISTS public.repair_locations (
  id smallint PRIMARY KEY,
  code text NOT NULL UNIQUE,
  zone text NOT NULL CHECK (zone IN ('root', 'mid', 'tip')),
  side text NOT NULL CHECK (side IN ('LE', 'TE', 'LW', 'WW')),
  sort_order smallint);
CREATE TABLE IF NOT EXISTS public.repair_damage_types (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL UNIQUE,
  is_active boolean NOT NULL DEFAULT true);
CREATE TABLE IF NOT EXISTS public.repair_photo_types (
  id smallint PRIMARY KEY,
  name text NOT NULL,
  is_pre_assessment boolean NOT NULL DEFAULT false,
  sort_order smallint);
CREATE TABLE IF NOT EXISTS public.repair_damages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects_backoffice(id) ON DELETE CASCADE,
  wind_farm_id uuid REFERENCES public.wind_farms(id) ON DELETE SET NULL,
  turbine_id uuid REFERENCES public.wind_turbines(id) ON DELETE SET NULL,
  blade_position public.blade_position_enum,
  team_id uuid REFERENCES public.project_teams(id) ON DELETE SET NULL,
  location_id smallint REFERENCES public.repair_locations(id),
  damage_type_id uuid REFERENCES public.repair_damage_types(id),
  status text NOT NULL DEFAULT 'en_proceso' CHECK (status IN ('en_proceso', 'finalizado')),
  severity smallint CHECK (severity BETWEEN 1 AND 5),
  repair_type text, description text, surface text, edge text, depth text, dimensions text,
  radius_start_mm numeric, radius_end_mm numeric, access_method text, damage_age text, blade_serial text,
  repair_number text, inspection_date date, ambient_temperature numeric, relative_humidity numeric,
  quality_control boolean NOT NULL DEFAULT false,
  section_status jsonb NOT NULL DEFAULT '{}'::jsonb,
  section_comments jsonb NOT NULL DEFAULT '{}'::jsonb,
  legacy_turbine_name text,
  legacy_data jsonb NOT NULL DEFAULT '{}'::jsonb,
  is_archived boolean NOT NULL DEFAULT false,
  legacy_source text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS public.repair_process_runs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  damage_id uuid NOT NULL REFERENCES public.repair_damages(id) ON DELETE CASCADE,
  process_id smallint NOT NULL REFERENCES public.repair_processes(id),
  sort_order smallint, performed_on date, completion_state smallint,
  ambient_temperature numeric, relative_humidity numeric, surface_temperature numeric,
  cure_time text, quantity_used text, extraction_max_cw text, extraction_min_sw text,
  comments text, quality_comments text,
  params jsonb NOT NULL DEFAULT '{}'::jsonb,
  legacy_source text,
  created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS public.repair_material_usage (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  damage_id uuid NOT NULL REFERENCES public.repair_damages(id) ON DELETE CASCADE,
  material_id uuid NOT NULL REFERENCES public.materials(id),
  serial_number text, lot_number text, expiry_date date, quantity text, unit text, brand text,
  created_at timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS public.repair_photos (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects_backoffice(id) ON DELETE CASCADE,
  damage_id uuid REFERENCES public.repair_damages(id) ON DELETE CASCADE,
  turbine_id uuid REFERENCES public.wind_turbines(id) ON DELETE SET NULL,
  blade_position public.blade_position_enum,
  process_id smallint REFERENCES public.repair_processes(id),
  photo_type_id smallint REFERENCES public.repair_photo_types(id),
  source text NOT NULL CHECK (source IN ('reparacion', 'pala')),
  file_name text NOT NULL,
  storage_path text,
  file_status text NOT NULL DEFAULT 'pendiente_respaldo' CHECK (file_status IN ('pendiente_respaldo', 'disponible', 'perdido')),
  client_image_uuid text, image_number smallint,
  is_primary boolean NOT NULL DEFAULT false,
  image_state text, legacy_source text,
  created_at timestamptz NOT NULL DEFAULT now());

CREATE INDEX IF NOT EXISTS repair_damages_project_idx ON public.repair_damages (project_id);
CREATE INDEX IF NOT EXISTS repair_damages_turbine_idx ON public.repair_damages (turbine_id);
CREATE INDEX IF NOT EXISTS repair_damages_farm_idx ON public.repair_damages (wind_farm_id);
CREATE INDEX IF NOT EXISTS repair_process_runs_damage_idx ON public.repair_process_runs (damage_id);
CREATE INDEX IF NOT EXISTS repair_material_usage_damage_idx ON public.repair_material_usage (damage_id);
CREATE INDEX IF NOT EXISTS repair_material_usage_material_idx ON public.repair_material_usage (material_id);
CREATE INDEX IF NOT EXISTS repair_photos_damage_idx ON public.repair_photos (damage_id);
CREATE INDEX IF NOT EXISTS repair_photos_project_idx ON public.repair_photos (project_id);

-- RLS, permisos y auditoría (igual que f5)
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['repair_damages','repair_process_runs','repair_material_usage','repair_photos',
                           'repair_processes','repair_locations','repair_damage_types','repair_photo_types'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || '_admin_write', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR ALL TO authenticated USING ((SELECT private.can_access_registry(''proyectos''::text))) WITH CHECK ((SELECT private.can_access_registry(''proyectos''::text)))', t || '_admin_write', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t || '_select', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR SELECT TO authenticated USING (private.is_staff())', t || '_select', t);
    EXECUTE format('REVOKE ALL ON public.%I FROM anon', t);
    EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON public.%I TO authenticated', t);
    EXECUTE format('GRANT ALL ON public.%I TO service_role', t);
    EXECUTE format('DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.%I', t);
    EXECUTE format('CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION private.audit_row_change()', t);
  END LOOP;
END $$;

-- H03 · columnas de origen Salvacon en projects_backoffice (valores: 01_cargar_supabase_test.mjs)
ALTER TABLE public.projects_backoffice ADD COLUMN IF NOT EXISTS legacy_source text;
ALTER TABLE public.projects_backoffice ADD COLUMN IF NOT EXISTS legacy_site_name text;
CREATE INDEX IF NOT EXISTS projects_backoffice_legacy_source_idx ON public.projects_backoffice (legacy_source);

-- H05 · precisión numérica igual a Supabase (auditoría: 0 valores la exceden)
ALTER TABLE public.projects_backoffice
  ALTER COLUMN hours_per_turbine TYPE numeric(11,2),
  ALTER COLUMN work_hours_per_week TYPE numeric(5,2);
ALTER TABLE public.wind_farms ALTER COLUMN wtg_capacity_mw TYPE numeric(6,3);

-- H23 · CHECK presentes en Supabase (auditoría: 0 filas los violan)
ALTER TABLE public.projects DROP CONSTRAINT IF EXISTS projects_lat_check;
ALTER TABLE public.projects ADD CONSTRAINT projects_lat_check CHECK (lat IS NULL OR (lat >= -90 AND lat <= 90));
ALTER TABLE public.projects DROP CONSTRAINT IF EXISTS projects_lon_check;
ALTER TABLE public.projects ADD CONSTRAINT projects_lon_check CHECK (lon IS NULL OR (lon >= -180 AND lon <= 180));
ALTER TABLE public.projects_backoffice DROP CONSTRAINT IF EXISTS projects_backoffice_status_check;
ALTER TABLE public.projects_backoffice ADD CONSTRAINT projects_backoffice_status_check CHECK (status IS NULL OR status = ANY (ARRAY[
  'planificacion','programado','en_ejecucion','pausado','finalizado','cancelado','rechazado']));

COMMIT;
NOTIFY pgrst, 'reload schema';
