-- rh_11_equipo_y_uniforme.sql  (APLICADO en avances-norm-db el 2026-12-15; prueba 28 en verde)
-- Bloque 3 (RH), parte 5: equipo de trabajo y uniforme (RF1.3). Compartido con HSE (equipo de emergencia y de izaje) y
-- Almacén (EPP con certificado). docs/MODELO_DATOS_PORTAL.md §6.2; docs/REGLAS_DE_NEGOCIO.md RN-RH-09, RN-RH-16,
-- RN-HSE-12 y RN-HSE-13.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • 6 tablas: equipment_types, facilities, equipment, equipment_assignments, uniform_items y uniform_deliveries. DDL
--     generado del spec del diagrama V5 (spec2sql.mjs rh11).
--   • Una pieza no está asignada dos veces a la vez (índice único parcial). Vista equipment_status: asignada o disponible
--     y con quién. Lo pendiente de devolver en una baja sale de ahí.
--   • Permiso nuevo equipment (read, write) para RH, HSE, Auxiliar de seguridad y Almacén.
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Tipos de equipo de arranque (del modelo y el Calendario SST): TI (laptop, teléfono, área rh); emergencia (extintor
--      PQS y CO2, botiquín, kit de salud, termómetro, oxímetro, baumanómetro) e izaje (canastilla, cabrestante, freno
--      secundario, cable de acero, grillete, eslinga), área hse. Extintores: revisión mensual y servicio anual
--      (NOM-002-STPS); los demás intervalos los pone HSE. El EPP con certificado lo da de alta Almacén.
--   D2 Prendas de uniforme e instalaciones nacen vacías: las captura RH.
--   D3 La capacidad usa las unidades del catálogo (3 t se captura como 3000 kg; no se agrega la tonelada).
--   D4 Una asignación es a una persona (laptop) o a un proyecto con su responsable (extintor, botiquín); se devuelve con su
--      estado (bueno, dañado o extraviado).
--   D5 Escriben quienes tienen equipment:write (RH, HSE, Auxiliar de seguridad, Almacén); el uniforme, RH. Leen el catálogo y
--      las piezas todo el personal; las asignaciones y entregas, la persona las suyas y gerencia y dev todas.
--
-- Pruebas: docker/local-db/tests/28_rh_11_equipo_y_uniforme.sql

BEGIN;

DO $$
BEGIN
  IF to_regclass('public.measurement_units') IS NULL THEN RAISE EXCEPTION 'Falta app_01 (unidades)'; END IF;
END $$;

-- 1) Tablas (generadas de final_spec.mjs con spec2sql.mjs rh11) ----------------------------------------------------------

CREATE TABLE public.equipment_types (
  code text PRIMARY KEY CHECK (code ~ '^[a-z][a-z0-9_]*$'),
  name text NOT NULL,
  area text NOT NULL CHECK (area IN ('rh', 'hse', 'almacen')),
  tracks_expiry boolean NOT NULL DEFAULT false,
  inspection_interval_months smallint CHECK (inspection_interval_months > 0),
  service_interval_months smallint CHECK (service_interval_months > 0)
);

CREATE TABLE public.facilities (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL UNIQUE,
  address text
);

CREATE TABLE public.equipment (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  equipment_type_code text NOT NULL REFERENCES public.equipment_types (code) ON UPDATE CASCADE,
  internal_code text UNIQUE,
  material_id uuid REFERENCES public.materials (id),
  parent_equipment_id uuid REFERENCES public.equipment (id) ON DELETE SET NULL,
  serial_number text UNIQUE,
  brand text,
  model text,
  capacity numeric CHECK (capacity > 0),
  capacity_unit_code text REFERENCES public.measurement_units (code) ON UPDATE CASCADE,
  expires_on date,
  certificate_file_id uuid REFERENCES public.stored_files (id),
  vehicle_id uuid REFERENCES public.vehicles (id) ON DELETE SET NULL,
  facility_id uuid REFERENCES public.facilities (id) ON DELETE SET NULL,
  CHECK (parent_equipment_id IS DISTINCT FROM id),
  CHECK ((capacity IS NULL) = (capacity_unit_code IS NULL))
);

CREATE TABLE public.equipment_assignments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  equipment_id uuid NOT NULL REFERENCES public.equipment (id) ON DELETE CASCADE,
  collaborator_id uuid REFERENCES public.collaborators (id),
  project_id uuid REFERENCES public.projects_backoffice (id),
  assigned_on date NOT NULL,
  returned_on date,
  return_condition text CHECK (return_condition IN ('BUENO', 'DANADO', 'EXTRAVIADO')),
  CHECK (collaborator_id IS NOT NULL OR project_id IS NOT NULL),
  CHECK (returned_on IS NULL OR returned_on >= assigned_on),
  CHECK ((returned_on IS NULL) = (return_condition IS NULL))
);

CREATE TABLE public.uniform_items (
  code text PRIMARY KEY CHECK (code ~ '^[a-z][a-z0-9_]*$'),
  name text NOT NULL
);

CREATE TABLE public.uniform_deliveries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  collaborator_id uuid NOT NULL REFERENCES public.collaborators (id) ON DELETE CASCADE,
  item_code text NOT NULL REFERENCES public.uniform_items (code) ON UPDATE CASCADE,
  size text,
  quantity smallint NOT NULL DEFAULT 1 CHECK (quantity > 0),
  delivered_on date NOT NULL
);


-- Una pieza no está asignada dos veces a la vez (RN-RH-09, RN-HSE-13)
CREATE UNIQUE INDEX equipment_assignments_one_open ON public.equipment_assignments (equipment_id) WHERE returned_on IS NULL;
CREATE INDEX equipment_type_idx ON public.equipment (equipment_type_code);
CREATE INDEX equipment_parent_idx ON public.equipment (parent_equipment_id);
CREATE INDEX equipment_assignments_collaborator_idx ON public.equipment_assignments (collaborator_id);
CREATE INDEX equipment_assignments_project_idx ON public.equipment_assignments (project_id);
CREATE INDEX uniform_deliveries_collaborator_idx ON public.uniform_deliveries (collaborator_id);

-- 2) Catálogo de arranque (D1) y permiso (D5) ---------------------------------------------------------------------------
INSERT INTO public.equipment_types (code, name, area, tracks_expiry, inspection_interval_months, service_interval_months) VALUES
  ('laptop', 'Laptop', 'rh', false, NULL, NULL),
  ('telefono', 'Teléfono', 'rh', false, NULL, NULL),
  ('extintor_pqs', 'Extintor PQS', 'hse', true, 1, 12),
  ('extintor_co2', 'Extintor CO2', 'hse', true, 1, 12),
  ('botiquin', 'Botiquín', 'hse', true, NULL, NULL),
  ('kit_salud', 'Kit de salud', 'hse', true, NULL, NULL),
  ('termometro', 'Termómetro', 'hse', false, NULL, NULL),
  ('oximetro', 'Oxímetro', 'hse', false, NULL, NULL),
  ('baumanometro', 'Baumanómetro', 'hse', false, NULL, NULL),
  ('canastilla', 'Canastilla', 'hse', false, NULL, NULL),
  ('cabrestante', 'Cabrestante', 'hse', false, NULL, NULL),
  ('freno_secundario', 'Freno secundario', 'hse', false, NULL, NULL),
  ('cable_acero', 'Cable de acero', 'hse', false, NULL, NULL),
  ('grillete', 'Grillete', 'hse', false, NULL, NULL),
  ('eslinga', 'Eslinga', 'hse', false, NULL, NULL);

INSERT INTO public.app_modules (code, name, hub) VALUES ('equipment', 'Equipo de trabajo', 'rh');
INSERT INTO public.module_actions (module_code, action, description) VALUES ('equipment', 'read', 'Consultar'), ('equipment', 'write', 'Crear y editar');
INSERT INTO public.role_permissions (role_key, module_code, action)
SELECT r, 'equipment', a FROM unnest(ARRAY['hr_admin', 'hse', 'hse_aux', 'almacen']) r CROSS JOIN unnest(ARRAY['read', 'write']) a;

-- 3) Lo calculado: asignada o disponible y con quién (RN-HSE-13; pendientes de la baja, RN-RH-09) -------------------------
CREATE VIEW public.equipment_status WITH (security_invoker = true) AS
SELECT e.id AS equipment_id, e.equipment_type_code, e.internal_code, e.serial_number, e.parent_equipment_id,
       a.id AS assignment_id, a.collaborator_id, a.project_id, a.assigned_on,
       CASE WHEN a.id IS NULL THEN 'disponible' ELSE 'asignado' END AS status
  FROM public.equipment e
  LEFT JOIN public.equipment_assignments a ON a.equipment_id = e.id AND a.returned_on IS NULL;

-- 4) RLS, privilegios y auditoría (D5) -----------------------------------------------------------------------------------
ALTER TABLE public.equipment_types ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.facilities ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.equipment ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.equipment_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.uniform_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.uniform_deliveries ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['equipment_types', 'facilities', 'equipment'] LOOP
    EXECUTE format('CREATE POLICY %I ON public.%I FOR SELECT TO authenticated USING ((SELECT private.is_staff()))', t || '_select', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR ALL TO authenticated
                      USING ((SELECT private.has_permission(''equipment'', ''write'')))
                      WITH CHECK ((SELECT private.has_permission(''equipment'', ''write'')))', t || '_write', t);
  END LOOP;
END $$;

CREATE POLICY equipment_assignments_select ON public.equipment_assignments FOR SELECT TO authenticated
  USING (collaborator_id = (SELECT private.my_collaborator_id()) OR (SELECT private.is_admin()));
CREATE POLICY equipment_assignments_write ON public.equipment_assignments FOR ALL TO authenticated
  USING ((SELECT private.has_permission('equipment', 'write'))) WITH CHECK ((SELECT private.has_permission('equipment', 'write')));

CREATE POLICY uniform_items_select ON public.uniform_items FOR SELECT TO authenticated USING ((SELECT private.is_staff()));
CREATE POLICY uniform_items_write ON public.uniform_items FOR ALL TO authenticated
  USING ((SELECT private.can_access_registry('rh'))) WITH CHECK ((SELECT private.can_access_registry('rh')));
CREATE POLICY uniform_deliveries_select ON public.uniform_deliveries FOR SELECT TO authenticated
  USING (collaborator_id = (SELECT private.my_collaborator_id()) OR (SELECT private.is_admin()));
CREATE POLICY uniform_deliveries_write ON public.uniform_deliveries FOR ALL TO authenticated
  USING ((SELECT private.can_access_registry('rh'))) WITH CHECK ((SELECT private.can_access_registry('rh')));

REVOKE ALL ON public.equipment_types, public.facilities, public.equipment, public.equipment_assignments, public.uniform_items,
  public.uniform_deliveries, public.equipment_status FROM anon;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.equipment_types, public.facilities, public.equipment, public.equipment_assignments,
  public.uniform_items, public.uniform_deliveries FROM authenticated;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['equipment_types', 'facilities', 'equipment', 'equipment_assignments', 'uniform_items', 'uniform_deliveries'] LOOP
    EXECUTE format('CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.%I
                      FOR EACH ROW EXECUTE FUNCTION private.audit_row_change()', t);
  END LOOP;
END $$;

-- 5) Verificación -------------------------------------------------------------------------------------------------------
DO $$
BEGIN
  ASSERT (SELECT count(*) FROM public.equipment_types) = 15, 'V1 deben ser 15 tipos de arranque';
  ASSERT (SELECT count(DISTINCT role_key) FROM public.role_permissions WHERE module_code = 'equipment') = 4, 'V2 permiso de equipo';
END $$;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP VIEW public.equipment_status;
--   DROP TABLE public.uniform_deliveries, public.uniform_items, public.equipment_assignments, public.equipment, public.facilities,
--     public.equipment_types;
--   DELETE FROM public.role_permissions WHERE module_code = 'equipment'; DELETE FROM public.module_actions WHERE module_code = 'equipment';
--   DELETE FROM public.app_modules WHERE code = 'equipment';
-- COMMIT;
