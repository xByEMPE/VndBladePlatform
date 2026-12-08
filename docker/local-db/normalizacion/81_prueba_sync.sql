-- =====================================================================================
-- 81 · PRUEBA de consistencia de 50_sync_triggers (no deja cambios: termina en ROLLBACK).
-- Huella de lo que generó el backfill (40–42) → recalcula TODAS las filas con los triggers (SET norm.force = 'on')
-- → huella otra vez. Deben ser iguales: la app que siga escribiendo las columnas viejas obtiene el mismo resultado
-- que la migración. Falla con excepción si alguna huella difiere.
-- =====================================================================================
\set ON_ERROR_STOP 1
BEGIN;
SET LOCAL search_path = public;
CREATE TEMP TABLE h (k text, fase text, v text) ON COMMIT DROP;
CREATE TEMP TABLE q (k text, sql text) ON COMMIT DROP;
INSERT INTO q VALUES
 ('projects.wind_farm_id', 'SELECT id, wind_farm_id FROM projects'),
 ('project_members', 'SELECT project_id, member_seq, role, user_id, full_name, email FROM project_members'),
 ('turbines.latlon', 'SELECT id, lat, lon FROM turbines'),
 ('turbine_section_aliases', 'SELECT * FROM turbine_section_aliases'),
 ('turbine_stitched_images', 'SELECT * FROM turbine_stitched_images'),
 ('user_modules', 'SELECT * FROM user_modules'),
 ('wtgm', 'SELECT f.wtgm_file_id, f.field_name FROM wtgm_missing_fields f'),
 ('material_brands', 'SELECT * FROM material_brands'),
 ('collaborators.derivadas', 'SELECT id, residence_street, residence_neighborhood, residence_city, residence_state, residence_postal_code,
     staff_category, risk_class, risk_premium_rate, first_name, last_name, second_last_name FROM collaborators'),
 ('collaborator_phones', 'SELECT * FROM collaborator_phones'),
 ('collaborator_emails', 'SELECT * FROM collaborator_emails'),
 ('emergencia', 'SELECT x.collaborator_id, e.full_name, e.curp, e.phone, x.relationship
     FROM collaborator_emergency_contacts x JOIN emergency_contacts e ON e.id = x.emergency_contact_id'),
 ('collaborator_health_restrictions', 'SELECT * FROM collaborator_health_restrictions'),
 ('collaborator_specialties', 'SELECT * FROM collaborator_specialties'),
 ('specialties', 'SELECT * FROM specialties'),
 ('companies.domicilio', 'SELECT id, address_street, address_neighborhood, address_city, address_state, address_postal_code FROM companies'),
 ('company_roles', 'SELECT * FROM company_roles'),
 ('manufacturers.derivadas', 'SELECT id, address_street, address_city, address_state, address_postal_code, contact_name, contact_email, contact_phone FROM manufacturers'),
 ('job_positions.company_id', 'SELECT id, company_id FROM job_positions'),
 ('projects_backoffice.derivadas', 'SELECT id, contractor_company_id, turbines_planned_norm, legacy_system, legacy_table, legacy_id FROM projects_backoffice'),
 ('project_role_event_members', 'SELECT * FROM project_role_event_members');

CREATE OR REPLACE FUNCTION pg_temp.snap(p_fase text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE r record; v text;
BEGIN
  FOR r IN SELECT * FROM q LOOP
    EXECUTE format('SELECT md5(coalesce(string_agg(t::text, %L ORDER BY t::text), %L)) FROM (%s) t', '|', '-', r.sql) INTO v;
    INSERT INTO h VALUES (r.k, p_fase, v);
  END LOOP;
END $f$;

SELECT pg_temp.snap('backfill');
SET LOCAL norm.force = 'on';
-- los guardas de la app (single_identity / guard_update) exigen un usuario: aquí actúa el dueño de la BD
UPDATE projects SET wind_farm = wind_farm;
UPDATE turbines SET coordinates = coordinates;
UPDATE staff_members SET allowed_modules = allowed_modules;
UPDATE user_profiles SET allowed_modules = allowed_modules;
UPDATE "wtgmFile" SET missing_fields = missing_fields;
UPDATE materials SET brands = brands;
UPDATE collaborators SET residence = residence;
UPDATE companies SET address = address;
UPDATE manufacturers SET location = location;
UPDATE job_positions SET company = company;
UPDATE projects_backoffice SET contractor = contractor;
UPDATE project_role_events SET principal_id = principal_id;
SET LOCAL norm.force = 'off';
SELECT pg_temp.snap('triggers');

SELECT a.k AS estructura, CASE WHEN a.v = b.v THEN 'IGUAL' ELSE 'DIFIERE' END AS resultado
FROM h a JOIN h b ON b.k = a.k AND b.fase = 'triggers' WHERE a.fase = 'backfill' ORDER BY 1;
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM h a JOIN h b ON b.k = a.k AND b.fase = 'triggers' WHERE a.fase = 'backfill' AND a.v <> b.v) THEN
    RAISE EXCEPTION '81_prueba_sync: la sincronización no reproduce el backfill';
  END IF;
  RAISE NOTICE '81_prueba_sync: triggers = backfill en todas las estructuras';
END $$;
ROLLBACK;
