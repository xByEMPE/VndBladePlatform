-- per_01_permisos_validados.sql  (APLICADO en avances-norm-db 2026-12-16; pruebas 18 a 45 en verde)
-- Permisos por rol validados por Operaciones y Enrique (Excel «permisos_por_rol_2026-12-16-actualizado», 16-dic-2026).
-- Cambia DATOS del catálogo (RN-PER-08), no la forma de las tablas, salvo una columna para el comentario del plan de cursos.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   1. Acción nueva «Vehículos · Crear y editar» (vehicles:write) y descripciones al día.
--   2. role_permissions: 20 permisos que se agregan y 4 que se quitan (lista abajo). El portal los ve igual porque
--      src/lib/permissions/catalog.js se actualiza en el mismo cambio (hasta el paso 2 de §1.4 el portal lee de ahí).
--   3. El rol «auxiliar» se llama «Auxiliar de reparación de palas» (comentario de Enrique; la clave no cambia).
--   4. Puestos: se crean DIRECTOR QHSE, AUXILIAR DE COORDINADOR DE PALAS, AUXILIAR DE REPARACION DE PALAS y DIRECCION
--      (VND GROUP) y el rol que sugiere cada puesto queda como lo dejó el Excel (RN-PER-07). Las cuentas que ya existen
--      no cambian de rol.
--   5. RN-RH-14 y RN-RH-15: Dirección autoriza de palabra (reuniones con RH y supervisor) y RH lo registra. Cuando quien
--      registra la decisión no es Dirección, el comentario es obligatorio («Autorizó Dirección en reunión del 16-dic»).
--      training_plans gana approval_comment para eso.
--
-- Lo que NO hace (queda para después):
--   • Desactivar los puestos que ya no existen y retirar VISUS: tienen colaboradores con historia (pregunta abierta).
--   • Vehículos y catálogos siguen con la RLS por sub-rol (can_access_registry) hasta el paso 3 de §1.4: hasta entonces
--     la base deja escribir vehículos al sub-rol de RH y todavía no al Gestor documental.
--
-- Pruebas: docker/local-db/tests/44_per_01_permisos_validados.sql (y la 19, que compara la base con catalog.js)

BEGIN;

-- 1) Acciones ----------------------------------------------------------------------------------------------------------------
INSERT INTO public.module_actions (module_code, action, description) VALUES ('vehicles', 'write', 'Crear y editar');
UPDATE public.module_actions SET description = 'Aprobar cambios en los repositorios' WHERE module_code = 'changes' AND action = 'approve';
UPDATE public.module_actions SET description = 'Autorizar (Dirección; RH registra lo que Dirección autorizó)'
 WHERE module_code = 'staffing' AND action = 'approve';
UPDATE public.module_actions SET description = 'Autorizar el plan anual (Dirección; RH registra lo que Dirección autorizó)'
 WHERE module_code = 'courses' AND action = 'approve';

-- 2) Permisos por rol --------------------------------------------------------------------------------------------------------
INSERT INTO public.role_permissions (role_key, module_code, action) VALUES
  -- Operaciones
  ('comercial',     'projects',             'write'),
  ('ti_lead',       'repair_reviews',       'read_published'),
  ('coord_palas',   'repair_reviews',       'read_published'),
  ('repairer',      'repair_reviews',       'read_published'),
  -- Catálogos
  ('planner_mtto',  'catalogs:materiales',  'read'),
  ('planner_mtto',  'catalogs:materiales',  'write'),
  ('coord_palas',   'catalogs:servicios',   'read'),
  ('coord_palas',   'catalogs:servicios',   'write'),
  -- Vehículos (RN-VEH-02: el Gestor documental carga la documentación)
  ('ti_lead',       'vehicles',             'write'),
  ('ti_dev',        'vehicles',             'write'),
  ('gestor_doc',    'vehicles',             'write'),
  ('gestor_doc',    'vehicles',             'read'),   -- escribir exige ver la lista
  ('hr_admin',      'vehicles',             'read'),
  -- Recursos Humanos y Documentación
  ('gestor_doc',    'courses',              'read'),
  ('supervisor',    'leave',                'read'),
  ('supervisor',    'leave',                'write'),
  ('supervisor',    'staffing',             'read'),
  ('hr_admin',      'staffing',             'approve'),  -- registra lo que Dirección autorizó (RN-RH-14)
  ('hr_admin',      'courses',              'approve'),  -- igual con el plan anual (RN-RH-15)
  ('hr_admin',      'documents',            'read');

DELETE FROM public.role_permissions WHERE (role_key, module_code, action) IN (
  ('ti_dev',   'repair_reviews', 'approve'),
  ('repairer', 'courses',        'read'),
  ('auxiliar', 'courses',        'read'),
  ('hse_aux',  'equipment',      'write'));

-- 3) Nombre del rol auxiliar ---------------------------------------------------------------------------------------------------
UPDATE public.role_keys SET name = 'Auxiliar de reparación de palas' WHERE key = 'auxiliar';

-- 4) Puestos y el rol que sugieren -----------------------------------------------------------------------------------------------
INSERT INTO public.job_positions (name, company)
SELECT n, 'VND GROUP' FROM unnest(ARRAY['DIRECTOR QHSE', 'AUXILIAR DE COORDINADOR DE PALAS', 'AUXILIAR DE REPARACION DE PALAS', 'DIRECCION']) n
 WHERE NOT EXISTS (SELECT 1 FROM public.job_positions jp WHERE upper(trim(jp.name)) = n);

CREATE TEMP TABLE per01_puestos (puesto text PRIMARY KEY, role_key text NOT NULL) ON COMMIT DROP;
INSERT INTO per01_puestos VALUES
  ('DIRECTOR OPERATIVO',                       'direccion'),
  ('ADMINISTRADORA DE RECURSOS HUMANOS',       'hr_admin'),
  ('RECLUTAMIENTO Y SELECCIÓN DE PERSONAL',    'hr_admin'),
  ('DIRECTOR QHSE',                            'quality'),   -- el puesto es Director QHSE; su departamento es Calidad
  ('RESPONSABLE DE HSE',                       'hse'),
  ('AUXILIAR QHS',                             'hse_aux'),
  ('ENCARGADO DE ALMACEN',                     'almacen'),
  ('GESTOR DOCUMENTAL',                        'gestor_doc'),
  ('GESTOR COMERCIAL',                         'comercial'),
  ('DIRECCION',                                'comercial'),
  ('SUPERVISOR DE OPERACIONES',                'supervisor'),
  ('PLANNER DE PALAS Y VERTICALES',            'planner_palas'),
  ('PLANNER DE CERTIFICACION Y MANTENIMIENTO', 'planner_mtto'),
  ('COORDINADOR DE PALAS',                     'coord_palas'),
  ('AUXILIAR DE COORDINADOR DE PALAS',         'coord_palas'),
  ('TECNICO DE MANTENIMIENTO',                 'repairer'),
  ('AUXILIAR DE REPARACION DE PALAS',          'auxiliar');

DO $$ BEGIN
  ASSERT (SELECT count(*) FROM per01_puestos p JOIN public.job_positions jp ON upper(trim(jp.name)) = p.puesto)
       = (SELECT count(*) FROM per01_puestos), 'per_01: un puesto de la lista no existe o está repetido';
END $$;

-- Los puestos que no están en la lista dejan de sugerir rol (las cuentas que ya existen no cambian)
DELETE FROM public.job_position_roles r
 WHERE NOT EXISTS (SELECT 1 FROM public.job_positions jp JOIN per01_puestos p ON upper(trim(jp.name)) = p.puesto
                    WHERE jp.id = r.job_position_id);
INSERT INTO public.job_position_roles (job_position_id, role_key)
SELECT jp.id, p.role_key FROM per01_puestos p JOIN public.job_positions jp ON upper(trim(jp.name)) = p.puesto
ON CONFLICT (job_position_id) DO UPDATE SET role_key = EXCLUDED.role_key;

-- 5) Dirección autoriza de palabra; si lo registra alguien más, el comentario es obligatorio ------------------------------
ALTER TABLE public.training_plans ADD COLUMN approval_comment text;
COMMENT ON COLUMN public.training_plans.approval_comment IS
  'Cómo y cuándo autorizó Dirección; obligatorio si quien registra la autorización no tiene el rol Dirección (RN-RH-15)';

CREATE OR REPLACE FUNCTION private.guard_staffing_request() RETURNS trigger
LANGUAGE plpgsql SET search_path TO '' AS $$
DECLARE
  v_api boolean := current_user = 'authenticated';
  v_approver boolean := (SELECT private.has_permission('staffing', 'approve'));
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF v_api AND NEW.status <> 'PENDIENTE' THEN
      RAISE EXCEPTION 'Una requisición nace pendiente' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
  END IF;
  IF v_api AND OLD.status <> 'PENDIENTE' AND NOT v_approver THEN
    RAISE EXCEPTION 'La requisición ya se decidió y no se edita' USING ERRCODE = '42501';
  END IF;
  IF NEW.status IN ('AUTORIZADA', 'RECHAZADA') AND NEW.status IS DISTINCT FROM OLD.status THEN
    IF v_api AND NOT v_approver THEN
      RAISE EXCEPTION 'Solo Dirección (o RH en su nombre) autoriza o rechaza una requisición' USING ERRCODE = '42501';
    END IF;
    -- RN-RH-14: Dirección decide de palabra; quien no es Dirección registra cómo y cuándo lo decidió
    IF v_api AND NOT (SELECT private.has_role('direccion')) AND length(trim(coalesce(NEW.decision_comment, ''))) < 5 THEN
      RAISE EXCEPTION 'Anota en el comentario cómo y cuándo decidió Dirección (por ejemplo, «Autorizó Dirección en reunión del 16-dic»)'
        USING ERRCODE = '23514';
    END IF;
    NEW.decided_by := coalesce(NEW.decided_by, (SELECT s.user_id FROM public.staff_members s WHERE s.user_id = (SELECT auth.uid())));
    NEW.decided_at := coalesce(NEW.decided_at, now());
  ELSIF NEW.status NOT IN ('AUTORIZADA', 'RECHAZADA') THEN
    NEW.decided_by := NULL;
    NEW.decided_at := NULL;
  END IF;
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION private.guard_training_plan() RETURNS trigger
LANGUAGE plpgsql SET search_path TO '' AS $$
DECLARE
  v_api boolean := current_user = 'authenticated';
  v_approver boolean := (SELECT private.has_permission('courses', 'approve'));
BEGIN
  IF (TG_OP = 'INSERT' AND NEW.approved_at IS NOT NULL)
     OR (TG_OP = 'UPDATE' AND NEW.approved_at IS DISTINCT FROM OLD.approved_at) THEN
    IF v_api AND NOT v_approver THEN
      RAISE EXCEPTION 'Solo Dirección (o RH en su nombre) autoriza el plan anual de cursos' USING ERRCODE = '42501';
    END IF;
    IF NEW.approved_at IS NOT NULL THEN
      -- RN-RH-15: igual que la requisición, quien no es Dirección registra cómo y cuándo autorizó
      IF v_api AND NOT (SELECT private.has_role('direccion')) AND length(trim(coalesce(NEW.approval_comment, ''))) < 5 THEN
        RAISE EXCEPTION 'Anota en el comentario cómo y cuándo autorizó Dirección el plan anual' USING ERRCODE = '23514';
      END IF;
      NEW.approved_by := coalesce(NEW.approved_by, (SELECT s.user_id FROM public.staff_members s WHERE s.user_id = (SELECT auth.uid())));
    ELSE
      NEW.approved_by := NULL;
      NEW.approval_comment := NULL;
    END IF;
  END IF;
  RETURN NEW;
END $$;

COMMIT;

-- Reversa (solo Docker): los permisos, puestos y el nombre se regresan con los mismos INSERT/DELETE invertidos; la columna:
-- ALTER TABLE public.training_plans DROP COLUMN approval_comment;  (y las guardas de rh_08 / rh_09)
