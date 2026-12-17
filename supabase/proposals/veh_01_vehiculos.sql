-- veh_01_vehiculos.sql  (APLICADO en avances-norm-db el 2026-12-16; pruebas 18 a 38 en verde)
-- Bloque 7 (Vehículos): modelos, pólizas, servicios, documentos y asignación semanal a equipos. docs/MODELO_DATOS_PORTAL.md
-- §6.6; docs/REGLAS_DE_NEGOCIO.md RN-VEH-01 a 08. Las zonas y los estados ya existen (hse_02).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • 5 tablas: vehicle_models, vehicle_insurance_policies, vehicle_services, vehicle_documents y vehicle_assignments; en
--     vehicles, vehicle_model_id, rental_company_id y operational_status. DDL generado del spec del diagrama V6
--     (spec2sql.mjs veh01). Hoy hay 0 vehículos: no hay nada que migrar de las columnas de texto.
--   • 2 tipos de documento de vehículo: tarjeta de circulación y verificación vehicular.
--   • Vista vehicle_status: disponible o no y por qué, póliza, próximo servicio, documentos y asignación de la semana.
--   • Bucket privado vehicle-files para pólizas, servicios y documentos.
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Quién: el catálogo de vehículos, modelos, pólizas y servicios lo llevan quienes ya tienen el registro «vehiculos»
--      (hoy el perfil RH y TI). Los documentos los carga además el Gestor documental (RN-VEH-02). La asignación semanal la
--      hacen planners y supervisor (y el registro «vehiculos»). Todo el personal consulta; el cliente no.
--   D2 Asignación (RN-VEH-01, 08): por semana (lunes) a un equipo; nunca dos equipos con el mismo vehículo ni un equipo con
--      dos vehículos la misma semana. Sin equipo = uso de oficina. La zona sale del estado del parque del proyecto del
--      equipo. Un vehículo en taller, fuera de servicio o con la póliza vencida no se asigna. Las semanas pasadas no se
--      cambian ni se borran.
--   D3 Póliza (RN-VEH-04): vencida = tiene pólizas y ninguna cubre la fecha. Si aún no tiene pólizas registradas no se
--      bloquea (rentados cuya póliza lleva la arrendadora). «Por vencer» = dentro de insurance_expiry_notice_days (30).
--      El aviso que se repite hasta atenderse necesita un envío programado: llega con las notificaciones por correo.
--   D4 Servicio (RN-VEH-03): el próximo es el último más el intervalo del modelo, en meses (fecha) y en km (kilometraje
--      objetivo), lo que ocurra primero. Saber si ya se pasó por km requiere el odómetro que manda la app con el combustible
--      (RN-VEH-05), que la app aún no define: por ahora la vista da el km objetivo. Un servicio no se edita ni se borra.
--   D5 Documentos: solo tipos de vehículo; vigente = el más reciente de cada tipo, con su vencimiento.
--   D6 Pendiente fuera de este bloque: reasignar antes de rentar (RN-VEH-06) es una consulta del front y el reporte de
--      estado de la unidad rentada al cerrar (RN-VEH-07) llega con las tablas de la app.
--
-- Pruebas: docker/local-db/tests/38_veh_01_vehiculos.sql

BEGIN;

-- 1) Tablas y columnas (generadas de final_spec.mjs con spec2sql.mjs veh01) -----------------------------------------------

CREATE TABLE public.vehicle_models (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  brand text NOT NULL,
  model text NOT NULL,
  service_interval_km integer CHECK (service_interval_km > 0),
  service_interval_months smallint CHECK (service_interval_months > 0),
  UNIQUE (brand, model)
);

CREATE TABLE public.vehicle_insurance_policies (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  vehicle_id uuid NOT NULL REFERENCES public.vehicles (id) ON DELETE CASCADE,
  insurer_company_id uuid NOT NULL REFERENCES public.companies (id),
  policy_number text NOT NULL,
  starts_on date NOT NULL,
  expires_on date NOT NULL,
  file_id uuid UNIQUE REFERENCES public.stored_files (id),
  CHECK (expires_on > starts_on)
);

CREATE TABLE public.vehicle_services (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  vehicle_id uuid NOT NULL REFERENCES public.vehicles (id) ON DELETE CASCADE,
  serviced_on date NOT NULL,
  odometer_km integer NOT NULL CHECK (odometer_km >= 0),
  notes text,
  file_id uuid UNIQUE REFERENCES public.stored_files (id)
);

CREATE TABLE public.vehicle_documents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  vehicle_id uuid NOT NULL REFERENCES public.vehicles (id) ON DELETE CASCADE,
  document_type_code text NOT NULL REFERENCES public.document_types (code) ON UPDATE CASCADE,
  file_id uuid NOT NULL UNIQUE REFERENCES public.stored_files (id),
  issued_on date,
  expires_on date,
  CHECK (expires_on IS NULL OR issued_on IS NULL OR expires_on >= issued_on)
);

CREATE TABLE public.vehicle_assignments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  vehicle_id uuid NOT NULL REFERENCES public.vehicles (id),
  team_id uuid REFERENCES public.project_teams (id),
  week_start date NOT NULL CHECK (extract(isodow FROM week_start) = 1),
  assigned_by uuid NOT NULL REFERENCES public.staff_members (user_id),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (vehicle_id, week_start)
);

ALTER TABLE public.vehicles ADD COLUMN vehicle_model_id uuid REFERENCES public.vehicle_models (id);

ALTER TABLE public.vehicles ADD COLUMN rental_company_id uuid REFERENCES public.companies (id);

ALTER TABLE public.vehicles ADD COLUMN operational_status text DEFAULT 'activo' CHECK (operational_status IN ('activo', 'en_taller', 'fuera_de_servicio'));


CREATE INDEX vehicle_insurance_policies_vehicle_idx ON public.vehicle_insurance_policies (vehicle_id, expires_on);
CREATE INDEX vehicle_insurance_policies_insurer_idx ON public.vehicle_insurance_policies (insurer_company_id);
CREATE INDEX vehicle_services_vehicle_idx ON public.vehicle_services (vehicle_id, serviced_on);
CREATE INDEX vehicle_documents_vehicle_idx ON public.vehicle_documents (vehicle_id, document_type_code);
CREATE INDEX vehicle_documents_type_idx ON public.vehicle_documents (document_type_code);
CREATE INDEX vehicle_assignments_team_idx ON public.vehicle_assignments (team_id);
CREATE INDEX vehicle_assignments_assigned_by_idx ON public.vehicle_assignments (assigned_by);
CREATE INDEX vehicles_model_idx ON public.vehicles (vehicle_model_id);
CREATE INDEX vehicles_rental_company_idx ON public.vehicles (rental_company_id);
-- Un equipo no lleva dos vehículos la misma semana (D2)
CREATE UNIQUE INDEX vehicle_assignments_one_per_team ON public.vehicle_assignments (team_id, week_start) WHERE team_id IS NOT NULL;

-- 2) Tipos de documento de vehículo (D5) ----------------------------------------------------------------------------------
INSERT INTO public.document_types (code, name, applies_to, is_mandatory_for_hire, requires_expiry, is_health) VALUES
  ('tarjeta_circulacion', 'Tarjeta de circulación', 'vehicle', false, true, false),
  ('verificacion_vehicular', 'Verificación vehicular', 'vehicle', false, true, false);

-- 3) Funciones (D1 a D3) ------------------------------------------------------------------------------------------------
CREATE FUNCTION private.can_manage_vehicles() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.can_access_registry('vehiculos');
$$;

CREATE FUNCTION private.can_load_vehicle_documents() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.can_access_registry('vehiculos') OR private.has_permission('documents', 'write');
$$;

CREATE FUNCTION private.can_assign_vehicles() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.can_access_registry('vehiculos') OR private.has_role('planner_palas') OR private.has_role('planner_mtto')
      OR private.has_role('supervisor');
$$;

-- Por qué no está disponible en una fecha (NULL = disponible): estado operativo o póliza vencida (D2, D3)
CREATE FUNCTION private.vehicle_unavailable_reason(p_vehicle uuid, p_on date) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT CASE
    WHEN coalesce(v.operational_status, 'activo') <> 'activo' THEN v.operational_status
    WHEN EXISTS (SELECT 1 FROM public.vehicle_insurance_policies p WHERE p.vehicle_id = v.id)
         AND NOT EXISTS (SELECT 1 FROM public.vehicle_insurance_policies p
                          WHERE p.vehicle_id = v.id AND p_on BETWEEN p.starts_on AND p.expires_on) THEN 'poliza_vencida'
    END
    FROM public.vehicles v WHERE v.id = p_vehicle;
$$;

REVOKE EXECUTE ON FUNCTION private.can_manage_vehicles(), private.can_load_vehicle_documents(), private.can_assign_vehicles(),
  private.vehicle_unavailable_reason(uuid, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.can_manage_vehicles(), private.can_load_vehicle_documents(), private.can_assign_vehicles(),
  private.vehicle_unavailable_reason(uuid, date) TO authenticated;

-- 4) Guardas. INVOKER a propósito: current_user es «authenticated» cuando llega por la API. -------------------------------
CREATE FUNCTION private.guard_vehicle_assignment() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  v_reason text;
BEGIN
  IF current_user <> 'authenticated' THEN
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
  END IF;
  IF TG_OP IN ('UPDATE', 'DELETE') AND OLD.week_start < date_trunc('week', current_date)::date THEN
    RAISE EXCEPTION 'Una semana pasada no se cambia' USING ERRCODE = '42501';
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  v_reason := (SELECT private.vehicle_unavailable_reason(NEW.vehicle_id, NEW.week_start));
  IF v_reason IS NOT NULL THEN
    RAISE EXCEPTION 'El vehículo no está disponible: %', replace(v_reason, '_', ' ') USING ERRCODE = '23514';
  END IF;
  NEW.assigned_by := (SELECT auth.uid());
  NEW.created_at := now();
  RETURN NEW;
END $$;
CREATE TRIGGER vehicle_assignments_guard BEFORE INSERT OR UPDATE OR DELETE ON public.vehicle_assignments
  FOR EACH ROW EXECUTE FUNCTION private.guard_vehicle_assignment();

CREATE FUNCTION private.guard_vehicle_service() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user = 'authenticated' AND NEW.serviced_on > current_date THEN
    RAISE EXCEPTION 'Un servicio no se registra en el futuro' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER vehicle_services_guard BEFORE INSERT ON public.vehicle_services
  FOR EACH ROW EXECUTE FUNCTION private.guard_vehicle_service();

CREATE FUNCTION private.guard_vehicle_document() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user = 'authenticated'
     AND (SELECT d.applies_to FROM public.document_types d WHERE d.code = NEW.document_type_code) IS DISTINCT FROM 'vehicle' THEN
    RAISE EXCEPTION 'Ese tipo de documento no es de vehículo' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER vehicle_documents_guard BEFORE INSERT OR UPDATE ON public.vehicle_documents
  FOR EACH ROW EXECUTE FUNCTION private.guard_vehicle_document();

-- 5) Estado de cada vehículo (D2 a D5). security_invoker: lo ve el personal. ------------------------------------------------
CREATE VIEW public.vehicle_status WITH (security_invoker = true) AS
SELECT v.id AS vehicle_id, v.license_plate, vm.brand AS model_brand, vm.model AS model_name, v.year,
       v.rental_company_id IS NOT NULL AS is_rented, v.rental_company_id, coalesce(v.operational_status, 'activo') AS operational_status,
       private.vehicle_unavailable_reason(v.id, current_date) AS unavailable_reason,
       private.vehicle_unavailable_reason(v.id, current_date) IS NULL AS available,
       pol.policy_number, pol.expires_on AS policy_expires_on,
       coalesce(pol.expires_on BETWEEN current_date AND current_date + pr.notice_days, false) AS policy_expiring_soon,
       sv.serviced_on AS last_service_on, sv.odometer_km AS last_service_km,
       (sv.serviced_on + make_interval(months => vm.service_interval_months))::date AS next_service_on,
       sv.odometer_km + vm.service_interval_km AS next_service_km,
       coalesce((sv.serviced_on + make_interval(months => vm.service_interval_months))::date <= current_date, false) AS service_due_by_date,
       doc.next_document_expires_on, coalesce(doc.next_document_expires_on < current_date, false) AS document_expired,
       asg.team_id AS week_team_id, t.project_id AS week_project_id, private.project_zone(t.project_id) AS week_zone_code
  FROM public.vehicles v
  LEFT JOIN public.vehicle_models vm ON vm.id = v.vehicle_model_id
  CROSS JOIN LATERAL (SELECT coalesce((SELECT b.value::integer FROM public.business_parameters b
                                        WHERE b.code = 'insurance_expiry_notice_days'), 30) AS notice_days) pr
  LEFT JOIN LATERAL (SELECT p.policy_number, p.expires_on FROM public.vehicle_insurance_policies p
                      WHERE p.vehicle_id = v.id ORDER BY p.expires_on DESC LIMIT 1) pol ON true
  LEFT JOIN LATERAL (SELECT s.serviced_on, s.odometer_km FROM public.vehicle_services s
                      WHERE s.vehicle_id = v.id ORDER BY s.serviced_on DESC, s.odometer_km DESC LIMIT 1) sv ON true
  LEFT JOIN LATERAL (SELECT min(x.expires_on) AS next_document_expires_on
                       FROM (SELECT DISTINCT ON (d.document_type_code) d.expires_on FROM public.vehicle_documents d
                              WHERE d.vehicle_id = v.id ORDER BY d.document_type_code, d.issued_on DESC NULLS LAST, d.expires_on DESC NULLS LAST) x) doc ON true
  LEFT JOIN public.vehicle_assignments asg ON asg.vehicle_id = v.id AND asg.week_start = date_trunc('week', current_date)::date
  LEFT JOIN public.project_teams t ON t.id = asg.team_id;

-- 6) RLS, privilegios, archivos y auditoría (D1) ------------------------------------------------------------------------
ALTER TABLE public.vehicle_models ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vehicle_insurance_policies ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vehicle_services ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vehicle_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vehicle_assignments ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['vehicle_models', 'vehicle_insurance_policies', 'vehicle_services', 'vehicle_documents', 'vehicle_assignments'] LOOP
    EXECUTE format('CREATE POLICY %I ON public.%I FOR SELECT TO authenticated USING ((SELECT private.is_staff()))', t || '_select', t);
    EXECUTE format('CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.%I
                      FOR EACH ROW EXECUTE FUNCTION private.audit_row_change()', t);
  END LOOP;
END $$;
CREATE POLICY vehicle_models_write ON public.vehicle_models FOR ALL TO authenticated
  USING ((SELECT private.can_manage_vehicles())) WITH CHECK ((SELECT private.can_manage_vehicles()));
CREATE POLICY vehicle_insurance_policies_write ON public.vehicle_insurance_policies FOR ALL TO authenticated
  USING ((SELECT private.can_manage_vehicles())) WITH CHECK ((SELECT private.can_manage_vehicles()));
CREATE POLICY vehicle_services_insert ON public.vehicle_services FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.can_manage_vehicles()));
CREATE POLICY vehicle_documents_write ON public.vehicle_documents FOR ALL TO authenticated
  USING ((SELECT private.can_load_vehicle_documents())) WITH CHECK ((SELECT private.can_load_vehicle_documents()));
CREATE POLICY vehicle_assignments_write ON public.vehicle_assignments FOR ALL TO authenticated
  USING ((SELECT private.can_assign_vehicles())) WITH CHECK ((SELECT private.can_assign_vehicles()));

REVOKE ALL ON public.vehicle_models, public.vehicle_insurance_policies, public.vehicle_services, public.vehicle_documents,
  public.vehicle_assignments, public.vehicle_status FROM anon;
REVOKE UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.vehicle_services FROM authenticated;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.vehicle_models, public.vehicle_insurance_policies, public.vehicle_documents,
  public.vehicle_assignments FROM authenticated;

-- Archivos del vehículo: vehicle-files/{vehículo}/… Regla de lectura de stored_files que base_01 (D6) deja a cada módulo.
INSERT INTO storage.buckets (id, name, public) VALUES ('vehicle-files', 'vehicle-files', false) ON CONFLICT (id) DO NOTHING;
CREATE POLICY vehicle_files_select ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'vehicle-files' AND (SELECT private.is_staff()));
CREATE POLICY vehicle_files_insert ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'vehicle-files' AND (SELECT private.can_load_vehicle_documents())
              AND EXISTS (SELECT 1 FROM public.vehicles v WHERE v.id = private.try_uuid(split_part(name, '/', 1))));
CREATE POLICY stored_files_select_vehicle_files ON public.stored_files FOR SELECT TO authenticated
  USING (bucket = 'vehicle-files' AND (SELECT private.is_staff()));

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP POLICY stored_files_select_vehicle_files ON public.stored_files;
--   DROP POLICY vehicle_files_select ON storage.objects; DROP POLICY vehicle_files_insert ON storage.objects;
--   DROP VIEW public.vehicle_status;
--   DROP TABLE public.vehicle_assignments, public.vehicle_documents, public.vehicle_services, public.vehicle_insurance_policies;
--   ALTER TABLE public.vehicles DROP COLUMN vehicle_model_id, DROP COLUMN rental_company_id, DROP COLUMN operational_status;
--   DROP TABLE public.vehicle_models;
--   DELETE FROM public.document_types WHERE code IN ('tarjeta_circulacion', 'verificacion_vehicular');
--   DELETE FROM public.stored_files WHERE bucket = 'vehicle-files'; DELETE FROM storage.buckets WHERE id = 'vehicle-files';
--   DROP FUNCTION private.guard_vehicle_document(), private.guard_vehicle_service(), private.guard_vehicle_assignment(),
--     private.vehicle_unavailable_reason(uuid, date), private.can_assign_vehicles(), private.can_load_vehicle_documents(),
--     private.can_manage_vehicles();
-- COMMIT;
