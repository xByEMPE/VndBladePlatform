-- =====================================================================================
-- 20 · Catálogos (Hoja 5 «Catálogos»): tablas nuevas + ajustes a los catálogos repair_* y materials
-- Generado por gen_fase_a.py desde Auditoria_Docker_Normalizacion.xlsx (hojas 2 y 2b) = Normalización.xlsx
-- Fase A (expandir): no borra columnas, no cambia tipos ni valores de columnas que la app ya usa.
-- Reversa: 99_revertir_todo.sql
-- =====================================================================================
\set ON_ERROR_STOP 1
BEGIN;
SET LOCAL search_path = public;

-- access_methods  (CREAR)
CREATE TABLE IF NOT EXISTS public.access_methods (
  code text NOT NULL,
  name text NOT NULL,
  CONSTRAINT access_methods_pkey PRIMARY KEY (code));

-- marital_statuses  (CREAR)
CREATE TABLE IF NOT EXISTS public.marital_statuses (
  code text NOT NULL,
  name text NOT NULL,
  CONSTRAINT marital_statuses_pkey PRIMARY KEY (code));

-- education_levels  (CREAR)
CREATE TABLE IF NOT EXISTS public.education_levels (
  code text NOT NULL,
  name text NOT NULL,
  CONSTRAINT education_levels_pkey PRIMARY KEY (code));

-- shift_types  (CREAR)
CREATE TABLE IF NOT EXISTS public.shift_types (
  code text NOT NULL,
  name text NOT NULL,
  CONSTRAINT shift_types_pkey PRIMARY KEY (code));

-- contract_types  (CREAR)
CREATE TABLE IF NOT EXISTS public.contract_types (
  code text NOT NULL,
  name text NOT NULL,
  CONSTRAINT contract_types_pkey PRIMARY KEY (code));

-- departments  (CREAR)
CREATE TABLE IF NOT EXISTS public.departments (
  code text NOT NULL,
  name text NOT NULL,
  CONSTRAINT departments_pkey PRIMARY KEY (code));

-- relationships  (CREAR)
CREATE TABLE IF NOT EXISTS public.relationships (
  code text NOT NULL,
  name text NOT NULL,
  CONSTRAINT relationships_pkey PRIMARY KEY (code));

-- specialties  (CREAR)
CREATE TABLE IF NOT EXISTS public.specialties (
  code text NOT NULL,
  name text NOT NULL,
  CONSTRAINT specialties_pkey PRIMARY KEY (code));

-- brands  (CREAR)
CREATE TABLE IF NOT EXISTS public.brands (
  id smallint NOT NULL,
  name text NOT NULL,
  CONSTRAINT brands_pkey PRIMARY KEY (id),
  UNIQUE (name));

-- material_roles  (CREAR)
CREATE TABLE IF NOT EXISTS public.material_roles (
  code text NOT NULL,
  description text NOT NULL,
  CONSTRAINT material_roles_pkey PRIMARY KEY (code));

-- repair_parameters  (CREAR)
CREATE TABLE IF NOT EXISTS public.repair_parameters (
  parameter_code text NOT NULL,
  unit text,
  value_type text NOT NULL,
  description text,
  CONSTRAINT repair_parameters_pkey PRIMARY KEY (parameter_code));

-- repair_process_parameters  (CREAR)
CREATE TABLE IF NOT EXISTS public.repair_process_parameters (
  process_id smallint NOT NULL,
  parameter_code text NOT NULL,
  CONSTRAINT repair_process_parameters_pkey PRIMARY KEY (process_id, parameter_code),
  CONSTRAINT repair_process_parameters_process_id_fkey FOREIGN KEY (process_id) REFERENCES public.repair_processes (id) ON DELETE CASCADE,
  CONSTRAINT repair_process_parameters_parameter_code_fkey FOREIGN KEY (parameter_code) REFERENCES public.repair_parameters (parameter_code) ON DELETE CASCADE);
CREATE INDEX IF NOT EXISTS repair_process_parameters_parameter_code_idx ON public.repair_process_parameters (parameter_code);

-- repair_process_material_roles  (CREAR)
CREATE TABLE IF NOT EXISTS public.repair_process_material_roles (
  process_id smallint NOT NULL,
  material_role text NOT NULL,
  CONSTRAINT repair_process_material_roles_pkey PRIMARY KEY (process_id, material_role),
  CONSTRAINT repair_process_material_roles_process_id_fkey FOREIGN KEY (process_id) REFERENCES public.repair_processes (id) ON DELETE CASCADE,
  CONSTRAINT repair_process_material_roles_material_role_fkey FOREIGN KEY (material_role) REFERENCES public.material_roles (code) ON DELETE CASCADE);
CREATE INDEX IF NOT EXISTS repair_process_material_roles_material_role_idx ON public.repair_process_material_roles (material_role);

-- repair_damage_type_aliases  (CREAR)
CREATE TABLE IF NOT EXISTS public.repair_damage_type_aliases (
  alias text NOT NULL,
  damage_type_id uuid NOT NULL,
  CONSTRAINT repair_damage_type_aliases_pkey PRIMARY KEY (alias),
  CONSTRAINT repair_damage_type_aliases_damage_type_id_fkey FOREIGN KEY (damage_type_id) REFERENCES public.repair_damage_types (id));
CREATE INDEX IF NOT EXISTS repair_damage_type_aliases_damage_type_id_idx ON public.repair_damage_type_aliases (damage_type_id);

-- material_fabric_weights  (CREAR)
CREATE TABLE IF NOT EXISTS public.material_fabric_weights (
  material_id uuid NOT NULL,
  weight_gsm integer NOT NULL CHECK (weight_gsm > 0),
  CONSTRAINT material_fabric_weights_pkey PRIMARY KEY (material_id, weight_gsm),
  CONSTRAINT material_fabric_weights_material_id_fkey FOREIGN KEY (material_id) REFERENCES public.materials (id) ON DELETE CASCADE);

-- employer_registrations  (CREAR)
CREATE TABLE IF NOT EXISTS public.employer_registrations (
  registration text NOT NULL CHECK (registration ~ '^[A-Z][0-9]{10}$'),
  company_id uuid NOT NULL,
  CONSTRAINT employer_registrations_pkey PRIMARY KEY (registration),
  CONSTRAINT employer_registrations_company_id_fkey FOREIGN KEY (company_id) REFERENCES public.companies (id));
CREATE INDEX IF NOT EXISTS employer_registrations_company_id_idx ON public.employer_registrations (company_id);

-- repair_locations  (CREAR (paridad Supabase f5 + normalizar))
DO $$ BEGIN ALTER TABLE public.repair_locations ADD CONSTRAINT repair_locations_zone_side_key UNIQUE (zone, side); EXCEPTION WHEN duplicate_table OR duplicate_object THEN NULL; END $$;

-- repair_damage_types  (CREAR (paridad Supabase f5 + normalizar))
ALTER TABLE public.repair_damage_types
  ADD COLUMN IF NOT EXISTS nature text CHECK (nature IN ('estetico', 'estructural', 'servicio'));

-- repair_photo_types  (CREAR (paridad Supabase f5 + normalizar))
ALTER TABLE public.repair_photo_types
  ADD COLUMN IF NOT EXISTS applies_to text CHECK (applies_to IN ('reparacion', 'pala', 'material'));

-- materials  (MODIFICAR)
ALTER TABLE public.materials
  ADD COLUMN IF NOT EXISTS is_active boolean DEFAULT true NOT NULL,
  ADD COLUMN IF NOT EXISTS merged_into_id uuid;
DO $$ BEGIN ALTER TABLE public.materials ADD CONSTRAINT materials_merged_into_id_fkey FOREIGN KEY (merged_into_id) REFERENCES public.materials (id); EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE INDEX IF NOT EXISTS materials_merged_into_id_idx ON public.materials (merged_into_id);

-- RLS, permisos y auditoría
ALTER TABLE public.access_methods ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.access_methods FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.access_methods TO authenticated;
GRANT ALL ON public.access_methods TO service_role;
DROP POLICY IF EXISTS access_methods_admin_write ON public.access_methods;
CREATE POLICY access_methods_admin_write ON public.access_methods FOR ALL TO authenticated USING ((SELECT private.can_access_registry('proyectos'::text))) WITH CHECK ((SELECT private.can_access_registry('proyectos'::text)));
DROP POLICY IF EXISTS access_methods_select ON public.access_methods;
CREATE POLICY access_methods_select ON public.access_methods FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.access_methods;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.access_methods FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.marital_statuses ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.marital_statuses FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.marital_statuses TO authenticated;
GRANT ALL ON public.marital_statuses TO service_role;
DROP POLICY IF EXISTS marital_statuses_admin_write ON public.marital_statuses;
CREATE POLICY marital_statuses_admin_write ON public.marital_statuses FOR ALL TO authenticated USING ((SELECT private.can_access_registry('rh'::text))) WITH CHECK ((SELECT private.can_access_registry('rh'::text)));
DROP POLICY IF EXISTS marital_statuses_select ON public.marital_statuses;
CREATE POLICY marital_statuses_select ON public.marital_statuses FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.marital_statuses;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.marital_statuses FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.education_levels ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.education_levels FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.education_levels TO authenticated;
GRANT ALL ON public.education_levels TO service_role;
DROP POLICY IF EXISTS education_levels_admin_write ON public.education_levels;
CREATE POLICY education_levels_admin_write ON public.education_levels FOR ALL TO authenticated USING ((SELECT private.can_access_registry('rh'::text))) WITH CHECK ((SELECT private.can_access_registry('rh'::text)));
DROP POLICY IF EXISTS education_levels_select ON public.education_levels;
CREATE POLICY education_levels_select ON public.education_levels FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.education_levels;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.education_levels FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.shift_types ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.shift_types FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.shift_types TO authenticated;
GRANT ALL ON public.shift_types TO service_role;
DROP POLICY IF EXISTS shift_types_admin_write ON public.shift_types;
CREATE POLICY shift_types_admin_write ON public.shift_types FOR ALL TO authenticated USING ((SELECT private.can_access_registry('rh'::text))) WITH CHECK ((SELECT private.can_access_registry('rh'::text)));
DROP POLICY IF EXISTS shift_types_select ON public.shift_types;
CREATE POLICY shift_types_select ON public.shift_types FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.shift_types;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.shift_types FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.contract_types ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.contract_types FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.contract_types TO authenticated;
GRANT ALL ON public.contract_types TO service_role;
DROP POLICY IF EXISTS contract_types_admin_write ON public.contract_types;
CREATE POLICY contract_types_admin_write ON public.contract_types FOR ALL TO authenticated USING ((SELECT private.can_access_registry('rh'::text))) WITH CHECK ((SELECT private.can_access_registry('rh'::text)));
DROP POLICY IF EXISTS contract_types_select ON public.contract_types;
CREATE POLICY contract_types_select ON public.contract_types FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.contract_types;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.contract_types FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.departments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.departments FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.departments TO authenticated;
GRANT ALL ON public.departments TO service_role;
DROP POLICY IF EXISTS departments_admin_write ON public.departments;
CREATE POLICY departments_admin_write ON public.departments FOR ALL TO authenticated USING ((SELECT private.can_access_registry('rh'::text))) WITH CHECK ((SELECT private.can_access_registry('rh'::text)));
DROP POLICY IF EXISTS departments_select ON public.departments;
CREATE POLICY departments_select ON public.departments FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.departments;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.departments FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.relationships ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.relationships FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.relationships TO authenticated;
GRANT ALL ON public.relationships TO service_role;
DROP POLICY IF EXISTS relationships_admin_write ON public.relationships;
CREATE POLICY relationships_admin_write ON public.relationships FOR ALL TO authenticated USING ((SELECT private.can_access_registry('rh'::text))) WITH CHECK ((SELECT private.can_access_registry('rh'::text)));
DROP POLICY IF EXISTS relationships_select ON public.relationships;
CREATE POLICY relationships_select ON public.relationships FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.relationships;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.relationships FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.specialties ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.specialties FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.specialties TO authenticated;
GRANT ALL ON public.specialties TO service_role;
DROP POLICY IF EXISTS specialties_admin_write ON public.specialties;
CREATE POLICY specialties_admin_write ON public.specialties FOR ALL TO authenticated USING ((SELECT private.can_access_registry('rh'::text))) WITH CHECK ((SELECT private.can_access_registry('rh'::text)));
DROP POLICY IF EXISTS specialties_select ON public.specialties;
CREATE POLICY specialties_select ON public.specialties FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.specialties;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.specialties FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.brands ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.brands FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.brands TO authenticated;
GRANT ALL ON public.brands TO service_role;
DROP POLICY IF EXISTS brands_admin_write ON public.brands;
CREATE POLICY brands_admin_write ON public.brands FOR ALL TO authenticated USING ((SELECT private.can_access_registry('materiales'::text))) WITH CHECK ((SELECT private.can_access_registry('materiales'::text)));
DROP POLICY IF EXISTS brands_select ON public.brands;
CREATE POLICY brands_select ON public.brands FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.brands;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.brands FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.material_roles ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.material_roles FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.material_roles TO authenticated;
GRANT ALL ON public.material_roles TO service_role;
DROP POLICY IF EXISTS material_roles_admin_write ON public.material_roles;
CREATE POLICY material_roles_admin_write ON public.material_roles FOR ALL TO authenticated USING ((SELECT private.can_access_registry('proyectos'::text))) WITH CHECK ((SELECT private.can_access_registry('proyectos'::text)));
DROP POLICY IF EXISTS material_roles_select ON public.material_roles;
CREATE POLICY material_roles_select ON public.material_roles FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.material_roles;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.material_roles FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.repair_parameters ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.repair_parameters FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.repair_parameters TO authenticated;
GRANT ALL ON public.repair_parameters TO service_role;
DROP POLICY IF EXISTS repair_parameters_admin_write ON public.repair_parameters;
CREATE POLICY repair_parameters_admin_write ON public.repair_parameters FOR ALL TO authenticated USING ((SELECT private.can_access_registry('proyectos'::text))) WITH CHECK ((SELECT private.can_access_registry('proyectos'::text)));
DROP POLICY IF EXISTS repair_parameters_select ON public.repair_parameters;
CREATE POLICY repair_parameters_select ON public.repair_parameters FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.repair_parameters;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.repair_parameters FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.repair_process_parameters ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.repair_process_parameters FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.repair_process_parameters TO authenticated;
GRANT ALL ON public.repair_process_parameters TO service_role;
DROP POLICY IF EXISTS repair_process_parameters_admin_write ON public.repair_process_parameters;
CREATE POLICY repair_process_parameters_admin_write ON public.repair_process_parameters FOR ALL TO authenticated USING ((SELECT private.can_access_registry('proyectos'::text))) WITH CHECK ((SELECT private.can_access_registry('proyectos'::text)));
DROP POLICY IF EXISTS repair_process_parameters_select ON public.repair_process_parameters;
CREATE POLICY repair_process_parameters_select ON public.repair_process_parameters FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.repair_process_parameters;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.repair_process_parameters FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.repair_process_material_roles ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.repair_process_material_roles FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.repair_process_material_roles TO authenticated;
GRANT ALL ON public.repair_process_material_roles TO service_role;
DROP POLICY IF EXISTS repair_process_material_roles_admin_write ON public.repair_process_material_roles;
CREATE POLICY repair_process_material_roles_admin_write ON public.repair_process_material_roles FOR ALL TO authenticated USING ((SELECT private.can_access_registry('proyectos'::text))) WITH CHECK ((SELECT private.can_access_registry('proyectos'::text)));
DROP POLICY IF EXISTS repair_process_material_roles_select ON public.repair_process_material_roles;
CREATE POLICY repair_process_material_roles_select ON public.repair_process_material_roles FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.repair_process_material_roles;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.repair_process_material_roles FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.repair_damage_type_aliases ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.repair_damage_type_aliases FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.repair_damage_type_aliases TO authenticated;
GRANT ALL ON public.repair_damage_type_aliases TO service_role;
DROP POLICY IF EXISTS repair_damage_type_aliases_admin_write ON public.repair_damage_type_aliases;
CREATE POLICY repair_damage_type_aliases_admin_write ON public.repair_damage_type_aliases FOR ALL TO authenticated USING ((SELECT private.can_access_registry('proyectos'::text))) WITH CHECK ((SELECT private.can_access_registry('proyectos'::text)));
DROP POLICY IF EXISTS repair_damage_type_aliases_select ON public.repair_damage_type_aliases;
CREATE POLICY repair_damage_type_aliases_select ON public.repair_damage_type_aliases FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.repair_damage_type_aliases;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.repair_damage_type_aliases FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.material_fabric_weights ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.material_fabric_weights FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.material_fabric_weights TO authenticated;
GRANT ALL ON public.material_fabric_weights TO service_role;
DROP POLICY IF EXISTS material_fabric_weights_admin_write ON public.material_fabric_weights;
CREATE POLICY material_fabric_weights_admin_write ON public.material_fabric_weights FOR ALL TO authenticated USING ((SELECT private.can_access_registry('materiales'::text))) WITH CHECK ((SELECT private.can_access_registry('materiales'::text)));
DROP POLICY IF EXISTS material_fabric_weights_select ON public.material_fabric_weights;
CREATE POLICY material_fabric_weights_select ON public.material_fabric_weights FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.material_fabric_weights;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.material_fabric_weights FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
ALTER TABLE public.employer_registrations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.employer_registrations FROM anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.employer_registrations TO authenticated;
GRANT ALL ON public.employer_registrations TO service_role;
DROP POLICY IF EXISTS employer_registrations_admin_write ON public.employer_registrations;
CREATE POLICY employer_registrations_admin_write ON public.employer_registrations FOR ALL TO authenticated USING ((SELECT private.can_access_registry('rh'::text))) WITH CHECK ((SELECT private.can_access_registry('rh'::text)));
DROP POLICY IF EXISTS employer_registrations_select ON public.employer_registrations;
CREATE POLICY employer_registrations_select ON public.employer_registrations FOR SELECT TO authenticated USING (private.is_staff());
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.employer_registrations;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR UPDATE OR DELETE ON public.employer_registrations FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

-- Mapas «valor capturado → valor canónico» de la Hoja 5 (secciones B y F). Los usan 40_backfill, 50_sync y la Fase C.
CREATE OR REPLACE FUNCTION legacy_archive.norm_key(v text) RETURNS text LANGUAGE sql IMMUTABLE AS $f$
  -- mayúsculas, sin acentos (Ñ se conserva), espacios simples y sin puntuación final ('IMPACTO DE BALA.' = 'IMPACTO DE BALA')
  SELECT nullif(regexp_replace(regexp_replace(upper(translate(btrim(v), 'áéíóúÁÉÍÓÚüÜ', 'aeiouAEIOUuU')), '\s+', ' ', 'g'), '[\s.,;:]+$', ''), '')
$f$;
CREATE TABLE IF NOT EXISTS legacy_archive.value_map (
  domain text NOT NULL,
  raw_key text NOT NULL,          -- legacy_archive.norm_key(valor capturado)
  canonical text,                 -- NULL = el valor no es dato válido (se archiva, no se migra)
  note text,
  PRIMARY KEY (domain, raw_key));
GRANT SELECT ON legacy_archive.value_map TO service_role;
COMMIT;
NOTIFY pgrst, 'reload schema';
