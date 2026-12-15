-- base_01_roles_permisos_archivos.sql  (APLICADO en avances-norm-db el 2026-12-15; prueba 19 en verde)
-- Bloque 1 (Base) del modelo del portal: docs/MODELO_DATOS_PORTAL.md §6.1 y §12; docs/REGLAS_DE_NEGOCIO.md §1.4 (paso 1).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace. Solo AGREGA: no quita ni cambia nada de lo que usa hoy el front.
--   • 8 tablas nuevas: stored_files, role_keys, user_roles, app_modules, module_actions, role_permissions,
--     client_platforms y business_parameters. Su DDL sale del mismo spec que dibuja el diagrama v6
--     (docker/local-db/modelo/: final_spec.mjs con spec2sql.mjs); aquí solo se agregan DEFAULT, ON DELETE, CHECK y únicos compuestos, que el diagrama no dibuja.
--   • 2 columnas: staff_members.collaborator_id y companies.client_platform_code.
--   • 2 FK sobre columnas existentes: job_position_roles.role_key → role_keys y user_modules.module_code → app_modules.
--     El CHECK con la lista fija de job_position_roles se queda hasta el paso 4 (contraer).
--   • Paso 1 del manejo de roles (expandir y rellenar): role_permissions = EXACTAMENTE lo que hoy da
--     src/lib/permissions/catalog.js (14 roles, 177 permisos). Nadie gana ni pierde acceso y la RLS de las tablas
--     existentes no cambia todavía (eso es el paso 3).
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 user_roles es un ESPEJO mientras exista staff_members.role_key: lo llenan triggers desde staff_members.role_key y
--      desde user_profiles.role = 'client'. Nadie lo escribe directo, ni dev, hasta el paso 4, cuando pasa a ser la fuente.
--   D2 Los roles nuevos (almacen, direccion, hse_aux) NO entran aquí: hoy no se podrían asignar porque el CHECK de
--      staff_members.role_key no los conoce. Entran en el paso 2, junto con la función tiene_permiso().
--   D3 staff_members.collaborator_id se llena por correo (collaborators.work_email = staff_members.email, solo si la
--      coincidencia es única) y un trigger lo liga solo al crear la cuenta o al cambiar su correo. Hoy ligan 8 de 11
--      cuentas; quedan sin colaborador danyblasgomez@gmail.com, dev.local@vindgroup.test y prueba.nuevo@example.com.
--   D4 business_parameters: 13 valores tomados de las reglas (§4). Por ahora solo dev los edita; en el paso 3 cada área
--      edita los suyos con su permiso (RN-KPI-08).
--   D5 client_platforms: Vendor, External y KPMG (requisito RD5 de RH), sin URL. La edita quien edita clientes.
--   D6 stored_files: cada quien ve lo que subió y dev ve todo; se exige uploaded_by = quien sube y un archivo registrado
--      no se edita. Cuando un módulo (expediente, informes…) apunte a un archivo, ese bloque agrega su regla de lectura.
--
-- Ensayo en seco y pruebas: docker/local-db/tests/19_base_01_roles_permisos_archivos.sql

BEGIN;

-- 0) Guardias ----------------------------------------------------------------------------------------------------------
DO $$
BEGIN
  IF to_regclass('storage.buckets') IS NULL THEN RAISE EXCEPTION 'Falta storage.buckets (stored_files apunta ahí)'; END IF;
  IF EXISTS (SELECT 1 FROM public.staff_members WHERE role_key IS NULL) THEN
    RAISE EXCEPTION 'Hay cuentas de personal sin role_key: user_roles quedaría incompleto';
  END IF;
END $$;

-- 1) Tablas y columnas (generadas de final_spec.mjs con spec2sql.mjs) ----------------------------------------------------

CREATE TABLE public.stored_files (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  bucket text NOT NULL REFERENCES storage.buckets(id) ON UPDATE CASCADE,
  path text NOT NULL,
  original_name text NOT NULL,
  mime_type text NOT NULL,
  size_bytes bigint NOT NULL CHECK (size_bytes >= 0),
  sha256 text NOT NULL CHECK (sha256 ~ '^[0-9a-f]{64}$'),
  uploaded_by uuid REFERENCES public.staff_members (user_id) ON DELETE SET NULL,
  uploaded_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (bucket, path),
  UNIQUE (bucket, sha256)
);

CREATE TABLE public.role_keys (
  key text PRIMARY KEY CHECK (key ~ '^[a-z][a-z0-9_]*$'),
  name text NOT NULL UNIQUE,
  area text
);

CREATE TABLE public.user_roles (
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  role_key text NOT NULL REFERENCES public.role_keys (key) ON UPDATE CASCADE,
  assigned_by uuid REFERENCES public.staff_members (user_id) ON DELETE SET NULL,
  assigned_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, role_key)
);

CREATE TABLE public.app_modules (
  code text PRIMARY KEY CHECK (code ~ '^[a-z][a-z0-9_:-]*$'),
  name text NOT NULL,
  hub text NOT NULL
);

CREATE TABLE public.module_actions (
  module_code text NOT NULL REFERENCES public.app_modules (code) ON DELETE CASCADE ON UPDATE CASCADE,
  action text NOT NULL CHECK (action ~ '^[a-z][a-z0-9_]*$'),
  description text,
  PRIMARY KEY (module_code, action)
);

CREATE TABLE public.role_permissions (
  role_key text NOT NULL REFERENCES public.role_keys (key) ON DELETE CASCADE ON UPDATE CASCADE,
  module_code text NOT NULL,
  action text NOT NULL,
  PRIMARY KEY (role_key, module_code, action),
  FOREIGN KEY (module_code, action) REFERENCES public.module_actions (module_code, action) ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE TABLE public.client_platforms (
  code text PRIMARY KEY CHECK (code ~ '^[a-z][a-z0-9_]*$'),
  name text NOT NULL UNIQUE,
  url text
);

CREATE TABLE public.business_parameters (
  code text PRIMARY KEY CHECK (code ~ '^[a-z][a-z0-9_]*$'),
  name text NOT NULL,
  value numeric NOT NULL,
  unit text,
  area text,
  note text
);

ALTER TABLE public.staff_members ADD COLUMN collaborator_id uuid UNIQUE REFERENCES public.collaborators (id) ON DELETE SET NULL;

ALTER TABLE public.companies ADD COLUMN client_platform_code text REFERENCES public.client_platforms (code) ON DELETE SET NULL ON UPDATE CASCADE;


-- 2) Índices de las FK que no cubre una PK o un único ----------------------------------------------------------------
CREATE INDEX stored_files_uploaded_by_idx ON public.stored_files (uploaded_by);
CREATE INDEX user_roles_role_key_idx ON public.user_roles (role_key);
CREATE INDEX user_roles_assigned_by_idx ON public.user_roles (assigned_by);
CREATE INDEX role_permissions_module_action_idx ON public.role_permissions (module_code, action);
CREATE INDEX companies_client_platform_code_idx ON public.companies (client_platform_code);
CREATE INDEX user_modules_module_code_idx ON public.user_modules (module_code);
CREATE INDEX job_position_roles_role_key_idx ON public.job_position_roles (role_key);

-- 3) Roles, módulos, acciones y permisos: generados de src/lib/permissions/catalog.js (gen_base_seed.mjs) --------------
--    Módulos: los de los permisos y las 5 rutas que hoy se habilitan por cuenta en user_modules. Hub = el del menú.

INSERT INTO public.role_keys (key, name, area) VALUES
  ('ti_lead', 'Master Dev', 'TI'),
  ('ti_dev', 'Desarrollador', 'TI'),
  ('planner_palas', 'Planner palas', 'Operaciones'),
  ('planner_mtto', 'Planner mantenimiento', 'Operaciones'),
  ('supervisor', 'Supervisor', 'Operaciones'),
  ('coord_palas', 'Coordinador palas', 'Operaciones'),
  ('comercial', 'Gestor comercial', 'Comercial'),
  ('gestor_doc', 'Gestor documental', 'Documentación'),
  ('quality', 'Calidad', 'Calidad'),
  ('hse', 'HSE', 'HSE'),
  ('hr_admin', 'Recursos Humanos', 'Recursos Humanos'),
  ('repairer', 'Técnico', 'Operaciones'),
  ('auxiliar', 'Auxiliar', 'Operaciones'),
  ('client', 'Cliente', NULL);

INSERT INTO public.app_modules (code, name, hub) VALUES
  ('projects', 'Proyectos', 'ops'),
  ('planning', 'Planeación', 'ops'),
  ('field_reports', 'Reportes diarios y semanales', 'ops'),
  ('repair_reviews', 'Revisión de reparaciones', 'ops'),
  ('inspections', 'Inspecciones de palas', 'ops'),
  ('repairs', 'Informes de reparación', 'ops'),
  ('documents', 'Documentación', 'doc'),
  ('vehicles', 'Vehículos', 'doc'),
  ('quality', 'Calidad', 'cal'),
  ('hse', 'HSE', 'hse'),
  ('hr', 'Recursos Humanos', 'rh'),
  ('courses', 'Capacitación', 'rh'),
  ('catalogs:parques', 'Parques eólicos', 'cat'),
  ('catalogs:fabricantes', 'Fabricantes', 'cat'),
  ('catalogs:componentes', 'Componentes', 'cat'),
  ('catalogs:clientes', 'Clientes', 'cat'),
  ('catalogs:materiales', 'Materiales', 'cat'),
  ('catalogs:servicios', 'Servicios', 'cat'),
  ('tickets', 'Tickets de soporte', 'sis'),
  ('changes', 'Aprobación de cambios', 'sis'),
  ('audit', 'Auditoría', 'sis'),
  ('progress', 'Progreso general', 'ops'),
  ('capture', 'Inspecciones LPS', 'ops'),
  ('reports-portal', 'Portal de reportes', 'ops'),
  ('wtg-generator', 'Generador WTG', 'ops');

INSERT INTO public.module_actions (module_code, action, description) VALUES
  ('audit', 'read', 'Consultar'),
  ('catalogs:clientes', 'read', 'Consultar'),
  ('catalogs:clientes', 'write', 'Crear y editar'),
  ('catalogs:componentes', 'read', 'Consultar'),
  ('catalogs:componentes', 'write', 'Crear y editar'),
  ('catalogs:fabricantes', 'read', 'Consultar'),
  ('catalogs:fabricantes', 'write', 'Crear y editar'),
  ('catalogs:materiales', 'read', 'Consultar'),
  ('catalogs:materiales', 'write', 'Crear y editar'),
  ('catalogs:parques', 'read', 'Consultar'),
  ('catalogs:parques', 'write', 'Crear y editar'),
  ('catalogs:servicios', 'read', 'Consultar'),
  ('catalogs:servicios', 'write', 'Crear y editar'),
  ('changes', 'approve', 'Aprobar'),
  ('courses', 'read', 'Consultar'),
  ('courses', 'write', 'Crear y editar'),
  ('documents', 'read', 'Consultar'),
  ('documents', 'write', 'Crear y editar'),
  ('field_reports', 'read', 'Consultar'),
  ('hr', 'read', 'Consultar'),
  ('hr', 'write', 'Crear y editar'),
  ('hse', 'read', 'Consultar'),
  ('hse', 'write', 'Crear y editar'),
  ('inspections', 'read', 'Consultar'),
  ('inspections', 'write', 'Crear y editar'),
  ('planning', 'read', 'Consultar'),
  ('planning', 'write', 'Crear y editar'),
  ('projects', 'approve_commercial', 'Dar el aprobado comercial'),
  ('projects', 'read', 'Consultar'),
  ('projects', 'write', 'Crear y editar'),
  ('quality', 'read', 'Consultar'),
  ('quality', 'write', 'Crear y editar'),
  ('repair_reviews', 'approve', 'Aprobar'),
  ('repair_reviews', 'read_published', 'Consultar lo publicado'),
  ('repairs', 'capture', 'Capturar en campo'),
  ('tickets', 'manage', 'Atender'),
  ('tickets', 'report', 'Reportar un problema'),
  ('vehicles', 'read', 'Consultar');

INSERT INTO public.role_permissions (role_key, module_code, action) VALUES
  ('ti_lead', 'audit', 'read'),
  ('ti_lead', 'catalogs:clientes', 'read'),
  ('ti_lead', 'catalogs:clientes', 'write'),
  ('ti_lead', 'catalogs:componentes', 'read'),
  ('ti_lead', 'catalogs:componentes', 'write'),
  ('ti_lead', 'catalogs:fabricantes', 'read'),
  ('ti_lead', 'catalogs:fabricantes', 'write'),
  ('ti_lead', 'catalogs:materiales', 'read'),
  ('ti_lead', 'catalogs:materiales', 'write'),
  ('ti_lead', 'catalogs:parques', 'read'),
  ('ti_lead', 'catalogs:parques', 'write'),
  ('ti_lead', 'catalogs:servicios', 'read'),
  ('ti_lead', 'catalogs:servicios', 'write'),
  ('ti_lead', 'changes', 'approve'),
  ('ti_lead', 'courses', 'read'),
  ('ti_lead', 'courses', 'write'),
  ('ti_lead', 'documents', 'read'),
  ('ti_lead', 'documents', 'write'),
  ('ti_lead', 'field_reports', 'read'),
  ('ti_lead', 'hr', 'read'),
  ('ti_lead', 'hr', 'write'),
  ('ti_lead', 'hse', 'read'),
  ('ti_lead', 'hse', 'write'),
  ('ti_lead', 'inspections', 'read'),
  ('ti_lead', 'inspections', 'write'),
  ('ti_lead', 'planning', 'read'),
  ('ti_lead', 'planning', 'write'),
  ('ti_lead', 'projects', 'approve_commercial'),
  ('ti_lead', 'projects', 'read'),
  ('ti_lead', 'projects', 'write'),
  ('ti_lead', 'quality', 'read'),
  ('ti_lead', 'quality', 'write'),
  ('ti_lead', 'repair_reviews', 'approve'),
  ('ti_lead', 'repairs', 'capture'),
  ('ti_lead', 'tickets', 'manage'),
  ('ti_lead', 'tickets', 'report'),
  ('ti_lead', 'vehicles', 'read'),
  ('ti_dev', 'audit', 'read'),
  ('ti_dev', 'catalogs:clientes', 'read'),
  ('ti_dev', 'catalogs:clientes', 'write'),
  ('ti_dev', 'catalogs:componentes', 'read'),
  ('ti_dev', 'catalogs:componentes', 'write'),
  ('ti_dev', 'catalogs:fabricantes', 'read'),
  ('ti_dev', 'catalogs:fabricantes', 'write'),
  ('ti_dev', 'catalogs:materiales', 'read'),
  ('ti_dev', 'catalogs:materiales', 'write'),
  ('ti_dev', 'catalogs:parques', 'read'),
  ('ti_dev', 'catalogs:parques', 'write'),
  ('ti_dev', 'catalogs:servicios', 'read'),
  ('ti_dev', 'catalogs:servicios', 'write'),
  ('ti_dev', 'courses', 'read'),
  ('ti_dev', 'courses', 'write'),
  ('ti_dev', 'documents', 'read'),
  ('ti_dev', 'documents', 'write'),
  ('ti_dev', 'field_reports', 'read'),
  ('ti_dev', 'hr', 'read'),
  ('ti_dev', 'hr', 'write'),
  ('ti_dev', 'hse', 'read'),
  ('ti_dev', 'hse', 'write'),
  ('ti_dev', 'inspections', 'read'),
  ('ti_dev', 'inspections', 'write'),
  ('ti_dev', 'planning', 'read'),
  ('ti_dev', 'planning', 'write'),
  ('ti_dev', 'projects', 'approve_commercial'),
  ('ti_dev', 'projects', 'read'),
  ('ti_dev', 'projects', 'write'),
  ('ti_dev', 'quality', 'read'),
  ('ti_dev', 'quality', 'write'),
  ('ti_dev', 'repair_reviews', 'approve'),
  ('ti_dev', 'repairs', 'capture'),
  ('ti_dev', 'tickets', 'manage'),
  ('ti_dev', 'tickets', 'report'),
  ('ti_dev', 'vehicles', 'read'),
  ('planner_palas', 'catalogs:clientes', 'read'),
  ('planner_palas', 'catalogs:clientes', 'write'),
  ('planner_palas', 'catalogs:componentes', 'read'),
  ('planner_palas', 'catalogs:componentes', 'write'),
  ('planner_palas', 'catalogs:fabricantes', 'read'),
  ('planner_palas', 'catalogs:fabricantes', 'write'),
  ('planner_palas', 'catalogs:materiales', 'read'),
  ('planner_palas', 'catalogs:materiales', 'write'),
  ('planner_palas', 'catalogs:parques', 'read'),
  ('planner_palas', 'catalogs:parques', 'write'),
  ('planner_palas', 'catalogs:servicios', 'read'),
  ('planner_palas', 'catalogs:servicios', 'write'),
  ('planner_palas', 'field_reports', 'read'),
  ('planner_palas', 'inspections', 'read'),
  ('planner_palas', 'inspections', 'write'),
  ('planner_palas', 'planning', 'read'),
  ('planner_palas', 'planning', 'write'),
  ('planner_palas', 'projects', 'read'),
  ('planner_palas', 'projects', 'write'),
  ('planner_palas', 'repair_reviews', 'approve'),
  ('planner_palas', 'tickets', 'report'),
  ('planner_mtto', 'catalogs:clientes', 'read'),
  ('planner_mtto', 'catalogs:clientes', 'write'),
  ('planner_mtto', 'catalogs:componentes', 'read'),
  ('planner_mtto', 'catalogs:componentes', 'write'),
  ('planner_mtto', 'catalogs:fabricantes', 'read'),
  ('planner_mtto', 'catalogs:fabricantes', 'write'),
  ('planner_mtto', 'catalogs:parques', 'read'),
  ('planner_mtto', 'catalogs:parques', 'write'),
  ('planner_mtto', 'catalogs:servicios', 'read'),
  ('planner_mtto', 'catalogs:servicios', 'write'),
  ('planner_mtto', 'field_reports', 'read'),
  ('planner_mtto', 'planning', 'read'),
  ('planner_mtto', 'planning', 'write'),
  ('planner_mtto', 'projects', 'read'),
  ('planner_mtto', 'projects', 'write'),
  ('planner_mtto', 'tickets', 'report'),
  ('supervisor', 'catalogs:clientes', 'read'),
  ('supervisor', 'catalogs:clientes', 'write'),
  ('supervisor', 'catalogs:componentes', 'read'),
  ('supervisor', 'catalogs:componentes', 'write'),
  ('supervisor', 'catalogs:fabricantes', 'read'),
  ('supervisor', 'catalogs:fabricantes', 'write'),
  ('supervisor', 'catalogs:parques', 'read'),
  ('supervisor', 'catalogs:parques', 'write'),
  ('supervisor', 'catalogs:servicios', 'read'),
  ('supervisor', 'catalogs:servicios', 'write'),
  ('supervisor', 'inspections', 'read'),
  ('supervisor', 'inspections', 'write'),
  ('supervisor', 'planning', 'read'),
  ('supervisor', 'projects', 'read'),
  ('supervisor', 'projects', 'write'),
  ('supervisor', 'tickets', 'report'),
  ('coord_palas', 'catalogs:componentes', 'read'),
  ('coord_palas', 'catalogs:componentes', 'write'),
  ('coord_palas', 'catalogs:fabricantes', 'read'),
  ('coord_palas', 'catalogs:fabricantes', 'write'),
  ('coord_palas', 'catalogs:materiales', 'read'),
  ('coord_palas', 'catalogs:materiales', 'write'),
  ('coord_palas', 'catalogs:parques', 'read'),
  ('coord_palas', 'catalogs:parques', 'write'),
  ('coord_palas', 'inspections', 'read'),
  ('coord_palas', 'inspections', 'write'),
  ('coord_palas', 'planning', 'read'),
  ('coord_palas', 'projects', 'read'),
  ('coord_palas', 'repair_reviews', 'approve'),
  ('coord_palas', 'repairs', 'capture'),
  ('coord_palas', 'tickets', 'report'),
  ('comercial', 'planning', 'read'),
  ('comercial', 'projects', 'approve_commercial'),
  ('comercial', 'projects', 'read'),
  ('comercial', 'tickets', 'report'),
  ('gestor_doc', 'documents', 'read'),
  ('gestor_doc', 'documents', 'write'),
  ('gestor_doc', 'projects', 'read'),
  ('gestor_doc', 'tickets', 'report'),
  ('quality', 'catalogs:materiales', 'read'),
  ('quality', 'projects', 'read'),
  ('quality', 'quality', 'read'),
  ('quality', 'quality', 'write'),
  ('quality', 'repair_reviews', 'approve'),
  ('quality', 'repairs', 'capture'),
  ('quality', 'tickets', 'report'),
  ('hse', 'hse', 'read'),
  ('hse', 'hse', 'write'),
  ('hse', 'projects', 'read'),
  ('hse', 'tickets', 'report'),
  ('hse', 'vehicles', 'read'),
  ('hr_admin', 'courses', 'read'),
  ('hr_admin', 'courses', 'write'),
  ('hr_admin', 'hr', 'read'),
  ('hr_admin', 'hr', 'write'),
  ('hr_admin', 'projects', 'read'),
  ('hr_admin', 'tickets', 'report'),
  ('repairer', 'courses', 'read'),
  ('repairer', 'projects', 'read'),
  ('repairer', 'repairs', 'capture'),
  ('repairer', 'tickets', 'report'),
  ('auxiliar', 'courses', 'read'),
  ('auxiliar', 'projects', 'read'),
  ('auxiliar', 'repairs', 'capture'),
  ('auxiliar', 'tickets', 'report'),
  ('client', 'inspections', 'read'),
  ('client', 'repair_reviews', 'read_published');


-- 4) Plataformas de clientes (D5) y parámetros de negocio (D4) ----------------------------------------------------------
INSERT INTO public.client_platforms (code, name) VALUES
  ('vendor', 'Vendor'),
  ('external', 'External'),
  ('kpmg', 'KPMG');

INSERT INTO public.business_parameters (code, name, value, unit, area, note) VALUES
  ('access_lead_business_days', 'Anticipación para accesos y reemplazos', 7, 'días hábiles', 'HSE',
   'De lunes a viernes, sin festivos. Con menos, la solicitud queda fuera de política (RN-SRV-03, SEG-05).'),
  ('access_urgent_hours', 'Mínimo para que el cliente libere un acceso', 48, 'horas', 'Operaciones',
   'Con menos, la solicitud se marca urgente (RN-SRV-03).'),
  ('mobilization_max_days', 'Plazo para movilizar', 15, 'días', 'Operaciones',
   'La movilización es a más tardar N días después de la aprobación (flujo del servicio, §3).'),
  ('training_expiry_notice_days', 'Aviso de vencimiento de cursos', 30, 'días', 'Recursos Humanos',
   'Aviso antes de que venza una capacitación o constancia.'),
  ('insurance_expiry_notice_days', 'Aviso de vencimiento de póliza', 30, 'días', 'Operaciones',
   'Se repite hasta atenderse (RN-VEH-04).'),
  ('equipment_expiry_notice_days', 'Aviso de caducidad o recarga de equipo', 7, 'días', 'HSE', 'RN-HSE-07.'),
  ('monthly_checklist_last_day', 'Último día para los checklists del mes', 6, 'día del mes', 'HSE',
   'EPP, botiquín, extintor y vehículo se entregan del 1 al N; el día siguiente ya es tarde (RN-HSE-05, RN-HSE-16).'),
  ('daily_evidence_cutoff_hour', 'Corte de las evidencias diarias', 17, 'hora (24 h)', 'HSE', 'RN-HSE-04.'),
  ('trir_base_hours', 'Base del TRIR', 200000, 'horas-hombre', 'HSE', 'Base OSHA (RN-KPI-08).'),
  ('rating_scale_min', 'Calificación mínima de la encuesta', 1, 'puntos', 'Calidad', '1 = deficiente o incompetente (RN-KPI-13).'),
  ('rating_scale_max', 'Calificación máxima de la encuesta', 5, 'puntos', 'Calidad', '5 = excelente; es la meta (RN-KPI-13).'),
  ('team_tools_min_technicians', 'Técnicos para ligar herramientas al equipo', 3, 'técnicos', 'Almacén',
   'Con más de 2 técnicos las herramientas van al equipo; si no, a cada técnico (RN-ALM-17).'),
  ('planning_versions_retention_months', 'Retención de versiones de la planificación', 3, 'meses', 'Operaciones', 'RN-SRV-06.');

-- 5) user_roles como espejo de staff_members.role_key y del cliente (D1) ------------------------------------------------
CREATE FUNCTION private.refresh_user_roles(p_user uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_actor uuid := (SELECT auth.uid());
BEGIN
  -- assigned_by solo apunta a personal (FK a staff_members); un cambio hecho por SQL queda sin actor
  IF v_actor IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.staff_members s WHERE s.user_id = v_actor) THEN
    v_actor := NULL;
  END IF;
  DELETE FROM public.user_roles ur
   WHERE ur.user_id = p_user
     AND ur.role_key NOT IN (SELECT s.role_key FROM public.staff_members s WHERE s.user_id = p_user
                             UNION ALL
                             SELECT 'client' FROM public.user_profiles p WHERE p.id = p_user AND p.role = 'client');
  INSERT INTO public.user_roles (user_id, role_key, assigned_by)
  SELECT p_user, w.role_key, v_actor
    FROM (SELECT s.role_key FROM public.staff_members s WHERE s.user_id = p_user
          UNION
          SELECT 'client' FROM public.user_profiles p WHERE p.id = p_user AND p.role = 'client') w
   WHERE EXISTS (SELECT 1 FROM auth.users a WHERE a.id = p_user)
  ON CONFLICT (user_id, role_key) DO NOTHING;
END $$;
REVOKE EXECUTE ON FUNCTION private.refresh_user_roles(uuid) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION private.user_roles_mirror() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF TG_TABLE_NAME = 'staff_members' THEN
    PERFORM private.refresh_user_roles(CASE WHEN TG_OP = 'DELETE' THEN OLD.user_id ELSE NEW.user_id END);
  ELSE
    PERFORM private.refresh_user_roles(CASE WHEN TG_OP = 'DELETE' THEN OLD.id ELSE NEW.id END);
  END IF;
  RETURN NULL;
END $$;
-- En UPDATE se compara el valor (WHEN) y no «UPDATE OF role_key»: role_key lo recalcula staff_role_key_sync en un trigger
-- BEFORE cuando cambian el rol o el sub-rol, y «UPDATE OF» solo ve las columnas del SET.
CREATE TRIGGER staff_members_mirror_user_roles AFTER INSERT OR DELETE ON public.staff_members
  FOR EACH ROW EXECUTE FUNCTION private.user_roles_mirror();
CREATE TRIGGER staff_members_mirror_user_roles_upd AFTER UPDATE ON public.staff_members
  FOR EACH ROW WHEN (OLD.role_key IS DISTINCT FROM NEW.role_key) EXECUTE FUNCTION private.user_roles_mirror();
CREATE TRIGGER user_profiles_mirror_user_roles AFTER INSERT OR DELETE ON public.user_profiles
  FOR EACH ROW EXECUTE FUNCTION private.user_roles_mirror();
CREATE TRIGGER user_profiles_mirror_user_roles_upd AFTER UPDATE ON public.user_profiles
  FOR EACH ROW WHEN (OLD.role IS DISTINCT FROM NEW.role) EXECUTE FUNCTION private.user_roles_mirror();

SELECT private.refresh_user_roles(u.id)
  FROM (SELECT user_id AS id FROM public.staff_members UNION SELECT id FROM public.user_profiles) u;

-- 6) Cuenta ↔ colaborador (D3) ------------------------------------------------------------------------------------------
CREATE FUNCTION private.staff_link_collaborator() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_ids uuid[];
BEGIN
  IF NEW.collaborator_id IS NULL AND NEW.email IS NOT NULL THEN
    SELECT array_agg(c.id) INTO v_ids FROM public.collaborators c
     WHERE lower(c.work_email) = lower(NEW.email)
       AND NOT EXISTS (SELECT 1 FROM public.staff_members s WHERE s.collaborator_id = c.id AND s.user_id <> NEW.user_id);
    IF cardinality(v_ids) = 1 THEN NEW.collaborator_id := v_ids[1]; END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER staff_members_link_collaborator BEFORE INSERT OR UPDATE OF email ON public.staff_members
  FOR EACH ROW EXECUTE FUNCTION private.staff_link_collaborator();

UPDATE public.staff_members s
   SET collaborator_id = m.collaborator_id
  FROM (SELECT s2.user_id, (array_agg(c.id))[1] AS collaborator_id
          FROM public.staff_members s2 JOIN public.collaborators c ON lower(c.work_email) = lower(s2.email)
         GROUP BY s2.user_id HAVING count(*) = 1) m
 WHERE m.user_id = s.user_id;

-- 7) FK nuevas sobre columnas existentes --------------------------------------------------------------------------------
ALTER TABLE public.job_position_roles
  ADD CONSTRAINT job_position_roles_role_key_fkey FOREIGN KEY (role_key) REFERENCES public.role_keys (key) ON UPDATE CASCADE;
ALTER TABLE public.user_modules
  ADD CONSTRAINT user_modules_module_code_fkey FOREIGN KEY (module_code) REFERENCES public.app_modules (code) ON UPDATE CASCADE;

-- 8) RLS, privilegios y auditoría ---------------------------------------------------------------------------------------
ALTER TABLE public.stored_files ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.role_keys ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.app_modules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.module_actions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.role_permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.client_platforms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.business_parameters ENABLE ROW LEVEL SECURITY;

-- Catálogo de roles y permisos: lo lee toda cuenta con sesión (el portal arma el menú con él); lo escribe dev.
CREATE POLICY role_keys_select ON public.role_keys FOR SELECT TO authenticated USING (true);
CREATE POLICY role_keys_write ON public.role_keys FOR ALL TO authenticated
  USING ((SELECT private.is_dev())) WITH CHECK ((SELECT private.is_dev()));
CREATE POLICY app_modules_select ON public.app_modules FOR SELECT TO authenticated USING (true);
CREATE POLICY app_modules_write ON public.app_modules FOR ALL TO authenticated
  USING ((SELECT private.is_dev())) WITH CHECK ((SELECT private.is_dev()));
CREATE POLICY module_actions_select ON public.module_actions FOR SELECT TO authenticated USING (true);
CREATE POLICY module_actions_write ON public.module_actions FOR ALL TO authenticated
  USING ((SELECT private.is_dev())) WITH CHECK ((SELECT private.is_dev()));
CREATE POLICY role_permissions_select ON public.role_permissions FOR SELECT TO authenticated USING (true);
CREATE POLICY role_permissions_write ON public.role_permissions FOR ALL TO authenticated
  USING ((SELECT private.is_dev())) WITH CHECK ((SELECT private.is_dev()));

-- user_roles: cada quien ve los suyos; gerencia y dev ven todos (igual que staff_members). Sin escritura directa (D1).
CREATE POLICY user_roles_select ON public.user_roles FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()) OR (SELECT private.is_admin()));
REVOKE INSERT, UPDATE, DELETE ON public.user_roles FROM authenticated;

-- Plataformas de clientes: igual que companies (lee el personal; escribe quien tiene el registro «cliente»).
CREATE POLICY client_platforms_select ON public.client_platforms FOR SELECT TO authenticated USING ((SELECT private.is_staff()));
CREATE POLICY client_platforms_write ON public.client_platforms FOR ALL TO authenticated
  USING ((SELECT private.can_access_registry('cliente'))) WITH CHECK ((SELECT private.can_access_registry('cliente')));

-- Parámetros: lee el personal; escribe dev hasta el paso 3 (D4).
CREATE POLICY business_parameters_select ON public.business_parameters FOR SELECT TO authenticated USING ((SELECT private.is_staff()));
CREATE POLICY business_parameters_write ON public.business_parameters FOR ALL TO authenticated
  USING ((SELECT private.is_dev())) WITH CHECK ((SELECT private.is_dev()));

-- Archivos (D6)
CREATE POLICY stored_files_select ON public.stored_files FOR SELECT TO authenticated
  USING (uploaded_by = (SELECT auth.uid()) OR (SELECT private.is_dev()));
CREATE POLICY stored_files_insert ON public.stored_files FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_staff()) AND uploaded_by = (SELECT auth.uid()));
CREATE POLICY stored_files_delete ON public.stored_files FOR DELETE TO authenticated USING ((SELECT private.is_dev()));
REVOKE UPDATE ON public.stored_files FROM authenticated;

-- Sin acceso anónimo, y sin TRUNCATE (se salta la RLS), REFERENCES ni TRIGGER para las cuentas con sesión.
REVOKE ALL ON public.stored_files, public.role_keys, public.user_roles, public.app_modules, public.module_actions,
  public.role_permissions, public.client_platforms, public.business_parameters FROM anon;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.stored_files, public.role_keys, public.user_roles, public.app_modules,
  public.module_actions, public.role_permissions, public.client_platforms, public.business_parameters FROM authenticated;

CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.stored_files
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.role_keys
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.user_roles
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.app_modules
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.module_actions
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.role_permissions
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.client_platforms
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.business_parameters
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

-- 9) Verificación: si algo no cuadra, se aborta todo --------------------------------------------------------------------
DO $$
BEGIN
  ASSERT (SELECT count(*) FROM public.role_keys) = 14, 'V1 deben ser los 14 roles de catalog.js';
  ASSERT (SELECT count(*) FROM public.role_permissions) = 177, 'V2 deben ser los 177 permisos de catalog.js';
  ASSERT NOT EXISTS (SELECT 1 FROM public.staff_members s
                      WHERE NOT EXISTS (SELECT 1 FROM public.user_roles u WHERE u.user_id = s.user_id AND u.role_key = s.role_key)),
         'V3 alguna cuenta de personal quedó sin su rol en user_roles';
  ASSERT (SELECT count(*) FROM public.user_roles)
       = (SELECT count(*) FROM public.staff_members) + (SELECT count(*) FROM public.user_profiles WHERE role = 'client'),
         'V3 user_roles no es espejo exacto (un rol por cuenta de personal y «client» por cliente)';
  ASSERT (SELECT count(*) FROM public.staff_members s WHERE s.collaborator_id IS NOT NULL)
       = (SELECT count(*) FROM (SELECT s2.user_id FROM public.staff_members s2
                                  JOIN public.collaborators c ON lower(c.work_email) = lower(s2.email)
                                 GROUP BY s2.user_id HAVING count(*) = 1) x),
         'V4 no se ligaron todas las cuentas con un solo colaborador por correo';
END $$;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   ALTER TABLE public.user_modules DROP CONSTRAINT user_modules_module_code_fkey;
--   ALTER TABLE public.job_position_roles DROP CONSTRAINT job_position_roles_role_key_fkey;
--   DROP INDEX public.user_modules_module_code_idx, public.job_position_roles_role_key_idx;
--   DROP TRIGGER staff_members_link_collaborator ON public.staff_members;
--   DROP TRIGGER staff_members_mirror_user_roles ON public.staff_members;
--   DROP TRIGGER staff_members_mirror_user_roles_upd ON public.staff_members;
--   DROP TRIGGER user_profiles_mirror_user_roles ON public.user_profiles;
--   DROP TRIGGER user_profiles_mirror_user_roles_upd ON public.user_profiles;
--   DROP FUNCTION private.staff_link_collaborator(), private.user_roles_mirror(), private.refresh_user_roles(uuid);
--   ALTER TABLE public.companies DROP COLUMN client_platform_code;
--   ALTER TABLE public.staff_members DROP COLUMN collaborator_id;
--   DROP TABLE public.role_permissions, public.module_actions, public.app_modules, public.user_roles, public.role_keys,
--     public.business_parameters, public.client_platforms, public.stored_files;
-- COMMIT;
