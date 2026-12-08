-- =====================================================================================
-- 99 · REVERSA de la Fase A (scripts 40 → 10). Deja la base como quedó tras el Paso 0 (00 + 01).
-- Generado por gen_fase_a.py. Restaura en sitio, desde legacy_archive, los catálogos que 21 corrigió.
-- La reversa del Paso 0 (tablas repair_*, telas, legacy_source) está en 98_revertir_paso0.sql.
-- =====================================================================================
\set ON_ERROR_STOP 1
BEGIN;
SET LOCAL search_path = public;
DO $$ BEGIN
  IF to_regnamespace('legacy_archive') IS NULL THEN RAISE EXCEPTION 'No existe legacy_archive: no hay de dónde restaurar'; END IF;
END $$;
-- 40 · (secciones de reversa de los backfill: se agregan al escribir cada 40_backfill_*.sql)
-- la reversa no debe mover updated_at ni llenar audit_logs: triggers de usuario apagados durante el script
DO $$ DECLARE t text; BEGIN FOR t IN SELECT tablename FROM pg_tables WHERE schemaname = 'public' LOOP
  EXECUTE format('ALTER TABLE public.%I DISABLE TRIGGER USER', t); END LOOP; END $$;
-- 60 · funciones reescritas → definición original guardada en legacy_archive.function_backup
DO $$ DECLARE r record; BEGIN
  IF to_regclass('legacy_archive.function_backup') IS NOT NULL THEN
    FOR r IN SELECT definition FROM legacy_archive.function_backup LOOP EXECUTE r.definition; END LOOP;
  END IF;
END $$;
DROP TABLE IF EXISTS legacy_archive.function_backup;

-- 50 · triggers y funciones de sincronización
DO $$ DECLARE r record; BEGIN
  FOR r IN SELECT DISTINCT event_object_table AS tab, trigger_name AS name FROM information_schema.triggers
           WHERE trigger_schema = 'public' AND trigger_name LIKE 'norm\_00\_%' LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS %I ON public.%I', r.name, r.tab);
  END LOOP;
  FOR r IN SELECT p.oid::regprocedure AS sig FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname = 'private' AND p.proname LIKE 'norm\_%' LOOP
    EXECUTE format('DROP FUNCTION IF EXISTS %s', r.sig);
  END LOOP;
END $$;
DROP FUNCTION IF EXISTS legacy_archive.changed(jsonb, jsonb, text[]), legacy_archive.map_has(text, text),
  legacy_archive.map_get(text, text), legacy_archive.resolve_company(text, text);

-- 41 · activos y RRHH: nombres completados en sitio → valores archivados
UPDATE public.collaborators c SET first_name = a.first_name, last_name = a.last_name, second_last_name = a.second_last_name
FROM legacy_archive.collaborators a
WHERE a.id = c.id AND (c.first_name, c.last_name, c.second_last_name) IS DISTINCT FROM (a.first_name, a.last_name, a.second_last_name);

-- 40 · reparaciones: restricciones agregadas, usos de tela fusionados/re-apuntados y tipos de daño
ALTER TABLE public.repair_material_usage DROP CONSTRAINT IF EXISTS repair_material_usage_damage_material_key;
ALTER TABLE public.repair_process_runs DROP CONSTRAINT IF EXISTS repair_process_runs_damage_process_key;
DO $$ DECLARE cols text; BEGIN
  SELECT string_agg(quote_ident(column_name), ', ' ORDER BY ordinal_position) INTO cols
  FROM information_schema.columns WHERE table_schema = 'legacy_archive' AND table_name = 'repair_material_usage';
  EXECUTE format('INSERT INTO public.repair_material_usage (%s) SELECT %s FROM legacy_archive.repair_material_usage a
                  WHERE NOT EXISTS (SELECT 1 FROM public.repair_material_usage u WHERE u.id = a.id)', cols, cols);
END $$;
UPDATE public.repair_material_usage u SET material_id = a.material_id
FROM legacy_archive.repair_material_usage a WHERE a.id = u.id AND u.material_id IS DISTINCT FROM a.material_id;
UPDATE public.repair_damages d SET damage_type_id = a.damage_type_id
FROM legacy_archive.repair_damages a WHERE a.id = d.id AND d.damage_type_id IS DISTINCT FROM a.damage_type_id;
UPDATE public.repair_damage_types t SET is_active = a.is_active
FROM legacy_archive.repair_damage_types a WHERE a.id = t.id AND t.is_active IS DISTINCT FROM a.is_active;

-- 42 · proyectos y app: proyecto 'prueba' borrado por D3 → se repone desde el archivo
DO $$ DECLARE cols text; BEGIN
  SELECT string_agg(quote_ident(column_name), ', ' ORDER BY ordinal_position) INTO cols
  FROM information_schema.columns WHERE table_schema = 'legacy_archive' AND table_name = 'projects';
  EXECUTE format('INSERT INTO public.projects (%s) SELECT %s FROM legacy_archive.projects a
                  WHERE NOT EXISTS (SELECT 1 FROM public.projects p WHERE p.id = a.id)', cols, cols);
END $$;

-- 35 · funciones de migración
DROP FUNCTION IF EXISTS legacy_archive.is_nullish(text), legacy_archive.parse_num(text), legacy_archive.unit_factor_mm(text, numeric), legacy_archive.len_mm(text, numeric), legacy_archive.dims_mm(text), legacy_archive.parse_date(text), legacy_archive.split_lots(text), legacy_archive.norm_qty_unit(text), legacy_archive.cure_minutes(text), legacy_archive.log_step(text, bigint, text), legacy_archive.set_audit(text[], boolean), legacy_archive.split_address(text) CASCADE;
DROP TABLE IF EXISTS legacy_archive.backfill_log;


-- 30 / 20 · columnas e índices nuevos en tablas existentes (primero: sus FK apuntan a tablas nuevas)
DROP INDEX IF EXISTS public.repair_damages_project_id_idx;
DROP INDEX IF EXISTS public.repair_damages_team_id_idx;
DROP INDEX IF EXISTS public.repair_damages_location_id_idx;
DROP INDEX IF EXISTS public.repair_damages_damage_type_id_idx;
DROP INDEX IF EXISTS public.repair_damages_access_method_idx;
ALTER TABLE public.repair_damages DROP COLUMN IF EXISTS blade_id, DROP COLUMN IF EXISTS shell_side, DROP COLUMN IF EXISTS edge_side, DROP COLUMN IF EXISTS length_mm, DROP COLUMN IF EXISTS width_mm, DROP COLUMN IF EXISTS depth_mm, DROP COLUMN IF EXISTS damage_age_months, DROP COLUMN IF EXISTS legacy_component, DROP COLUMN IF EXISTS legacy_system, DROP COLUMN IF EXISTS legacy_table, DROP COLUMN IF EXISTS legacy_id;
DROP INDEX IF EXISTS public.repair_process_runs_damage_id_idx;
DROP INDEX IF EXISTS public.repair_process_runs_process_id_idx;
ALTER TABLE public.repair_process_runs DROP COLUMN IF EXISTS position_zone, DROP COLUMN IF EXISTS position_radius_mm, DROP COLUMN IF EXISTS position_raw_text, DROP COLUMN IF EXISTS cure_time_min, DROP COLUMN IF EXISTS legacy_system, DROP COLUMN IF EXISTS legacy_table, DROP COLUMN IF EXISTS legacy_id;
DROP INDEX IF EXISTS public.repair_material_usage_damage_id_idx;
DROP INDEX IF EXISTS public.repair_material_usage_material_id_idx;
DROP INDEX IF EXISTS public.repair_material_usage_brand_idx;
ALTER TABLE public.repair_material_usage DROP COLUMN IF EXISTS quantity_unit, DROP COLUMN IF EXISTS piece_length_mm, DROP COLUMN IF EXISTS piece_width_mm, DROP COLUMN IF EXISTS quantity_norm, DROP COLUMN IF EXISTS brand_norm;
ALTER TABLE public.repair_photos DROP COLUMN IF EXISTS legacy_system, DROP COLUMN IF EXISTS legacy_table, DROP COLUMN IF EXISTS legacy_id, DROP COLUMN IF EXISTS image_state_norm;
DROP INDEX IF EXISTS public.wind_farms_company_id_idx;
DROP INDEX IF EXISTS public.wind_farms_manufacturer_id_idx;
DROP INDEX IF EXISTS public.wind_farms_wtg_model_id_idx;
DROP INDEX IF EXISTS public.wind_turbines_farm_id_idx;
ALTER TABLE public.manufacturers DROP COLUMN IF EXISTS address_street, DROP COLUMN IF EXISTS address_city, DROP COLUMN IF EXISTS address_state, DROP COLUMN IF EXISTS address_postal_code, DROP COLUMN IF EXISTS contact_name, DROP COLUMN IF EXISTS contact_email, DROP COLUMN IF EXISTS contact_phone;
DROP INDEX IF EXISTS public.wind_farm_clients_company_id_idx;
ALTER TABLE public.companies DROP COLUMN IF EXISTS address_street, DROP COLUMN IF EXISTS address_neighborhood, DROP COLUMN IF EXISTS address_city, DROP COLUMN IF EXISTS address_state, DROP COLUMN IF EXISTS address_postal_code;
DROP INDEX IF EXISTS public.projects_backoffice_service_id_idx;
DROP INDEX IF EXISTS public.projects_backoffice_client_contact_id_idx;
DROP INDEX IF EXISTS public.projects_backoffice_supervisor_id_idx;
DROP INDEX IF EXISTS public.projects_backoffice_coordinator_id_idx;
DROP INDEX IF EXISTS public.projects_backoffice_planner_id_idx;
DROP INDEX IF EXISTS public.projects_backoffice_access_method_idx;
ALTER TABLE public.projects_backoffice DROP COLUMN IF EXISTS contractor_company_id, DROP COLUMN IF EXISTS legacy_system, DROP COLUMN IF EXISTS legacy_table, DROP COLUMN IF EXISTS legacy_id, DROP COLUMN IF EXISTS turbines_planned_norm;
DROP INDEX IF EXISTS public.project_teams_project_id_idx;
DROP INDEX IF EXISTS public.project_technicians_team_id_idx;
DROP INDEX IF EXISTS public.project_role_events_project_id_idx;
DROP INDEX IF EXISTS public.project_role_events_team_id_idx;
DROP INDEX IF EXISTS public.collaborators_marital_status_idx;
DROP INDEX IF EXISTS public.collaborators_education_level_idx;
DROP INDEX IF EXISTS public.collaborators_department_idx;
DROP INDEX IF EXISTS public.collaborators_shift_type_idx;
DROP INDEX IF EXISTS public.collaborators_contract_type_idx;
ALTER TABLE public.collaborators DROP COLUMN IF EXISTS residence_street, DROP COLUMN IF EXISTS residence_neighborhood, DROP COLUMN IF EXISTS residence_city, DROP COLUMN IF EXISTS residence_state, DROP COLUMN IF EXISTS residence_postal_code, DROP COLUMN IF EXISTS staff_category, DROP COLUMN IF EXISTS risk_class, DROP COLUMN IF EXISTS risk_premium_rate;
ALTER TABLE public.job_positions DROP COLUMN IF EXISTS company_id;
DROP INDEX IF EXISTS public.staff_members_invited_by_idx;
DROP INDEX IF EXISTS public.staff_invitations_invited_by_idx;
DROP INDEX IF EXISTS public.staff_invitations_accepted_user_id_idx;
DROP INDEX IF EXISTS public.projects_created_by_idx;
ALTER TABLE public.projects DROP COLUMN IF EXISTS wind_farm_id;
ALTER TABLE public.turbines DROP COLUMN IF EXISTS wind_turbine_id, DROP COLUMN IF EXISTS lat, DROP COLUMN IF EXISTS lon;
ALTER TABLE public.blades DROP COLUMN IF EXISTS physical_blade_id;
DROP INDEX IF EXISTS public."wtgmFile_created_by_idx";
ALTER TABLE public.repair_damage_types DROP COLUMN IF EXISTS nature;
ALTER TABLE public.repair_photo_types DROP COLUMN IF EXISTS applies_to;
ALTER TABLE public.materials DROP COLUMN IF EXISTS is_active, DROP COLUMN IF EXISTS merged_into_id;

-- 30 / 20 · tablas nuevas (orden inverso de dependencias)
DROP TABLE IF EXISTS public.turbine_section_aliases;
DROP TABLE IF EXISTS public.wtgm_missing_fields;
DROP TABLE IF EXISTS public.wtgm_photos;
DROP TABLE IF EXISTS public.user_modules;
DROP TABLE IF EXISTS public.turbine_stitched_images;
DROP TABLE IF EXISTS public.project_members;
DROP TABLE IF EXISTS public.collaborator_specialties;
DROP TABLE IF EXISTS public.collaborator_health_restrictions;
DROP TABLE IF EXISTS public.collaborator_emergency_contacts;
DROP TABLE IF EXISTS public.emergency_contacts;
DROP TABLE IF EXISTS public.collaborator_emails;
DROP TABLE IF EXISTS public.collaborator_phones;
DROP TABLE IF EXISTS public.project_role_event_members;
DROP TABLE IF EXISTS public.company_roles;
DROP TABLE IF EXISTS public.wind_turbine_blade_legacy_refs;
DROP TABLE IF EXISTS public.wind_turbine_blades;
DROP TABLE IF EXISTS public.material_usage_merge_log;
DROP TABLE IF EXISTS public.material_brands;
DROP TABLE IF EXISTS public.repair_blade_photos;
DROP TABLE IF EXISTS public.repair_damage_photos;
DROP TABLE IF EXISTS public.repair_material_usage_lots;
DROP TABLE IF EXISTS public.repair_process_run_sides;
DROP TABLE IF EXISTS public.repair_process_run_measurements;
DROP TABLE IF EXISTS public.repair_process_run_material_lots;
DROP TABLE IF EXISTS public.repair_process_run_materials;
DROP TABLE IF EXISTS public.repair_damage_signoffs;
DROP TABLE IF EXISTS public.repair_damage_sections;
DROP TABLE IF EXISTS public.employer_registrations;
DROP TABLE IF EXISTS public.material_fabric_weights;
DROP TABLE IF EXISTS public.repair_damage_type_aliases;
DROP TABLE IF EXISTS public.repair_process_material_roles;
DROP TABLE IF EXISTS public.repair_process_parameters;
DROP TABLE IF EXISTS public.repair_parameters;
DROP TABLE IF EXISTS public.material_roles;
DROP TABLE IF EXISTS public.brands;
DROP TABLE IF EXISTS public.specialties;
DROP TABLE IF EXISTS public.relationships;
DROP TABLE IF EXISTS public.departments;
DROP TABLE IF EXISTS public.contract_types;
DROP TABLE IF EXISTS public.shift_types;
DROP TABLE IF EXISTS public.education_levels;
DROP TABLE IF EXISTS public.marital_statuses;
DROP TABLE IF EXISTS public.access_methods;

-- 21 · datos corregidos en sitio → valores archivados
ALTER TABLE public.repair_processes DROP CONSTRAINT IF EXISTS repair_processes_sort_order_key;
ALTER TABLE public.repair_photo_types DROP CONSTRAINT IF EXISTS repair_photo_types_sort_order_key;
UPDATE public.repair_processes p SET name = a.name, sort_order = a.sort_order FROM legacy_archive.repair_processes a WHERE a.id = p.id;
DELETE FROM public.repair_photo_types p WHERE NOT EXISTS (SELECT 1 FROM legacy_archive.repair_photo_types a WHERE a.id = p.id);
UPDATE public.repair_photo_types p SET sort_order = a.sort_order FROM legacy_archive.repair_photo_types a WHERE a.id = p.id;
DELETE FROM public.repair_damage_types d WHERE NOT EXISTS (SELECT 1 FROM legacy_archive.repair_damage_types a WHERE a.id = d.id);
DELETE FROM public.companies c WHERE NOT EXISTS (SELECT 1 FROM legacy_archive.companies a WHERE a.id = c.id);
-- en f5 los tres sort_order admiten NULL
ALTER TABLE public.repair_processes ALTER COLUMN sort_order DROP NOT NULL;
ALTER TABLE public.repair_locations ALTER COLUMN sort_order DROP NOT NULL;
ALTER TABLE public.repair_photo_types ALTER COLUMN sort_order DROP NOT NULL;
ALTER TABLE public.repair_locations DROP CONSTRAINT IF EXISTS repair_locations_zone_side_key;

-- 20 / 10 · mapas y archivo
DROP FUNCTION IF EXISTS legacy_archive.norm_key(text) CASCADE;
DROP TABLE IF EXISTS legacy_archive.value_map;
DO $$ DECLARE t text; BEGIN FOR t IN SELECT tablename FROM pg_tables WHERE schemaname = 'public' LOOP
  EXECUTE format('ALTER TABLE public.%I ENABLE TRIGGER USER', t); END LOOP; END $$;
-- El esquema legacy_archive NO se borra aquí: es el respaldo. Para quitarlo: DROP SCHEMA legacy_archive CASCADE;
COMMIT;
NOTIFY pgrst, 'reload schema';
