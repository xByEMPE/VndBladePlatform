-- app_01_tablas_existentes_y_configuracion.sql  (APLICADO en avances-norm-db el 2026-12-15; prueba 21 en verde)
-- Bloque 2 (App de campo), parte 1: lo que la app necesita en tablas que ya existen y su configuración, con las tablas y
-- columnas del PDF «Tablas que usa la app de campo» tal cual (decisión del 15-dic). docs/MODELO_DATOS_PORTAL.md §4, §6.5,
-- §6.8 y §8; docs/REGLAS_DE_NEGOCIO.md §4.9. La parte 2 (app_02) trae las 9 tablas que escribe la app y los permisos de
-- los técnicos.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace (solo agrega; no quita nada de lo que usa hoy el front y no da permisos nuevos a los técnicos):
--   • 3 tablas: measurement_units (las 7 unidades de la app), service_profiles (flujo de la app por servicio) y
--     project_non_working_days (días no laborables del proyecto). DDL generado del spec del diagrama V5 (spec2sql.mjs app01).
--   • projects_backoffice + service_line, daily_work_minutes, work_weekdays, time_zone y field_app (como los pide la app).
--   • materials + unit (FK measurement_units), code y blade_category.
--   • repair_damages + finalized_by y finalized_at, con el sello automático y el candado del daño finalizado (RN-APP-04).
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 service_line = PALAS si el servicio del proyecto es de la categoría «Servicios de palas» (RN-PRY-05); si no,
--      MANTENIMIENTO. El PDF dice «MANTENIMIENTO o palas»; se escribe en mayúsculas como el resto de sus valores.
--   D2 service_profiles: REPARACION_PALAS para los 3 servicios de reparación de palas (Reparación de palas, Reparación
--      interna de palas, Reparación de tapa de pala); los demás, MANTENIMIENTO.
--   D3 daily_work_minutes = horas por semana × 60 ÷ días por semana (46.8 h ÷ 5 = 562 min, la jornada de 9.36 h).
--   D4 work_weekdays: 5 días = lunes a viernes, 6 = lunes a sábado, 7 = toda la semana; sin dato, vacío.
--   D5 time_zone por el estado del parque: Baja California → America/Tijuana; Baja California Sur → America/Mazatlan;
--      el resto, America/Mexico_City. (La franja fronteriza de Tamaulipas usa horario de verano: se revisa por parque.)
--   D6 field_app: ningún proyecto se marca todavía; Operaciones marca NUEVA cuando un proyecto use la app.
--   D7 materials.code, unit y blade_category quedan vacíos: los llena el catálogo del Excel de Almacén (bloque Almacén).
--      Mientras, la app no baja materiales (pide código y unidad). El código sigue el formato del Excel (MAT-CON-0013).
--   D8 Daño finalizado: al pasar a «finalizado» se sella quién (el colaborador de la cuenta) y cuándo; si se reabre, se
--      borra el sello. Desde la API solo gerencia y dev lo cambian una vez finalizado (quién reabre está pendiente, §10).
--   D9 Las palas no entran aquí: falta que la app confirme si lee blades o wind_turbine_blades (§10).
--
-- Pruebas: docker/local-db/tests/21_app_01_tablas_existentes_y_configuracion.sql

BEGIN;

-- 0) Guardias ----------------------------------------------------------------------------------------------------------
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'collaborators'
                  AND column_name = 'user_id') THEN
    RAISE EXCEPTION 'Falta base_02: no existe collaborators.user_id (el sello del daño finalizado lo usa)';
  END IF;
END $$;

-- 1) Tablas y columnas (generadas de final_spec.mjs con spec2sql.mjs app01) ----------------------------------------------

CREATE TABLE public.measurement_units (
  code text PRIMARY KEY CHECK (code ~ '^[a-z]+$'),
  name text NOT NULL UNIQUE
);

CREATE TABLE public.service_profiles (
  service_id uuid PRIMARY KEY REFERENCES public.services (id) ON DELETE CASCADE,
  flow text NOT NULL CHECK (flow IN ('MANTENIMIENTO', 'REPARACION_PALAS'))
);

CREATE TABLE public.project_non_working_days (
  project_id uuid NOT NULL REFERENCES public.projects_backoffice (id) ON DELETE CASCADE,
  non_working_on date NOT NULL,
  reason text NOT NULL,
  PRIMARY KEY (project_id, non_working_on)
);

ALTER TABLE public.materials ADD COLUMN unit text REFERENCES public.measurement_units (code) ON UPDATE CASCADE;

ALTER TABLE public.materials ADD COLUMN code text UNIQUE CHECK (code ~ '^[A-Z]{3}-[A-Z]{3}-[0-9]{4}$');

ALTER TABLE public.materials ADD COLUMN blade_category text;

ALTER TABLE public.projects_backoffice ADD COLUMN service_line text CHECK (service_line IN ('MANTENIMIENTO', 'PALAS'));

ALTER TABLE public.projects_backoffice ADD COLUMN daily_work_minutes integer CHECK (daily_work_minutes BETWEEN 1 AND 1440);

ALTER TABLE public.projects_backoffice ADD COLUMN work_weekdays smallint[] CHECK (work_weekdays <@ ARRAY[1, 2, 3, 4, 5, 6, 7]::smallint[]);

ALTER TABLE public.projects_backoffice ADD COLUMN time_zone text NOT NULL DEFAULT 'America/Mexico_City' CHECK (time_zone ~ '^[A-Za-z]+(/[A-Za-z_]+)+$');

ALTER TABLE public.projects_backoffice ADD COLUMN field_app text CHECK (field_app = 'NUEVA');

ALTER TABLE public.repair_damages ADD COLUMN finalized_by uuid REFERENCES public.collaborators (id);

ALTER TABLE public.repair_damages ADD COLUMN finalized_at timestamptz;


ALTER TABLE public.repair_damages ADD CONSTRAINT repair_damages_finalized_only_when_final
  CHECK (status = 'finalizado' OR (finalized_by IS NULL AND finalized_at IS NULL));

-- 2) Índices de las FK que no cubre una PK o un único ----------------------------------------------------------------
CREATE INDEX materials_unit_idx ON public.materials (unit);
CREATE INDEX repair_damages_finalized_by_idx ON public.repair_damages (finalized_by);

-- 3) Datos -------------------------------------------------------------------------------------------------------------
INSERT INTO public.measurement_units (code, name) VALUES
  ('pza', 'Pieza'), ('m', 'Metro'), ('kg', 'Kilogramo'), ('lts', 'Litros'), ('galones', 'Galones'), ('rollos', 'Rollos'),
  ('caja', 'Caja');

-- D2
INSERT INTO public.service_profiles (service_id, flow)
SELECT s.id, CASE WHEN s.category = 'Servicios de palas' AND s.name ILIKE 'reparaci%pala%' THEN 'REPARACION_PALAS'
                  ELSE 'MANTENIMIENTO' END
  FROM public.services s;

-- D1, D3, D4 y D5
UPDATE public.projects_backoffice p
   SET service_line = CASE WHEN coalesce(s.category, p.service_category) = 'Servicios de palas' THEN 'PALAS' ELSE 'MANTENIMIENTO' END,
       daily_work_minutes = CASE WHEN p.work_hours_per_week > 0 AND p.work_days_per_week > 0
                                 THEN round(p.work_hours_per_week * 60 / p.work_days_per_week)::integer END,
       work_weekdays = CASE p.work_days_per_week WHEN 5 THEN '{1,2,3,4,5}'::smallint[] WHEN 6 THEN '{1,2,3,4,5,6}'::smallint[]
                                                 WHEN 7 THEN '{1,2,3,4,5,6,7}'::smallint[] END,
       time_zone = CASE f.state WHEN 'Baja California' THEN 'America/Tijuana' WHEN 'Baja California Sur' THEN 'America/Mazatlan'
                                ELSE 'America/Mexico_City' END
  FROM public.projects_backoffice p2
  LEFT JOIN public.services s ON s.id = p2.service_id
  LEFT JOIN public.wind_farms f ON f.id = p2.wind_farm_id
 WHERE p2.id = p.id;

-- 4) Daño finalizado: sello y candado (D8) -----------------------------------------------------------------------------
-- INVOKER a propósito: current_user es «authenticated» cuando el cambio llega por la API (app o portal) y el dueño cuando
-- lo hace una función del sistema o una migración.
CREATE FUNCTION private.repair_damage_finalize() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF TG_OP = 'UPDATE' AND OLD.status = 'finalizado' AND current_user = 'authenticated' AND NOT (SELECT private.is_admin()) THEN
    RAISE EXCEPTION 'El daño está finalizado y no admite cambios' USING ERRCODE = '42501';
  END IF;
  IF NEW.status = 'finalizado' AND (TG_OP = 'INSERT' OR OLD.status IS DISTINCT FROM 'finalizado') THEN
    NEW.finalized_at := coalesce(NEW.finalized_at, now());
    NEW.finalized_by := coalesce(NEW.finalized_by,
                                 (SELECT c.id FROM public.collaborators c WHERE c.user_id = (SELECT auth.uid())));
  ELSIF NEW.status IS DISTINCT FROM 'finalizado' THEN
    NEW.finalized_at := NULL;
    NEW.finalized_by := NULL;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER repair_damages_finalize BEFORE INSERT OR UPDATE ON public.repair_damages
  FOR EACH ROW EXECUTE FUNCTION private.repair_damage_finalize();

-- 5) RLS, privilegios y auditoría ---------------------------------------------------------------------------------------
ALTER TABLE public.measurement_units ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.service_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_non_working_days ENABLE ROW LEVEL SECURITY;

-- Lee todo el personal (la app entra con cuenta de técnico); escribe quien tiene el registro de ese catálogo.
CREATE POLICY measurement_units_select ON public.measurement_units FOR SELECT TO authenticated USING ((SELECT private.is_staff()));
CREATE POLICY measurement_units_write ON public.measurement_units FOR ALL TO authenticated
  USING ((SELECT private.can_access_registry('materiales'))) WITH CHECK ((SELECT private.can_access_registry('materiales')));
CREATE POLICY service_profiles_select ON public.service_profiles FOR SELECT TO authenticated USING ((SELECT private.is_staff()));
CREATE POLICY service_profiles_write ON public.service_profiles FOR ALL TO authenticated
  USING ((SELECT private.can_access_registry('servicios'))) WITH CHECK ((SELECT private.can_access_registry('servicios')));
CREATE POLICY project_non_working_days_select ON public.project_non_working_days FOR SELECT TO authenticated
  USING ((SELECT private.is_staff()));
CREATE POLICY project_non_working_days_write ON public.project_non_working_days FOR ALL TO authenticated
  USING ((SELECT private.can_access_registry('proyectos'))) WITH CHECK ((SELECT private.can_access_registry('proyectos')));

REVOKE ALL ON public.measurement_units, public.service_profiles, public.project_non_working_days FROM anon;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.measurement_units, public.service_profiles, public.project_non_working_days
  FROM authenticated;

CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.measurement_units
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.service_profiles
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.project_non_working_days
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

-- 6) Verificación: si algo no cuadra, se aborta todo --------------------------------------------------------------------
DO $$
BEGIN
  ASSERT (SELECT count(*) FROM public.measurement_units) = 7, 'V1 deben ser las 7 unidades de la app';
  ASSERT (SELECT count(*) FROM public.service_profiles) = (SELECT count(*) FROM public.services), 'V2 un perfil por servicio';
  ASSERT (SELECT count(*) FROM public.service_profiles WHERE flow = 'REPARACION_PALAS') = 3, 'V2 deben ser 3 servicios de reparación de palas';
  ASSERT NOT EXISTS (SELECT 1 FROM public.projects_backoffice WHERE service_line IS NULL), 'V3 proyecto sin línea de servicio';
  ASSERT NOT EXISTS (SELECT 1 FROM public.projects_backoffice
                      WHERE work_days_per_week IN (5, 6, 7) AND cardinality(work_weekdays) <> work_days_per_week),
         'V4 los días de trabajo no coinciden con días por semana';
  ASSERT NOT EXISTS (SELECT 1 FROM public.projects_backoffice WHERE field_app IS NOT NULL), 'V5 no se marca ningún proyecto todavía';
  ASSERT NOT EXISTS (SELECT 1 FROM public.repair_damages WHERE finalized_at IS NOT NULL), 'V6 los daños viejos no llevan sello';
END $$;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP TRIGGER repair_damages_finalize ON public.repair_damages;
--   DROP FUNCTION private.repair_damage_finalize();
--   ALTER TABLE public.repair_damages DROP CONSTRAINT repair_damages_finalized_only_when_final;
--   ALTER TABLE public.repair_damages DROP COLUMN finalized_by, DROP COLUMN finalized_at;
--   ALTER TABLE public.projects_backoffice DROP COLUMN service_line, DROP COLUMN daily_work_minutes, DROP COLUMN work_weekdays,
--     DROP COLUMN time_zone, DROP COLUMN field_app;
--   ALTER TABLE public.materials DROP COLUMN unit, DROP COLUMN code, DROP COLUMN blade_category;
--   DROP TABLE public.project_non_working_days, public.service_profiles, public.measurement_units;
-- COMMIT;
