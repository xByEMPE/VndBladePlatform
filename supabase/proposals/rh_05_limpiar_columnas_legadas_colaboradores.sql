-- rh_05_limpiar_columnas_legadas_colaboradores.sql  (BORRADOR v2 — no aplicado)
-- RH: collaborators guarda SOLO lo que captura el formulario de RH. Todo lo demás (datos personales, domicilio, contrato,
-- riesgo, tablas hijas y catálogos que quedan sin uso) se elimina. Decisión del usuario 2026-12-14.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- collaborators queda con 14 columnas (41 → 14):
--   id · first_name (obligatorio) · last_name · second_last_name · full_name (GENERADA) · job_position_id · manager_id ·
--   department_code (FK → departments) · technician_role · hire_date · work_email · is_active · created_at · updated_at
--   = Nombre(s), Apellido paterno, Apellido materno, Puesto, Jefe directo, Departamento, Rol técnico, Fecha de ingreso,
--     Correo de trabajo y Estado del formulario.
--
-- Se eliminan:
--   • 28 columnas de collaborators: birth_date, gender, marital_status, children_count, education_level, degree_name, curp,
--     nss, rfc, residence, residence_street/neighborhood/city/state/postal_code, blood_type, employer_registration,
--     position_type, area, staff_category, department (texto → department_code), contract_type, contract_end_date,
--     contract_end_on, position_profile, risk_premium, risk_class, risk_premium_rate.
--   • 6 tablas hijas: collaborator_phones, collaborator_emails, collaborator_emergency_contacts, emergency_contacts,
--     collaborator_health_restrictions, collaborator_specialties.
--   • 7 catálogos sin uso: marital_statuses, education_levels, contract_types, shift_types, relationships, specialties,
--     employer_registrations.  (departments SE CONSERVA: lo usa Departamento.)
--   • La sincronización plano→normalizado (triggers norm_00_sync_* y sus funciones).
--
-- Medido en avances-norm-db (conteos, sin datos personales):
--   full_name = nombre+apellidos en 258/258 (exacto); 3 fichas sin first_name → first_name := full_name (se ven igual).
--   department → catálogo: 199/200 por legacy_archive.value_map + 'Tecnologia' (D1).
--   «Mis proyectos» encuentra colaborador para 8 de 11 cuentas por collaborator_emails y las MISMAS 8 por work_email (0 solo
--   por correo personal) → puede leer collaborators.work_email sin perder a nadie.
--   Ninguna función, vista ni política fuera de estas tablas depende de lo que se borra; audit_logs no tiene filas de ellas.
--
-- D1  'Tecnologia' (1 colaborador) no existe en departments → se agrega 'tecnologia' («Tecnología»).
--
-- Cambios del FRONT que van en el mismo paso:
--   src/config/adminRegistries.js (RH): department → department_code con selector del catálogo departments; quitar las
--     columnas Área (area/position_type); full_name fuera del formulario y de derive (se genera solo); first_name obligatorio;
--     select con department_code y departments(name).
--   src/hooks/useRegistryMutations.js: nombre del alta con acceso = nombre y apellidos (payload ya no trae full_name).
--   src/data/repositories/projectsRepository.js: «Mis proyectos» busca en collaborators.work_email (ya no existe
--     collaborator_emails).
--   Pruebas: admin-registry-page.test.jsx, registry-access.test.jsx, projects.test.js.
--
-- Respaldo (solo postgres): legacy_archive.collaborators_pre_rh05 (fila completa) y legacy_archive.<tabla>_pre_rh05 de cada
-- tabla eliminada. OJO: legacy_archive.collaborators y collaborators_pre_rh01 ya guardaban datos personales de antes.

BEGIN;

-- 0) Guardias: aborta si algo se perdería sin querer --------------------------------------------------------------------
DO $$
DECLARE n int;
BEGIN
  SELECT count(*) INTO n FROM public.collaborators
   WHERE first_name IS NOT NULL
     AND full_name <> btrim(btrim(first_name) || coalesce(' ' || nullif(btrim(last_name), ''), '') || coalesce(' ' || nullif(btrim(second_last_name), ''), ''));
  IF n > 0 THEN RAISE EXCEPTION '% nombres completos que cambiarían al generarlos', n; END IF;

  SELECT count(*) INTO n FROM public.collaborators
   WHERE NOT legacy_archive.is_nullish(department) AND legacy_archive.map_get('department', department) IS NULL
     AND legacy_archive.norm_key(department) <> legacy_archive.norm_key('Tecnologia');
  IF n > 0 THEN RAISE EXCEPTION '% departamentos sin mapa al catálogo', n; END IF;

  -- «Mis proyectos»: ninguna cuenta puede depender solo de un correo de la tabla hija
  SELECT count(*) INTO n FROM public.staff_members s
   WHERE EXISTS (SELECT 1 FROM public.collaborator_emails e WHERE lower(e.email) = lower(s.email))
     AND NOT EXISTS (SELECT 1 FROM public.collaborators c WHERE lower(btrim(c.work_email)) = lower(s.email));
  IF n > 0 THEN RAISE EXCEPTION '% cuentas perderían «Mis proyectos» (su correo no es work_email)', n; END IF;
END $$;

-- 1) Respaldos (solo postgres los lee) ---------------------------------------------------------------------------------
CREATE TABLE legacy_archive.collaborators_pre_rh05                    AS TABLE public.collaborators;
CREATE TABLE legacy_archive.collaborator_phones_pre_rh05              AS TABLE public.collaborator_phones;
CREATE TABLE legacy_archive.collaborator_emails_pre_rh05              AS TABLE public.collaborator_emails;
CREATE TABLE legacy_archive.collaborator_emergency_contacts_pre_rh05  AS TABLE public.collaborator_emergency_contacts;
CREATE TABLE legacy_archive.emergency_contacts_pre_rh05               AS TABLE public.emergency_contacts;
CREATE TABLE legacy_archive.collaborator_health_restrictions_pre_rh05 AS TABLE public.collaborator_health_restrictions;
CREATE TABLE legacy_archive.collaborator_specialties_pre_rh05         AS TABLE public.collaborator_specialties;
CREATE TABLE legacy_archive.specialties_pre_rh05                      AS TABLE public.specialties;
CREATE TABLE legacy_archive.relationships_pre_rh05                    AS TABLE public.relationships;
CREATE TABLE legacy_archive.marital_statuses_pre_rh05                 AS TABLE public.marital_statuses;
CREATE TABLE legacy_archive.education_levels_pre_rh05                 AS TABLE public.education_levels;
CREATE TABLE legacy_archive.contract_types_pre_rh05                   AS TABLE public.contract_types;
CREATE TABLE legacy_archive.shift_types_pre_rh05                      AS TABLE public.shift_types;
CREATE TABLE legacy_archive.employer_registrations_pre_rh05           AS TABLE public.employer_registrations;
DO $$
DECLARE t text;
BEGIN
  FOR t IN SELECT table_name FROM information_schema.tables WHERE table_schema = 'legacy_archive' AND table_name LIKE '%\_pre\_rh05' LOOP
    EXECUTE format('REVOKE ALL ON legacy_archive.%I FROM PUBLIC, anon, authenticated', t);
  END LOOP;
END $$;

-- 2) Departamento: catálogo con FK (D1: se agrega Tecnología) ----------------------------------------------------------
INSERT INTO public.departments (code, name) VALUES ('tecnologia', 'Tecnología') ON CONFLICT (code) DO NOTHING;

ALTER TABLE public.collaborators
  ADD COLUMN department_code text REFERENCES public.departments (code) ON UPDATE CASCADE;
UPDATE public.collaborators SET department_code = coalesce(
  legacy_archive.map_get('department', department),
  CASE WHEN legacy_archive.norm_key(department) = legacy_archive.norm_key('Tecnologia') THEN 'tecnologia' END);
CREATE INDEX collaborators_department_code_idx ON public.collaborators (department_code);

-- 3) Nombre: las 3 fichas sin desglose conservan su nombre completo en first_name (RH las separa después) ----------------
UPDATE public.collaborators SET first_name = btrim(full_name) WHERE first_name IS NULL;

-- 4) Sin columnas planas ya no hay nada que sincronizar ----------------------------------------------------------------
DROP TRIGGER norm_00_sync_before ON public.collaborators;
DROP TRIGGER norm_00_sync_after  ON public.collaborators;
DROP FUNCTION private.norm_sync_collaborators_before();
DROP FUNCTION private.norm_sync_collaborators_after();
DROP FUNCTION private.norm_refresh_collaborator_work_email(uuid);

-- 5) Tablas hijas y catálogos sin uso (sin CASCADE: si algo más dependiera, falla y no borra nada) -----------------------
DROP TABLE public.collaborator_emergency_contacts;
DROP TABLE public.emergency_contacts;
DROP TABLE public.collaborator_specialties;
DROP TABLE public.collaborator_phones;
DROP TABLE public.collaborator_emails;
DROP TABLE public.collaborator_health_restrictions;
DROP TABLE public.specialties;
DROP TABLE public.relationships;
DROP TABLE public.marital_statuses;
DROP TABLE public.education_levels;
DROP TABLE public.contract_types;
DROP TABLE public.shift_types;
DROP TABLE public.employer_registrations;

-- 6) Columnas que el formulario no captura (sus índices y CHECK caen con ellas) -----------------------------------------
ALTER TABLE public.collaborators
  DROP COLUMN birth_date, DROP COLUMN gender, DROP COLUMN marital_status, DROP COLUMN children_count,
  DROP COLUMN education_level, DROP COLUMN degree_name, DROP COLUMN curp, DROP COLUMN nss, DROP COLUMN rfc,
  DROP COLUMN residence, DROP COLUMN residence_street, DROP COLUMN residence_neighborhood, DROP COLUMN residence_city,
  DROP COLUMN residence_state, DROP COLUMN residence_postal_code, DROP COLUMN blood_type, DROP COLUMN employer_registration,
  DROP COLUMN position_type, DROP COLUMN area, DROP COLUMN staff_category, DROP COLUMN department,
  DROP COLUMN contract_type, DROP COLUMN contract_end_date, DROP COLUMN contract_end_on, DROP COLUMN position_profile,
  DROP COLUMN risk_premium, DROP COLUMN risk_class, DROP COLUMN risk_premium_rate;

-- 7) full_name generado con nombre y apellidos (se lee igual; escribirlo da error) --------------------------------------
ALTER TABLE public.collaborators ALTER COLUMN first_name SET NOT NULL;
ALTER TABLE public.collaborators DROP COLUMN full_name;
ALTER TABLE public.collaborators ADD COLUMN full_name text NOT NULL GENERATED ALWAYS AS (
  btrim(btrim(first_name) || coalesce(' ' || nullif(btrim(last_name), ''), '') || coalesce(' ' || nullif(btrim(second_last_name), ''), ''))
) STORED;
CREATE INDEX collaborators_full_name_idx ON public.collaborators (full_name);   -- la app ordena por nombre

NOTIFY pgrst, 'reload schema';
COMMIT;

-- ROLLBACK (manual, desde legacy_archive.*_pre_rh05):
--   1) Recrear las 13 tablas con su estructura original (docker/local-db/normalizacion/20_catalogos.sql y 30_tablas_nuevas.sql),
--      sus políticas (cloud_replica + 20_catalogos) y volcar los datos desde su respaldo *_pre_rh05.
--   2) collaborators: DROP full_name generado → ADD full_name text; ADD las 28 columnas; volcarlas por id desde
--      legacy_archive.collaborators_pre_rh05; restaurar first_name de las 3 fichas; full_name SET NOT NULL; first_name DROP NOT NULL;
--      DROP department_code. CHECK de risk_class y staff_category desde 20_catalogos.sql.
--   3) DELETE FROM public.departments WHERE code = 'tecnologia' (si nadie más la usa).
--   4) Triggers y funciones de sincronización desde docker/local-db/normalizacion/50_sync_triggers.sql + rh_01.
