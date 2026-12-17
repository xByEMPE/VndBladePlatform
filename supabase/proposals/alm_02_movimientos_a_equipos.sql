-- alm_02_movimientos_a_equipos.sql  (APLICADO en avances-norm-db el 2026-12-16; pruebas 18 a 37 en verde)
-- Bloque 6 (Almacén), parte 2: movimientos de material y equipo a los equipos de los proyectos. docs/MODELO_DATOS_PORTAL.md
-- §6.7; docs/ROL_ALMACEN.md; docs/REGLAS_DE_NEGOCIO.md RN-ALM-03, 04, 06 a 12, 15, 17, 18 y 19, RN-SRV-12.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • 3 tablas: team_material_movements, sus renglones (material, lote, cantidad) y sus piezas de EPP. DDL generado del spec
--     del diagrama V6 (spec2sql.mjs alm02).
--   • Existencias = entradas ± ajustes − entregado a equipos + devoluciones (reemplaza la función de alm_01).
--   • Vistas: saldo por equipo y por técnico, control semanal, dónde está cada pieza y pendientes de devolver.
--   • Parámetro inventory_overdraw_blocked (0 mientras se carga el inventario inicial) y aviso del consumo excedido.
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Movimientos (RN-ALM-04, 10, 11): asignación y adicional (almacén → equipo), sobrante (equipo → equipo de OTRO
--      proyecto) y devolución (equipo → almacén). Cada uno sella quién entrega (Almacén) y lleva al técnico del equipo que
--      recibe (o que devuelve), que debe estar en ese equipo (RN-ALM-18). Son registros: no se editan ni se borran; un error
--      se corrige con el movimiento contrario. Solo Almacén y TI los registran; consultan quienes leen Almacén.
--   D2 Existencias (RN-ALM-03): mientras inventory_overdraw_blocked = 0 (carga del inventario inicial), entregar de más se
--      permite y la vista muestra la existencia negativa para advertir; con 1, se bloquea. Lo cambia TI al cerrar la carga.
--   D3 Saldo del equipo = recibido − enviado (sobrante y devolución) − consumido. El consumo es el material registrado en
--      cada reparación (repair_material_consumptions, sin las anuladas; RN-ALM-06 y 08) y cae al equipo del técnico que lo
--      registró en ese proyecto. Un sobrante o una devolución no superan el saldo del equipo. Un consumo mayor al saldo se
--      marca (no se bloquea) y avisa en la campana a Almacén y a la planner del proyecto cuando el saldo pasa a negativo
--      (RN-ALM-07). El saldo por técnico (RN-ALM-19) es una consulta; la regla de 1 o 2 técnicos (RN-ALM-17) se respeta
--      eligiendo a quién se entrega, no se valida aparte.
--   D4 EPP por pieza (RN-ALM-15): una pieza es equipo con material_id. En cada movimiento las piezas de un material deben
--      sumar la cantidad de su renglón (se revisa al confirmar), y la pieza debe estar donde el movimiento dice que sale
--      (almacén o el equipo de origen). Dónde está hoy = su último movimiento.
--   D5 Pendientes de devolver (RN-ALM-09, RN-SRV-12): herramientas con saldo y piezas de EPP que siguen en el equipo.
--   D6 Control semanal de lunes a domingo con número de semana (RN-ALM-12): entregado, enviado y consumido por equipo y
--      material. El formato de Excel lo arma el front.
--
-- Pruebas: docker/local-db/tests/37_alm_02_movimientos_a_equipos.sql

BEGIN;

-- 1) Tablas (generadas de final_spec.mjs con spec2sql.mjs alm02) ---------------------------------------------------------

CREATE TABLE public.team_material_movements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  kind text NOT NULL CHECK (kind IN ('asignacion', 'adicional', 'sobrante', 'devolucion')),
  from_team_id uuid REFERENCES public.project_teams (id),
  to_team_id uuid REFERENCES public.project_teams (id),
  received_by_collaborator_id uuid REFERENCES public.collaborators (id),
  moved_on date NOT NULL,
  recorded_by uuid NOT NULL REFERENCES public.staff_members (user_id),
  notes text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK ((kind IN ('asignacion', 'adicional') AND from_team_id IS NULL AND to_team_id IS NOT NULL) OR (kind = 'sobrante' AND from_team_id IS NOT NULL AND to_team_id IS NOT NULL AND from_team_id <> to_team_id) OR (kind = 'devolucion' AND from_team_id IS NOT NULL AND to_team_id IS NULL)),
  CHECK (received_by_collaborator_id IS NOT NULL)
);

CREATE TABLE public.team_material_movement_items (
  movement_id uuid NOT NULL REFERENCES public.team_material_movements (id) ON DELETE CASCADE,
  line_no smallint NOT NULL CHECK (line_no >= 1),
  material_id uuid NOT NULL REFERENCES public.materials (id),
  lot_number text,
  quantity numeric NOT NULL CHECK (quantity > 0),
  PRIMARY KEY (movement_id, line_no),
  UNIQUE NULLS NOT DISTINCT (movement_id, material_id, lot_number)
);

CREATE TABLE public.team_material_movement_pieces (
  movement_id uuid NOT NULL REFERENCES public.team_material_movements (id) ON DELETE CASCADE,
  equipment_id uuid NOT NULL REFERENCES public.equipment (id),
  PRIMARY KEY (movement_id, equipment_id)
);


CREATE INDEX team_material_movements_from_idx ON public.team_material_movements (from_team_id);
CREATE INDEX team_material_movements_to_idx ON public.team_material_movements (to_team_id);
CREATE INDEX team_material_movements_received_by_idx ON public.team_material_movements (received_by_collaborator_id);
CREATE INDEX team_material_movements_recorded_by_idx ON public.team_material_movements (recorded_by);
CREATE INDEX team_material_movement_items_material_idx ON public.team_material_movement_items (material_id);
CREATE INDEX team_material_movement_pieces_equipment_idx ON public.team_material_movement_pieces (equipment_id);

-- 2) Parámetro de la carga inicial (D2) ---------------------------------------------------------------------------------
INSERT INTO public.business_parameters (code, name, value, unit, area, note)
VALUES ('inventory_overdraw_blocked', 'Bloquear entregas sin existencia', 0, '0 = advertir, 1 = bloquear', 'Almacén',
        'Vale 0 mientras se carga el inventario inicial: entregar de más se advierte. Al cerrar la carga se pone en 1 (RN-ALM-03).');

-- 3) Existencias, saldos y piezas (D2 a D5). DEFINER: el consumo de reparaciones solo lo lee el equipo del proyecto. ------
CREATE OR REPLACE FUNCTION private.material_stock(p_material uuid) RETURNS numeric
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce((SELECT sum(i.quantity) FROM public.warehouse_receipt_items i WHERE i.material_id = p_material), 0)
       + coalesce((SELECT sum(i.quantity_delta) FROM public.inventory_adjustment_items i WHERE i.material_id = p_material), 0)
       - coalesce((SELECT sum(i.quantity) FROM public.team_material_movement_items i
                     JOIN public.team_material_movements m ON m.id = i.movement_id
                    WHERE i.material_id = p_material AND m.kind IN ('asignacion', 'adicional')), 0)
       + coalesce((SELECT sum(i.quantity) FROM public.team_material_movement_items i
                     JOIN public.team_material_movements m ON m.id = i.movement_id
                    WHERE i.material_id = p_material AND m.kind = 'devolucion'), 0);
$$;

-- Todo lo que entra, sale y se consume en cada equipo, por técnico y día. Sin filtro: solo para las funciones del sistema.
CREATE FUNCTION private.team_material_flows_all()
RETURNS TABLE (team_id uuid, collaborator_id uuid, material_id uuid, flow_on date, received numeric, sent numeric, consumed numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT m.to_team_id, m.received_by_collaborator_id, i.material_id, m.moved_on, i.quantity, 0::numeric, 0::numeric
    FROM public.team_material_movements m JOIN public.team_material_movement_items i ON i.movement_id = m.id
   WHERE m.to_team_id IS NOT NULL
  UNION ALL
  SELECT m.from_team_id, m.received_by_collaborator_id, i.material_id, m.moved_on, 0, i.quantity, 0
    FROM public.team_material_movements m JOIN public.team_material_movement_items i ON i.movement_id = m.id
   WHERE m.from_team_id IS NOT NULL
  UNION ALL
  SELECT pt.team_id, rc.recorded_by, rc.material_id, (rc.recorded_at AT TIME ZONE 'America/Mexico_City')::date, 0, 0, rc.quantity
    FROM public.repair_material_consumptions rc
    JOIN public.project_technicians pt ON pt.project_id = rc.project_id AND pt.collaborator_id = rc.recorded_by
   WHERE NOT rc.voided AND pt.team_id IS NOT NULL;
$$;
REVOKE EXECUTE ON FUNCTION private.team_material_flows_all() FROM PUBLIC, anon, authenticated;

-- La misma información para las vistas, solo para quien consulta Almacén
CREATE FUNCTION private.team_material_flows()
RETURNS TABLE (team_id uuid, collaborator_id uuid, material_id uuid, flow_on date, received numeric, sent numeric, consumed numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT * FROM private.team_material_flows_all() WHERE private.has_permission('warehouse', 'read');
$$;

CREATE FUNCTION private.team_material_balance(p_team uuid, p_material uuid) RETURNS numeric
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce(sum(f.received - f.sent - f.consumed), 0) FROM private.team_material_flows_all() f
   WHERE f.team_id = p_team AND f.material_id = p_material;
$$;

CREATE FUNCTION private.team_project(p_team uuid) RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT t.project_id FROM public.project_teams t WHERE t.id = p_team;
$$;

-- Dónde está cada pieza: el destino de su último movimiento (NULL = en almacén)
CREATE FUNCTION private.piece_location(p_equipment uuid) RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT m.to_team_id FROM public.team_material_movement_pieces p JOIN public.team_material_movements m ON m.id = p.movement_id
   WHERE p.equipment_id = p_equipment ORDER BY m.moved_on DESC, m.created_at DESC LIMIT 1;
$$;

-- Piezas de EPP con su certificado y dónde están (RN-ALM-15), para quien consulta Almacén (Gestor documental incluido)
CREATE FUNCTION private.piece_locations()
RETURNS TABLE (equipment_id uuid, internal_code text, serial_number text, material_id uuid, expires_on date,
               certificate_file_id uuid, team_id uuid, last_moved_on date)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT e.id, e.internal_code, e.serial_number, e.material_id, e.expires_on, e.certificate_file_id, l.to_team_id, l.moved_on
    FROM public.equipment e
    LEFT JOIN LATERAL (SELECT m.to_team_id, m.moved_on FROM public.team_material_movement_pieces p
                         JOIN public.team_material_movements m ON m.id = p.movement_id
                        WHERE p.equipment_id = e.id ORDER BY m.moved_on DESC, m.created_at DESC LIMIT 1) l ON true
   WHERE e.material_id IS NOT NULL AND private.has_permission('warehouse', 'read');
$$;

REVOKE EXECUTE ON FUNCTION private.team_material_flows(), private.team_material_balance(uuid, uuid), private.team_project(uuid),
  private.piece_location(uuid), private.piece_locations() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.team_material_flows(), private.team_material_balance(uuid, uuid), private.team_project(uuid),
  private.piece_location(uuid), private.piece_locations() TO authenticated;

-- 4) Guardas. INVOKER a propósito: current_user es «authenticated» cuando llega por la API. -------------------------------
CREATE FUNCTION private.guard_material_movement() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  v_team uuid := CASE WHEN NEW.kind = 'devolucion' THEN NEW.from_team_id ELSE NEW.to_team_id END;
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  IF NEW.moved_on > current_date THEN
    RAISE EXCEPTION 'Un movimiento no se registra en el futuro' USING ERRCODE = '23514';
  END IF;
  IF NEW.kind = 'sobrante'
     AND (SELECT private.team_project(NEW.from_team_id)) = (SELECT private.team_project(NEW.to_team_id)) THEN
    RAISE EXCEPTION 'El sobrante solo pasa a un equipo de otro proyecto (RN-ALM-10)' USING ERRCODE = '23514';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.project_technicians pt
                  WHERE pt.team_id = v_team AND pt.collaborator_id = NEW.received_by_collaborator_id
                    AND (pt.is_active OR NEW.kind = 'devolucion')) THEN
    RAISE EXCEPTION 'Quien recibe o devuelve debe ser técnico de ese equipo' USING ERRCODE = '23514';
  END IF;
  NEW.recorded_by := (SELECT auth.uid());
  NEW.created_at := clock_timestamp();  -- ordena los movimientos aunque vayan en la misma transacción
  RETURN NEW;
END $$;
CREATE TRIGGER team_material_movements_guard BEFORE INSERT ON public.team_material_movements
  FOR EACH ROW EXECUTE FUNCTION private.guard_material_movement();

CREATE FUNCTION private.guard_material_movement_item() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  mv public.team_material_movements%ROWTYPE;
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  SELECT * INTO mv FROM public.team_material_movements WHERE id = NEW.movement_id;
  IF mv.recorded_by IS DISTINCT FROM (SELECT auth.uid()) OR mv.created_at < now() - interval '24 hours' THEN
    RAISE EXCEPTION 'Los renglones los captura quien registró el movimiento, el mismo día' USING ERRCODE = '42501';
  END IF;
  IF (SELECT m.unit FROM public.materials m WHERE m.id = NEW.material_id) IS NULL THEN
    RAISE EXCEPTION 'Un material sin unidad de control no se entrega (RN-ALM-02)' USING ERRCODE = '23514';
  END IF;
  IF mv.kind IN ('asignacion', 'adicional') THEN
    IF coalesce((SELECT b.value FROM public.business_parameters b WHERE b.code = 'inventory_overdraw_blocked'), 1) = 1
       AND (SELECT private.material_stock(NEW.material_id)) < NEW.quantity THEN
      RAISE EXCEPTION 'No hay existencia suficiente (RN-ALM-03)' USING ERRCODE = '23514';
    END IF;
  ELSIF (SELECT private.team_material_balance(mv.from_team_id, NEW.material_id)) < NEW.quantity THEN
    RAISE EXCEPTION 'El % supera el saldo del equipo (RN-ALM-10, 11)', mv.kind USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER team_material_movement_items_guard BEFORE INSERT ON public.team_material_movement_items
  FOR EACH ROW EXECUTE FUNCTION private.guard_material_movement_item();

CREATE FUNCTION private.guard_material_movement_piece() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  mv public.team_material_movements%ROWTYPE;
  v_material uuid;
  v_at uuid;
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  SELECT * INTO mv FROM public.team_material_movements WHERE id = NEW.movement_id;
  IF mv.recorded_by IS DISTINCT FROM (SELECT auth.uid()) OR mv.created_at < now() - interval '24 hours' THEN
    RAISE EXCEPTION 'Las piezas las captura quien registró el movimiento, el mismo día' USING ERRCODE = '42501';
  END IF;
  SELECT e.material_id INTO v_material FROM public.equipment e WHERE e.id = NEW.equipment_id;
  IF v_material IS NULL OR NOT EXISTS (SELECT 1 FROM public.team_material_movement_items i
                                        WHERE i.movement_id = NEW.movement_id AND i.material_id = v_material) THEN
    RAISE EXCEPTION 'La pieza no corresponde a ningún renglón del movimiento' USING ERRCODE = '23514';
  END IF;
  v_at := (SELECT private.piece_location(NEW.equipment_id));
  IF v_at IS DISTINCT FROM (CASE WHEN mv.kind IN ('asignacion', 'adicional') THEN NULL ELSE mv.from_team_id END) THEN
    RAISE EXCEPTION 'La pieza no está donde dice el movimiento (RN-ALM-15)' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER team_material_movement_pieces_guard BEFORE INSERT ON public.team_material_movement_pieces
  FOR EACH ROW EXECUTE FUNCTION private.guard_material_movement_piece();

-- Al confirmar: las piezas de cada material suman la cantidad de su renglón (D4). DEFINER: cuenta todo el equipo.
CREATE FUNCTION private.check_movement_pieces() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT i.material_id, sum(i.quantity) AS quantity,
           (SELECT count(*) FROM public.team_material_movement_pieces p JOIN public.equipment e ON e.id = p.equipment_id
             WHERE p.movement_id = NEW.movement_id AND e.material_id = i.material_id) AS pieces
      FROM public.team_material_movement_items i
     WHERE i.movement_id = NEW.movement_id
       AND EXISTS (SELECT 1 FROM public.equipment e WHERE e.material_id = i.material_id)
     GROUP BY i.material_id
  LOOP
    IF r.pieces <> r.quantity THEN
      RAISE EXCEPTION 'El renglón dice % y van % piezas de EPP (RN-ALM-15)', r.quantity, r.pieces USING ERRCODE = '23514';
    END IF;
  END LOOP;
  RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER team_material_movement_items_pieces AFTER INSERT ON public.team_material_movement_items
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION private.check_movement_pieces();
CREATE CONSTRAINT TRIGGER team_material_movement_pieces_count AFTER INSERT ON public.team_material_movement_pieces
  DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION private.check_movement_pieces();

-- Consumo excedido (D3, RN-ALM-07): se marca y avisa cuando el saldo del equipo pasa a negativo. DEFINER: avisa el sistema.
CREATE FUNCTION private.notify_material_overuse() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_team uuid;
  v_after numeric;
BEGIN
  IF NEW.voided THEN RETURN NULL; END IF;
  SELECT pt.team_id INTO v_team FROM public.project_technicians pt
   WHERE pt.project_id = NEW.project_id AND pt.collaborator_id = NEW.recorded_by AND pt.team_id IS NOT NULL;
  IF v_team IS NULL THEN RETURN NULL; END IF;
  v_after := private.team_material_balance(v_team, NEW.material_id);
  IF v_after < 0 AND v_after + NEW.quantity >= 0 THEN
    PERFORM private.notify_user(u.user_id, 'sistema', 'Consumo mayor al saldo del equipo',
                                coalesce(m.code, m.name) || ': saldo ' || v_after::text || ' en ' || t.name, NULL)
       FROM public.materials m, public.project_teams t,
            (SELECT ur.user_id FROM public.user_roles ur WHERE ur.role_key = 'almacen'
             UNION SELECT c.user_id FROM public.projects_backoffice p JOIN public.collaborators c ON c.id = p.planner_id
              WHERE p.id = NEW.project_id) u
      WHERE m.id = NEW.material_id AND t.id = v_team;
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER repair_material_consumptions_overuse AFTER INSERT ON public.repair_material_consumptions
  FOR EACH ROW EXECUTE FUNCTION private.notify_material_overuse();

REVOKE EXECUTE ON FUNCTION private.check_movement_pieces(), private.notify_material_overuse() FROM PUBLIC, anon, authenticated;

-- 5) Vistas (D3, D5, D6). Los datos salen de funciones que ya filtran por permiso de Almacén. -----------------------------
CREATE VIEW public.team_material_balance WITH (security_invoker = true) AS
SELECT f.team_id, t.project_id, t.name AS team_name, f.material_id, m.code, m.name AS material_name, m.category, m.unit,
       sum(f.received) AS received, sum(f.sent) AS sent, sum(f.consumed) AS consumed,
       sum(f.received - f.sent - f.consumed) AS balance, sum(f.received - f.sent - f.consumed) < 0 AS exceeded
  FROM private.team_material_flows() f
  JOIN public.project_teams t ON t.id = f.team_id
  JOIN public.materials m ON m.id = f.material_id
 GROUP BY f.team_id, t.project_id, t.name, f.material_id, m.code, m.name, m.category, m.unit;

CREATE VIEW public.technician_material_balance WITH (security_invoker = true) AS
SELECT f.team_id, f.collaborator_id, c.full_name, f.material_id, m.code, m.name AS material_name, m.unit,
       sum(f.received) AS received, sum(f.sent) AS sent, sum(f.consumed) AS consumed,
       sum(f.received - f.sent - f.consumed) AS balance
  FROM private.team_material_flows() f
  JOIN public.collaborators c ON c.id = f.collaborator_id
  JOIN public.materials m ON m.id = f.material_id
 GROUP BY f.team_id, f.collaborator_id, c.full_name, f.material_id, m.code, m.name, m.unit;

CREATE VIEW public.material_weekly_control WITH (security_invoker = true) AS
SELECT f.team_id, f.material_id, date_trunc('week', f.flow_on)::date AS week_start,
       (date_trunc('week', f.flow_on)::date + 6) AS week_end,
       extract(isoyear FROM f.flow_on)::integer AS iso_year, extract(week FROM f.flow_on)::integer AS week_no,
       sum(f.received) AS received, sum(f.sent) AS sent, sum(f.consumed) AS consumed
  FROM private.team_material_flows() f
 GROUP BY 1, 2, 3, 4, 5, 6;

CREATE VIEW public.equipment_piece_location WITH (security_invoker = true) AS
SELECT l.equipment_id, l.internal_code, l.serial_number, l.material_id, l.expires_on, l.certificate_file_id,
       l.team_id, t.project_id, l.last_moved_on, l.team_id IS NULL AS in_warehouse
  FROM private.piece_locations() l
  LEFT JOIN public.project_teams t ON t.id = l.team_id;

CREATE VIEW public.team_pending_returns WITH (security_invoker = true) AS
SELECT b.team_id, b.project_id, 'herramienta'::text AS kind, b.material_id, NULL::uuid AS equipment_id, b.code AS item_code,
       b.material_name AS item_name, b.balance AS quantity
  FROM public.team_material_balance b
 WHERE b.category = 'tool' AND b.balance > 0
UNION ALL
SELECT l.team_id, l.project_id, 'pieza', l.material_id, l.equipment_id, l.internal_code, m.name, 1
  FROM public.equipment_piece_location l JOIN public.materials m ON m.id = l.material_id
 WHERE l.team_id IS NOT NULL;

-- 6) RLS, privilegios y auditoría (D1) ------------------------------------------------------------------------------------
ALTER TABLE public.team_material_movements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.team_material_movement_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.team_material_movement_pieces ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['team_material_movements', 'team_material_movement_items', 'team_material_movement_pieces'] LOOP
    EXECUTE format('CREATE POLICY %I ON public.%I FOR SELECT TO authenticated
                      USING ((SELECT private.has_permission(''warehouse'', ''read'')))', t || '_select', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR INSERT TO authenticated
                      WITH CHECK ((SELECT private.has_permission(''warehouse'', ''write'')))', t || '_insert', t);
    EXECUTE format('CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.%I
                      FOR EACH ROW EXECUTE FUNCTION private.audit_row_change()', t);
  END LOOP;
END $$;

REVOKE ALL ON public.team_material_movements, public.team_material_movement_items, public.team_material_movement_pieces,
  public.team_material_balance, public.technician_material_balance, public.material_weekly_control,
  public.equipment_piece_location, public.team_pending_returns FROM anon;
REVOKE UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.team_material_movements, public.team_material_movement_items,
  public.team_material_movement_pieces FROM authenticated;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP VIEW public.team_pending_returns, public.equipment_piece_location, public.material_weekly_control,
--     public.technician_material_balance, public.team_material_balance;
--   DROP TRIGGER repair_material_consumptions_overuse ON public.repair_material_consumptions;
--   DROP TABLE public.team_material_movement_pieces, public.team_material_movement_items, public.team_material_movements;
--   DELETE FROM public.business_parameters WHERE code = 'inventory_overdraw_blocked';
--   DROP FUNCTION private.notify_material_overuse(), private.check_movement_pieces(), private.guard_material_movement_piece(),
--     private.guard_material_movement_item(), private.guard_material_movement(), private.piece_locations(),
--     private.piece_location(uuid), private.team_project(uuid), private.team_material_balance(uuid, uuid),
--     private.team_material_flows(), private.team_material_flows_all();
--   -- y volver a crear private.material_stock(uuid) como en alm_01 (entradas ± ajustes)
-- COMMIT;
