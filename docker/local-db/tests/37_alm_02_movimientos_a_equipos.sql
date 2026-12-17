-- Pruebas de supabase/proposals/alm_02_movimientos_a_equipos.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/alm_02_movimientos_a_equipos.sql; sed '' docker/local-db/tests/37_alm_02_movimientos_a_equipos.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/37_alm_02_movimientos_a_equipos.sql
-- KEVIN pasa a Almacén · ANNY pasa a Gestor documental · PRUEBA = supervisor · JOSE en el equipo T1 · FER en el equipo T2
-- (de otro proyecto) · DANY = Calidad

BEGIN;

-- alm_05 (17-dic) borró las herramientas viejas sin código: la prueba da de alta dos herramientas del catálogo
INSERT INTO public.materials (code, name, category, unit, group_code)
VALUES ('HER-PRB-0371', 'Herramienta de prueba 1', 'tool', 'pza', 'herramientas'),
       ('HER-PRB-0372', 'Herramienta de prueba 2', 'tool', 'pza', 'herramientas');

-- rh_13 (17-dic) borró las fichas de colaborador de KEVIN y ANNY (sus cuentas siguen): la prueba las restaura del respaldo
INSERT INTO public.collaborators (id, first_name, last_name, second_last_name, job_position_id, hire_date, work_email, is_active,
                                  department_code, user_id)
SELECT b.id, b.first_name, b.last_name, b.second_last_name, b.job_position_id, b.hire_date, b.work_email, b.is_active,
       b.department_code, b.user_id
  FROM legacy_archive.collaborators_pre_rh13 b
 WHERE b.user_id IN ('02943747-e646-4f85-9513-79b789b53c7b', '77443e72-4006-4a46-97b6-67c015761db9')
   AND NOT EXISTS (SELECT 1 FROM public.collaborators c WHERE c.user_id = b.user_id);
UPDATE public.projects_backoffice p
   SET supervisor_id = CASE WHEN r.supervisor_id IN (SELECT c.id FROM public.collaborators c) THEN r.supervisor_id ELSE p.supervisor_id END,
       planner_id = CASE WHEN r.planner_id IN (SELECT c.id FROM public.collaborators c) THEN r.planner_id ELSE p.planner_id END,
       coordinator_id = CASE WHEN r.coordinator_id IN (SELECT c.id FROM public.collaborators c) THEN r.coordinator_id ELSE p.coordinator_id END
  FROM legacy_archive.projects_backoffice_roles_pre_rh13 r WHERE r.project_id = p.id;

-- Escenario: un daño abierto con torre en un proyecto con equipo activo (T1, con JOSE); otro proyecto con equipo (T2, con FER);
-- un segundo equipo T1b en el proyecto de T1. Un consumible (M1), una herramienta (M2) y una herramienta de EPP por pieza (M3).
SELECT set_config('t.dano', (SELECT d.id::text FROM public.repair_damages d
         WHERE d.status = 'en_proceso' AND d.turbine_id IS NOT NULL
           AND EXISTS (SELECT 1 FROM public.project_teams t WHERE t.project_id = d.project_id AND t.is_active)
         ORDER BY d.id LIMIT 1), true);
SELECT set_config('t.p1', (SELECT project_id::text FROM public.repair_damages WHERE id = current_setting('t.dano')::uuid), true),
       set_config('t.torre', (SELECT turbine_id::text FROM public.repair_damages WHERE id = current_setting('t.dano')::uuid), true);
SELECT set_config('t.t1', (SELECT id::text FROM public.project_teams WHERE project_id = current_setting('t.p1')::uuid AND is_active ORDER BY id LIMIT 1), true),
       set_config('t.t2', (SELECT id::text FROM public.project_teams WHERE project_id <> current_setting('t.p1')::uuid AND is_active ORDER BY id LIMIT 1), true),
       set_config('t.jose', (SELECT id::text FROM public.collaborators WHERE user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64'), true),
       set_config('t.fer', (SELECT id::text FROM public.collaborators WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8'), true),
       set_config('t.m1', (SELECT id::text FROM public.materials WHERE category = 'consumable' AND is_active ORDER BY id LIMIT 1), true),
       set_config('t.m2', (SELECT id::text FROM public.materials WHERE category = 'tool' AND is_active ORDER BY id LIMIT 1), true),
       set_config('t.m3', (SELECT id::text FROM public.materials WHERE category = 'tool' AND is_active ORDER BY id OFFSET 1 LIMIT 1), true),
       set_config('t.prueba', (SELECT user_id::text FROM public.staff_members WHERE email = 'prueba.nuevo@example.com'), true);
SELECT set_config('t.p2', (SELECT project_id::text FROM public.project_teams WHERE id = current_setting('t.t2')::uuid), true);
INSERT INTO public.project_teams (id, project_id, name, is_active) VALUES ('eeeeeeee-0000-5000-8000-000000000001', current_setting('t.p1')::uuid, 'T1b prueba', true);
INSERT INTO public.project_technicians (project_id, collaborator_id, team_id, is_active)
VALUES (current_setting('t.p1')::uuid, current_setting('t.jose')::uuid, current_setting('t.t1')::uuid, true),
       (current_setting('t.p2')::uuid, current_setting('t.fer')::uuid, current_setting('t.t2')::uuid, true),
       (current_setting('t.p1')::uuid, current_setting('t.fer')::uuid, 'eeeeeeee-0000-5000-8000-000000000001', true)
ON CONFLICT (project_id, collaborator_id) DO UPDATE SET team_id = EXCLUDED.team_id, is_active = true;
UPDATE public.materials SET unit = 'kg' WHERE id = current_setting('t.m1')::uuid;
UPDATE public.materials SET unit = 'pza' WHERE id IN (current_setting('t.m2')::uuid, current_setting('t.m3')::uuid);
INSERT INTO public.equipment (id, equipment_type_code, internal_code, material_id, serial_number, expires_on) VALUES
  ('eeeeeeee-0000-5000-8000-0000000000e1', 'eslinga', 'EPP-T-001', current_setting('t.m3')::uuid, 'SN-1', current_date + 300),
  ('eeeeeeee-0000-5000-8000-0000000000e2', 'eslinga', 'EPP-T-002', current_setting('t.m3')::uuid, 'SN-2', current_date + 300);
-- Inventario inicial: 20 kg de M1, 5 de M2 y 2 de M3
INSERT INTO public.warehouse_receipts (id, received_on, recorded_by) VALUES ('eeeeeeee-0000-5000-8000-0000000000aa', current_date, '02943747-e646-4f85-9513-79b789b53c7b');
INSERT INTO public.warehouse_receipt_items (receipt_id, material_id, quantity) VALUES
  ('eeeeeeee-0000-5000-8000-0000000000aa', current_setting('t.m1')::uuid, 20),
  ('eeeeeeee-0000-5000-8000-0000000000aa', current_setting('t.m2')::uuid, 5),
  ('eeeeeeee-0000-5000-8000-0000000000aa', current_setting('t.m3')::uuid, 2);

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'almacen'),
       public.set_user_role_key('77443e72-4006-4a46-97b6-67c015761db9', 'gestor_doc');
RESET ROLE;

-- T1 estructura y parámetro -------------------------------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['team_material_movements', 'team_material_movement_items', 'team_material_movement_pieces'] LOOP
    ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = ('public.' || t)::regclass), format('T1 %s sin RLS', t);
    ASSERT NOT has_table_privilege('anon', 'public.' || t, 'select'), format('T1 anon lee %s', t);
    ASSERT NOT has_table_privilege('authenticated', 'public.' || t, 'update')
       AND NOT has_table_privilege('authenticated', 'public.' || t, 'delete'), format('T1 se puede editar o borrar en %s', t);
  END LOOP;
  ASSERT (SELECT value FROM public.business_parameters WHERE code = 'inventory_overdraw_blocked') = 0, 'T1 el parámetro no arranca en 0';
  ASSERT (SELECT bool_and(reloptions::text LIKE '%security_invoker=true%') FROM pg_class
           WHERE oid IN ('public.team_material_balance'::regclass, 'public.technician_material_balance'::regclass,
                         'public.material_weekly_control'::regclass, 'public.equipment_piece_location'::regclass,
                         'public.team_pending_returns'::regclass)), 'T1 alguna vista no respeta la RLS';
END $$;

-- T2 asignación con piezas de EPP; validaciones ---------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE mv uuid; t1 uuid := current_setting('t.t1')::uuid; j uuid := current_setting('t.jose')::uuid;
        m1 uuid := current_setting('t.m1')::uuid; m2 uuid := current_setting('t.m2')::uuid; m3 uuid := current_setting('t.m3')::uuid;
BEGIN
  INSERT INTO public.team_material_movements (kind, to_team_id, received_by_collaborator_id, moved_on, recorded_by)
  VALUES ('asignacion', t1, j, current_date, '77443e72-4006-4a46-97b6-67c015761db9') RETURNING id INTO mv;
  INSERT INTO public.team_material_movement_items (movement_id, line_no, material_id, lot_number, quantity)
  VALUES (mv, 1, m1, 'L-2026-11', 8), (mv, 2, m2, NULL, 2), (mv, 3, m3, NULL, 2);
  INSERT INTO public.team_material_movement_pieces (movement_id, equipment_id)
  VALUES (mv, 'eeeeeeee-0000-5000-8000-0000000000e1'), (mv, 'eeeeeeee-0000-5000-8000-0000000000e2');
  EXECUTE 'SET CONSTRAINTS ALL IMMEDIATE';
  EXECUTE 'SET CONSTRAINTS ALL DEFERRED';
  ASSERT (SELECT recorded_by = (SELECT auth.uid()) FROM public.team_material_movements WHERE id = mv), 'T2 no quedó quién entregó';
  ASSERT (SELECT stock FROM public.material_stock WHERE material_id = m1) = 12
     AND (SELECT stock FROM public.material_stock WHERE material_id = m3) = 0, 'T2 las existencias no bajaron con la asignación';
  ASSERT (SELECT balance FROM public.team_material_balance WHERE team_id = t1 AND material_id = m1) = 8, 'T2 el saldo del equipo no es 8';

  BEGIN INSERT INTO public.team_material_movements (kind, to_team_id, received_by_collaborator_id, moved_on, recorded_by)
        VALUES ('adicional', t1, current_setting('t.fer')::uuid, current_date, (SELECT auth.uid()));
    ASSERT false, 'T2 recibió alguien que no es del equipo (RN-ALM-18)';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.team_material_movements (kind, to_team_id, received_by_collaborator_id, moved_on, recorded_by)
        VALUES ('adicional', t1, j, current_date + 1, (SELECT auth.uid()));
    ASSERT false, 'T2 un movimiento en el futuro';
  EXCEPTION WHEN check_violation THEN NULL; END;

  -- Un renglón de EPP sin sus piezas no se confirma
  BEGIN
    INSERT INTO public.team_material_movements (kind, to_team_id, received_by_collaborator_id, moved_on, recorded_by)
    VALUES ('adicional', t1, j, current_date, (SELECT auth.uid())) RETURNING id INTO mv;
    INSERT INTO public.team_material_movement_items (movement_id, line_no, material_id, quantity) VALUES (mv, 1, m2, 1);
    INSERT INTO public.team_material_movement_pieces (movement_id, equipment_id) VALUES (mv, 'eeeeeeee-0000-5000-8000-0000000000e1');
    ASSERT false, 'T2 una pieza que no es del material del renglón';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN
    INSERT INTO public.warehouse_receipts (received_on, recorded_by) VALUES (current_date, (SELECT auth.uid())) RETURNING id INTO mv;
    INSERT INTO public.warehouse_receipt_items (receipt_id, material_id, quantity) VALUES (mv, m3, 1);
    INSERT INTO public.team_material_movements (kind, to_team_id, received_by_collaborator_id, moved_on, recorded_by)
    VALUES ('adicional', t1, j, current_date, (SELECT auth.uid())) RETURNING id INTO mv;
    INSERT INTO public.team_material_movement_items (movement_id, line_no, material_id, quantity) VALUES (mv, 1, m3, 1);
    EXECUTE 'SET CONSTRAINTS ALL IMMEDIATE';
    ASSERT false, 'T2 se confirmó un renglón de EPP sin sus piezas (RN-ALM-15)';
  EXCEPTION WHEN check_violation THEN NULL; END;
  EXECUTE 'SET CONSTRAINTS ALL DEFERRED';
  BEGIN
    INSERT INTO public.team_material_movements (kind, to_team_id, received_by_collaborator_id, moved_on, recorded_by)
    VALUES ('adicional', t1, j, current_date, (SELECT auth.uid())) RETURNING id INTO mv;
    INSERT INTO public.team_material_movement_items (movement_id, line_no, material_id, quantity) VALUES (mv, 1, m3, 1);
    INSERT INTO public.team_material_movement_pieces (movement_id, equipment_id) VALUES (mv, 'eeeeeeee-0000-5000-8000-0000000000e1');
    ASSERT false, 'T2 se entregó una pieza que ya está en un equipo';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
RESET ROLE;

-- Sin existencia: con el parámetro en 1 se bloquea; en 0 se permite y la existencia queda negativa para advertir
UPDATE public.business_parameters SET value = 1 WHERE code = 'inventory_overdraw_blocked';
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE mv uuid;
BEGIN
  INSERT INTO public.team_material_movements (kind, to_team_id, received_by_collaborator_id, moved_on, recorded_by)
  VALUES ('adicional', current_setting('t.t1')::uuid, current_setting('t.jose')::uuid, current_date, (SELECT auth.uid())) RETURNING id INTO mv;
  PERFORM set_config('t.mv_extra', mv::text, false);
  BEGIN INSERT INTO public.team_material_movement_items (movement_id, line_no, material_id, quantity) VALUES (mv, 1, current_setting('t.m1')::uuid, 100);
    ASSERT false, 'T2 se entregó sin existencia con el bloqueo activo (RN-ALM-03)';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
RESET ROLE;
UPDATE public.business_parameters SET value = 0 WHERE code = 'inventory_overdraw_blocked';
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  INSERT INTO public.team_material_movement_items (movement_id, line_no, material_id, quantity)
  VALUES (current_setting('t.mv_extra')::uuid, 1, current_setting('t.m1')::uuid, 100);
  ASSERT (SELECT stock FROM public.material_stock WHERE material_id = current_setting('t.m1')::uuid) = -88,
         'T2 durante la carga inicial la entrega de más no dejó la existencia negativa para advertir';
END $$;
RESET ROLE;
DELETE FROM public.team_material_movements WHERE id = current_setting('t.mv_extra')::uuid;

-- T3 consumo de la app: baja el saldo; si lo rebasa se marca y avisa (RN-ALM-07) ------------------------------------------------
INSERT INTO public.repair_material_consumptions (id, project_id, turbine_id, damage_id, material_id, quantity, unit, recorded_by, recorded_at)
VALUES ('eeeeeeee-0000-5000-8000-0000000000c1', current_setting('t.p1')::uuid, current_setting('t.torre')::uuid, current_setting('t.dano')::uuid,
        current_setting('t.m1')::uuid, 3, 'kg', current_setting('t.jose')::uuid, now()),
       ('eeeeeeee-0000-5000-8000-0000000000c2', current_setting('t.p1')::uuid, current_setting('t.torre')::uuid, current_setting('t.dano')::uuid,
        current_setting('t.m1')::uuid, 6, 'kg', current_setting('t.jose')::uuid, now());
DO $$ BEGIN
  ASSERT EXISTS (SELECT 1 FROM public.notifications WHERE user_id = '02943747-e646-4f85-9513-79b789b53c7b'
                    AND title = 'Consumo mayor al saldo del equipo'), 'T3 Almacén no recibió el aviso del consumo excedido';
END $$;

SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE t1 uuid := current_setting('t.t1')::uuid; m1 uuid := current_setting('t.m1')::uuid;
BEGIN
  ASSERT (SELECT consumed = 9 AND balance = -1 AND exceeded FROM public.team_material_balance WHERE team_id = t1 AND material_id = m1),
         'T3 el consumo mayor al saldo no se marcó como excedido';
  ASSERT (SELECT received = 8 AND consumed = 9 FROM public.technician_material_balance WHERE team_id = t1 AND material_id = m1
           AND collaborator_id = current_setting('t.jose')::uuid), 'T3 el saldo por técnico no cuadra (RN-ALM-19)';
  ASSERT (SELECT received = 8 AND consumed = 9 AND week_no = extract(week FROM current_date)::int
            FROM public.material_weekly_control WHERE team_id = t1 AND material_id = m1
             AND week_start = date_trunc('week', current_date)::date), 'T3 el control semanal no cuadra (RN-ALM-12)';
END $$;

-- T4 sobrante a otro proyecto y devoluciones; pendientes de devolver ----------------------------------------------------------
DO $$
DECLARE mv uuid; t1 uuid := current_setting('t.t1')::uuid; t2 uuid := current_setting('t.t2')::uuid;
        m2 uuid := current_setting('t.m2')::uuid; m3 uuid := current_setting('t.m3')::uuid; j uuid := current_setting('t.jose')::uuid;
BEGIN
  INSERT INTO public.team_material_movements (kind, from_team_id, to_team_id, received_by_collaborator_id, moved_on, recorded_by)
  VALUES ('sobrante', t1, t2, current_setting('t.fer')::uuid, current_date, (SELECT auth.uid())) RETURNING id INTO mv;
  INSERT INTO public.team_material_movement_items (movement_id, line_no, material_id, quantity) VALUES (mv, 1, m2, 1);
  BEGIN INSERT INTO public.team_material_movement_items (movement_id, line_no, material_id, quantity) VALUES (mv, 2, current_setting('t.m1')::uuid, 1);
    ASSERT false, 'T4 un sobrante mayor al saldo del equipo (RN-ALM-10)';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.team_material_movements (kind, from_team_id, to_team_id, received_by_collaborator_id, moved_on, recorded_by)
        VALUES ('sobrante', t1, 'eeeeeeee-0000-5000-8000-000000000001', current_setting('t.fer')::uuid, current_date, (SELECT auth.uid()));
    ASSERT false, 'T4 un sobrante a un equipo del mismo proyecto';
  EXCEPTION WHEN check_violation THEN NULL; END;

  INSERT INTO public.team_material_movements (kind, from_team_id, received_by_collaborator_id, moved_on, recorded_by)
  VALUES ('devolucion', t1, j, current_date, (SELECT auth.uid())) RETURNING id INTO mv;
  INSERT INTO public.team_material_movement_items (movement_id, line_no, material_id, quantity) VALUES (mv, 1, m2, 1), (mv, 2, m3, 1);
  INSERT INTO public.team_material_movement_pieces (movement_id, equipment_id) VALUES (mv, 'eeeeeeee-0000-5000-8000-0000000000e1');
  BEGIN INSERT INTO public.team_material_movement_items (movement_id, line_no, material_id, lot_number, quantity) VALUES (mv, 3, m2, 'L-X', 5);
    ASSERT false, 'T4 una devolución mayor al saldo (RN-ALM-11)';
  EXCEPTION WHEN check_violation THEN NULL; END;
  EXECUTE 'SET CONSTRAINTS ALL IMMEDIATE';
  EXECUTE 'SET CONSTRAINTS ALL DEFERRED';

  ASSERT (SELECT stock FROM public.material_stock WHERE material_id = m2) = 4, 'T4 la devolución no regresó a existencias';
  ASSERT (SELECT in_warehouse FROM public.equipment_piece_location WHERE equipment_id = 'eeeeeeee-0000-5000-8000-0000000000e1'),
         'T4 la pieza devuelta no quedó en almacén';
  ASSERT (SELECT string_agg(kind || ':' || coalesce(item_code, ''), ',' ORDER BY kind, item_code) FROM public.team_pending_returns
           WHERE team_id = t1) = 'herramienta:' || coalesce((SELECT code FROM public.materials WHERE id = m3), '') || ',pieza:EPP-T-002',
         'T4 los pendientes de devolver de T1 no son la herramienta M3 y la pieza EPP-T-002 (RN-ALM-09)';
END $$;
RESET ROLE;

-- T5 quién consulta: supervisor y Gestor documental sí; técnico y Calidad no ----------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.equipment_piece_location WHERE serial_number IN ('SN-1', 'SN-2')) = 2,
         'T5 el Gestor documental no ve las piezas de EPP con su serie (RN-ALM-15)';
  BEGIN INSERT INTO public.team_material_movements (kind, to_team_id, received_by_collaborator_id, moved_on, recorded_by)
        VALUES ('adicional', current_setting('t.t1')::uuid, current_setting('t.jose')::uuid, current_date, (SELECT auth.uid()));
    ASSERT false, 'T5 el Gestor documental registró un movimiento';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('t.prueba'), 'email', 'prueba.nuevo@example.com', 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.team_material_balance WHERE team_id = current_setting('t.t1')::uuid) >= 3, 'T5 el supervisor no consulta el saldo';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.team_material_balance) + (SELECT count(*) FROM public.team_material_movements)
       + (SELECT count(*) FROM public.equipment_piece_location) = 0, 'T5 un técnico ve Almacén';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.team_material_balance) + (SELECT count(*) FROM public.team_pending_returns) = 0, 'T5 Calidad ve Almacén';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de alm_02 (movimientos a equipos) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND c.table_name IN ('team_material_movements', 'team_material_movement_items',
                                                                 'team_material_movement_pieces')),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f')
              AND con.conrelid IN ('public.team_material_movements'::regclass, 'public.team_material_movement_items'::regclass,
                                   'public.team_material_movement_pieces'::regclass)));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
