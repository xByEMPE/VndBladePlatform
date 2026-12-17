-- Pruebas de supabase/proposals/alm_01_catalogo_entradas_y_ajustes.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/alm_01_catalogo_entradas_y_ajustes.sql; sed '' docker/local-db/tests/36_alm_01_catalogo_entradas_y_ajustes.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/36_alm_01_catalogo_entradas_y_ajustes.sql
-- KEVIN pasa a Almacén · ANNY = planner (requisiciones) · PRUEBA = supervisor (consulta) · DANY = Calidad · JOSE = técnico

BEGIN;

-- Dos materiales: uno con unidad y grupo, otro sin unidad (como los 73 de hoy)
SELECT set_config('t.m1', (SELECT id::text FROM public.materials WHERE is_active ORDER BY id LIMIT 1), true);
SELECT set_config('t.m2', (SELECT id::text FROM public.materials WHERE is_active AND id <> current_setting('t.m1')::uuid ORDER BY id LIMIT 1), true),
       set_config('t.prueba', (SELECT user_id::text FROM public.staff_members WHERE email = 'prueba.nuevo@example.com'), true);
UPDATE public.materials SET unit = 'kg', group_code = 'resinas_infusion', commercial_presentation = 'Cubeta de 20 kg'
 WHERE id = current_setting('t.m1')::uuid;
UPDATE public.materials SET unit = NULL WHERE id = current_setting('t.m2')::uuid;

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'almacen');
RESET ROLE;

-- T1 estructura, catálogos y permiso ------------------------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['material_groups', 'odoo_requisitions', 'warehouse_receipts', 'warehouse_receipt_items',
                           'inventory_adjustment_reasons', 'inventory_adjustments', 'inventory_adjustment_items'] LOOP
    ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = ('public.' || t)::regclass), format('T1 %s sin RLS', t);
    ASSERT NOT has_table_privilege('anon', 'public.' || t, 'select'), format('T1 anon lee %s', t);
    ASSERT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = ('public.' || t)::regclass AND tgname = 'audit_capture_row_changes'),
           format('T1 %s sin auditoría', t);
  END LOOP;
  FOREACH t IN ARRAY ARRAY['odoo_requisitions', 'warehouse_receipts', 'warehouse_receipt_items', 'inventory_adjustments',
                           'inventory_adjustment_items'] LOOP
    ASSERT NOT has_table_privilege('authenticated', 'public.' || t, 'update')
       AND NOT has_table_privilege('authenticated', 'public.' || t, 'delete'), format('T1 se puede editar o borrar en %s', t);
  END LOOP;
  ASSERT (SELECT count(*) FROM public.material_groups WHERE code <> 'herramientas') = 9 AND  -- herramientas: alm_04
         (SELECT count(*) FROM public.inventory_adjustment_reasons) = 6,
         'T1 faltan grupos o motivos de ajuste';
  ASSERT (SELECT string_agg(role_key || ':' || action, ',' ORDER BY role_key, action) FROM public.role_permissions
           WHERE module_code = 'warehouse' AND action = 'write') = 'almacen:write,ti_dev:write,ti_lead:write',
         'T1 escriben en Almacén otros además de Almacén y TI (RN-ALM-01)';
  ASSERT (SELECT reloptions::text FROM pg_class WHERE oid = 'public.material_stock'::regclass) LIKE '%security_invoker=true%',
         'T1 la vista no respeta la RLS de quien consulta';
  ASSERT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'odoo-requisitions' AND NOT public), 'T1 falta el bucket privado';
END $$;

-- T2 la planner registra la requisición de ODOO con su captura -------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE f uuid; r uuid; me text := (SELECT auth.uid())::text;
BEGIN
  INSERT INTO public.stored_files (bucket, path, original_name, mime_type, size_bytes, sha256, uploaded_by)
  VALUES ('odoo-requisitions', me || '/REQ-PRUEBA-001.png', 'REQ-PRUEBA-001.png', 'image/png', 5000, repeat('f', 64), (SELECT auth.uid()))
  RETURNING id INTO f;
  INSERT INTO storage.objects (bucket_id, name) VALUES ('odoo-requisitions', me || '/REQ-PRUEBA-001.png');
  INSERT INTO public.odoo_requisitions (folio, screenshot_file_id, registered_by) VALUES ('REQ-PRUEBA-001', f, '02943747-e646-4f85-9513-79b789b53c7b')
  RETURNING id INTO r;
  PERFORM set_config('t.req', r::text, false);
  ASSERT (SELECT registered_by = (SELECT auth.uid()) FROM public.odoo_requisitions WHERE id = r), 'T2 no quedó quién registró la requisición';
  BEGIN INSERT INTO public.odoo_requisitions (folio, screenshot_file_id, registered_by) VALUES ('REQ-PRUEBA-001', f, (SELECT auth.uid()));
    ASSERT false, 'T2 se repitió el folio de una requisición';
  EXCEPTION WHEN unique_violation THEN NULL; END;
END $$;
RESET ROLE;

-- T3 Almacén registra la entrada; sin unidad no entra; la consulta el supervisor ---------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE e uuid; m1 uuid := current_setting('t.m1')::uuid;
BEGIN
  BEGIN INSERT INTO public.odoo_requisitions (folio, screenshot_file_id, registered_by)
        VALUES ('REQ-X', (SELECT screenshot_file_id FROM public.odoo_requisitions LIMIT 1), (SELECT auth.uid()));
    ASSERT false, 'T3 Almacén registró una requisición (las registran las planners)';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  ASSERT (SELECT count(*) FROM public.odoo_requisitions WHERE folio = 'REQ-PRUEBA-001') = 1, 'T3 Almacén no ve la requisición';

  INSERT INTO public.warehouse_receipts (received_on, requisition_id, recorded_by, notes)
  VALUES (current_date, current_setting('t.req')::uuid, '77443e72-4006-4a46-97b6-67c015761db9', 'Inventario inicial') RETURNING id INTO e;
  PERFORM set_config('t.entrada', e::text, false);
  ASSERT (SELECT recorded_by = (SELECT auth.uid()) FROM public.warehouse_receipts WHERE id = e), 'T3 no quedó quién registró la entrada';
  INSERT INTO public.warehouse_receipt_items (receipt_id, material_id, quantity) VALUES (e, m1, 10);
  BEGIN INSERT INTO public.warehouse_receipt_items (receipt_id, material_id, quantity) VALUES (e, current_setting('t.m2')::uuid, 5);
    ASSERT false, 'T3 entró un material sin unidad de control (RN-ALM-02)';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.warehouse_receipts (received_on, recorded_by) VALUES (current_date + 1, (SELECT auth.uid()));
    ASSERT false, 'T3 una entrada en el futuro';
  EXCEPTION WHEN check_violation THEN NULL; END;
  ASSERT (SELECT stock FROM public.material_stock WHERE material_id = m1) = 10, 'T3 las existencias no son 10';
  BEGIN UPDATE public.warehouse_receipt_items SET quantity = 100 WHERE receipt_id = e;
    ASSERT false, 'T3 se editó una entrada';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN INSERT INTO public.warehouse_receipt_items (receipt_id, material_id, quantity)
        VALUES (current_setting('t.entrada')::uuid, current_setting('t.m2')::uuid, 1);
    ASSERT false, 'T3 alguien más agregó renglones a la entrada de Almacén';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('t.prueba'), 'email', 'prueba.nuevo@example.com', 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.warehouse_receipts WHERE id = current_setting('t.entrada')::uuid) = 1
     AND (SELECT stock FROM public.material_stock WHERE material_id = current_setting('t.m1')::uuid) = 10,
         'T3 el supervisor no consulta las entradas ni las existencias';
  BEGIN INSERT INTO public.warehouse_receipts (received_on, recorded_by) VALUES (current_date, (SELECT auth.uid()));
    ASSERT false, 'T3 el supervisor registró una entrada (RN-ALM-01)';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T4 conteo físico: ajuste con motivo, sin existencias negativas -------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE a uuid; m1 uuid := current_setting('t.m1')::uuid;
BEGIN
  INSERT INTO public.inventory_adjustments (adjusted_on, reason_code, recorded_by, notes)
  VALUES (current_date, 'merma', (SELECT auth.uid()), 'Conteo de fin de mes') RETURNING id INTO a;
  INSERT INTO public.inventory_adjustment_items (adjustment_id, material_id, quantity_delta) VALUES (a, m1, -3);
  ASSERT (SELECT stock FROM public.material_stock WHERE material_id = m1) = 7, 'T4 tras la merma las existencias no son 7';
  INSERT INTO public.inventory_adjustments (adjusted_on, reason_code, recorded_by) VALUES (current_date, 'extravio', (SELECT auth.uid())) RETURNING id INTO a;
  BEGIN INSERT INTO public.inventory_adjustment_items (adjustment_id, material_id, quantity_delta) VALUES (a, m1, -8);
    ASSERT false, 'T4 un ajuste dejó existencias negativas';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.inventory_adjustment_items (adjustment_id, material_id, quantity_delta) VALUES (a, m1, 0);
    ASSERT false, 'T4 un ajuste de cero';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
RESET ROLE;

-- T5 Calidad, técnicos y cliente no ven Almacén -------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.warehouse_receipts) + (SELECT count(*) FROM public.material_stock) = 0, 'T5 Calidad ve Almacén';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.warehouse_receipts) + (SELECT count(*) FROM public.material_stock)
       + (SELECT count(*) FROM public.odoo_requisitions) = 0, 'T5 un técnico ve Almacén';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","email":"demo@vindgroup.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.warehouse_receipts) + (SELECT count(*) FROM public.material_groups) = 0, 'T5 el cliente ve Almacén';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de alm_01 (catálogo, entradas y ajustes) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND (c.table_name IN ('material_groups', 'odoo_requisitions', 'warehouse_receipts',
                    'warehouse_receipt_items', 'inventory_adjustment_reasons', 'inventory_adjustments', 'inventory_adjustment_items')
                    OR (c.table_name = 'materials' AND c.column_name IN ('group_code', 'commercial_presentation')))),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f')
              AND (con.conrelid IN ('public.material_groups'::regclass, 'public.odoo_requisitions'::regclass,
                                    'public.warehouse_receipts'::regclass, 'public.warehouse_receipt_items'::regclass,
                                    'public.inventory_adjustment_reasons'::regclass, 'public.inventory_adjustments'::regclass,
                                    'public.inventory_adjustment_items'::regclass)
                   OR (con.conrelid = 'public.materials'::regclass AND con.confrelid = 'public.material_groups'::regclass))));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
