-- =====================================================================================
-- 40 · BACKFILL — Núcleo de reparaciones (Normalización.xlsx: 1FN 1–11, 2FN 1–5, 3FN 1–7, Catálogos A–D)
-- Llena las tablas y columnas nuevas desde las columnas actuales. NO borra columnas (Fase C).
-- Cambios en sitio (todos reversibles desde legacy_archive con 99_revertir_todo.sql):
--   · damage_type_id: UNON → UNIÓN y repair_type → tipo por alias (solo donde damage_type_id es NULL)
--   · telas: 14 usos 'solo consumible' se re-apuntan a la tela; 604 duplicados pasan a material_usage_merge_log
--     (86 pares con medida distinta o incompleta se quedan: los decide Ingeniería)
-- Requiere 10, 20, 21, 30 y 35. Una transacción.
-- =====================================================================================
\set ON_ERROR_STOP 1
BEGIN;
SET LOCAL search_path = public;

-- Sin auditoría fila a fila durante la migración (≈150 mil filas); la bitácora queda en legacy_archive.backfill_log
SELECT FROM legacy_archive.set_audit(ARRAY['repair_damages','repair_damage_types','repair_process_runs','repair_material_usage','repair_photos',
    'materials','repair_damage_sections','repair_damage_signoffs','repair_process_run_materials','repair_process_run_material_lots',
    'repair_process_run_measurements','repair_process_run_sides','repair_material_usage_lots','repair_damage_photos',
    'repair_blade_photos','wind_turbine_blades','wind_turbine_blade_legacy_refs','material_usage_merge_log','material_brands'], false);

-- ───────────────────────────── 1. Tipo de daño (Catálogos A2 y B)
WITH u AS (SELECT id FROM repair_damage_types WHERE name = 'GRIETAS EN LA UNON ADHESIVA DE BS'),
     v AS (SELECT id FROM repair_damage_types WHERE name = 'GRIETAS EN LA UNIÓN ADHESIVA DE BS'),
     x AS (UPDATE repair_damages d SET damage_type_id = v.id FROM u, v WHERE d.damage_type_id = u.id RETURNING 1)
SELECT FROM legacy_archive.log_step('rep.unon_a_union', (SELECT count(*) FROM x));
UPDATE repair_damage_types SET is_active = false WHERE name = 'GRIETAS EN LA UNON ADHESIVA DE BS';

WITH x AS (
  UPDATE repair_damages d SET damage_type_id = a.damage_type_id
  FROM repair_damage_type_aliases a
  WHERE d.damage_type_id IS NULL AND NOT legacy_archive.is_nullish(d.repair_type)
    AND legacy_archive.norm_key(d.repair_type) = legacy_archive.norm_key(a.alias)
  RETURNING 1)
SELECT FROM legacy_archive.log_step('rep.repair_type_a_tipo', (SELECT count(*) FROM x),
  'repair_type sin alias (revisión manual) se conserva en la columna original');

-- ───────────────────────────── 2. repair_damages: columnas atómicas (1FN 1, Catálogos F)
UPDATE repair_damages d SET
  legacy_system     = split_part(d.legacy_source, ':', 1),
  legacy_table      = CASE WHEN d.legacy_source ~ '^[^:]+:[^:]+:' THEN split_part(d.legacy_source, ':', 2) END,
  legacy_id         = CASE WHEN d.legacy_source ~ '^[^:]+:[^:]+:' THEN split_part(d.legacy_source, ':', 3) ELSE split_part(d.legacy_source, ':', 2) END,
  edge_side         = (SELECT m.canonical FROM legacy_archive.value_map m WHERE m.domain = 'edge_side' AND m.raw_key = legacy_archive.norm_key(d.edge)),
  shell_side        = (SELECT m.canonical FROM legacy_archive.value_map m WHERE m.domain = 'shell_side' AND m.raw_key = legacy_archive.norm_key(d.surface)),
  length_mm         = CASE WHEN d.dimensions !~ '^\s*[0-9]+([.,][0-9]+)?\s*$' THEN (legacy_archive.dims_mm(d.dimensions)).a_mm END,
  width_mm          = CASE WHEN d.dimensions !~ '^\s*[0-9]+([.,][0-9]+)?\s*$' THEN (legacy_archive.dims_mm(d.dimensions)).b_mm END,
  depth_mm          = legacy_archive.len_mm(d.depth),
  damage_age_months = CASE WHEN legacy_archive.parse_num(d.damage_age) = trunc(legacy_archive.parse_num(d.damage_age))
                           AND legacy_archive.parse_num(d.damage_age) >= 0 THEN legacy_archive.parse_num(d.damage_age)::int END,
  legacy_component  = CASE WHEN NOT legacy_archive.is_nullish(d.legacy_data->>'componente') THEN btrim(d.legacy_data->>'componente') END;
SELECT FROM legacy_archive.log_step('rep.damages_columnas', (SELECT count(*) FROM repair_damages));

-- 5 secciones × (estado, comentario) → una fila por sección (1FN 2)
INSERT INTO repair_damage_sections (damage_id, section_code, status, comment)
SELECT d.id, s.k, (s.v)::smallint,
       nullif(btrim(d.section_comments->>s.k), '')
FROM repair_damages d, jsonb_each_text(d.section_status) s(k, v)
WHERE s.v ~ '^\d+$';
SELECT FROM legacy_archive.log_step('rep.damage_sections', (SELECT count(*) FROM repair_damage_sections));
ALTER TABLE repair_damage_sections ADD CONSTRAINT repair_damage_sections_status_check CHECK (status BETWEEN 0 AND 3);

-- firmas por rol → una fila por firma, legacy_signer_id sin FK (1FN 3, aprobado)
INSERT INTO repair_damage_signoffs (damage_id, signer_role, legacy_signer_id)
SELECT d.id, r.role, btrim(d.legacy_data->>r.k)
FROM repair_damages d
CROSS JOIN (VALUES ('firma_calidad', 'calidad'), ('firma_cliente', 'cliente'), ('firma_tecnico', 'tecnico')) r(k, role)
WHERE NOT legacy_archive.is_nullish(d.legacy_data->>r.k);
SELECT FROM legacy_archive.log_step('rep.damage_signoffs', (SELECT count(*) FROM repair_damage_signoffs));

-- ───────────────────────────── 3. Pala física (3FN 1–3)
-- Pala = (turbina, posición) cuando el daño tiene turbina; si no, cada id de pala Salvacon es una pala
-- con parque y nombre heredado (contexto condicional). Atributos = valor más frecuente entre sus daños.
CREATE TEMP TABLE tmp_dmg ON COMMIT DROP AS
SELECT d.id AS damage_id, d.legacy_data->>'pala_salvacon' AS pala_ref,
       CASE WHEN d.turbine_id IS NOT NULL THEN 't:' || d.turbine_id || ':' || coalesce(d.blade_position::text, '?')
            ELSE 'p:' || (d.legacy_data->>'pala_salvacon') END AS blade_key,
       d.turbine_id, d.wind_farm_id, d.legacy_turbine_name, d.blade_position, d.created_at,
       nullif(btrim(d.blade_serial), '') AS serial,
       CASE WHEN NOT legacy_archive.is_nullish(d.legacy_data->>'fabricante_pala') THEN btrim(d.legacy_data->>'fabricante_pala') END AS manufacturer,
       CASE WHEN NOT legacy_archive.is_nullish(d.legacy_data->>'modelo_pala') THEN btrim(d.legacy_data->>'modelo_pala') END AS model,
       -- longitud de pala en m: gana la fuente con unidad explícita (legacy_data.longitud); número suelto en dimensions = m
       coalesce(
         CASE WHEN (d.legacy_data->>'longitud') ~* '[0-9]\s*(m|mts?|metros?)\M' THEN legacy_archive.parse_num(d.legacy_data->>'longitud')
              WHEN legacy_archive.parse_num(d.legacy_data->>'longitud') > 1000 THEN legacy_archive.parse_num(d.legacy_data->>'longitud') / 1000
              WHEN legacy_archive.parse_num(d.legacy_data->>'longitud') BETWEEN 5 AND 200 THEN legacy_archive.parse_num(d.legacy_data->>'longitud') END,
         CASE WHEN d.dimensions ~ '^\s*[0-9]+([.,][0-9]+)?\s*$' THEN legacy_archive.parse_num(d.dimensions) END) AS length_m
FROM repair_damages d;

CREATE TEMP TABLE tmp_blade ON COMMIT DROP AS
SELECT gen_random_uuid() AS id, k.blade_key,
       (array_agg(t.turbine_id))[1] AS turbine_id,
       CASE WHEN (array_agg(t.turbine_id))[1] IS NULL THEN (array_agg(t.wind_farm_id))[1] END AS wind_farm_id,
       CASE WHEN (array_agg(t.turbine_id))[1] IS NULL THEN (array_agg(t.legacy_turbine_name))[1] END AS legacy_turbine_name,
       (array_agg(t.blade_position))[1] AS position,
       (SELECT x.serial FROM tmp_dmg x WHERE x.blade_key = k.blade_key AND x.serial IS NOT NULL
         GROUP BY x.serial ORDER BY count(*) DESC, max(x.created_at) DESC LIMIT 1) AS serial_number,
       (SELECT x.manufacturer FROM tmp_dmg x WHERE x.blade_key = k.blade_key AND x.manufacturer IS NOT NULL
         GROUP BY x.manufacturer ORDER BY count(*) DESC, max(x.created_at) DESC LIMIT 1) AS manufacturer,
       (SELECT x.model FROM tmp_dmg x WHERE x.blade_key = k.blade_key AND x.model IS NOT NULL
         GROUP BY x.model ORDER BY count(*) DESC, max(x.created_at) DESC LIMIT 1) AS model,
       (SELECT x.length_m FROM tmp_dmg x WHERE x.blade_key = k.blade_key AND x.length_m IS NOT NULL
         GROUP BY x.length_m ORDER BY count(*) DESC, max(x.created_at) DESC LIMIT 1) AS length_m
FROM (SELECT DISTINCT blade_key FROM tmp_dmg) k
JOIN tmp_dmg t USING (blade_key)
GROUP BY k.blade_key;

INSERT INTO wind_turbine_blades (id, turbine_id, wind_farm_id, legacy_turbine_name, position, serial_number, manufacturer, model, length_m)
SELECT id, turbine_id, wind_farm_id, legacy_turbine_name, position, serial_number, manufacturer, model, length_m FROM tmp_blade;
SELECT FROM legacy_archive.log_step('rep.wind_turbine_blades', (SELECT count(*) FROM wind_turbine_blades));

INSERT INTO wind_turbine_blade_legacy_refs (legacy_blade_ref, blade_id)
SELECT DISTINCT t.pala_ref, b.id FROM tmp_dmg t JOIN tmp_blade b USING (blade_key) WHERE t.pala_ref IS NOT NULL;
SELECT FROM legacy_archive.log_step('rep.blade_legacy_refs', (SELECT count(*) FROM wind_turbine_blade_legacy_refs));

UPDATE repair_damages d SET blade_id = b.id FROM tmp_dmg t JOIN tmp_blade b USING (blade_key) WHERE t.damage_id = d.id;
ALTER TABLE repair_damages ALTER COLUMN blade_id SET NOT NULL;      -- 3FN: los 1,208 daños se ligan a una pala

ALTER TABLE wind_turbine_blades
  ADD CONSTRAINT wind_turbine_blades_context_check CHECK (turbine_id IS NOT NULL OR wind_farm_id IS NOT NULL OR legacy_turbine_name IS NOT NULL),
  ADD CONSTRAINT wind_turbine_blades_turbine_xor_farm_check CHECK (NOT (turbine_id IS NOT NULL AND wind_farm_id IS NOT NULL));
CREATE UNIQUE INDEX IF NOT EXISTS wind_turbine_blades_current_position_key
  ON wind_turbine_blades (turbine_id, position) WHERE removed_on IS NULL;
SELECT FROM legacy_archive.log_step('rep.blades_sin_contexto',
  (SELECT count(*) FROM wind_turbine_blades WHERE turbine_id IS NULL AND wind_farm_id IS NULL AND legacy_turbine_name IS NULL),
  'palas sin turbina, parque ni nombre (debe ser 0)');

-- ───────────────────────────── 4. Corridas de proceso (1FN 4–8, 2FN 1–4)
UPDATE repair_process_runs r SET
  legacy_system = split_part(r.legacy_source, ':', 1),
  legacy_table  = CASE WHEN r.legacy_source ~ '^[^:]+:[^:]+:' THEN split_part(r.legacy_source, ':', 2) END,
  legacy_id     = CASE WHEN r.legacy_source ~ '^[^:]+:[^:]+:' THEN split_part(r.legacy_source, ':', 3) ELSE split_part(r.legacy_source, ':', 2) END,
  cure_time_min = legacy_archive.cure_minutes(r.cure_time);

-- posición (proceso 1): texto original + zona + radio; lados a repair_process_run_sides
CREATE TEMP TABLE tmp_pos ON COMMIT DROP AS
SELECT r.id AS run_id, r.params->>'posicion' AS raw,
       translate(upper(r.params->>'posicion'), 'ÁÉÍÓÚ', 'AEIOU') AS u
FROM repair_process_runs r WHERE NOT legacy_archive.is_nullish(r.params->>'posicion');
UPDATE repair_process_runs r SET
  position_raw_text = p.raw,
  position_zone = CASE
    WHEN (p.u ~ '\m(TIP|PUNTA)\M')::int + (p.u ~ '\m(ROOT|RAIZ)\M')::int + (p.u ~ '\m(MID|MEDIO|CENTRO)\M')::int <> 1 THEN NULL
    WHEN p.u ~ '\m(TIP|PUNTA)\M' THEN 'tip' WHEN p.u ~ '\m(ROOT|RAIZ)\M' THEN 'root' ELSE 'mid' END,
  position_radius_mm = coalesce(
    legacy_archive.parse_num(substring(p.u FROM '(?:\mR\s*[.=]|RADIO)\s*([0-9][0-9.,]*)')),
    legacy_archive.parse_num(substring(p.u FROM '([0-9][0-9.,]*)\s*MM')))
FROM tmp_pos p WHERE p.run_id = r.id;
INSERT INTO repair_process_run_sides (run_id, side)
SELECT p.run_id, s.side FROM tmp_pos p
JOIN LATERAL (VALUES
  ('LE', p.u ~ '(\mLE\M|\mBA\M|BORDE DE ATAQUE)'),
  ('TE', p.u ~ '(\mTE\M|\mBS\M|BORDE DE SALIDA)'),
  ('LW', p.u ~ '(\mLW\M|SUCCION|\mC\.?\s?S\M|\mCNS\M)'),
  ('WW', p.u ~ '(\mWW\M|PRESION|\mC\.?\s?P\M|\mP\.\s?S\M)')) s(side, hit) ON s.hit;
SELECT FROM legacy_archive.log_step('rep.run_sides', (SELECT count(*) FROM repair_process_run_sides),
  'posiciones sin lado reconocible (ARRIBA, UP TOWER…) conservan el texto en position_raw_text');

-- mediciones: params + extraction_* (varios valores en una celda → seq)
CREATE TEMP TABLE tmp_meas_src ON COMMIT DROP AS
SELECT r.id AS run_id, m.code, m.v
FROM repair_process_runs r
CROSS JOIN LATERAL (VALUES
  ('cw_max', r.params->>'cw_max'), ('sw_max', r.params->>'sw_max'), ('espesor_nucleo', r.params->>'espesor_nucleo'),
  ('nucleo_cw', r.params->>'nucleo_cw'), ('nucleo_sw', r.params->>'nucleo_sw'), ('numero_capas', r.params->>'numero_capas'),
  ('descripcion_capas', r.params->>'descripcion_capas'), ('temp_inicio_curado', r.params->>'inicio_temperatura_curado'),
  ('temp_media_curado', r.params->>'temperatura_media_curado'), ('temp_fin_curado', r.params->>'temperatura_fin_curado'),
  ('temp_curado', r.params->>'temperatura_curado'), ('vacio', r.params->>'vacio'), ('profundidad', r.params->>'profundidad')
) m(code, v)
WHERE NOT legacy_archive.is_nullish(m.v);

INSERT INTO repair_process_run_measurements (run_id, parameter_code, seq, value_num, value_text)
SELECT s.run_id, s.code, 1,
       CASE WHEN p.value_type = 'text' THEN NULL
            WHEN p.unit = 'mm' THEN legacy_archive.len_mm(s.v)
            ELSE legacy_archive.parse_num(s.v) END,
       CASE WHEN p.value_type = 'text'
              OR legacy_archive.parse_num(s.v) IS NULL
              OR s.v !~* '^\s*-?\s*[0-9.,]+\s*(mm|mil[ií]metros?|cm|°\s*c|°|c|grados|capas?|inhg|bar|mts?)?\.?\s*$'
            THEN btrim(s.v) END
FROM tmp_meas_src s JOIN repair_parameters p ON p.parameter_code = s.code;

INSERT INTO repair_process_run_measurements (run_id, parameter_code, seq, value_num, value_text)
SELECT r.id, c.code, n.ord::smallint,
       legacy_archive.parse_num(nn.num) * legacy_archive.unit_factor_mm(substring(c.v FROM '[0-9]\s*([A-Za-z]+)'), 1),
       CASE WHEN c.v !~* '^[\s0-9.,ymMY/-]*(mm|mil[ií]metros?|cm)?[\s.]*$' THEN btrim(c.v) END
FROM repair_process_runs r
CROSS JOIN LATERAL (VALUES ('extraccion_max_cw', r.extraction_max_cw), ('extraccion_min_sw', r.extraction_min_sw)) c(code, v)
CROSS JOIN LATERAL regexp_matches(c.v, '[0-9]+(?:[.,][0-9]+)?', 'g') WITH ORDINALITY n(arr, ord)
CROSS JOIN LATERAL (SELECT n.arr[1] AS num) nn
WHERE NOT legacy_archive.is_nullish(c.v);
-- (texto de extracción sin ningún número: se guarda como value_text)
INSERT INTO repair_process_run_measurements (run_id, parameter_code, seq, value_num, value_text)
SELECT r.id, c.code, 1, NULL, btrim(c.v)
FROM repair_process_runs r
CROSS JOIN LATERAL (VALUES ('extraccion_max_cw', r.extraction_max_cw), ('extraccion_min_sw', r.extraction_min_sw)) c(code, v)
WHERE NOT legacy_archive.is_nullish(c.v) AND c.v !~ '[0-9]';
SELECT FROM legacy_archive.log_step('rep.run_measurements', (SELECT count(*) FROM repair_process_run_measurements));

-- materiales del proceso (1FN 5) + lotes (1FN 6); caducidad '0000-00-00' = sin dato
CREATE TEMP TABLE tmp_rm ON COMMIT DROP AS
SELECT r.id AS run_id, r.process_id, m.role,
       CASE WHEN NOT legacy_archive.is_nullish(m.product) THEN btrim(m.product) END AS product_name,
       CASE WHEN NOT legacy_archive.is_nullish(m.supplier) THEN btrim(m.supplier) END AS supplier,
       legacy_archive.parse_date(m.expiry) AS expiry_date, m.lot
FROM repair_process_runs r
CROSS JOIN LATERAL (VALUES
  ('resina',      coalesce(r.params->>'tipo_resina', r.params->>'resina_utilizada'), NULL, r.params->>'numero_lote_resina', r.params->>'caducidad_resina'),
  ('endurecedor', r.params->>'tipo_endurecedor', NULL, r.params->>'numero_lote_endurecedor', r.params->>'caducidad_endurecedor'),
  ('nucleo',      r.params->>'tipo_nucleo', NULL, r.params->>'numero_lote_nucleo', NULL),
  ('fibra',       NULL, r.params->>'proveedor_fibra', r.params->>'numero_lote_fibras', NULL),
  ('laminado',    r.params->>'laminado_utilizado', NULL, NULL, NULL),
  ('adhesivo',    r.params->>'adhesivo_utilizado', NULL, r.params->>'numero_lote_adhesivo', r.params->>'caducidad_adhesivo'),
  ('relleno',     CASE WHEN r.process_id = 10 THEN r.params->>'sistema_pintura' END, NULL,
                  CASE WHEN r.process_id = 10 THEN r.params->>'numero_lote' END, CASE WHEN r.process_id = 10 THEN r.params->>'fecha_caducidad' END),
  ('sellador',    CASE WHEN r.process_id = 11 THEN r.params->>'sellador_borde' END, NULL,
                  CASE WHEN r.process_id = 11 THEN r.params->>'numero_lote' END, CASE WHEN r.process_id = 11 THEN r.params->>'fecha_caducidad' END),
  ('pintura',     CASE WHEN r.process_id = 12 THEN r.params->>'tipo_pintado' END, NULL,
                  CASE WHEN r.process_id = 12 THEN r.params->>'numero_lote' END, CASE WHEN r.process_id = 12 THEN r.params->>'fecha_caducidad' END)
) m(role, product, supplier, lot, expiry)
WHERE NOT (legacy_archive.is_nullish(m.product) AND legacy_archive.is_nullish(m.supplier)
           AND legacy_archive.is_nullish(m.lot) AND legacy_archive.parse_date(m.expiry) IS NULL);

INSERT INTO repair_process_run_materials (run_id, material_role, product_name, supplier, expiry_date)
SELECT run_id, role, product_name, supplier, expiry_date FROM tmp_rm;
INSERT INTO repair_process_run_material_lots (run_id, material_role, lot_seq, component, lot_number)
SELECT t.run_id, t.role, l.lot_seq, l.component, l.lot FROM tmp_rm t CROSS JOIN LATERAL legacy_archive.split_lots(t.lot) l;
SELECT FROM legacy_archive.log_step('rep.run_materials', (SELECT count(*) FROM repair_process_run_materials));
SELECT FROM legacy_archive.log_step('rep.run_material_lots', (SELECT count(*) FROM repair_process_run_material_lots));

-- cantidad usada (quantity_used) → cantidad por material: con nombre del material o, si la corrida tiene uno solo, a ese
WITH parts AS (
  SELECT r.id AS run_id, x.arr[1] AS num, x.arr[2] AS unit, upper(x.arr[3]) AS word
  FROM repair_process_runs r
  CROSS JOIN LATERAL regexp_matches(r.quantity_used, '([0-9]+(?:[.,][0-9]+)?)\s*([A-Za-z]+)?\.?\s*([A-Za-zÁÉÍÓÚáéíóú]+)?', 'g') x(arr)
  WHERE NOT legacy_archive.is_nullish(r.quantity_used)),
named AS (
  SELECT run_id, num, unit, CASE WHEN word ~ 'RESINA' THEN 'resina' WHEN word ~ 'CATALIZ|ENDUREC' THEN 'endurecedor'
    WHEN word ~ 'PINTURA' THEN 'pintura' WHEN word ~ 'ADHESIV' THEN 'adhesivo' WHEN word ~ 'RELLENO|MASILLA' THEN 'relleno'
    WHEN word ~ 'SELLADOR' THEN 'sellador' END AS role
  FROM parts),
u1 AS (
  UPDATE repair_process_run_materials m SET quantity = legacy_archive.parse_num(n.num), quantity_unit = legacy_archive.norm_qty_unit(n.unit)
  FROM named n WHERE n.role IS NOT NULL AND m.run_id = n.run_id AND m.material_role = n.role RETURNING 1),
single AS (
  SELECT p.run_id, min(p.num) AS num, min(p.unit) AS unit FROM parts p GROUP BY p.run_id
  HAVING count(*) = 1 AND (SELECT count(*) FROM repair_process_run_materials m WHERE m.run_id = p.run_id) = 1),
u2 AS (
  UPDATE repair_process_run_materials m SET quantity = legacy_archive.parse_num(s.num), quantity_unit = legacy_archive.norm_qty_unit(s.unit)
  FROM single s WHERE m.run_id = s.run_id AND m.quantity IS NULL RETURNING 1)
SELECT FROM legacy_archive.log_step('rep.run_material_quantity', (SELECT count(*) FROM u1) + (SELECT count(*) FROM u2),
  'quantity_used sin material identificable se conserva en la columna original');

ALTER TABLE repair_process_runs ADD CONSTRAINT repair_process_runs_damage_process_key UNIQUE (damage_id, process_id);

-- ───────────────────────────── 5. Usos de material (1FN 9–10, 2FN 5, 3FN 4, Catálogos D)
UPDATE repair_material_usage u SET
  piece_length_mm = (legacy_archive.dims_mm(coalesce(u.quantity, '') || ' ' || coalesce(u.unit, ''))).a_mm,
  piece_width_mm  = (legacy_archive.dims_mm(coalesce(u.quantity, '') || ' ' || coalesce(u.unit, ''))).b_mm;
UPDATE repair_material_usage u SET
  quantity_norm = CASE WHEN u.piece_length_mm IS NULL THEN legacy_archive.parse_num(u.quantity)
                  WHEN u.unit ~ '^\s*0*[0-9]{1,2}\s*$' THEN u.unit::numeric END,               -- nº de piezas en 'unit'
  quantity_unit = CASE WHEN u.piece_length_mm IS NULL AND legacy_archive.parse_num(u.quantity) IS NOT NULL
                         THEN coalesce(legacy_archive.norm_qty_unit(substring(u.quantity FROM '[0-9]\s*([A-Za-z].*)$')),
                                       legacy_archive.norm_qty_unit(u.unit))
                       WHEN u.unit ~ '^\s*0*[0-9]{1,2}\s*$' THEN 'pza' END;
SELECT FROM legacy_archive.log_step('rep.usage_cantidad', (SELECT count(*) FROM repair_material_usage WHERE quantity_norm IS NOT NULL));
SELECT FROM legacy_archive.log_step('rep.usage_medidas', (SELECT count(*) FROM repair_material_usage WHERE piece_length_mm IS NOT NULL));

-- lotes: una fila por lote; serie y caducidad heredada replicada en cada lote (regla de campo de Ingeniería)
INSERT INTO repair_material_usage_lots (usage_id, lot_seq, component, lot_number, serial_number, expiry_date)
SELECT u.id, g.seq, coalesce(l.component, s.component), l.lot, s.lot, u.expiry_date
FROM repair_material_usage u
CROSS JOIN LATERAL (SELECT greatest((SELECT count(*) FROM legacy_archive.split_lots(u.lot_number)),
                                    (SELECT count(*) FROM legacy_archive.split_lots(u.serial_number)))::int AS n) c
CROSS JOIN LATERAL generate_series(1, c.n) g(seq)
LEFT JOIN LATERAL (SELECT * FROM legacy_archive.split_lots(u.lot_number) x WHERE x.lot_seq = g.seq) l ON true
LEFT JOIN LATERAL (SELECT * FROM legacy_archive.split_lots(u.serial_number) x WHERE x.lot_seq = g.seq) s ON true;
-- uso sin lote ni serie pero con caducidad: un lote sin número para no perder la fecha
INSERT INTO repair_material_usage_lots (usage_id, lot_seq, expiry_date)
SELECT u.id, 1, u.expiry_date FROM repair_material_usage u
WHERE u.expiry_date IS NOT NULL AND NOT EXISTS (SELECT 1 FROM repair_material_usage_lots l WHERE l.usage_id = u.id);
SELECT FROM legacy_archive.log_step('rep.usage_lots', (SELECT count(*) FROM repair_material_usage_lots));

-- telas duplicadas (Catálogos D): sobrevive la fila 'fabric'
CREATE TEMP TABLE tmp_fab ON COMMIT DROP AS
SELECT mc.id AS consumable_id, mf.id AS fabric_id
FROM (VALUES ('BIAX', 'Biaxial'), ('TRIAX', 'Triaxial'), ('HARDBACK', 'Hardback'), ('UNIDIRECCIONAL', 'Unidireccional')) p(c, f)
JOIN materials mc ON mc.category = 'consumable' AND mc.name = p.c
JOIN materials mf ON mf.category = 'fabric' AND mf.name = p.f;
DO $$ BEGIN IF (SELECT count(*) FROM tmp_fab) <> 4 THEN RAISE EXCEPTION 'telas: no se encontraron los 4 pares consumable/fabric'; END IF; END $$;

-- 86 pares que decide Ingeniería (Revision_Inge_Danos_y_Telas.xlsx): 68 diferencia real + 18 dato incompleto
CREATE TEMP TABLE tmp_fab_pending (consumable_usage_id uuid PRIMARY KEY) ON COMMIT DROP;
INSERT INTO tmp_fab_pending VALUES
  ('b16742eb-7899-1190-d424-87bf45f2c63c'),
  ('87a1bef3-2ad0-8de1-83b8-934ac9e74f72'),
  ('fc13c9e1-b52e-1a2f-191b-78d6220502df'),
  ('a0c333c9-741b-9c41-955b-d73364c9d0a7'),
  ('9420f5d8-de86-51a7-a497-34db1f41dc16'),
  ('152a57cc-a00f-150c-84da-e1ce67dbce48'),
  ('3b5dc138-345d-7c13-9017-4a30ab9c0951'),
  ('4f55a2b6-d4df-be54-9b28-6b524b193792'),
  ('546a2aed-c8f6-7950-74cb-ed54885c819a'),
  ('bdc79feb-9e6f-5e2f-eeb3-c1f410e1f161'),
  ('aafda8a6-29d3-62ea-bbe4-7baa0cf50c33'),
  ('595a89cd-fddd-0f22-fc17-0d4f7d17d0e1'),
  ('fc2223d6-c3a1-46cd-9169-55debed91a51'),
  ('ce15185c-8635-038f-b6e7-fcd535752d9c'),
  ('e84b738f-0fe9-d74f-be8b-fde4aa2ff1b7'),
  ('d89b8781-a882-6782-ef36-c06b23e83a0a'),
  ('29880d25-d87a-0913-f0dc-7c02f867ab6d'),
  ('b5825686-9309-206c-676f-e482981f7b2c'),
  ('b0130404-23e5-efd4-fbdf-a8512eb7bdf8'),
  ('fbb91d47-8614-a75a-169b-0b3994452cd9'),
  ('ba0b6fcf-9868-ce26-34de-878d86b78573'),
  ('555d10b3-bf2e-a247-0d28-b4d1c52083aa'),
  ('a141e6fb-6170-4e55-fbc5-9e21e6171114'),
  ('4634a344-0c3a-bf37-b2b2-0f2760900064'),
  ('3d947410-d650-060c-6a72-20db179b0e5c'),
  ('e99094e0-c4f2-1d5f-7d0a-7c6c2d812d3a'),
  ('a7d1d624-0c07-625c-dccc-e2d7932d2348'),
  ('e388bf97-dd5c-3409-c247-0c54dbee1195'),
  ('ae53cd04-50bc-b77c-70f0-a3c22212b138'),
  ('da0e2ed1-9beb-74c3-08f4-66e5d2a32fcc'),
  ('f050fd1e-97d8-decc-76fc-f27d583d3d11'),
  ('51a89679-fc7a-cdf2-d4d6-20d26880282e'),
  ('d0ea7cb4-ea67-d213-d5b3-43244b3a1c12'),
  ('a4763793-d2a5-b39c-e491-88936aa80fe4'),
  ('66b09235-f9a9-e490-d0fb-79fbb1ef9870'),
  ('6ecde671-1f21-d5c8-892a-e7437270ec88'),
  ('695c3df7-cdf4-12bc-da59-f8a9772b0edb'),
  ('613fb093-9f18-dc85-1d3e-009ae37677c6'),
  ('904716bb-eea7-a9bb-6a20-109d8abade88'),
  ('8a318c1b-7710-edfd-07ed-e69c43130715'),
  ('bd951746-6abf-6498-c333-fffcb74efb32'),
  ('0507a79f-1972-b6a8-cfce-a16fb73ec4e6'),
  ('b353752a-4d4b-4f02-bfb5-c26c4ee6fd10'),
  ('92b32b3f-d51f-f113-aca3-828351b33a82'),
  ('9bd4f489-5db7-cb3d-e544-4e590dcf2055'),
  ('16903d0d-9060-2601-8967-8e3233e9647e'),
  ('13df3d9e-4b57-7424-9bd9-38c89703cc43'),
  ('48112bfe-ae79-a21b-601e-c6734e29b363'),
  ('dcd54c57-29ae-7cdd-f94a-5015ab6713be'),
  ('3ed6de82-7efe-d61b-8465-af9c0ec011df'),
  ('8896a6ca-26e1-db45-c279-2794c1d686b7'),
  ('cb0f2047-eaf9-9c61-78ce-9c0e43aacf3e'),
  ('26b0f8e9-8cba-d2b3-f131-7c91614c6c7e'),
  ('098acb13-3d4c-6aac-4b7c-f7a44cdd1c5c'),
  ('2d8bbc17-d72c-8e2d-f2c4-5452d97c03fa'),
  ('4dd36704-b92e-02f2-61d1-c2b730943df3'),
  ('459d81d7-3511-ecd1-2e08-bdb03f29faca'),
  ('2324fdfe-f210-e0c9-4acb-f2c13385ed8b'),
  ('7db6c99e-3c22-294d-3ce4-03a5dcb76683'),
  ('45a18cf8-6a25-474f-0728-731e6e71bc01'),
  ('0943fb8f-581a-40c6-2a63-1c95aebc56cc'),
  ('803ca44b-cf47-f1e0-7c05-ef861c5c99d2'),
  ('173fbcc2-6d01-34a1-eca3-b1c96d87392e'),
  ('8ef3d2df-ab9c-b6a6-c0b1-81553acc0cb9'),
  ('ef73bd0a-7b0b-2954-d7a5-cec6ed3022f9'),
  ('8c9c6080-074a-95c2-2ee3-bf0682cf320a'),
  ('d6189517-9b31-8c52-ac8a-852da86549d1'),
  ('92bdd79e-b0da-7b6b-cfce-d2933ec0c4af'),
  ('19ec7248-7d21-3968-c238-44b355357a76'),
  ('8105130c-a514-be58-414d-68de4659da00'),
  ('2e25656f-2eb6-b166-a64f-4cfa476f25d1'),
  ('5945cbf2-048f-0684-0b88-ecd49ecab5ef'),
  ('13c7b6e2-2b93-57dd-9b11-34986605608d'),
  ('4467470d-87f0-8acf-080c-46621ae51c11'),
  ('c8ff9aab-dfbf-ee12-2061-b57ace1de402'),
  ('44b503fa-d73a-81b8-d5cb-6800152489e3'),
  ('08172b70-8755-0655-5a82-d05c7bdb2b92'),
  ('548b0555-5938-60e7-11db-a8acc96df6a7'),
  ('d08cca64-2fac-51c6-afe5-e321b61fbe99'),
  ('6980a49d-0581-da36-3e8c-2bda4f77d7f8'),
  ('723168dc-0d0c-04d5-74a1-c8e9c796448c'),
  ('7868f418-b5d6-c6dd-f6ed-b72ec14e7aea'),
  ('20ed07b4-9971-ff8d-b2af-17c10f6ea015'),
  ('eced137a-193d-0372-2cc8-73a60cbbeb09'),
  ('31b6a4bf-02a5-ff2d-34e2-2e3fc187d01a'),
  ('975fb3e9-20b1-d4de-fada-fe3c1b891c1c');

WITH dup AS (
  SELECT uc.id AS c_usage, uf.id AS f_usage
  FROM tmp_fab p
  JOIN repair_material_usage uc ON uc.material_id = p.consumable_id
  JOIN repair_material_usage uf ON uf.material_id = p.fabric_id AND uf.damage_id = uc.damage_id
  WHERE NOT EXISTS (SELECT 1 FROM tmp_fab_pending x WHERE x.consumable_usage_id = uc.id)),
ins AS (
  INSERT INTO material_usage_merge_log (id, damage_id, material_id, quantity, quantity_unit, piece_length_mm, piece_width_mm, brand,
                                        created_at, merged_into_usage_id, merged_at)
  SELECT u.id, u.damage_id, u.material_id, u.quantity_norm, u.quantity_unit, u.piece_length_mm, u.piece_width_mm, u.brand,
         u.created_at, d.f_usage, now()
  FROM dup d JOIN repair_material_usage u ON u.id = d.c_usage RETURNING id),
del AS (DELETE FROM repair_material_usage u USING ins WHERE u.id = ins.id RETURNING 1)
SELECT FROM legacy_archive.log_step('rep.telas_fusionadas', (SELECT count(*) FROM del), 'fila consumible archivada en material_usage_merge_log');

WITH x AS (
  UPDATE repair_material_usage u SET material_id = p.fabric_id
  FROM tmp_fab p
  WHERE u.material_id = p.consumable_id
    AND NOT EXISTS (SELECT 1 FROM repair_material_usage f WHERE f.damage_id = u.damage_id AND f.material_id = p.fabric_id)
  RETURNING 1)
SELECT FROM legacy_archive.log_step('rep.telas_reapuntadas', (SELECT count(*) FROM x), 'usos solo consumible → id fabric');
SELECT FROM legacy_archive.log_step('rep.telas_pendientes',
  (SELECT count(*) FROM repair_material_usage u JOIN tmp_fab p ON p.consumable_id = u.material_id), 'pares que decide Ingeniería');

UPDATE materials m SET is_active = false, merged_into_id = p.fabric_id FROM tmp_fab p WHERE m.id = p.consumable_id;
ALTER TABLE repair_material_usage ADD CONSTRAINT repair_material_usage_damage_material_key UNIQUE (damage_id, material_id);

-- marcas por material (1FN 13): lista separada por comas; 'Sherwin, Williams' es UNA marca. Las telas traen gramajes (21).
INSERT INTO material_brands (material_id, brand)
SELECT m.id, b.id
FROM materials m
CROSS JOIN LATERAL regexp_split_to_table(replace(m.brands, 'Sherwin, Williams', 'Sherwin-Williams'), '\s*,\s*') x(name)
JOIN brands b ON lower(b.name) = lower(btrim(x.name))
WHERE m.category <> 'fabric' AND NOT legacy_archive.is_nullish(m.brands)
ON CONFLICT DO NOTHING;
SELECT FROM legacy_archive.log_step('rep.material_brands', (SELECT count(*) FROM material_brands),
  'marcas sin catálogo: ' || (SELECT count(*) FROM materials m
     CROSS JOIN LATERAL regexp_split_to_table(replace(m.brands, 'Sherwin, Williams', 'Sherwin-Williams'), '\s*,\s*') x(name)
     WHERE m.category <> 'fabric' AND NOT legacy_archive.is_nullish(m.brands)
       AND NOT EXISTS (SELECT 1 FROM brands b WHERE lower(b.name) = lower(btrim(x.name)))));

-- ───────────────────────────── 6. Fotos: supertipo + subtipos (3FN 5–7)
UPDATE repair_photos p SET
  legacy_system = split_part(p.legacy_source, ':', 1),
  legacy_table  = CASE WHEN p.legacy_source ~ '^[^:]+:[^:]+:' THEN split_part(p.legacy_source, ':', 2) END,
  legacy_id     = CASE WHEN p.legacy_source ~ '^[^:]+:[^:]+:' THEN split_part(p.legacy_source, ':', 3) ELSE split_part(p.legacy_source, ':', 2) END,
  image_state_norm = CASE WHEN p.image_state ~ '^\s*[0-9]+\s*$' THEN p.image_state::smallint END;

INSERT INTO repair_damage_photos (photo_id, damage_id, process_id, photo_type_id, image_number)
SELECT id, damage_id, process_id, photo_type_id, image_number FROM repair_photos WHERE source = 'reparacion';
SELECT FROM legacy_archive.log_step('rep.damage_photos', (SELECT count(*) FROM repair_damage_photos));

INSERT INTO repair_blade_photos (photo_id, damage_id, project_id, turbine_id, blade_position)
SELECT id, damage_id,
       CASE WHEN damage_id IS NULL THEN project_id END,
       CASE WHEN damage_id IS NULL THEN turbine_id END,
       CASE WHEN damage_id IS NULL THEN blade_position END
FROM repair_photos WHERE source = 'pala';
SELECT FROM legacy_archive.log_step('rep.blade_photos', (SELECT count(*) FROM repair_blade_photos));
ALTER TABLE repair_blade_photos ADD CONSTRAINT repair_blade_photos_context_check CHECK (
  (damage_id IS NOT NULL AND project_id IS NULL AND turbine_id IS NULL AND blade_position IS NULL)
  OR (damage_id IS NULL AND project_id IS NOT NULL));

-- ningún archivo sin subtipo
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM repair_photos p WHERE NOT EXISTS (SELECT 1 FROM repair_damage_photos d WHERE d.photo_id = p.id)
                                              AND NOT EXISTS (SELECT 1 FROM repair_blade_photos b WHERE b.photo_id = p.id)) THEN
    RAISE EXCEPTION 'repair_photos: hay fotos sin subtipo';
  END IF;
END $$;

SELECT FROM legacy_archive.set_audit(ARRAY['repair_damages','repair_damage_types','repair_process_runs','repair_material_usage','repair_photos',
    'materials','repair_damage_sections','repair_damage_signoffs','repair_process_run_materials','repair_process_run_material_lots',
    'repair_process_run_measurements','repair_process_run_sides','repair_material_usage_lots','repair_damage_photos',
    'repair_blade_photos','wind_turbine_blades','wind_turbine_blade_legacy_refs','material_usage_merge_log','material_brands'], true);
COMMIT;
NOTIFY pgrst, 'reload schema';
