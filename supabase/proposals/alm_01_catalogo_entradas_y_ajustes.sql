-- alm_01_catalogo_entradas_y_ajustes.sql  (APLICADO en avances-norm-db el 2026-12-16; pruebas 18 a 36 en verde)
-- Bloque 6 (Almacén), parte 1: catálogo, requisiciones de ODOO, entradas y conteo físico. docs/MODELO_DATOS_PORTAL.md §6.7;
-- docs/ROL_ALMACEN.md; docs/REGLAS_DE_NEGOCIO.md RN-ALM-01, 02, 03, 05 y 16, RN-SRV-01.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • 7 tablas: material_groups (9 grupos), odoo_requisitions (el spec la dibuja en Operaciones; Almacén la necesita antes),
--     warehouse_receipts y sus renglones, inventory_adjustment_reasons (6 motivos), inventory_adjustments y sus renglones.
--     En materials, group_code y commercial_presentation. DDL generado del spec del diagrama V6 (spec2sql.mjs alm01).
--   • Permiso nuevo «warehouse» (Almacén), como los módulos que agregaron rh_07 a rh_11.
--   • material_stock: existencias por material (en alm_02 se le suman los movimientos a equipos).
--   • Bucket privado odoo-requisitions para la captura de cada requisición.
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Permiso «warehouse» (RN-ALM-01): escribe Almacén (rol almacen) y TI; consultan planners, supervisor, coordinador de
--      palas, Gestor documental y Dirección. catalog.js aún no lo conoce (el menú llega con el front).
--   D2 Requisiciones (RN-ALM-05, RN-SRV-01): las registran las planners (y TI) con folio único y su captura de pantalla,
--      ligadas al proyecto si aplica. Quedan selladas (quién y cuándo) y no se editan.
--   D3 Entradas (RN-ALM-03): un solo almacén; el inventario inicial se carga como una entrada. Un material sin unidad de
--      control no se recibe (RN-ALM-02; hoy ninguno de los 73 tiene unidad: el catálogo de Almacén está pendiente de cargar).
--      La entrada se sella (quién y cuándo) y no se edita; sus renglones se capturan el mismo día por quien la registró.
--      Un error se corrige con un ajuste de motivo «corrección de captura».
--   D4 Conteo físico (RN-ALM-16): ajuste con motivo de catálogo (merma, daño, extravío, diferencia de conteo, caducidad,
--      corrección de captura), solo por Almacén, con cantidad con signo. Un ajuste no deja existencias negativas.
--   D5 Existencias = entradas ± ajustes (y, con alm_02, − entregado a equipos + devoluciones). Se calculan, no se guardan.
--
-- Pruebas: docker/local-db/tests/36_alm_01_catalogo_entradas_y_ajustes.sql

BEGIN;

-- 1) Tablas y columnas (generadas de final_spec.mjs con spec2sql.mjs alm01) -----------------------------------------------

CREATE TABLE public.material_groups (
  code text PRIMARY KEY CHECK (code ~ '^[a-z][a-z0-9_]*$'),
  name text NOT NULL UNIQUE
);

CREATE TABLE public.odoo_requisitions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  folio text NOT NULL UNIQUE CHECK (folio ~ '^\S+$'),
  project_id uuid REFERENCES public.projects_backoffice (id),
  screenshot_file_id uuid NOT NULL UNIQUE REFERENCES public.stored_files (id),
  registered_by uuid NOT NULL REFERENCES public.staff_members (user_id),
  registered_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.warehouse_receipts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  received_on date NOT NULL,
  requisition_id uuid REFERENCES public.odoo_requisitions (id),
  recorded_by uuid NOT NULL REFERENCES public.staff_members (user_id),
  notes text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.warehouse_receipt_items (
  receipt_id uuid NOT NULL REFERENCES public.warehouse_receipts (id) ON DELETE CASCADE,
  material_id uuid NOT NULL REFERENCES public.materials (id),
  quantity numeric NOT NULL CHECK (quantity > 0),
  PRIMARY KEY (receipt_id, material_id)
);

CREATE TABLE public.inventory_adjustment_reasons (
  code text PRIMARY KEY CHECK (code ~ '^[a-z][a-z0-9_]*$'),
  name text NOT NULL UNIQUE
);

CREATE TABLE public.inventory_adjustments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  adjusted_on date NOT NULL,
  reason_code text NOT NULL REFERENCES public.inventory_adjustment_reasons (code) ON UPDATE CASCADE,
  recorded_by uuid NOT NULL REFERENCES public.staff_members (user_id),
  notes text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.inventory_adjustment_items (
  adjustment_id uuid NOT NULL REFERENCES public.inventory_adjustments (id) ON DELETE CASCADE,
  material_id uuid NOT NULL REFERENCES public.materials (id),
  quantity_delta numeric NOT NULL CHECK (quantity_delta <> 0),
  PRIMARY KEY (adjustment_id, material_id)
);

ALTER TABLE public.materials ADD COLUMN group_code text REFERENCES public.material_groups (code) ON UPDATE CASCADE;

ALTER TABLE public.materials ADD COLUMN commercial_presentation text;


CREATE INDEX materials_group_idx ON public.materials (group_code);
CREATE INDEX odoo_requisitions_project_idx ON public.odoo_requisitions (project_id);
CREATE INDEX odoo_requisitions_registered_by_idx ON public.odoo_requisitions (registered_by);
CREATE INDEX warehouse_receipts_requisition_idx ON public.warehouse_receipts (requisition_id);
CREATE INDEX warehouse_receipts_recorded_by_idx ON public.warehouse_receipts (recorded_by);
CREATE INDEX warehouse_receipt_items_material_idx ON public.warehouse_receipt_items (material_id);
CREATE INDEX inventory_adjustments_reason_idx ON public.inventory_adjustments (reason_code);
CREATE INDEX inventory_adjustments_recorded_by_idx ON public.inventory_adjustments (recorded_by);
CREATE INDEX inventory_adjustment_items_material_idx ON public.inventory_adjustment_items (material_id);

-- 2) Catálogos y permiso (D1, D4) ----------------------------------------------------------------------------------------
INSERT INTO public.material_groups (code, name) VALUES
  ('fibras_refuerzos', 'Fibras y refuerzos'), ('consumibles_vacio', 'Consumibles de vacío'),
  ('adhesivos_estructurales', 'Adhesivos estructurales'), ('masillas_acabados', 'Masillas y acabados'),
  ('resinas_infusion', 'Resinas e infusión'), ('pinturas_topcoats', 'Pinturas y topcoats'),
  ('solventes_limpiadores', 'Solventes y limpiadores'), ('abrasivos', 'Abrasivos'), ('consumibles', 'Consumibles');

INSERT INTO public.inventory_adjustment_reasons (code, name) VALUES
  ('merma', 'Merma'), ('dano', 'Daño'), ('extravio', 'Extravío'), ('diferencia_conteo', 'Diferencia de conteo'),
  ('caducidad', 'Caducidad'), ('correccion_captura', 'Corrección de captura');

INSERT INTO public.app_modules (code, name, hub) VALUES ('warehouse', 'Almacén', 'ops');
INSERT INTO public.module_actions (module_code, action, description) VALUES ('warehouse', 'read', 'Consultar'), ('warehouse', 'write', 'Registrar');
INSERT INTO public.role_permissions (role_key, module_code, action)
SELECT r, 'warehouse', a FROM unnest(ARRAY['almacen', 'ti_dev', 'ti_lead']) r CROSS JOIN unnest(ARRAY['read', 'write']) a
UNION ALL
SELECT r, 'warehouse', 'read' FROM unnest(ARRAY['planner_palas', 'planner_mtto', 'supervisor', 'coord_palas', 'gestor_doc', 'direccion']) r;

-- 3) Funciones (D1, D2, D5) ---------------------------------------------------------------------------------------------
CREATE FUNCTION private.can_register_requisition() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.has_role('planner_palas') OR private.has_role('planner_mtto') OR private.is_dev();
$$;

-- Existencias del único almacén (D5). alm_02 la reemplaza para sumar los movimientos a equipos.
CREATE FUNCTION private.material_stock(p_material uuid) RETURNS numeric
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce((SELECT sum(i.quantity) FROM public.warehouse_receipt_items i WHERE i.material_id = p_material), 0)
       + coalesce((SELECT sum(i.quantity_delta) FROM public.inventory_adjustment_items i WHERE i.material_id = p_material), 0);
$$;

REVOKE EXECUTE ON FUNCTION private.can_register_requisition(), private.material_stock(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.can_register_requisition(), private.material_stock(uuid) TO authenticated;

-- 4) Guardas. INVOKER a propósito: current_user es «authenticated» cuando llega por la API. -------------------------------
CREATE FUNCTION private.guard_odoo_requisition() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  NEW.registered_by := (SELECT auth.uid());
  NEW.registered_at := now();
  RETURN NEW;
END $$;
CREATE TRIGGER odoo_requisitions_guard BEFORE INSERT ON public.odoo_requisitions
  FOR EACH ROW EXECUTE FUNCTION private.guard_odoo_requisition();

-- Cabecera de entrada o de ajuste: se sella quién y cuándo, y no va en el futuro
CREATE FUNCTION private.guard_warehouse_document() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  IF TG_TABLE_NAME = 'warehouse_receipts' THEN
    IF NEW.received_on > current_date THEN
      RAISE EXCEPTION 'Una entrada no se registra en el futuro' USING ERRCODE = '23514';
    END IF;
  ELSIF NEW.adjusted_on > current_date THEN
    RAISE EXCEPTION 'Un ajuste no se registra en el futuro' USING ERRCODE = '23514';
  END IF;
  NEW.recorded_by := (SELECT auth.uid());
  NEW.created_at := now();
  RETURN NEW;
END $$;
CREATE TRIGGER warehouse_receipts_guard BEFORE INSERT ON public.warehouse_receipts
  FOR EACH ROW EXECUTE FUNCTION private.guard_warehouse_document();
CREATE TRIGGER inventory_adjustments_guard BEFORE INSERT ON public.inventory_adjustments
  FOR EACH ROW EXECUTE FUNCTION private.guard_warehouse_document();

-- Renglones de entrada o de ajuste (D3, D4)
CREATE FUNCTION private.guard_warehouse_document_item() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  v_by uuid;
  v_at timestamptz;
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  IF TG_TABLE_NAME = 'warehouse_receipt_items' THEN
    SELECT r.recorded_by, r.created_at INTO v_by, v_at FROM public.warehouse_receipts r WHERE r.id = NEW.receipt_id;
  ELSE
    SELECT a.recorded_by, a.created_at INTO v_by, v_at FROM public.inventory_adjustments a WHERE a.id = NEW.adjustment_id;
  END IF;
  IF v_by IS DISTINCT FROM (SELECT auth.uid()) OR v_at < now() - interval '24 hours' THEN
    RAISE EXCEPTION 'Los renglones los captura quien registró el documento, el mismo día' USING ERRCODE = '42501';
  END IF;
  IF (SELECT m.unit FROM public.materials m WHERE m.id = NEW.material_id) IS NULL THEN
    RAISE EXCEPTION 'Un material sin unidad de control no entra al almacén (RN-ALM-02)' USING ERRCODE = '23514';
  END IF;
  IF TG_TABLE_NAME = 'inventory_adjustment_items' THEN
    IF (SELECT private.material_stock(NEW.material_id)) + NEW.quantity_delta < 0 THEN
      RAISE EXCEPTION 'El ajuste dejaría existencias negativas' USING ERRCODE = '23514';
    END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER warehouse_receipt_items_guard BEFORE INSERT ON public.warehouse_receipt_items
  FOR EACH ROW EXECUTE FUNCTION private.guard_warehouse_document_item();
CREATE TRIGGER inventory_adjustment_items_guard BEFORE INSERT ON public.inventory_adjustment_items
  FOR EACH ROW EXECUTE FUNCTION private.guard_warehouse_document_item();

-- 5) Existencias (D5). security_invoker: la ve quien consulta Almacén. ------------------------------------------------------
CREATE VIEW public.material_stock WITH (security_invoker = true) AS
SELECT m.id AS material_id, m.code, m.name, m.category, m.group_code, m.unit, private.material_stock(m.id) AS stock
  FROM public.materials m
 WHERE m.is_active AND (SELECT private.has_permission('warehouse', 'read'));

-- 6) RLS, privilegios, archivos y auditoría (D1 a D4) ---------------------------------------------------------------------
ALTER TABLE public.material_groups ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.odoo_requisitions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.warehouse_receipts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.warehouse_receipt_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventory_adjustment_reasons ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventory_adjustments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventory_adjustment_items ENABLE ROW LEVEL SECURITY;

CREATE POLICY material_groups_select ON public.material_groups FOR SELECT TO authenticated USING ((SELECT private.is_staff()));
CREATE POLICY material_groups_write ON public.material_groups FOR ALL TO authenticated
  USING ((SELECT private.has_permission('warehouse', 'write'))) WITH CHECK ((SELECT private.has_permission('warehouse', 'write')));
CREATE POLICY inventory_adjustment_reasons_select ON public.inventory_adjustment_reasons FOR SELECT TO authenticated
  USING ((SELECT private.has_permission('warehouse', 'read')));
CREATE POLICY inventory_adjustment_reasons_write ON public.inventory_adjustment_reasons FOR ALL TO authenticated
  USING ((SELECT private.has_permission('warehouse', 'write'))) WITH CHECK ((SELECT private.has_permission('warehouse', 'write')));

CREATE POLICY odoo_requisitions_select ON public.odoo_requisitions FOR SELECT TO authenticated
  USING ((SELECT private.has_permission('warehouse', 'read')) OR (SELECT private.can_register_requisition())
         OR (SELECT private.can_access_registry('proyectos')));
CREATE POLICY odoo_requisitions_insert ON public.odoo_requisitions FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.can_register_requisition()));

CREATE POLICY warehouse_receipts_select ON public.warehouse_receipts FOR SELECT TO authenticated
  USING ((SELECT private.has_permission('warehouse', 'read')));
CREATE POLICY warehouse_receipts_insert ON public.warehouse_receipts FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.has_permission('warehouse', 'write')));
CREATE POLICY warehouse_receipt_items_select ON public.warehouse_receipt_items FOR SELECT TO authenticated
  USING ((SELECT private.has_permission('warehouse', 'read')));
CREATE POLICY warehouse_receipt_items_insert ON public.warehouse_receipt_items FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.has_permission('warehouse', 'write')));

CREATE POLICY inventory_adjustments_select ON public.inventory_adjustments FOR SELECT TO authenticated
  USING ((SELECT private.has_permission('warehouse', 'read')));
CREATE POLICY inventory_adjustments_insert ON public.inventory_adjustments FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.has_permission('warehouse', 'write')));
CREATE POLICY inventory_adjustment_items_select ON public.inventory_adjustment_items FOR SELECT TO authenticated
  USING ((SELECT private.has_permission('warehouse', 'read')));
CREATE POLICY inventory_adjustment_items_insert ON public.inventory_adjustment_items FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.has_permission('warehouse', 'write')));

REVOKE ALL ON public.material_groups, public.odoo_requisitions, public.warehouse_receipts, public.warehouse_receipt_items,
  public.inventory_adjustment_reasons, public.inventory_adjustments, public.inventory_adjustment_items, public.material_stock FROM anon;
REVOKE UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.odoo_requisitions, public.warehouse_receipts,
  public.warehouse_receipt_items, public.inventory_adjustments, public.inventory_adjustment_items FROM authenticated;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.material_groups, public.inventory_adjustment_reasons FROM authenticated;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['material_groups', 'odoo_requisitions', 'warehouse_receipts', 'warehouse_receipt_items',
                           'inventory_adjustment_reasons', 'inventory_adjustments', 'inventory_adjustment_items'] LOOP
    EXECUTE format('CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.%I
                      FOR EACH ROW EXECUTE FUNCTION private.audit_row_change()', t);
  END LOOP;
END $$;

-- Captura de la requisición: odoo-requisitions/{cuenta}/… Regla de lectura de stored_files que base_01 (D6) deja a cada módulo.
INSERT INTO storage.buckets (id, name, public) VALUES ('odoo-requisitions', 'odoo-requisitions', false) ON CONFLICT (id) DO NOTHING;
CREATE POLICY odoo_requisitions_files_select ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'odoo-requisitions' AND ((SELECT private.has_permission('warehouse', 'read'))
                                              OR (SELECT private.can_register_requisition())
                                              OR (SELECT private.can_access_registry('proyectos'))));
CREATE POLICY odoo_requisitions_files_insert ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'odoo-requisitions' AND (SELECT private.can_register_requisition())
              AND split_part(name, '/', 1) = (SELECT auth.uid())::text);
CREATE POLICY stored_files_select_odoo_requisitions ON public.stored_files FOR SELECT TO authenticated
  USING (bucket = 'odoo-requisitions' AND ((SELECT private.has_permission('warehouse', 'read'))
                                           OR (SELECT private.can_register_requisition())
                                           OR (SELECT private.can_access_registry('proyectos'))));

-- 7) Verificación ------------------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.material_groups) = 9, 'V1 no están los 9 grupos';
  ASSERT (SELECT count(*) FROM public.role_permissions WHERE module_code = 'warehouse') = 12, 'V2 permiso de Almacén';
END $$;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP POLICY stored_files_select_odoo_requisitions ON public.stored_files;
--   DROP POLICY odoo_requisitions_files_select ON storage.objects; DROP POLICY odoo_requisitions_files_insert ON storage.objects;
--   DROP VIEW public.material_stock;
--   DROP TABLE public.inventory_adjustment_items, public.inventory_adjustments, public.inventory_adjustment_reasons,
--     public.warehouse_receipt_items, public.warehouse_receipts, public.odoo_requisitions, public.material_groups CASCADE;
--   ALTER TABLE public.materials DROP COLUMN IF EXISTS group_code, DROP COLUMN commercial_presentation;
--   DELETE FROM public.stored_files WHERE bucket = 'odoo-requisitions'; DELETE FROM storage.buckets WHERE id = 'odoo-requisitions';
--   DELETE FROM public.role_permissions WHERE module_code = 'warehouse'; DELETE FROM public.module_actions WHERE module_code = 'warehouse';
--   DELETE FROM public.app_modules WHERE code = 'warehouse';
--   DROP FUNCTION private.guard_warehouse_document_item(), private.guard_warehouse_document(), private.guard_odoo_requisition(),
--     private.material_stock(uuid), private.can_register_requisition();
-- COMMIT;
