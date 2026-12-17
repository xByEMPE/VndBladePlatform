-- =====================================================================================
-- 30 · Tablas nuevas de 1FN/2FN/3FN y columnas nuevas en tablas existentes (nullable hasta 40_backfill)
-- Generado por gen_fase_a.py desde Auditoria_Docker_Normalizacion.xlsx (hojas 2 y 2b) = Normalización.xlsx
-- Fase A (expandir): no borra columnas, no cambia tipos ni valores de columnas que la app ya usa.
-- Reversa: 99_revertir_todo.sql
-- =====================================================================================
\set ON_ERROR_STOP 1
BEGIN;
SET LOCAL search_path = public;

-- repair_damage_sections  (A. Núcleo de reparaciones)
CREATE TABLE IF NOT EXISTS public.repair_damage_sections (
  damage_id uuid NOT NULL,
  section_code text NOT NULL,
  status smallint NOT NULL,
  comment text,
  CONSTRAINT repair_damage_sections_pkey PRIMARY KEY (damage_id, section_code),
  CONSTRAINT repair_damage_sections_damage_id_fkey FOREIGN KEY (damage_id) REFERENCES public.repair_damages (id) ON DELETE CASCADE);

-- repair_damage_signoffs  (A. Núcleo de reparaciones)
CREATE TABLE IF NOT EXISTS public.repair_damage_signoffs (
  damage_id uuid NOT NULL,
  signer_role text NOT NULL,
  legacy_signer_id text NOT NULL,
  CONSTRAINT repair_damage_signoffs_pkey PRIMARY KEY (damage_id, signer_role),
  CONSTRAINT repair_damage_signoffs_damage_id_fkey FOREIGN KEY (damage_id) REFERENCES public.repair_damages (id) ON DELETE CASCADE);

-- repair_process_run_materials  (A. Núcleo de reparaciones)
CREATE TABLE IF NOT EXISTS public.repair_process_run_materials (
  run_id uuid NOT NULL,
  material_role text NOT NULL,
  product_name text,
  supplier text,
  expiry_date date,
  quantity numeric,
  quantity_unit text,
  CONSTRAINT repair_process_run_materials_pkey PRIMARY KEY (run_id, material_role),
  CONSTRAINT repair_process_run_materials_run_id_fkey FOREIGN KEY (run_id) REFERENCES public.repair_process_runs (id) ON DELETE CASCADE,
  CONSTRAINT repair_process_run_materials_material_role_fkey FOREIGN KEY (material_role) REFERENCES public.material_roles (code) ON DELETE CASCADE);
CREATE INDEX IF NOT EXISTS repair_process_run_materials_material_role_idx ON public.repair_process_run_materials (material_role);

-- repair_process_run_material_lots  (A. Núcleo de reparaciones)
CREATE TABLE IF NOT EXISTS public.repair_process_run_material_lots (
  run_id uuid NOT NULL,
  material_role text NOT NULL,
  lot_seq smallint NOT NULL,
  component text,
  lot_number text NOT NULL,
  CONSTRAINT repair_process_run_material_lots_pkey PRIMARY KEY (run_id, material_role, lot_seq),
  CONSTRAINT repair_process_run_material_lots_run_id_material_role_fkey FOREIGN KEY (run_id, material_role) REFERENCES public.repair_process_run_materials (run_id, material_role) ON DELETE CASCADE);
CREATE INDEX IF NOT EXISTS repair_process_run_material_lots_material_role_idx ON public.repair_process_run_material_lots (material_role);

-- repair_process_run_measurements  (A. Núcleo de reparaciones)
CREATE TABLE IF NOT EXISTS public.repair_process_run_measurements (
  run_id uuid NOT NULL,
  parameter_code text NOT NULL,
  seq smallint NOT NULL,
  value_num numeric,
  value_text text,
  CONSTRAINT repair_process_run_measurements_pkey PRIMARY KEY (run_id, parameter_code, seq),
  CONSTRAINT repair_process_run_measurements_run_id_fkey FOREIGN KEY (run_id) REFERENCES public.repair_process_runs (id) ON DELETE CASCADE,
  CONSTRAINT repair_process_run_measurements_parameter_code_fkey FOREIGN KEY (parameter_code) REFERENCES public.repair_parameters (parameter_code) ON DELETE CASCADE);
CREATE INDEX IF NOT EXISTS repair_process_run_measurements_parameter_code_idx ON public.repair_process_run_measurements (parameter_code);

-- repair_process_run_sides  (A. Núcleo de reparaciones)
CREATE TABLE IF NOT EXISTS public.repair_process_run_sides (
  run_id uuid NOT NULL,
  side text NOT NULL CHECK (side IN ('LE', 'TE', 'LW', 'WW')),
  CONSTRAINT repair_process_run_sides_pkey PRIMARY KEY (run_id, side),
  CONSTRAINT repair_process_run_sides_run_id_fkey FOREIGN KEY (run_id) REFERENCES public.repair_process_runs (id) ON DELETE CASCADE);

-- repair_material_usage_lots  (A. Núcleo de reparaciones)
CREATE TABLE IF NOT EXISTS public.repair_material_usage_lots (
  usage_id uuid NOT NULL,
  lot_seq smallint NOT NULL,
  component text,
  lot_number text,
  serial_number text,
  expiry_date date,
  photo_id uuid,
  CONSTRAINT repair_material_usage_lots_pkey PRIMARY KEY (usage_id, lot_seq),
  CONSTRAINT repair_material_usage_lots_usage_id_fkey FOREIGN KEY (usage_id) REFERENCES public.repair_material_usage (id) ON DELETE CASCADE,
  CONSTRAINT repair_material_usage_lots_photo_id_fkey FOREIGN KEY (photo_id) REFERENCES public.repair_photos (id) ON DELETE SET NULL);
CREATE INDEX IF NOT EXISTS repair_material_usage_lots_photo_id_idx ON public.repair_material_usage_lots (photo_id);

-- repair_damage_photos  (A. Núcleo de reparaciones)
CREATE TABLE IF NOT EXISTS public.repair_damage_photos (
  photo_id uuid NOT NULL,
  damage_id uuid NOT NULL,
  process_id smallint NOT NULL,
  photo_type_id smallint NOT NULL,
  image_number smallint,
  CONSTRAINT repair_damage_photos_pkey PRIMARY KEY (photo_id),
  CONSTRAINT repair_damage_photos_photo_id_fkey FOREIGN KEY (photo_id) REFERENCES public.repair_photos (id) ON DELETE CASCADE,
  CONSTRAINT repair_damage_photos_damage_id_fkey FOREIGN KEY (damage_id) REFERENCES public.repair_damages (id),
  CONSTRAINT repair_damage_photos_process_id_fkey FOREIGN KEY (process_id) REFERENCES public.repair_processes (id),
  CONSTRAINT repair_damage_photos_photo_type_id_fkey FOREIGN KEY (photo_type_id) REFERENCES public.repair_photo_types (id));
CREATE INDEX IF NOT EXISTS repair_damage_photos_damage_id_idx ON public.repair_damage_photos (damage_id);
CREATE INDEX IF NOT EXISTS repair_damage_photos_process_id_idx ON public.repair_damage_photos (process_id);
CREATE INDEX IF NOT EXISTS repair_damage_photos_photo_type_id_idx ON public.repair_damage_photos (photo_type_id);

-- repair_blade_photos  (A. Núcleo de reparaciones)
CREATE TABLE IF NOT EXISTS public.repair_blade_photos (
  photo_id uuid NOT NULL,
  damage_id uuid,
  project_id uuid,
  turbine_id uuid,
  blade_position blade_position_enum,
  CONSTRAINT repair_blade_photos_pkey PRIMARY KEY (photo_id),
  CONSTRAINT repair_blade_photos_photo_id_fkey FOREIGN KEY (photo_id) REFERENCES public.repair_photos (id) ON DELETE CASCADE,
  CONSTRAINT repair_blade_photos_damage_id_fkey FOREIGN KEY (damage_id) REFERENCES public.repair_damages (id),
  CONSTRAINT repair_blade_photos_project_id_fkey FOREIGN KEY (project_id) REFERENCES public.projects_backoffice (id),
  CONSTRAINT repair_blade_photos_turbine_id_fkey FOREIGN KEY (turbine_id) REFERENCES public.wind_turbines (id));
CREATE INDEX IF NOT EXISTS repair_blade_photos_damage_id_idx ON public.repair_blade_photos (damage_id);
CREATE INDEX IF NOT EXISTS repair_blade_photos_project_id_idx ON public.repair_blade_photos (project_id);
CREATE INDEX IF NOT EXISTS repair_blade_photos_turbine_id_idx ON public.repair_blade_photos (turbine_id);

-- material_brands  (B. Catálogos del núcleo)
CREATE TABLE IF NOT EXISTS public.material_brands (
  material_id uuid NOT NULL,
  brand smallint NOT NULL,
  CONSTRAINT material_brands_pkey PRIMARY KEY (material_id, brand),
  CONSTRAINT material_brands_material_id_fkey FOREIGN KEY (material_id) REFERENCES public.materials (id) ON DELETE CASCADE,
  CONSTRAINT material_brands_brand_fkey FOREIGN KEY (brand) REFERENCES public.brands (id) ON DELETE CASCADE);
CREATE INDEX IF NOT EXISTS material_brands_brand_idx ON public.material_brands (brand);

-- material_usage_merge_log  (B. Catálogos del núcleo)
CREATE TABLE IF NOT EXISTS public.material_usage_merge_log (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  damage_id uuid NOT NULL,
  material_id uuid NOT NULL,
  quantity numeric,
  quantity_unit text,
  piece_length_mm numeric,
  piece_width_mm numeric,
  brand text,
  created_at timestamptz DEFAULT now() NOT NULL,
  merged_into_usage_id uuid NOT NULL,
  merged_at timestamptz DEFAULT now() NOT NULL,
  CONSTRAINT material_usage_merge_log_pkey PRIMARY KEY (id),
  CONSTRAINT material_usage_merge_log_merged_into_usage_id_fkey FOREIGN KEY (merged_into_usage_id) REFERENCES public.repair_material_usage (id));
CREATE INDEX IF NOT EXISTS material_usage_merge_log_merged_into_usage_id_idx ON public.material_usage_merge_log (merged_into_usage_id);

-- wind_turbine_blades  (C. Activos eólicos y empresas)
CREATE TABLE IF NOT EXISTS public.wind_turbine_blades (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  turbine_id uuid,
  wind_farm_id uuid,
  legacy_turbine_name text,
  position blade_position_enum,
  serial_number text,
  manufacturer text,
  model text,
  length_m numeric,
  installed_on date,
  removed_on date,
  CONSTRAINT wind_turbine_blades_pkey PRIMARY KEY (id),
  CONSTRAINT wind_turbine_blades_turbine_id_fkey FOREIGN KEY (turbine_id) REFERENCES public.wind_turbines (id),
  CONSTRAINT wind_turbine_blades_wind_farm_id_fkey FOREIGN KEY (wind_farm_id) REFERENCES public.wind_farms (id));
CREATE INDEX IF NOT EXISTS wind_turbine_blades_turbine_id_idx ON public.wind_turbine_blades (turbine_id);
CREATE INDEX IF NOT EXISTS wind_turbine_blades_wind_farm_id_idx ON public.wind_turbine_blades (wind_farm_id);

-- wind_turbine_blade_legacy_refs  (C. Activos eólicos y empresas)
CREATE TABLE IF NOT EXISTS public.wind_turbine_blade_legacy_refs (
  legacy_blade_ref text NOT NULL,
  blade_id uuid NOT NULL,
  CONSTRAINT wind_turbine_blade_legacy_refs_pkey PRIMARY KEY (legacy_blade_ref),
  CONSTRAINT wind_turbine_blade_legacy_refs_blade_id_fkey FOREIGN KEY (blade_id) REFERENCES public.wind_turbine_blades (id));
CREATE INDEX IF NOT EXISTS wind_turbine_blade_legacy_refs_blade_id_idx ON public.wind_turbine_blade_legacy_refs (blade_id);

-- company_roles  (C. Activos eólicos y empresas)
CREATE TABLE IF NOT EXISTS public.company_roles (
  company_id uuid NOT NULL,
  role text NOT NULL CHECK (role IN ('client', 'oem', 'developer', 'group', 'test')),
  CONSTRAINT company_roles_pkey PRIMARY KEY (company_id, role),
  CONSTRAINT company_roles_company_id_fkey FOREIGN KEY (company_id) REFERENCES public.companies (id) ON DELETE CASCADE);

-- project_role_event_members  (D. Proyectos back-office)
CREATE TABLE IF NOT EXISTS public.project_role_event_members (
  event_id uuid NOT NULL,
  role text NOT NULL CHECK (role IN ('principal', 'helper')),
  is_substitute boolean NOT NULL,
  collaborator_id uuid NOT NULL,
  CONSTRAINT project_role_event_members_pkey PRIMARY KEY (event_id, role, is_substitute),
  CONSTRAINT project_role_event_members_event_id_fkey FOREIGN KEY (event_id) REFERENCES public.project_role_events (id) ON DELETE CASCADE,
  CONSTRAINT project_role_event_members_collaborator_id_fkey FOREIGN KEY (collaborator_id) REFERENCES public.collaborators (id));
CREATE INDEX IF NOT EXISTS project_role_event_members_collaborator_id_idx ON public.project_role_event_members (collaborator_id);

-- collaborator_phones  (E. Recursos humanos)
CREATE TABLE IF NOT EXISTS public.collaborator_phones (
  collaborator_id uuid NOT NULL,
  phone_number text NOT NULL,
  phone_type text NOT NULL CHECK (phone_type IN ('personal', 'casa', 'trabajo')),
  CONSTRAINT collaborator_phones_pkey PRIMARY KEY (collaborator_id, phone_number),
  CONSTRAINT collaborator_phones_collaborator_id_fkey FOREIGN KEY (collaborator_id) REFERENCES public.collaborators (id) ON DELETE CASCADE);

-- collaborator_emails  (E. Recursos humanos)
CREATE TABLE IF NOT EXISTS public.collaborator_emails (
  collaborator_id uuid NOT NULL,
  email text NOT NULL,
  email_type text NOT NULL CHECK (email_type IN ('personal', 'trabajo')),
  CONSTRAINT collaborator_emails_pkey PRIMARY KEY (collaborator_id, email),
  CONSTRAINT collaborator_emails_collaborator_id_fkey FOREIGN KEY (collaborator_id) REFERENCES public.collaborators (id) ON DELETE CASCADE);

-- emergency_contacts  (E. Recursos humanos)
CREATE TABLE IF NOT EXISTS public.emergency_contacts (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  full_name text NOT NULL,
  curp text,
  phone text,
  CONSTRAINT emergency_contacts_pkey PRIMARY KEY (id));

-- collaborator_emergency_contacts  (E. Recursos humanos)
CREATE TABLE IF NOT EXISTS public.collaborator_emergency_contacts (
  collaborator_id uuid NOT NULL,
  emergency_contact_id uuid NOT NULL,
  relationship text,
  CONSTRAINT collaborator_emergency_contacts_pkey PRIMARY KEY (collaborator_id, emergency_contact_id),
  CONSTRAINT collaborator_emergency_contacts_collaborator_id_fkey FOREIGN KEY (collaborator_id) REFERENCES public.collaborators (id) ON DELETE CASCADE,
  CONSTRAINT collaborator_emergency_contacts_emergency_contact_id_fkey FOREIGN KEY (emergency_contact_id) REFERENCES public.emergency_contacts (id) ON DELETE CASCADE,
  CONSTRAINT collaborator_emergency_contacts_relationship_fkey FOREIGN KEY (relationship) REFERENCES public.relationships (code));
CREATE INDEX IF NOT EXISTS collaborator_emergency_contacts_emergency_contact_id_idx ON public.collaborator_emergency_contacts (emergency_contact_id);
CREATE INDEX IF NOT EXISTS collaborator_emergency_contacts_relationship_idx ON public.collaborator_emergency_contacts (relationship);

-- collaborator_health_restrictions  (E. Recursos humanos)
CREATE TABLE IF NOT EXISTS public.collaborator_health_restrictions (
  collaborator_id uuid NOT NULL,
  restriction text NOT NULL,
  CONSTRAINT collaborator_health_restrictions_pkey PRIMARY KEY (collaborator_id, restriction),
  CONSTRAINT collaborator_health_restrictions_collaborator_id_fkey FOREIGN KEY (collaborator_id) REFERENCES public.collaborators (id) ON DELETE CASCADE);

-- collaborator_specialties  (E. Recursos humanos)
CREATE TABLE IF NOT EXISTS public.collaborator_specialties (
  collaborator_id uuid NOT NULL,
  specialty text NOT NULL,
  CONSTRAINT collaborator_specialties_pkey PRIMARY KEY (collaborator_id, specialty),
  CONSTRAINT collaborator_specialties_collaborator_id_fkey FOREIGN KEY (collaborator_id) REFERENCES public.collaborators (id) ON DELETE CASCADE,
  CONSTRAINT collaborator_specialties_specialty_fkey FOREIGN KEY (specialty) REFERENCES public.specialties (code) ON DELETE CASCADE);
CREATE INDEX IF NOT EXISTS collaborator_specialties_specialty_idx ON public.collaborator_specialties (specialty);

-- project_members  (F. App de inspección (drones))
CREATE TABLE IF NOT EXISTS public.project_members (
  project_id uuid NOT NULL,
  member_seq smallint NOT NULL,
  role text NOT NULL,
  user_id uuid,
  full_name text,
  email text,
  CONSTRAINT project_members_pkey PRIMARY KEY (project_id, member_seq),
  CONSTRAINT project_members_project_id_fkey FOREIGN KEY (project_id) REFERENCES public.projects (id) ON DELETE CASCADE,
  CONSTRAINT project_members_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users (id));
CREATE INDEX IF NOT EXISTS project_members_user_id_idx ON public.project_members (user_id);

-- turbine_stitched_images  (F. App de inspección (drones))
CREATE TABLE IF NOT EXISTS public.turbine_stitched_images (
  turbine_id uuid NOT NULL,
  blade_position blade_position_enum NOT NULL,
  blade_side text NOT NULL,
  storage_path text NOT NULL,
  CONSTRAINT turbine_stitched_images_pkey PRIMARY KEY (turbine_id, blade_position, blade_side),
  CONSTRAINT turbine_stitched_images_turbine_id_fkey FOREIGN KEY (turbine_id) REFERENCES public.turbines (id) ON DELETE CASCADE);

-- user_modules  (F. App de inspección (drones))
CREATE TABLE IF NOT EXISTS public.user_modules (
  user_id uuid NOT NULL,
  module_code text NOT NULL,
  CONSTRAINT user_modules_pkey PRIMARY KEY (user_id, module_code),
  CONSTRAINT user_modules_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users (id) ON DELETE CASCADE);

-- wtgm_photos  (F. App de inspección (drones))
CREATE TABLE IF NOT EXISTS public.wtgm_photos (
  wtgm_file_id uuid NOT NULL,
  photo_index smallint NOT NULL,
  path text,
  name text,
  width integer,
  height integer,
  CONSTRAINT wtgm_photos_pkey PRIMARY KEY (wtgm_file_id, photo_index),
  CONSTRAINT wtgm_photos_wtgm_file_id_fkey FOREIGN KEY (wtgm_file_id) REFERENCES public."wtgmFile" (id) ON DELETE CASCADE);

-- wtgm_missing_fields  (F. App de inspección (drones))
CREATE TABLE IF NOT EXISTS public.wtgm_missing_fields (
  wtgm_file_id uuid NOT NULL,
  field_name text NOT NULL,
  CONSTRAINT wtgm_missing_fields_pkey PRIMARY KEY (wtgm_file_id, field_name),
  CONSTRAINT wtgm_missing_fields_wtgm_file_id_fkey FOREIGN KEY (wtgm_file_id) REFERENCES public."wtgmFile" (id) ON DELETE CASCADE);

-- turbine_section_aliases  (F. App de inspección (drones))
CREATE TABLE IF NOT EXISTS public.turbine_section_aliases (
  turbine_id uuid NOT NULL,
  section capture_section_enum NOT NULL,
  maps_to capture_section_enum NOT NULL,
  CONSTRAINT turbine_section_aliases_pkey PRIMARY KEY (turbine_id, section),
  CONSTRAINT turbine_section_aliases_turbine_id_fkey FOREIGN KEY (turbine_id) REFERENCES public.turbines (id) ON DELETE CASCADE);

-- repair_damages  (CREAR (paridad Supabase f5 + normalizar))
ALTER TABLE public.repair_damages
  ADD COLUMN IF NOT EXISTS blade_id uuid,
  ADD COLUMN IF NOT EXISTS shell_side text CHECK (shell_side IN ('LW', 'WW')),
  ADD COLUMN IF NOT EXISTS edge_side text CHECK (edge_side IN ('LE', 'TE')),
  ADD COLUMN IF NOT EXISTS length_mm numeric,
  ADD COLUMN IF NOT EXISTS width_mm numeric,
  ADD COLUMN IF NOT EXISTS depth_mm numeric,
  ADD COLUMN IF NOT EXISTS damage_age_months integer CHECK (damage_age_months >= 0),
  ADD COLUMN IF NOT EXISTS legacy_component text,
  ADD COLUMN IF NOT EXISTS legacy_system text,
  ADD COLUMN IF NOT EXISTS legacy_table text,
  ADD COLUMN IF NOT EXISTS legacy_id text;
DO $$ BEGIN ALTER TABLE public.repair_damages ADD CONSTRAINT repair_damages_blade_id_fkey FOREIGN KEY (blade_id) REFERENCES public.wind_turbine_blades (id); EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE INDEX IF NOT EXISTS repair_damages_blade_id_idx ON public.repair_damages (blade_id);
CREATE INDEX IF NOT EXISTS repair_damages_team_id_idx ON public.repair_damages (team_id);
CREATE INDEX IF NOT EXISTS repair_damages_location_id_idx ON public.repair_damages (location_id);
CREATE INDEX IF NOT EXISTS repair_damages_damage_type_id_idx ON public.repair_damages (damage_type_id);
CREATE INDEX IF NOT EXISTS repair_damages_access_method_idx ON public.repair_damages (access_method);

-- repair_process_runs  (CREAR (paridad Supabase f5 + normalizar))
ALTER TABLE public.repair_process_runs
  ADD COLUMN IF NOT EXISTS position_zone text,
  ADD COLUMN IF NOT EXISTS position_radius_mm numeric,
  ADD COLUMN IF NOT EXISTS position_raw_text text,
  ADD COLUMN IF NOT EXISTS cure_time_min integer,
  ADD COLUMN IF NOT EXISTS legacy_system text,
  ADD COLUMN IF NOT EXISTS legacy_table text,
  ADD COLUMN IF NOT EXISTS legacy_id text;
CREATE INDEX IF NOT EXISTS repair_process_runs_process_id_idx ON public.repair_process_runs (process_id);

-- repair_material_usage  (CREAR (paridad Supabase f5 + normalizar))
ALTER TABLE public.repair_material_usage
  ADD COLUMN IF NOT EXISTS quantity_unit text,
  ADD COLUMN IF NOT EXISTS piece_length_mm numeric,
  ADD COLUMN IF NOT EXISTS piece_width_mm numeric,
  ADD COLUMN IF NOT EXISTS quantity_norm numeric,
  ADD COLUMN IF NOT EXISTS brand_norm smallint REFERENCES public.brands (id);
CREATE INDEX IF NOT EXISTS repair_material_usage_brand_idx ON public.repair_material_usage (brand);

-- repair_photos  (CREAR (paridad Supabase f5 + normalizar))
ALTER TABLE public.repair_photos
  ADD COLUMN IF NOT EXISTS legacy_system text,
  ADD COLUMN IF NOT EXISTS legacy_table text,
  ADD COLUMN IF NOT EXISTS legacy_id text,
  ADD COLUMN IF NOT EXISTS image_state_norm smallint;

-- wind_farms  (MODIFICAR)
CREATE INDEX IF NOT EXISTS wind_farms_company_id_idx ON public.wind_farms (company_id);
CREATE INDEX IF NOT EXISTS wind_farms_manufacturer_id_idx ON public.wind_farms (manufacturer_id);
CREATE INDEX IF NOT EXISTS wind_farms_wtg_model_id_idx ON public.wind_farms (wtg_model_id);

-- wind_turbines  (SIN CAMBIOS)
CREATE INDEX IF NOT EXISTS wind_turbines_farm_id_idx ON public.wind_turbines (farm_id);

-- manufacturers  (MODIFICAR)
ALTER TABLE public.manufacturers
  ADD COLUMN IF NOT EXISTS address_street text,
  ADD COLUMN IF NOT EXISTS address_city text,
  ADD COLUMN IF NOT EXISTS address_state text,
  ADD COLUMN IF NOT EXISTS address_postal_code text,
  ADD COLUMN IF NOT EXISTS contact_name text,
  ADD COLUMN IF NOT EXISTS contact_email text,
  ADD COLUMN IF NOT EXISTS contact_phone text;

-- wind_farm_clients  (SIN CAMBIOS)
CREATE INDEX IF NOT EXISTS wind_farm_clients_company_id_idx ON public.wind_farm_clients (company_id);

-- companies  (MODIFICAR)
ALTER TABLE public.companies
  ADD COLUMN IF NOT EXISTS address_street text,
  ADD COLUMN IF NOT EXISTS address_neighborhood text,
  ADD COLUMN IF NOT EXISTS address_city text,
  ADD COLUMN IF NOT EXISTS address_state text,
  ADD COLUMN IF NOT EXISTS address_postal_code text;

-- projects_backoffice  (MODIFICAR)
ALTER TABLE public.projects_backoffice
  ADD COLUMN IF NOT EXISTS contractor_company_id uuid,
  ADD COLUMN IF NOT EXISTS legacy_system text,
  ADD COLUMN IF NOT EXISTS legacy_table text,
  ADD COLUMN IF NOT EXISTS legacy_id text,
  ADD COLUMN IF NOT EXISTS turbines_planned_norm integer;
DO $$ BEGIN ALTER TABLE public.projects_backoffice ADD CONSTRAINT projects_backoffice_contractor_company_id_fkey FOREIGN KEY (contractor_company_id) REFERENCES public.companies (id); EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE INDEX IF NOT EXISTS projects_backoffice_service_id_idx ON public.projects_backoffice (service_id);
CREATE INDEX IF NOT EXISTS projects_backoffice_client_contact_id_idx ON public.projects_backoffice (client_contact_id);
CREATE INDEX IF NOT EXISTS projects_backoffice_supervisor_id_idx ON public.projects_backoffice (supervisor_id);
CREATE INDEX IF NOT EXISTS projects_backoffice_coordinator_id_idx ON public.projects_backoffice (coordinator_id);
CREATE INDEX IF NOT EXISTS projects_backoffice_planner_id_idx ON public.projects_backoffice (planner_id);
CREATE INDEX IF NOT EXISTS projects_backoffice_access_method_idx ON public.projects_backoffice (access_method);
CREATE INDEX IF NOT EXISTS projects_backoffice_contractor_company_id_idx ON public.projects_backoffice (contractor_company_id);

-- project_teams  (SIN CAMBIOS)
CREATE INDEX IF NOT EXISTS project_teams_project_id_idx ON public.project_teams (project_id);

-- project_technicians  (SIN CAMBIOS)
CREATE INDEX IF NOT EXISTS project_technicians_team_id_idx ON public.project_technicians (team_id);

-- project_role_events  (MODIFICAR)
CREATE INDEX IF NOT EXISTS project_role_events_project_id_idx ON public.project_role_events (project_id);
CREATE INDEX IF NOT EXISTS project_role_events_team_id_idx ON public.project_role_events (team_id);

-- collaborators  (MODIFICAR)
ALTER TABLE public.collaborators
  ADD COLUMN IF NOT EXISTS residence_street text,
  ADD COLUMN IF NOT EXISTS residence_neighborhood text,
  ADD COLUMN IF NOT EXISTS residence_city text,
  ADD COLUMN IF NOT EXISTS residence_state text,
  ADD COLUMN IF NOT EXISTS residence_postal_code text,
  ADD COLUMN IF NOT EXISTS staff_category text CHECK (staff_category IN ('A', 'O', 'M')),
  ADD COLUMN IF NOT EXISTS risk_class text CHECK (risk_class IN ('I', 'II', 'III', 'IV', 'V')),
  ADD COLUMN IF NOT EXISTS risk_premium_rate numeric;
CREATE INDEX IF NOT EXISTS collaborators_marital_status_idx ON public.collaborators (marital_status);
CREATE INDEX IF NOT EXISTS collaborators_education_level_idx ON public.collaborators (education_level);
CREATE INDEX IF NOT EXISTS collaborators_department_idx ON public.collaborators (department);
CREATE INDEX IF NOT EXISTS collaborators_shift_type_idx ON public.collaborators (shift_type);
CREATE INDEX IF NOT EXISTS collaborators_contract_type_idx ON public.collaborators (contract_type);

-- job_positions  (MODIFICAR)
ALTER TABLE public.job_positions
  ADD COLUMN IF NOT EXISTS company_id uuid;
DO $$ BEGIN ALTER TABLE public.job_positions ADD CONSTRAINT job_positions_company_id_fkey FOREIGN KEY (company_id) REFERENCES public.companies (id); EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE INDEX IF NOT EXISTS job_positions_company_id_idx ON public.job_positions (company_id);

-- staff_members  (MODIFICAR)
CREATE INDEX IF NOT EXISTS staff_members_invited_by_idx ON public.staff_members (invited_by);

-- staff_invitations  (SIN CAMBIOS)
CREATE INDEX IF NOT EXISTS staff_invitations_invited_by_idx ON public.staff_invitations (invited_by);
CREATE INDEX IF NOT EXISTS staff_invitations_accepted_user_id_idx ON public.staff_invitations (accepted_user_id);

-- projects  (MODIFICAR)
ALTER TABLE public.projects
  ADD COLUMN IF NOT EXISTS wind_farm_id uuid;
DO $$ BEGIN ALTER TABLE public.projects ADD CONSTRAINT projects_wind_farm_id_fkey FOREIGN KEY (wind_farm_id) REFERENCES public.wind_farms (id) ON DELETE SET NULL; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE INDEX IF NOT EXISTS projects_wind_farm_id_idx ON public.projects (wind_farm_id);
CREATE INDEX IF NOT EXISTS projects_created_by_idx ON public.projects (created_by);

-- turbines  (MODIFICAR)
ALTER TABLE public.turbines
  ADD COLUMN IF NOT EXISTS wind_turbine_id uuid,
  ADD COLUMN IF NOT EXISTS lat double precision,
  ADD COLUMN IF NOT EXISTS lon double precision;
DO $$ BEGIN ALTER TABLE public.turbines ADD CONSTRAINT turbines_wind_turbine_id_fkey FOREIGN KEY (wind_turbine_id) REFERENCES public.wind_turbines (id) ON DELETE SET NULL; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE INDEX IF NOT EXISTS turbines_wind_turbine_id_idx ON public.turbines (wind_turbine_id);

-- blades  (MODIFICAR)
ALTER TABLE public.blades
  ADD COLUMN IF NOT EXISTS physical_blade_id uuid;
DO $$ BEGIN ALTER TABLE public.blades ADD CONSTRAINT blades_physical_blade_id_fkey FOREIGN KEY (physical_blade_id) REFERENCES public.wind_turbine_blades (id) ON DELETE SET NULL; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE INDEX IF NOT EXISTS blades_physical_blade_id_idx ON public.blades (physical_blade_id);

-- wtgmFile  (MODIFICAR)
CREATE INDEX IF NOT EXISTS "wtgmFile_created_by_idx" ON public."wtgmFile" (created_by);

-- RLS, permisos y auditoría de las tablas nuevas
ALTER TABLE public.repair_damage_sections ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.repair_damage_sections FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.repair_damage_sections TO authenticated;
GRANT ALL ON public.repair_damage_sections TO service_role;
DROP POLICY IF EXISTS repair_damage_sections_admin_write ON public.repair_damage_sections;
CREATE POLICY repair_damage_sections_admin_write ON public.repair_damage_sections FOR ALL TO authenticated USING ((SELECT private.can_access_registry('proyectos'::text))) WITH CHECK ((SELECT private.can_access_registry('proyectos'::text)));
DROP POLICY IF EXISTS repair_damage_sections_select ON public.repair_damage_sections;
CREATE POLICY repair_damage_sections_select ON public.repair_damage_sections FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.repair_damage_sections;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.repair_damage_sections FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.repair_damage_signoffs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.repair_damage_signoffs FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.repair_damage_signoffs TO authenticated;
GRANT ALL ON public.repair_damage_signoffs TO service_role;
DROP POLICY IF EXISTS repair_damage_signoffs_admin_write ON public.repair_damage_signoffs;
CREATE POLICY repair_damage_signoffs_admin_write ON public.repair_damage_signoffs FOR ALL TO authenticated USING ((SELECT private.can_access_registry('proyectos'::text))) WITH CHECK ((SELECT private.can_access_registry('proyectos'::text)));
DROP POLICY IF EXISTS repair_damage_signoffs_select ON public.repair_damage_signoffs;
CREATE POLICY repair_damage_signoffs_select ON public.repair_damage_signoffs FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.repair_damage_signoffs;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.repair_damage_signoffs FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.repair_process_run_materials ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.repair_process_run_materials FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.repair_process_run_materials TO authenticated;
GRANT ALL ON public.repair_process_run_materials TO service_role;
DROP POLICY IF EXISTS repair_process_run_materials_admin_write ON public.repair_process_run_materials;
CREATE POLICY repair_process_run_materials_admin_write ON public.repair_process_run_materials FOR ALL TO authenticated USING ((SELECT private.can_access_registry('proyectos'::text))) WITH CHECK ((SELECT private.can_access_registry('proyectos'::text)));
DROP POLICY IF EXISTS repair_process_run_materials_select ON public.repair_process_run_materials;
CREATE POLICY repair_process_run_materials_select ON public.repair_process_run_materials FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.repair_process_run_materials;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.repair_process_run_materials FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.repair_process_run_material_lots ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.repair_process_run_material_lots FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.repair_process_run_material_lots TO authenticated;
GRANT ALL ON public.repair_process_run_material_lots TO service_role;
DROP POLICY IF EXISTS repair_process_run_material_lots_admin_write ON public.repair_process_run_material_lots;
CREATE POLICY repair_process_run_material_lots_admin_write ON public.repair_process_run_material_lots FOR ALL TO authenticated USING ((SELECT private.can_access_registry('proyectos'::text))) WITH CHECK ((SELECT private.can_access_registry('proyectos'::text)));
DROP POLICY IF EXISTS repair_process_run_material_lots_select ON public.repair_process_run_material_lots;
CREATE POLICY repair_process_run_material_lots_select ON public.repair_process_run_material_lots FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.repair_process_run_material_lots;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.repair_process_run_material_lots FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.repair_process_run_measurements ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.repair_process_run_measurements FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.repair_process_run_measurements TO authenticated;
GRANT ALL ON public.repair_process_run_measurements TO service_role;
DROP POLICY IF EXISTS repair_process_run_measurements_admin_write ON public.repair_process_run_measurements;
CREATE POLICY repair_process_run_measurements_admin_write ON public.repair_process_run_measurements FOR ALL TO authenticated USING ((SELECT private.can_access_registry('proyectos'::text))) WITH CHECK ((SELECT private.can_access_registry('proyectos'::text)));
DROP POLICY IF EXISTS repair_process_run_measurements_select ON public.repair_process_run_measurements;
CREATE POLICY repair_process_run_measurements_select ON public.repair_process_run_measurements FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.repair_process_run_measurements;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.repair_process_run_measurements FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.repair_process_run_sides ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.repair_process_run_sides FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.repair_process_run_sides TO authenticated;
GRANT ALL ON public.repair_process_run_sides TO service_role;
DROP POLICY IF EXISTS repair_process_run_sides_admin_write ON public.repair_process_run_sides;
CREATE POLICY repair_process_run_sides_admin_write ON public.repair_process_run_sides FOR ALL TO authenticated USING ((SELECT private.can_access_registry('proyectos'::text))) WITH CHECK ((SELECT private.can_access_registry('proyectos'::text)));
DROP POLICY IF EXISTS repair_process_run_sides_select ON public.repair_process_run_sides;
CREATE POLICY repair_process_run_sides_select ON public.repair_process_run_sides FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.repair_process_run_sides;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.repair_process_run_sides FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.repair_material_usage_lots ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.repair_material_usage_lots FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.repair_material_usage_lots TO authenticated;
GRANT ALL ON public.repair_material_usage_lots TO service_role;
DROP POLICY IF EXISTS repair_material_usage_lots_admin_write ON public.repair_material_usage_lots;
CREATE POLICY repair_material_usage_lots_admin_write ON public.repair_material_usage_lots FOR ALL TO authenticated USING ((SELECT private.can_access_registry('proyectos'::text))) WITH CHECK ((SELECT private.can_access_registry('proyectos'::text)));
DROP POLICY IF EXISTS repair_material_usage_lots_select ON public.repair_material_usage_lots;
CREATE POLICY repair_material_usage_lots_select ON public.repair_material_usage_lots FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.repair_material_usage_lots;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.repair_material_usage_lots FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.repair_damage_photos ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.repair_damage_photos FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.repair_damage_photos TO authenticated;
GRANT ALL ON public.repair_damage_photos TO service_role;
DROP POLICY IF EXISTS repair_damage_photos_admin_write ON public.repair_damage_photos;
CREATE POLICY repair_damage_photos_admin_write ON public.repair_damage_photos FOR ALL TO authenticated USING ((SELECT private.can_access_registry('proyectos'::text))) WITH CHECK ((SELECT private.can_access_registry('proyectos'::text)));
DROP POLICY IF EXISTS repair_damage_photos_select ON public.repair_damage_photos;
CREATE POLICY repair_damage_photos_select ON public.repair_damage_photos FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.repair_damage_photos;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.repair_damage_photos FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.repair_blade_photos ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.repair_blade_photos FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.repair_blade_photos TO authenticated;
GRANT ALL ON public.repair_blade_photos TO service_role;
DROP POLICY IF EXISTS repair_blade_photos_admin_write ON public.repair_blade_photos;
CREATE POLICY repair_blade_photos_admin_write ON public.repair_blade_photos FOR ALL TO authenticated USING ((SELECT private.can_access_registry('proyectos'::text))) WITH CHECK ((SELECT private.can_access_registry('proyectos'::text)));
DROP POLICY IF EXISTS repair_blade_photos_select ON public.repair_blade_photos;
CREATE POLICY repair_blade_photos_select ON public.repair_blade_photos FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.repair_blade_photos;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.repair_blade_photos FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.material_brands ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.material_brands FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.material_brands TO authenticated;
GRANT ALL ON public.material_brands TO service_role;
DROP POLICY IF EXISTS material_brands_admin_write ON public.material_brands;
CREATE POLICY material_brands_admin_write ON public.material_brands FOR ALL TO authenticated USING ((SELECT private.can_access_registry('materiales'::text))) WITH CHECK ((SELECT private.can_access_registry('materiales'::text)));
DROP POLICY IF EXISTS material_brands_select ON public.material_brands;
CREATE POLICY material_brands_select ON public.material_brands FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.material_brands;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.material_brands FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.material_usage_merge_log ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.material_usage_merge_log FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.material_usage_merge_log TO authenticated;
GRANT ALL ON public.material_usage_merge_log TO service_role;
DROP POLICY IF EXISTS material_usage_merge_log_admin_write ON public.material_usage_merge_log;
CREATE POLICY material_usage_merge_log_admin_write ON public.material_usage_merge_log FOR ALL TO authenticated USING ((SELECT private.can_access_registry('proyectos'::text))) WITH CHECK ((SELECT private.can_access_registry('proyectos'::text)));
DROP POLICY IF EXISTS material_usage_merge_log_select ON public.material_usage_merge_log;
CREATE POLICY material_usage_merge_log_select ON public.material_usage_merge_log FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.material_usage_merge_log;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.material_usage_merge_log FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.wind_turbine_blades ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.wind_turbine_blades FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.wind_turbine_blades TO authenticated;
GRANT ALL ON public.wind_turbine_blades TO service_role;
DROP POLICY IF EXISTS wind_turbine_blades_admin_write ON public.wind_turbine_blades;
CREATE POLICY wind_turbine_blades_admin_write ON public.wind_turbine_blades FOR ALL TO authenticated USING ((SELECT private.can_access_registry('pe'::text))) WITH CHECK ((SELECT private.can_access_registry('pe'::text)));
DROP POLICY IF EXISTS wind_turbine_blades_select ON public.wind_turbine_blades;
CREATE POLICY wind_turbine_blades_select ON public.wind_turbine_blades FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.wind_turbine_blades;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.wind_turbine_blades FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.wind_turbine_blade_legacy_refs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.wind_turbine_blade_legacy_refs FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.wind_turbine_blade_legacy_refs TO authenticated;
GRANT ALL ON public.wind_turbine_blade_legacy_refs TO service_role;
DROP POLICY IF EXISTS wind_turbine_blade_legacy_refs_admin_write ON public.wind_turbine_blade_legacy_refs;
CREATE POLICY wind_turbine_blade_legacy_refs_admin_write ON public.wind_turbine_blade_legacy_refs FOR ALL TO authenticated USING ((SELECT private.can_access_registry('pe'::text))) WITH CHECK ((SELECT private.can_access_registry('pe'::text)));
DROP POLICY IF EXISTS wind_turbine_blade_legacy_refs_select ON public.wind_turbine_blade_legacy_refs;
CREATE POLICY wind_turbine_blade_legacy_refs_select ON public.wind_turbine_blade_legacy_refs FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.wind_turbine_blade_legacy_refs;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.wind_turbine_blade_legacy_refs FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.company_roles ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.company_roles FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.company_roles TO authenticated;
GRANT ALL ON public.company_roles TO service_role;
DROP POLICY IF EXISTS company_roles_admin_write ON public.company_roles;
CREATE POLICY company_roles_admin_write ON public.company_roles FOR ALL TO authenticated USING ((SELECT private.can_access_registry('cliente'::text))) WITH CHECK ((SELECT private.can_access_registry('cliente'::text)));
DROP POLICY IF EXISTS company_roles_select ON public.company_roles;
CREATE POLICY company_roles_select ON public.company_roles FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.company_roles;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.company_roles FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.project_role_event_members ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.project_role_event_members FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.project_role_event_members TO authenticated;
GRANT ALL ON public.project_role_event_members TO service_role;
DROP POLICY IF EXISTS project_role_event_members_admin_write ON public.project_role_event_members;
CREATE POLICY project_role_event_members_admin_write ON public.project_role_event_members FOR ALL TO authenticated USING ((SELECT private.can_access_registry('proyectos'::text))) WITH CHECK ((SELECT private.can_access_registry('proyectos'::text)));
DROP POLICY IF EXISTS project_role_event_members_select ON public.project_role_event_members;
CREATE POLICY project_role_event_members_select ON public.project_role_event_members FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.project_role_event_members;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.project_role_event_members FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.collaborator_phones ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.collaborator_phones FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.collaborator_phones TO authenticated;
GRANT ALL ON public.collaborator_phones TO service_role;
DROP POLICY IF EXISTS collaborator_phones_admin_write ON public.collaborator_phones;
CREATE POLICY collaborator_phones_admin_write ON public.collaborator_phones FOR ALL TO authenticated USING ((SELECT private.can_access_registry('rh'::text))) WITH CHECK ((SELECT private.can_access_registry('rh'::text)));
DROP POLICY IF EXISTS collaborator_phones_select ON public.collaborator_phones;
CREATE POLICY collaborator_phones_select ON public.collaborator_phones FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.collaborator_phones;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.collaborator_phones FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.collaborator_emails ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.collaborator_emails FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.collaborator_emails TO authenticated;
GRANT ALL ON public.collaborator_emails TO service_role;
DROP POLICY IF EXISTS collaborator_emails_admin_write ON public.collaborator_emails;
CREATE POLICY collaborator_emails_admin_write ON public.collaborator_emails FOR ALL TO authenticated USING ((SELECT private.can_access_registry('rh'::text))) WITH CHECK ((SELECT private.can_access_registry('rh'::text)));
DROP POLICY IF EXISTS collaborator_emails_select ON public.collaborator_emails;
CREATE POLICY collaborator_emails_select ON public.collaborator_emails FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.collaborator_emails;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.collaborator_emails FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.collaborator_emergency_contacts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.collaborator_emergency_contacts FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.collaborator_emergency_contacts TO authenticated;
GRANT ALL ON public.collaborator_emergency_contacts TO service_role;
DROP POLICY IF EXISTS collaborator_emergency_contacts_admin_write ON public.collaborator_emergency_contacts;
CREATE POLICY collaborator_emergency_contacts_admin_write ON public.collaborator_emergency_contacts FOR ALL TO authenticated USING ((SELECT private.can_access_registry('rh'::text))) WITH CHECK ((SELECT private.can_access_registry('rh'::text)));
DROP POLICY IF EXISTS collaborator_emergency_contacts_select ON public.collaborator_emergency_contacts;
CREATE POLICY collaborator_emergency_contacts_select ON public.collaborator_emergency_contacts FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.collaborator_emergency_contacts;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.collaborator_emergency_contacts FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.emergency_contacts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.emergency_contacts FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.emergency_contacts TO authenticated;
GRANT ALL ON public.emergency_contacts TO service_role;
DROP POLICY IF EXISTS emergency_contacts_admin_write ON public.emergency_contacts;
CREATE POLICY emergency_contacts_admin_write ON public.emergency_contacts FOR ALL TO authenticated USING ((SELECT private.can_access_registry('rh'::text))) WITH CHECK ((SELECT private.can_access_registry('rh'::text)));
DROP POLICY IF EXISTS emergency_contacts_select ON public.emergency_contacts;
CREATE POLICY emergency_contacts_select ON public.emergency_contacts FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.emergency_contacts;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.emergency_contacts FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.collaborator_health_restrictions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.collaborator_health_restrictions FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.collaborator_health_restrictions TO authenticated;
GRANT ALL ON public.collaborator_health_restrictions TO service_role;
DROP POLICY IF EXISTS collaborator_health_restrictions_admin_write ON public.collaborator_health_restrictions;
CREATE POLICY collaborator_health_restrictions_admin_write ON public.collaborator_health_restrictions FOR ALL TO authenticated USING ((SELECT private.can_access_registry('rh'::text))) WITH CHECK ((SELECT private.can_access_registry('rh'::text)));
DROP POLICY IF EXISTS collaborator_health_restrictions_select ON public.collaborator_health_restrictions;
CREATE POLICY collaborator_health_restrictions_select ON public.collaborator_health_restrictions FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.collaborator_health_restrictions;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.collaborator_health_restrictions FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.collaborator_specialties ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.collaborator_specialties FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.collaborator_specialties TO authenticated;
GRANT ALL ON public.collaborator_specialties TO service_role;
DROP POLICY IF EXISTS collaborator_specialties_admin_write ON public.collaborator_specialties;
CREATE POLICY collaborator_specialties_admin_write ON public.collaborator_specialties FOR ALL TO authenticated USING ((SELECT private.can_access_registry('rh'::text))) WITH CHECK ((SELECT private.can_access_registry('rh'::text)));
DROP POLICY IF EXISTS collaborator_specialties_select ON public.collaborator_specialties;
CREATE POLICY collaborator_specialties_select ON public.collaborator_specialties FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.collaborator_specialties;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.collaborator_specialties FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.project_members ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.project_members FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.project_members TO authenticated;
GRANT ALL ON public.project_members TO service_role;
DROP POLICY IF EXISTS project_members_select ON public.project_members;
CREATE POLICY project_members_select ON public.project_members FOR SELECT TO authenticated USING (project_id IN (SELECT private.readable_project_ids()));
DROP POLICY IF EXISTS project_members_write ON public.project_members;
CREATE POLICY project_members_write ON public.project_members FOR ALL TO authenticated USING (project_id IN (SELECT private.writable_project_ids())) WITH CHECK (project_id IN (SELECT private.writable_project_ids()));
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.project_members;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.project_members FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.turbine_stitched_images ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.turbine_stitched_images FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.turbine_stitched_images TO authenticated;
GRANT ALL ON public.turbine_stitched_images TO service_role;
DROP POLICY IF EXISTS turbine_stitched_images_select ON public.turbine_stitched_images;
CREATE POLICY turbine_stitched_images_select ON public.turbine_stitched_images FOR SELECT TO authenticated USING (EXISTS (SELECT 1 FROM public.turbines tu WHERE tu.id = turbine_stitched_images.turbine_id AND tu.project_id IN (SELECT private.readable_project_ids())));
DROP POLICY IF EXISTS turbine_stitched_images_write ON public.turbine_stitched_images;
CREATE POLICY turbine_stitched_images_write ON public.turbine_stitched_images FOR ALL TO authenticated USING (EXISTS (SELECT 1 FROM public.turbines tu WHERE tu.id = turbine_stitched_images.turbine_id AND tu.project_id IN (SELECT private.writable_project_ids()))) WITH CHECK (EXISTS (SELECT 1 FROM public.turbines tu WHERE tu.id = turbine_stitched_images.turbine_id AND tu.project_id IN (SELECT private.writable_project_ids())));
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.turbine_stitched_images;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.turbine_stitched_images FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.user_modules ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.user_modules FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.user_modules TO authenticated;
GRANT ALL ON public.user_modules TO service_role;
DROP POLICY IF EXISTS user_modules_select ON public.user_modules;
CREATE POLICY user_modules_select ON public.user_modules FOR SELECT TO authenticated USING (user_id = (SELECT auth.uid()) OR (SELECT private.is_admin()));
DROP POLICY IF EXISTS user_modules_admin_write ON public.user_modules;
CREATE POLICY user_modules_admin_write ON public.user_modules FOR ALL TO authenticated USING ((SELECT private.is_admin())) WITH CHECK ((SELECT private.is_admin()));
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.user_modules;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.user_modules FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.wtgm_photos ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.wtgm_photos FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.wtgm_photos TO authenticated;
GRANT ALL ON public.wtgm_photos TO service_role;
DROP POLICY IF EXISTS wtgm_photos_admin_all ON public.wtgm_photos;
CREATE POLICY wtgm_photos_admin_all ON public.wtgm_photos FOR ALL TO authenticated USING (get_current_user_role() = 'management'::access_role_enum) WITH CHECK (get_current_user_role() = 'management'::access_role_enum);
DROP POLICY IF EXISTS wtgm_photos_read ON public.wtgm_photos;
CREATE POLICY wtgm_photos_read ON public.wtgm_photos FOR SELECT TO authenticated USING (true);
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.wtgm_photos;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.wtgm_photos FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.wtgm_missing_fields ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.wtgm_missing_fields FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.wtgm_missing_fields TO authenticated;
GRANT ALL ON public.wtgm_missing_fields TO service_role;
DROP POLICY IF EXISTS wtgm_missing_fields_admin_all ON public.wtgm_missing_fields;
CREATE POLICY wtgm_missing_fields_admin_all ON public.wtgm_missing_fields FOR ALL TO authenticated USING (get_current_user_role() = 'management'::access_role_enum) WITH CHECK (get_current_user_role() = 'management'::access_role_enum);
DROP POLICY IF EXISTS wtgm_missing_fields_read ON public.wtgm_missing_fields;
CREATE POLICY wtgm_missing_fields_read ON public.wtgm_missing_fields FOR SELECT TO authenticated USING (true);
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.wtgm_missing_fields;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.wtgm_missing_fields FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.turbine_section_aliases ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.turbine_section_aliases FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.turbine_section_aliases TO authenticated;
GRANT ALL ON public.turbine_section_aliases TO service_role;
DROP POLICY IF EXISTS turbine_section_aliases_select ON public.turbine_section_aliases;
CREATE POLICY turbine_section_aliases_select ON public.turbine_section_aliases FOR SELECT TO authenticated USING (EXISTS (SELECT 1 FROM public.turbines tu WHERE tu.id = turbine_section_aliases.turbine_id AND tu.project_id IN (SELECT private.readable_project_ids())));
DROP POLICY IF EXISTS turbine_section_aliases_write ON public.turbine_section_aliases;
CREATE POLICY turbine_section_aliases_write ON public.turbine_section_aliases FOR ALL TO authenticated USING (EXISTS (SELECT 1 FROM public.turbines tu WHERE tu.id = turbine_section_aliases.turbine_id AND tu.project_id IN (SELECT private.writable_project_ids()))) WITH CHECK (EXISTS (SELECT 1 FROM public.turbines tu WHERE tu.id = turbine_section_aliases.turbine_id AND tu.project_id IN (SELECT private.writable_project_ids())));
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.turbine_section_aliases;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.turbine_section_aliases FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

-- FK a catálogo sobre columnas que la app escribe hoy: se agregan en la Fase C (90_contraer.sql)
--   collaborators(contract_type) → public.contract_types(code)
--   collaborators(department) → public.departments(code)
--   collaborators(education_level) → public.education_levels(code)
--   collaborators(marital_status) → public.marital_statuses(code)
--   collaborators(shift_type) → public.shift_types(code)
--   projects(created_by) → auth.users(id)
--   projects_backoffice(access_method) → public.access_methods(code)
--   repair_damages(access_method) → public.access_methods(code)
--   repair_material_usage(brand) → public.brands(id)
COMMIT;
NOTIFY pgrst, 'reload schema';
