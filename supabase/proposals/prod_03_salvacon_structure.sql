-- prod_03 · BORRADOR (no aplicado) · estructura de los módulos Salvacon en PRODUCCIÓN (yhmhpxwnxcbpouyoxarr).
-- Fuente: DDL extraído en solo lectura de pruebas (tddtfhmkjlpbcqtahcgf) el 2026-12-02. Solo estructura, sin datos
-- (los datos F1–F4 van después). Requiere prod_02 aplicado (usa private.audit_row_change, update_updated_at_column,
-- companies, wind_farms y wind_turbines, que ya existen en producción).
--
-- Diferencia deliberada con pruebas (endurecimiento): en pruebas 10 de estas tablas conservan los privilegios por
-- defecto de Supabase (authenticated con TRUNCATE, TRIGGER y REFERENCES; TRUNCATE ignora el RLS). Aquí TODAS quedan con
-- solo SELECT/INSERT/UPDATE/DELETE para authenticated y nada para anon. El RLS sigue decidiendo quién puede qué.
--
-- PENDIENTE de cotejar contra producción antes de aplicar (no se puede hasta reconectar el conector a producción):
--   * columnas nuevas en tablas que ya existen (projects: latitud/longitud; wind_farms: metadatos, ciudad, estado)
--   * funciones públicas y storage.objects (ver prod_05, aún sin escribir)

BEGIN;

-- ============================== 1) Tablas (orden por dependencias) ==============================
CREATE TABLE IF NOT EXISTS public.job_positions (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  name text NOT NULL,
  company text,
  is_active boolean DEFAULT true NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.collaborators (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  full_name text NOT NULL,
  first_name text,
  last_name text,
  second_last_name text,
  job_position_id uuid,
  manager_id uuid,
  employee_number integer,
  hire_date date,
  birth_date date,
  gender text,
  marital_status text,
  children_count integer,
  education_level text,
  degree_name text,
  curp text,
  nss text,
  rfc text,
  residence text,
  blood_type text,
  health_restrictions text,
  personal_phone text,
  home_phone text,
  work_phone text,
  work_email text,
  personal_email text,
  emergency_contact_name text,
  emergency_contact_curp text,
  emergency_contact_relationship text,
  emergency_contact_phone text,
  employer_registration text,
  position_type text,
  department text,
  area text,
  shift_type text,
  contract_type text,
  contract_end_date text,
  position_profile text,
  risk_premium text,
  is_technician boolean DEFAULT false NOT NULL,
  specialty text,
  technician_role text,
  is_active boolean DEFAULT true NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  contract_end_on date
);

CREATE TABLE IF NOT EXISTS public.company_contacts (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  company_id uuid,
  name text NOT NULL,
  job_title text,
  email text,
  phone text,
  is_active boolean DEFAULT true NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.components (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  name text NOT NULL,
  sort_order integer,
  is_active boolean DEFAULT true NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.manufacturers (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  name text NOT NULL,
  location text,
  contact text,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.manufacturer_models (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  manufacturer_id uuid NOT NULL,
  model text NOT NULL,
  platform text,
  type text,
  tower_height_m numeric,
  capacity_mw numeric,
  rotor_diameter_m numeric,
  rated_power_kw numeric,
  voltage_v numeric,
  frequency_hz numeric,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.materials (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  category text NOT NULL,
  name text NOT NULL,
  description text,
  brands text,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.services (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  name text NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  is_active boolean DEFAULT true NOT NULL,
  category text
);

CREATE TABLE IF NOT EXISTS public.vehicles (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  license_plate text,
  brand text,
  model text,
  year smallint,
  drivetrain text,
  insurance text,
  circulation_card text,
  maintenance text,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.wind_farm_clients (
  wind_farm_id uuid NOT NULL,
  company_id uuid NOT NULL,
  is_active boolean DEFAULT true NOT NULL,
  source text DEFAULT 'supabase'::text NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.projects_backoffice (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  code text,
  name text NOT NULL,
  client_id uuid,
  wind_farm_id uuid,
  service_id uuid,
  client_contact_id uuid,
  supervisor_id uuid,
  coordinator_id uuid,
  planner_id uuid,
  status text,
  workflow_state text,
  stage text,
  current_responsible_role text,
  service_category text,
  component text,
  start_date date,
  end_date date,
  actual_start_date date,
  actual_end_date date,
  turbines_planned text,
  turbines_planning_cap integer,
  turbines_involved integer,
  hours_per_turbine numeric(11,2),
  work_days_per_week smallint,
  work_hours_per_week numeric(5,2),
  access_method text,
  tools_ownership text,
  manufacturer text,
  contractor text,
  comments text,
  return_reason text,
  rejection_code text,
  rejection_phase text,
  rejection_detail text,
  team_locked boolean DEFAULT false NOT NULL,
  planning_approved_at timestamp with time zone,
  commercial_approved_at timestamp with time zone,
  archived_type text,
  is_active boolean DEFAULT true NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  legacy_site_name text,
  legacy_source text
);

CREATE TABLE IF NOT EXISTS public.project_wind_farms (
  project_id uuid NOT NULL,
  wind_farm_id uuid NOT NULL,
  is_primary boolean DEFAULT false NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.project_turbines (
  project_id uuid NOT NULL,
  turbine_id uuid NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.project_teams (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  project_id uuid NOT NULL,
  name text NOT NULL,
  sort_order integer,
  is_active boolean DEFAULT true NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.project_technicians (
  project_id uuid NOT NULL,
  collaborator_id uuid NOT NULL,
  team_id uuid,
  is_leader boolean DEFAULT false NOT NULL,
  is_accredited boolean DEFAULT false NOT NULL,
  is_supervisor boolean DEFAULT false NOT NULL,
  start_date date,
  end_date date,
  is_active boolean DEFAULT true NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE IF NOT EXISTS public.project_role_events (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  project_id uuid NOT NULL,
  team_id uuid,
  principal_id uuid,
  helper_id uuid,
  principal_substitute_id uuid,
  helper_substitute_id uuid,
  event_at timestamp with time zone,
  event_type text,
  auto_assigned boolean,
  notes text,
  created_at timestamp with time zone DEFAULT now() NOT NULL
);

-- ============================== 2) Claves primarias, únicas y CHECK ==============================
ALTER TABLE public.job_positions ADD CONSTRAINT job_positions_pkey PRIMARY KEY (id);
ALTER TABLE public.job_positions ADD CONSTRAINT job_positions_name_company_key UNIQUE (name, company);
ALTER TABLE public.collaborators ADD CONSTRAINT collaborators_pkey PRIMARY KEY (id);
ALTER TABLE public.company_contacts ADD CONSTRAINT company_contacts_pkey PRIMARY KEY (id);
ALTER TABLE public.components ADD CONSTRAINT components_pkey PRIMARY KEY (id);
ALTER TABLE public.components ADD CONSTRAINT components_name_key UNIQUE (name);
ALTER TABLE public.manufacturers ADD CONSTRAINT manufacturers_pkey PRIMARY KEY (id);
ALTER TABLE public.manufacturers ADD CONSTRAINT manufacturers_name_key UNIQUE (name);
ALTER TABLE public.manufacturer_models ADD CONSTRAINT manufacturer_models_pkey PRIMARY KEY (id);
ALTER TABLE public.manufacturer_models ADD CONSTRAINT manufacturer_models_manufacturer_model_key UNIQUE (manufacturer_id, model);
ALTER TABLE public.manufacturer_models ADD CONSTRAINT manufacturer_models_capacity_mw_check CHECK (((capacity_mw IS NULL) OR (capacity_mw > (0)::numeric)));
ALTER TABLE public.manufacturer_models ADD CONSTRAINT manufacturer_models_frequency_hz_check CHECK (((frequency_hz IS NULL) OR (frequency_hz > (0)::numeric)));
ALTER TABLE public.manufacturer_models ADD CONSTRAINT manufacturer_models_rated_power_kw_check CHECK (((rated_power_kw IS NULL) OR (rated_power_kw > (0)::numeric)));
ALTER TABLE public.manufacturer_models ADD CONSTRAINT manufacturer_models_rotor_diameter_m_check CHECK (((rotor_diameter_m IS NULL) OR (rotor_diameter_m > (0)::numeric)));
ALTER TABLE public.manufacturer_models ADD CONSTRAINT manufacturer_models_tower_height_m_check CHECK (((tower_height_m IS NULL) OR (tower_height_m > (0)::numeric)));
ALTER TABLE public.manufacturer_models ADD CONSTRAINT manufacturer_models_voltage_v_check CHECK (((voltage_v IS NULL) OR (voltage_v > (0)::numeric)));
ALTER TABLE public.materials ADD CONSTRAINT materials_pkey PRIMARY KEY (id);
ALTER TABLE public.materials ADD CONSTRAINT materials_category_name_key UNIQUE (category, name);
ALTER TABLE public.materials ADD CONSTRAINT materials_category_check CHECK ((category = ANY (ARRAY['consumable'::text, 'tool'::text, 'substance'::text])));
ALTER TABLE public.services ADD CONSTRAINT services_pkey PRIMARY KEY (id);
ALTER TABLE public.services ADD CONSTRAINT services_name_key UNIQUE (name);
ALTER TABLE public.vehicles ADD CONSTRAINT vehicles_pkey PRIMARY KEY (id);
ALTER TABLE public.vehicles ADD CONSTRAINT vehicles_license_plate_key UNIQUE (license_plate);
ALTER TABLE public.vehicles ADD CONSTRAINT vehicles_year_check CHECK (((year IS NULL) OR ((year >= 1950) AND (year <= 2100))));
ALTER TABLE public.wind_farm_clients ADD CONSTRAINT wind_farm_clients_pkey PRIMARY KEY (wind_farm_id, company_id);
ALTER TABLE public.projects_backoffice ADD CONSTRAINT projects_backoffice_pkey PRIMARY KEY (id);
ALTER TABLE public.projects_backoffice ADD CONSTRAINT projects_backoffice_status_check CHECK (((status IS NULL) OR (status = ANY (ARRAY['planificacion'::text, 'programado'::text, 'en_ejecucion'::text, 'pausado'::text, 'finalizado'::text, 'cancelado'::text, 'rechazado'::text]))));
ALTER TABLE public.project_wind_farms ADD CONSTRAINT project_wind_farms_pkey PRIMARY KEY (project_id, wind_farm_id);
ALTER TABLE public.project_turbines ADD CONSTRAINT project_turbines_pkey PRIMARY KEY (project_id, turbine_id);
ALTER TABLE public.project_teams ADD CONSTRAINT project_teams_pkey PRIMARY KEY (id);
ALTER TABLE public.project_technicians ADD CONSTRAINT project_technicians_pkey PRIMARY KEY (project_id, collaborator_id);
ALTER TABLE public.project_role_events ADD CONSTRAINT project_role_events_pkey PRIMARY KEY (id);

-- ============================== 3) Claves foráneas ==============================
ALTER TABLE public.collaborators ADD CONSTRAINT collaborators_job_position_id_fkey FOREIGN KEY (job_position_id) REFERENCES public.job_positions(id) ON DELETE SET NULL;
ALTER TABLE public.collaborators ADD CONSTRAINT collaborators_manager_id_fkey FOREIGN KEY (manager_id) REFERENCES public.collaborators(id) ON DELETE SET NULL;
ALTER TABLE public.company_contacts ADD CONSTRAINT company_contacts_company_id_fkey FOREIGN KEY (company_id) REFERENCES public.companies(id) ON DELETE SET NULL;
ALTER TABLE public.manufacturer_models ADD CONSTRAINT manufacturer_models_manufacturer_id_fkey FOREIGN KEY (manufacturer_id) REFERENCES public.manufacturers(id) ON DELETE CASCADE;
ALTER TABLE public.wind_farm_clients ADD CONSTRAINT wind_farm_clients_company_id_fkey FOREIGN KEY (company_id) REFERENCES public.companies(id) ON DELETE CASCADE;
ALTER TABLE public.wind_farm_clients ADD CONSTRAINT wind_farm_clients_wind_farm_id_fkey FOREIGN KEY (wind_farm_id) REFERENCES public.wind_farms(id) ON DELETE CASCADE;
ALTER TABLE public.projects_backoffice ADD CONSTRAINT projects_backoffice_client_contact_id_fkey FOREIGN KEY (client_contact_id) REFERENCES public.company_contacts(id) ON DELETE SET NULL;
ALTER TABLE public.projects_backoffice ADD CONSTRAINT projects_backoffice_client_id_fkey FOREIGN KEY (client_id) REFERENCES public.companies(id) ON DELETE SET NULL;
ALTER TABLE public.projects_backoffice ADD CONSTRAINT projects_backoffice_coordinator_id_fkey FOREIGN KEY (coordinator_id) REFERENCES public.collaborators(id) ON DELETE SET NULL;
ALTER TABLE public.projects_backoffice ADD CONSTRAINT projects_backoffice_planner_id_fkey FOREIGN KEY (planner_id) REFERENCES public.collaborators(id) ON DELETE SET NULL;
ALTER TABLE public.projects_backoffice ADD CONSTRAINT projects_backoffice_service_id_fkey FOREIGN KEY (service_id) REFERENCES public.services(id) ON DELETE SET NULL;
ALTER TABLE public.projects_backoffice ADD CONSTRAINT projects_backoffice_supervisor_id_fkey FOREIGN KEY (supervisor_id) REFERENCES public.collaborators(id) ON DELETE SET NULL;
ALTER TABLE public.projects_backoffice ADD CONSTRAINT projects_backoffice_wind_farm_id_fkey FOREIGN KEY (wind_farm_id) REFERENCES public.wind_farms(id) ON DELETE SET NULL;
ALTER TABLE public.project_wind_farms ADD CONSTRAINT project_wind_farms_project_id_fkey FOREIGN KEY (project_id) REFERENCES public.projects_backoffice(id) ON DELETE CASCADE;
ALTER TABLE public.project_wind_farms ADD CONSTRAINT project_wind_farms_wind_farm_id_fkey FOREIGN KEY (wind_farm_id) REFERENCES public.wind_farms(id) ON DELETE CASCADE;
ALTER TABLE public.project_turbines ADD CONSTRAINT project_turbines_project_id_fkey FOREIGN KEY (project_id) REFERENCES public.projects_backoffice(id) ON DELETE CASCADE;
ALTER TABLE public.project_turbines ADD CONSTRAINT project_turbines_turbine_id_fkey FOREIGN KEY (turbine_id) REFERENCES public.wind_turbines(id) ON DELETE CASCADE;
ALTER TABLE public.project_teams ADD CONSTRAINT project_teams_project_id_fkey FOREIGN KEY (project_id) REFERENCES public.projects_backoffice(id) ON DELETE CASCADE;
ALTER TABLE public.project_technicians ADD CONSTRAINT project_technicians_collaborator_id_fkey FOREIGN KEY (collaborator_id) REFERENCES public.collaborators(id) ON DELETE CASCADE;
ALTER TABLE public.project_technicians ADD CONSTRAINT project_technicians_project_id_fkey FOREIGN KEY (project_id) REFERENCES public.projects_backoffice(id) ON DELETE CASCADE;
ALTER TABLE public.project_technicians ADD CONSTRAINT project_technicians_team_id_fkey FOREIGN KEY (team_id) REFERENCES public.project_teams(id) ON DELETE SET NULL;
ALTER TABLE public.project_role_events ADD CONSTRAINT project_role_events_helper_id_fkey FOREIGN KEY (helper_id) REFERENCES public.collaborators(id) ON DELETE SET NULL;
ALTER TABLE public.project_role_events ADD CONSTRAINT project_role_events_helper_substitute_id_fkey FOREIGN KEY (helper_substitute_id) REFERENCES public.collaborators(id) ON DELETE SET NULL;
ALTER TABLE public.project_role_events ADD CONSTRAINT project_role_events_principal_id_fkey FOREIGN KEY (principal_id) REFERENCES public.collaborators(id) ON DELETE SET NULL;
ALTER TABLE public.project_role_events ADD CONSTRAINT project_role_events_principal_substitute_id_fkey FOREIGN KEY (principal_substitute_id) REFERENCES public.collaborators(id) ON DELETE SET NULL;
ALTER TABLE public.project_role_events ADD CONSTRAINT project_role_events_project_id_fkey FOREIGN KEY (project_id) REFERENCES public.projects_backoffice(id) ON DELETE CASCADE;
ALTER TABLE public.project_role_events ADD CONSTRAINT project_role_events_team_id_fkey FOREIGN KEY (team_id) REFERENCES public.project_teams(id) ON DELETE SET NULL;

-- ============================== 4) Índices ==============================
CREATE INDEX collaborators_job_position_idx ON public.collaborators USING btree (job_position_id);
CREATE INDEX collaborators_manager_idx ON public.collaborators USING btree (manager_id);
CREATE UNIQUE INDEX collaborators_curp_key ON public.collaborators USING btree (upper(TRIM(BOTH FROM curp))) WHERE (NULLIF(TRIM(BOTH FROM curp), ''::text) IS NOT NULL);
CREATE INDEX company_contacts_company_idx ON public.company_contacts USING btree (company_id);
CREATE INDEX manufacturer_models_manufacturer_idx ON public.manufacturer_models USING btree (manufacturer_id);
CREATE INDEX project_technicians_collaborator_idx ON public.project_technicians USING btree (collaborator_id);
CREATE INDEX project_turbines_turbine_idx ON public.project_turbines USING btree (turbine_id);
CREATE INDEX project_wind_farms_farm_idx ON public.project_wind_farms USING btree (wind_farm_id);
CREATE INDEX projects_backoffice_client_idx ON public.projects_backoffice USING btree (client_id);
CREATE INDEX projects_backoffice_legacy_source_idx ON public.projects_backoffice USING btree (legacy_source);
CREATE INDEX projects_backoffice_wind_farm_idx ON public.projects_backoffice USING btree (wind_farm_id);

-- ============================== 5) Triggers ==============================
-- updated_at (collaborators, company_contacts, job_positions, manufacturer_models, manufacturers, materials,
-- projects_backoffice, services, vehicles)
CREATE TRIGGER update_collaborators_modtime BEFORE UPDATE ON public.collaborators FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER update_company_contacts_modtime BEFORE UPDATE ON public.company_contacts FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER update_job_positions_modtime BEFORE UPDATE ON public.job_positions FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER update_manufacturer_models_modtime BEFORE UPDATE ON public.manufacturer_models FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER update_manufacturers_modtime BEFORE UPDATE ON public.manufacturers FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER update_materials_modtime BEFORE UPDATE ON public.materials FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER update_projects_backoffice_modtime BEFORE UPDATE ON public.projects_backoffice FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER update_services_modtime BEFORE UPDATE ON public.services FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER update_vehicles_modtime BEFORE UPDATE ON public.vehicles FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- auditoría (todas menos collaborators, que en pruebas no la tiene: datos personales/RH)
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.company_contacts FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.components FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.job_positions FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.manufacturer_models FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.manufacturers FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.materials FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.project_role_events FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.project_teams FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.project_technicians FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.project_turbines FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.project_wind_farms FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.projects_backoffice FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.services FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.vehicles FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.wind_farm_clients FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

-- ============================== 6) RLS y permisos ==============================
-- Las políticas van en prod_04. Con RLS activado y sin políticas, nadie accede por la API hasta que se aplique prod_04:
-- prod_03 y prod_04 deben aplicarse seguidos.
ALTER TABLE public.collaborators        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.company_contacts     ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.components           ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.job_positions        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.manufacturer_models  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.manufacturers        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.materials            ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_role_events  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_teams        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_technicians  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_turbines     ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_wind_farms   ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.projects_backoffice  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.services             ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vehicles             ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.wind_farm_clients    ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE
  public.collaborators, public.company_contacts, public.components, public.job_positions,
  public.manufacturer_models, public.manufacturers, public.materials, public.project_role_events,
  public.project_teams, public.project_technicians, public.project_turbines, public.project_wind_farms,
  public.projects_backoffice, public.services, public.vehicles, public.wind_farm_clients
  FROM PUBLIC, anon, authenticated;

GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE
  public.collaborators, public.company_contacts, public.components, public.job_positions,
  public.manufacturer_models, public.manufacturers, public.materials, public.project_role_events,
  public.project_teams, public.project_technicians, public.project_turbines, public.project_wind_farms,
  public.projects_backoffice, public.services, public.vehicles, public.wind_farm_clients
  TO authenticated;

COMMIT;
