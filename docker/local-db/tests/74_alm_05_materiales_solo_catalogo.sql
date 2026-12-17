-- Pruebas de supabase/proposals/alm_05_materiales_solo_catalogo.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/alm_05_materiales_solo_catalogo.sql; sed '' docker/local-db/tests/74_alm_05_materiales_solo_catalogo.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada:
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/74_alm_05_materiales_solo_catalogo.sql

BEGIN;

DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.materials WHERE code IS NULL), 'T1 quedó un material sin código';
  ASSERT (SELECT is_nullable FROM information_schema.columns WHERE table_name = 'materials' AND column_name = 'code') = 'NO',
         'T1 el código no quedó obligatorio';
  -- cada consumo de los 33 con pareja quedó en su material del Excel (solo o junto con otro del mismo daño)
  ASSERT NOT EXISTS (SELECT 1 FROM legacy_archive.repair_material_usage_pre_alm05 b
                       JOIN legacy_archive.materials_pre_alm05 m ON m.id = b.material_id AND m.merged_into_id IS NOT NULL
                      WHERE NOT EXISTS (SELECT 1 FROM public.repair_material_usage u
                                         WHERE u.damage_id = b.damage_id AND u.material_id = m.merged_into_id)),
         'T2 un consumo de un material con pareja no quedó en su material del Excel';
  ASSERT (SELECT count(*) FROM legacy_archive.repair_material_usage_pre_alm05 b
            JOIN legacy_archive.materials_pre_alm05 m ON m.id = b.material_id AND m.merged_into_id IS NOT NULL) = 8519,
         'T2 el respaldo no tiene los 8,519 consumos de los materiales con pareja';
  ASSERT NOT EXISTS (SELECT 1 FROM public.repair_material_usage u JOIN legacy_archive.materials_pre_alm05 m ON m.id = u.material_id),
         'T2 un consumo apunta a un material borrado';
  ASSERT (SELECT count(*) FROM legacy_archive.repair_material_usage_pre_alm05 b
            JOIN legacy_archive.materials_pre_alm05 m ON m.id = b.material_id AND m.merged_into_id IS NULL) = 10217,
         'T2 el respaldo no tiene los 10,217 consumos de los materiales sin pareja';
END $$;

-- T3 un material nuevo exige código (lo da de alta Almacén)
DO $$ BEGIN
  BEGIN
    INSERT INTO public.materials (name, category) VALUES ('Herramienta sin código', 'tool');
    ASSERT false, 'T3 se dio de alta un material sin código';
  EXCEPTION WHEN not_null_violation THEN NULL; END;
END $$;

SELECT 'OK: todas las pruebas de alm_05 (solo materiales del catálogo) pasaron' AS resultado;

ROLLBACK;
