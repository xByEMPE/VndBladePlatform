-- alm_05_materiales_solo_catalogo.sql  (APLICADO 2026-12-17 en avances-norm-db; regresión 18–75 en verde)
-- Decisión del usuario (17-dic): «la lista de materiales está en el Excel PROYECTO ALMACEN 2027 COPIA DANY, lo demás
-- eliminar». Quedan solo los 71 materiales del catálogo de Almacén (con código, alm_03); las herramientas las da de alta
-- Almacén a mano. Con respaldo.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace (contado el 17-dic; todo queda en legacy_archive.*_pre_alm05):
--   • Los 33 materiales viejos de la app que ya tienen pareja en el Excel (merged_into_id): sus 8,519 consumos históricos
--     (repair_material_usage) pasan a su material del Excel (los que caen en el mismo daño y material se juntan en un
--     renglón sumando la cantidad: 86 casos); luego se borran.
--   • Los 40 sin pareja (25 herramientas y 15 inactivos): se borran con sus 10,217 consumos históricos, y sus marcas y
--     gramajes.
--   • Desde aquí todo material lleva código (RN-ALM-02): materials.code pasa a obligatorio.
--
-- Pruebas: docker/local-db/tests/74_alm_05_materiales_solo_catalogo.sql

BEGIN;

-- 1) Respaldo -------------------------------------------------------------------------------------------------------------
CREATE TABLE legacy_archive.materials_pre_alm05 AS SELECT * FROM public.materials WHERE code IS NULL;
CREATE TABLE legacy_archive.repair_material_usage_pre_alm05 AS
  SELECT * FROM public.repair_material_usage WHERE material_id IN (SELECT id FROM legacy_archive.materials_pre_alm05);
CREATE TABLE legacy_archive.material_brands_pre_alm05 AS
  SELECT * FROM public.material_brands WHERE material_id IN (SELECT id FROM legacy_archive.materials_pre_alm05);
CREATE TABLE legacy_archive.material_fabric_weights_pre_alm05 AS
  SELECT * FROM public.material_fabric_weights WHERE material_id IN (SELECT id FROM legacy_archive.materials_pre_alm05);

-- 2) Los consumos de los que tienen pareja pasan a su material del Excel; los demás se borran -----------------------------
-- Un daño tiene un solo renglón por material (UNIQUE damage_id, material_id): si al pasar al material del Excel un daño queda
-- con dos renglones del mismo material (86 casos), se juntan en uno: se conserva el que ya era del catálogo o el más
-- antiguo, se suma la cantidad normalizada y se unen los textos de cantidad con « + ». Los originales quedan en el respaldo.
CREATE TEMP TABLE alm05_target ON COMMIT DROP AS
  SELECT u.id, u.damage_id, coalesce(m.merged_into_id, u.material_id) AS target, u.created_at, (m.code IS NOT NULL) AS ya_catalogo
    FROM public.repair_material_usage u JOIN public.materials m ON m.id = u.material_id
   WHERE m.code IS NOT NULL OR m.merged_into_id IS NOT NULL;
CREATE TEMP TABLE alm05_keep ON COMMIT DROP AS
  SELECT DISTINCT ON (damage_id, target) damage_id, target, id AS keep_id
    FROM alm05_target ORDER BY damage_id, target, ya_catalogo DESC, created_at, id;
UPDATE public.repair_material_usage u
   SET quantity_norm = s.qn, quantity = s.q
  FROM (SELECT k.keep_id, sum(x.quantity_norm) AS qn,
               string_agg(coalesce(x.quantity, ''), ' + ' ORDER BY x.created_at, x.id) AS q
          FROM alm05_keep k
          JOIN alm05_target t ON t.damage_id = k.damage_id AND t.target = k.target
          JOIN public.repair_material_usage x ON x.id = t.id
         GROUP BY k.keep_id HAVING count(*) > 1) s
 WHERE u.id = s.keep_id;
DELETE FROM public.repair_material_usage u
 USING alm05_target t
 WHERE u.id = t.id AND NOT EXISTS (SELECT 1 FROM alm05_keep k WHERE k.keep_id = t.id);

UPDATE public.repair_material_usage u SET material_id = m.merged_into_id
  FROM public.materials m
 WHERE u.material_id = m.id AND m.code IS NULL AND m.merged_into_id IS NOT NULL;
DELETE FROM public.repair_material_usage WHERE material_id IN (SELECT id FROM public.materials WHERE code IS NULL);

-- 3) Se borran los materiales fuera del catálogo y el código queda obligatorio ---------------------------------------------
DELETE FROM public.materials WHERE code IS NULL;
ALTER TABLE public.materials ALTER COLUMN code SET NOT NULL;

-- 4) Verificación ---------------------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM legacy_archive.materials_pre_alm05) = 73, 'alm_05: el respaldo no tiene los 73 materiales';
  ASSERT (SELECT count(*) FROM legacy_archive.repair_material_usage_pre_alm05) = 18736, 'alm_05: el respaldo no tiene los 18,736 consumos';
  ASSERT (SELECT count(*) FROM public.materials) = 71, 'alm_05: no quedaron los 71 materiales del Excel';
END $$;

COMMIT;

-- Reversa (solo Docker): ALTER TABLE public.materials ALTER COLUMN code DROP NOT NULL; reinsertar desde
-- legacy_archive.materials_pre_alm05, material_brands_pre_alm05, material_fabric_weights_pre_alm05 y devolver
-- repair_material_usage desde repair_material_usage_pre_alm05 (por id: material_id original e insertar los borrados).
