-- Réplica LOCAL de los módulos que en la nube (proyecto de pruebas tddtfhmkjlpbcqtahcgf) existen solo en la base:
--   salvacon_modules_schema, add_projects_lat_lon, add_city_state_to_wind_farms.
-- Reconstruido en 2026-12-01 de solo lectura (information_schema, pg_constraint, pg_policies, pg_indexes, pg_trigger).
-- Se aplica DESPUÉS de las migraciones <= 20261125220000 y ANTES de 20261127180000 (las políticas de escritura nacen con
-- private.is_admin(); las migraciones 20261127181000/182000 las migran a private.can_access_registry). SOLO base local.

ALTER TABLE public.projects ADD COLUMN IF NOT EXISTS lat double precision;
ALTER TABLE public.projects ADD COLUMN IF NOT EXISTS lon double precision;
ALTER TABLE public.wind_farms ADD COLUMN IF NOT EXISTS city text;
ALTER TABLE public.wind_farms ADD COLUMN IF NOT EXISTS state text;

CREATE TABLE IF NOT EXISTS public.manufacturers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL UNIQUE,
  location text, contact text,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.manufacturers IS 'Wind turbine manufacturers: one row per manufacturer.';

CREATE TABLE IF NOT EXISTS public.manufacturer_models (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  manufacturer_id uuid NOT NULL REFERENCES public.manufacturers(id) ON DELETE CASCADE,
  model text NOT NULL, platform text, type text,
  tower_height_m numeric CHECK (tower_height_m IS NULL OR tower_height_m > 0),
  capacity_mw numeric CHECK (capacity_mw IS NULL OR capacity_mw > 0),
  rotor_diameter_m numeric CHECK (rotor_diameter_m IS NULL OR rotor_diameter_m > 0),
  rated_power_kw numeric CHECK (rated_power_kw IS NULL OR rated_power_kw > 0),
  voltage_v numeric CHECK (voltage_v IS NULL OR voltage_v > 0),
  frequency_hz numeric CHECK (frequency_hz IS NULL OR frequency_hz > 0),
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT manufacturer_models_manufacturer_model_key UNIQUE (manufacturer_id, model)
);
COMMENT ON TABLE public.manufacturer_models IS 'Turbine models of each manufacturer (N per manufacturer).';
CREATE INDEX IF NOT EXISTS manufacturer_models_manufacturer_idx ON public.manufacturer_models (manufacturer_id);

-- companies y wind_farms: columnas que la nube tiene y el esquema del repo puede no tener
ALTER TABLE public.companies ADD COLUMN IF NOT EXISTS legal_name text;
ALTER TABLE public.companies ADD COLUMN IF NOT EXISTS tax_id text;
ALTER TABLE public.companies ADD COLUMN IF NOT EXISTS address text;
ALTER TABLE public.companies ADD COLUMN IF NOT EXISTS is_active boolean NOT NULL DEFAULT true;
ALTER TABLE public.companies ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE public.wind_farms ADD COLUMN IF NOT EXISTS client_id uuid REFERENCES public.companies(id) ON DELETE SET NULL;

CREATE TABLE IF NOT EXISTS public.company_contacts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id uuid REFERENCES public.companies(id) ON DELETE SET NULL,
  name text NOT NULL, job_title text, email text, phone text,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.company_contacts IS 'Client contacts (Salvacon ENCARGADOS, de-duplicated). company_id is null when Salvacon had no client for the contact.';
CREATE INDEX IF NOT EXISTS company_contacts_company_idx ON public.company_contacts (company_id);

CREATE TABLE IF NOT EXISTS public.materials (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  category text NOT NULL CHECK (category IN ('consumable','tool','substance')),
  name text NOT NULL, description text, brands text,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT materials_category_name_key UNIQUE (category, name)
);
COMMENT ON TABLE public.materials IS 'Repair materials catalog (consumables, tools, substances). Not linked to other tables yet.';

CREATE TABLE IF NOT EXISTS public.job_positions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL, company text,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT job_positions_name_company_key UNIQUE (name, company)
);

CREATE TABLE IF NOT EXISTS public.collaborators (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  full_name text NOT NULL, first_name text, last_name text, second_last_name text,
  job_position_id uuid REFERENCES public.job_positions(id) ON DELETE SET NULL,
  manager_id uuid REFERENCES public.collaborators(id) ON DELETE SET NULL,
  employee_number integer, hire_date date, birth_date date, gender text, marital_status text,
  children_count integer, education_level text, degree_name text,
  curp text, nss text, rfc text, residence text, blood_type text, health_restrictions text,
  personal_phone text, home_phone text, work_phone text, work_email text, personal_email text,
  emergency_contact_name text, emergency_contact_curp text, emergency_contact_relationship text, emergency_contact_phone text,
  employer_registration text, position_type text, department text, area text, shift_type text,
  contract_type text, contract_end_date text, position_profile text, risk_premium text,
  is_technician boolean NOT NULL DEFAULT false, specialty text, technician_role text,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.collaborators IS 'Employees and technicians fused in one table (Salvacon RH_COLABORADORES + TECNICOS). Contains sensitive personal data: admin only.';
CREATE INDEX IF NOT EXISTS collaborators_job_position_idx ON public.collaborators (job_position_id);
CREATE INDEX IF NOT EXISTS collaborators_manager_idx ON public.collaborators (manager_id);

CREATE TABLE IF NOT EXISTS public.services (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.vehicles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  license_plate text UNIQUE, brand text, model text,
  year smallint CHECK (year IS NULL OR (year >= 1950 AND year <= 2100)),
  drivetrain text, insurance text, circulation_card text, maintenance text,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.projects_backoffice (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text, name text NOT NULL,
  client_id uuid REFERENCES public.companies(id) ON DELETE SET NULL,
  wind_farm_id uuid REFERENCES public.wind_farms(id) ON DELETE SET NULL,
  service_id uuid REFERENCES public.services(id) ON DELETE SET NULL,
  client_contact_id uuid REFERENCES public.company_contacts(id) ON DELETE SET NULL,
  supervisor_id uuid REFERENCES public.collaborators(id) ON DELETE SET NULL,
  coordinator_id uuid REFERENCES public.collaborators(id) ON DELETE SET NULL,
  planner_id uuid REFERENCES public.collaborators(id) ON DELETE SET NULL,
  status text, workflow_state text, stage text, current_responsible_role text, service_category text, component text,
  start_date date, end_date date, actual_start_date date, actual_end_date date,
  turbines_planned text, turbines_planning_cap integer, turbines_involved integer,
  hours_per_turbine numeric, work_days_per_week smallint, work_hours_per_week numeric,
  access_method text, tools_ownership text, manufacturer text, contractor text, comments text,
  return_reason text, rejection_code text, rejection_phase text, rejection_detail text,
  team_locked boolean NOT NULL DEFAULT false,
  planning_approved_at timestamptz, commercial_approved_at timestamptz, archived_type text,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.projects_backoffice IS 'Back-office projects (structure from Salvacon PROYECTOS). Empty on purpose: no data is migrated yet; separate from public.projects.';
CREATE INDEX IF NOT EXISTS projects_backoffice_client_idx ON public.projects_backoffice (client_id);
CREATE INDEX IF NOT EXISTS projects_backoffice_wind_farm_idx ON public.projects_backoffice (wind_farm_id);

CREATE OR REPLACE FUNCTION public.update_updated_at_column() RETURNS trigger LANGUAGE plpgsql SET search_path TO 'public' AS $f$
BEGIN NEW.updated_at = NOW(); RETURN NEW; END; $f$;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['manufacturers','manufacturer_models','company_contacts','materials','job_positions','collaborators','services','vehicles','projects_backoffice'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('DROP TRIGGER IF EXISTS update_%s_modtime ON public.%I', t, t);
    EXECUTE format('CREATE TRIGGER update_%s_modtime BEFORE UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column()', t, t);
    IF t <> 'collaborators' THEN
      EXECUTE format('DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.%I', t);
      EXECUTE format('CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION private.audit_row_change()', t);
    END IF;
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t||'_select', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR SELECT TO authenticated USING (private.is_staff())', t||'_select', t);
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', t||'_admin_write', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR ALL TO authenticated USING ((SELECT private.is_admin())) WITH CHECK ((SELECT private.is_admin()))', t||'_admin_write', t);
  END LOOP;
END $$;

GRANT SELECT, INSERT, UPDATE, DELETE ON public.manufacturers, public.manufacturer_models, public.company_contacts, public.materials,
  public.job_positions, public.collaborators, public.services, public.vehicles, public.projects_backoffice TO authenticated;
