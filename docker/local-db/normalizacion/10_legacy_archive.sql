-- =====================================================================================
-- 10 · Archivo íntegro de las tablas que la normalización modifica (esquema legacy_archive)
-- Generado por gen_fase_a.py desde Auditoria_Docker_Normalizacion.xlsx (hojas 2 y 2b) = Normalización.xlsx
-- Fase A (expandir): no borra columnas, no cambia tipos ni valores de columnas que la app ya usa.
-- Reversa: 99_revertir_todo.sql
-- =====================================================================================
\set ON_ERROR_STOP 1
BEGIN;
SET LOCAL search_path = public;
CREATE SCHEMA IF NOT EXISTS legacy_archive;
REVOKE ALL ON SCHEMA legacy_archive FROM PUBLIC;
DO $$ BEGIN REVOKE ALL ON SCHEMA legacy_archive FROM anon, authenticated; EXCEPTION WHEN undefined_object THEN NULL; END $$;
GRANT USAGE ON SCHEMA legacy_archive TO service_role;
CREATE TABLE IF NOT EXISTS legacy_archive.manifest (
  table_name text PRIMARY KEY,
  row_count bigint NOT NULL,
  content_md5 text NOT NULL,
  archived_at timestamptz NOT NULL DEFAULT now());
-- Copia solo si aún no existe: correr el script dos veces no pisa el archivo original.
DO $$
DECLARE t text; n bigint; h text;
BEGIN
  FOREACH t IN ARRAY ARRAY['blades', 'collaborators', 'companies', 'job_positions', 'manufacturers', 'materials', 'project_role_events', 'projects', 'projects_backoffice', 'repair_damage_types', 'repair_damages', 'repair_locations', 'repair_material_usage', 'repair_photo_types', 'repair_photos', 'repair_process_runs', 'repair_processes', 'staff_members', 'turbines', 'user_profiles', 'wind_farms', 'wtgmFile'] LOOP
    IF to_regclass(format('legacy_archive.%I', t)) IS NULL THEN
      EXECUTE format('CREATE TABLE legacy_archive.%I AS TABLE public.%I', t, t);
      EXECUTE format('SELECT count(*), md5(coalesce(string_agg(x::text, %L ORDER BY x::text), %L)) FROM public.%I x', '|', '-', t) INTO n, h;
      INSERT INTO legacy_archive.manifest (table_name, row_count, content_md5) VALUES (t, n, h);
    END IF;
  END LOOP;
END $$;
GRANT SELECT ON ALL TABLES IN SCHEMA legacy_archive TO service_role;
COMMIT;
NOTIFY pgrst, 'reload schema';
