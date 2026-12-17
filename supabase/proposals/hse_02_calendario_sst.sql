-- hse_02_calendario_sst.sql  (APLICADO en avances-norm-db el 2026-12-16; pruebas 18 a 34 en verde)
-- Bloque 5 (HSE), parte 2: Calendario SST, zonas, estados y hospitales. docs/MODELO_DATOS_PORTAL.md §6.4 y §6.6;
-- docs/REGLAS_DE_NEGOCIO.md RN-HSE-14, RN-HSE-15 y RN-VEH-01 (la zona sale del estado del parque).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • 5 tablas: operating_zones y mx_states (el spec las dibuja en Vehículos, pero HSE las necesita primero), hospitals,
--     sst_activity_types y sst_calendar_events; y en wind_farms las columnas state_code y nearest_hospital_id. DDL generado
--     del spec del diagrama V6 (spec2sql.mjs hse02).
--   • Vista sst_calendar_compliance: programadas, realizadas y cumplimiento por mes, actividad y zona (RN-HSE-14).
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Zonas Norte y Sur (confirmado el 15-dic). Los 32 estados con su clave ISO (OAX, TAM, NLE…). Norte = estados con
--      capital arriba de 21.5° N: Baja California y Sur, Sonora, Chihuahua, Coahuila, Nuevo León, Tamaulipas, Sinaloa,
--      Durango, Zacatecas, San Luis Potosí, Aguascalientes y Nayarit. Sur = el resto (Oaxaca, Istmo incluido, Chiapas,
--      Yucatán, Puebla, Jalisco, Querétaro, Guanajuato…). A CONFIRMAR con HSE y Operaciones sobre todo Jalisco, Querétaro
--      y Guanajuato. La zona de un estado la cambian TI o la jefa de HSE.
--   D2 El estado del parque pasa a la clave (wind_farms.state_code): los 79 parques ya traen su estado y se ligan por
--      nombre. Mientras el front siga escribiendo el texto (wind_farms.state), texto y clave se mantienen iguales solos;
--      el texto se quita al final, con el front.
--   D3 Hospitales IMSS (RN-HSE-15): los captura HSE y liga cada parque a su hospital más cercano; los ve todo el personal
--      (es información de emergencia del proyecto). Arrancan vacíos: la lista no está en lo que tenemos. Del parque, HSE
--      solo cambia el hospital. Ojo: en la transición todo rol HSE entra como administrativo y conserva el registro de
--      parques; esta regla se nota cuando cada rol tenga solo sus permisos (paso 4).
--   D4 Calendario SST anual (RN-HSE-14) con 8 tipos de actividad: simulacro, visita a proyectos por zona, recorrido de
--      comisión mixta, inspección y mantenimiento de extintores, curso, reunión y reporte trimestral. La visita lleva
--      zona; si se liga a un proyecto, la zona sale del estado de su parque y no se puede contradecir. Una actividad
--      realizada no se borra y no se marca en el futuro. Lo capturan HSE (hse:write); lo ven HSE, gerencia y
--      administrativos, Dirección y TI.
--   D5 Cumplimiento = realizadas ÷ programadas, por mes de la fecha programada (vista). Las bandas por proyecto de
--      RN-HSE-11 salen de las evidencias diarias de la app, no de este calendario: llegan con las tablas de la app.
--
-- Pruebas: docker/local-db/tests/34_hse_02_calendario_sst.sql

BEGIN;

-- 1) Tablas y columnas (generadas de final_spec.mjs con spec2sql.mjs hse02) -----------------------------------------------

CREATE TABLE public.operating_zones (
  code text PRIMARY KEY CHECK (code ~ '^[a-z]+$'),
  name text NOT NULL UNIQUE
);

CREATE TABLE public.mx_states (
  code text PRIMARY KEY CHECK (code ~ '^[A-Z]{3}$'),
  name text NOT NULL UNIQUE,
  zone_code text NOT NULL REFERENCES public.operating_zones (code) ON UPDATE CASCADE
);

CREATE TABLE public.hospitals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  address text NOT NULL,
  maps_url text CHECK (maps_url ~ '^https://')
);

CREATE TABLE public.sst_activity_types (
  code text PRIMARY KEY CHECK (code ~ '^[a-z][a-z0-9_]*$'),
  name text NOT NULL UNIQUE
);

CREATE TABLE public.sst_calendar_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  activity_type_code text NOT NULL REFERENCES public.sst_activity_types (code) ON UPDATE CASCADE,
  planned_on date NOT NULL,
  zone_code text REFERENCES public.operating_zones (code) ON UPDATE CASCADE,
  project_id uuid REFERENCES public.projects_backoffice (id),
  responsible_id uuid REFERENCES public.collaborators (id) ON DELETE SET NULL,
  completed_on date,
  notes text
);

ALTER TABLE public.wind_farms ADD COLUMN state_code text REFERENCES public.mx_states (code) ON UPDATE CASCADE;

ALTER TABLE public.wind_farms ADD COLUMN nearest_hospital_id uuid REFERENCES public.hospitals (id) ON DELETE SET NULL;


CREATE INDEX mx_states_zone_idx ON public.mx_states (zone_code);
CREATE INDEX sst_calendar_events_type_idx ON public.sst_calendar_events (activity_type_code);
CREATE INDEX sst_calendar_events_planned_idx ON public.sst_calendar_events (planned_on);
CREATE INDEX sst_calendar_events_zone_idx ON public.sst_calendar_events (zone_code);
CREATE INDEX sst_calendar_events_project_idx ON public.sst_calendar_events (project_id);
CREATE INDEX sst_calendar_events_responsible_idx ON public.sst_calendar_events (responsible_id);
CREATE INDEX wind_farms_state_code_idx ON public.wind_farms (state_code);
CREATE INDEX wind_farms_nearest_hospital_idx ON public.wind_farms (nearest_hospital_id);

-- 2) Catálogos (D1, D4) -------------------------------------------------------------------------------------------------
INSERT INTO public.operating_zones (code, name) VALUES ('norte', 'Norte'), ('sur', 'Sur');

INSERT INTO public.mx_states (code, name, zone_code) VALUES
  ('AGU', 'Aguascalientes', 'norte'), ('BCN', 'Baja California', 'norte'), ('BCS', 'Baja California Sur', 'norte'),
  ('CAM', 'Campeche', 'sur'), ('CHP', 'Chiapas', 'sur'), ('CHH', 'Chihuahua', 'norte'), ('CMX', 'Ciudad de México', 'sur'),
  ('COA', 'Coahuila', 'norte'), ('COL', 'Colima', 'sur'), ('DUR', 'Durango', 'norte'), ('GUA', 'Guanajuato', 'sur'),
  ('GRO', 'Guerrero', 'sur'), ('HID', 'Hidalgo', 'sur'), ('JAL', 'Jalisco', 'sur'), ('MEX', 'Estado de México', 'sur'),
  ('MIC', 'Michoacán', 'sur'), ('MOR', 'Morelos', 'sur'), ('NAY', 'Nayarit', 'norte'), ('NLE', 'Nuevo León', 'norte'),
  ('OAX', 'Oaxaca', 'sur'), ('PUE', 'Puebla', 'sur'), ('QUE', 'Querétaro', 'sur'), ('ROO', 'Quintana Roo', 'sur'),
  ('SLP', 'San Luis Potosí', 'norte'), ('SIN', 'Sinaloa', 'norte'), ('SON', 'Sonora', 'norte'), ('TAB', 'Tabasco', 'sur'),
  ('TAM', 'Tamaulipas', 'norte'), ('TLA', 'Tlaxcala', 'sur'), ('VER', 'Veracruz', 'sur'), ('YUC', 'Yucatán', 'sur'),
  ('ZAC', 'Zacatecas', 'norte');

INSERT INTO public.sst_activity_types (code, name) VALUES
  ('simulacro', 'Simulacro'), ('visita_proyectos', 'Visita a proyectos por zona'),
  ('recorrido_comision_mixta', 'Recorrido de la comisión mixta'), ('inspeccion_extintores', 'Inspección de extintores'),
  ('mantenimiento_extintores', 'Mantenimiento de extintores'), ('curso', 'Curso'), ('reunion', 'Reunión'),
  ('reporte_trimestral', 'Reporte trimestral');

-- 3) Estado del parque: texto ↔ clave mientras el front escriba el texto (D2) -------------------------------------------------
CREATE FUNCTION private.mx_state_code(p_name text) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT s.code FROM public.mx_states s WHERE lower(s.name) = lower(btrim(p_name));
$$;

UPDATE public.wind_farms w SET state_code = private.mx_state_code(w.state) WHERE w.state IS NOT NULL;

-- Sincroniza el texto y la clave; quien solo escribe en HSE solo cambia el hospital. INVOKER: current_user dice si es API.
CREATE FUNCTION private.guard_wind_farm() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF TG_OP = 'INSERT' OR NEW.state_code IS NOT DISTINCT FROM OLD.state_code THEN
    IF TG_OP = 'INSERT' OR NEW.state IS DISTINCT FROM OLD.state THEN
      NEW.state_code := coalesce(NEW.state_code, (SELECT private.mx_state_code(NEW.state)));
      IF TG_OP = 'UPDATE' THEN NEW.state_code := (SELECT private.mx_state_code(NEW.state)); END IF;
    END IF;
  ELSE
    NEW.state := (SELECT s.name FROM public.mx_states s WHERE s.code = NEW.state_code);
  END IF;

  IF current_user = 'authenticated' AND TG_OP = 'UPDATE' AND NOT (SELECT private.can_access_registry('pe'))
     AND (to_jsonb(NEW) - 'nearest_hospital_id') IS DISTINCT FROM (to_jsonb(OLD) - 'nearest_hospital_id') THEN
    RAISE EXCEPTION 'HSE solo liga el hospital del parque' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER wind_farms_guard_state BEFORE INSERT OR UPDATE ON public.wind_farms
  FOR EACH ROW EXECUTE FUNCTION private.guard_wind_farm();

-- 4) Calendario SST (D4) -------------------------------------------------------------------------------------------------
CREATE FUNCTION private.project_zone(p_project uuid) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT s.zone_code FROM public.projects_backoffice p
    JOIN public.wind_farms w ON w.id = p.wind_farm_id
    JOIN public.mx_states s ON s.code = w.state_code
   WHERE p.id = p_project;
$$;

CREATE FUNCTION private.guard_sst_event() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  v_zone text;
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  IF NEW.project_id IS NOT NULL THEN
    v_zone := (SELECT private.project_zone(NEW.project_id));
    IF v_zone IS NOT NULL THEN
      IF NEW.zone_code IS NOT NULL AND NEW.zone_code <> v_zone THEN
        RAISE EXCEPTION 'El proyecto está en la zona %', v_zone USING ERRCODE = '23514';
      END IF;
      NEW.zone_code := v_zone;
    END IF;
  END IF;
  IF NEW.activity_type_code = 'visita_proyectos' AND NEW.zone_code IS NULL THEN
    RAISE EXCEPTION 'Una visita a proyectos lleva su zona (Norte o Sur)' USING ERRCODE = '23514';
  END IF;
  IF NEW.completed_on > current_date THEN
    RAISE EXCEPTION 'Una actividad no se marca realizada en el futuro' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER sst_calendar_events_guard BEFORE INSERT OR UPDATE ON public.sst_calendar_events
  FOR EACH ROW EXECUTE FUNCTION private.guard_sst_event();

REVOKE EXECUTE ON FUNCTION private.mx_state_code(text), private.project_zone(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.mx_state_code(text), private.project_zone(uuid) TO authenticated;

-- Cumplimiento del calendario (D5). security_invoker: cada quien ve lo que su RLS le deja.
CREATE VIEW public.sst_calendar_compliance WITH (security_invoker = true) AS
SELECT extract(year FROM e.planned_on)::integer AS plan_year, extract(month FROM e.planned_on)::integer AS plan_month,
       e.activity_type_code, t.name AS activity_name, e.zone_code,
       count(*) AS planned, count(e.completed_on) AS completed,
       round(count(e.completed_on) * 100.0 / count(*), 1) AS compliance_pct
  FROM public.sst_calendar_events e
  JOIN public.sst_activity_types t ON t.code = e.activity_type_code
 GROUP BY 1, 2, 3, 4, 5;

-- 5) RLS, privilegios y auditoría (D1 a D4) -------------------------------------------------------------------------------
ALTER TABLE public.operating_zones ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.mx_states ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.hospitals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sst_activity_types ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sst_calendar_events ENABLE ROW LEVEL SECURITY;

CREATE POLICY operating_zones_select ON public.operating_zones FOR SELECT TO authenticated USING ((SELECT private.is_staff()));
CREATE POLICY operating_zones_write ON public.operating_zones FOR ALL TO authenticated
  USING ((SELECT private.is_dev())) WITH CHECK ((SELECT private.is_dev()));
CREATE POLICY mx_states_select ON public.mx_states FOR SELECT TO authenticated USING ((SELECT private.is_staff()));
CREATE POLICY mx_states_write ON public.mx_states FOR ALL TO authenticated
  USING ((SELECT private.is_dev()) OR (SELECT private.has_role('hse')))
  WITH CHECK ((SELECT private.is_dev()) OR (SELECT private.has_role('hse')));

CREATE POLICY hospitals_select ON public.hospitals FOR SELECT TO authenticated USING ((SELECT private.is_staff()));
CREATE POLICY hospitals_write ON public.hospitals FOR ALL TO authenticated
  USING ((SELECT private.has_permission('hse', 'write'))) WITH CHECK ((SELECT private.has_permission('hse', 'write')));

CREATE POLICY sst_activity_types_select ON public.sst_activity_types FOR SELECT TO authenticated USING ((SELECT private.is_staff()));
CREATE POLICY sst_activity_types_write ON public.sst_activity_types FOR ALL TO authenticated
  USING ((SELECT private.has_permission('hse', 'write'))) WITH CHECK ((SELECT private.has_permission('hse', 'write')));

CREATE POLICY sst_calendar_events_select ON public.sst_calendar_events FOR SELECT TO authenticated
  USING ((SELECT private.has_permission('hse', 'read')) OR (SELECT private.is_admin()));
CREATE POLICY sst_calendar_events_insert ON public.sst_calendar_events FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.has_permission('hse', 'write')));
CREATE POLICY sst_calendar_events_update ON public.sst_calendar_events FOR UPDATE TO authenticated
  USING ((SELECT private.has_permission('hse', 'write'))) WITH CHECK ((SELECT private.has_permission('hse', 'write')));
CREATE POLICY sst_calendar_events_delete ON public.sst_calendar_events FOR DELETE TO authenticated
  USING ((SELECT private.has_permission('hse', 'write')) AND completed_on IS NULL);

-- HSE liga el hospital del parque (la guarda no le deja cambiar lo demás)
CREATE POLICY wind_farms_hospital_update ON public.wind_farms FOR UPDATE TO authenticated
  USING ((SELECT private.has_permission('hse', 'write'))) WITH CHECK ((SELECT private.has_permission('hse', 'write')));

REVOKE ALL ON public.operating_zones, public.mx_states, public.hospitals, public.sst_activity_types, public.sst_calendar_events,
  public.sst_calendar_compliance FROM anon;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.operating_zones, public.mx_states, public.hospitals, public.sst_activity_types,
  public.sst_calendar_events FROM authenticated;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['operating_zones', 'mx_states', 'hospitals', 'sst_activity_types', 'sst_calendar_events'] LOOP
    EXECUTE format('CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.%I
                      FOR EACH ROW EXECUTE FUNCTION private.audit_row_change()', t);
  END LOOP;
END $$;

-- 6) Verificación ------------------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.mx_states) = 32, 'V1 no están los 32 estados';
  ASSERT NOT EXISTS (SELECT 1 FROM public.wind_farms WHERE state IS NOT NULL AND state_code IS NULL),
         'V2 quedó un parque con estado sin clave';
END $$;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP POLICY wind_farms_hospital_update ON public.wind_farms; DROP TRIGGER wind_farms_guard_state ON public.wind_farms;
--   DROP VIEW public.sst_calendar_compliance;
--   ALTER TABLE public.wind_farms DROP COLUMN state_code, DROP COLUMN nearest_hospital_id;
--   DROP TABLE public.sst_calendar_events, public.sst_activity_types, public.hospitals, public.mx_states, public.operating_zones;
--   DROP FUNCTION private.guard_sst_event(), private.project_zone(uuid), private.guard_wind_farm(), private.mx_state_code(text);
-- COMMIT;
