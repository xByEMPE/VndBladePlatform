-- Pruebas de supabase/proposals/alm_04_parejas_y_grupo_herramientas.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/alm_04_parejas_y_grupo_herramientas.sql; sed '' docker/local-db/tests/60_alm_04_parejas_y_grupo_herramientas.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/60_alm_04_parejas_y_grupo_herramientas.sql

BEGIN;

DO $$ BEGIN
  ASSERT (SELECT t.code FROM legacy_archive.materials_pre_alm05 m JOIN public.materials t ON t.id = m.merged_into_id WHERE m.name = 'TUBO DE VACIO') = 'MAT-CON-0057',
         'T1 TUBO DE VACIO no apunta a la Sonda de vacío';
  ASSERT (SELECT t.code FROM legacy_archive.materials_pre_alm05 m JOIN public.materials t ON t.id = m.merged_into_id WHERE m.name = 'DISCOS DE BELCRO PARA RADIAL') = 'MAT-CON-0044',
         'T1 DISCOS DE BELCRO no apunta al Disco de goma con Velcro';
  ASSERT (SELECT merged_into_id IS NULL AND NOT is_active FROM legacy_archive.materials_pre_alm05 WHERE name = 'FILLER (7800 U 800)'),
         'T1 FILLER (7800 U 800) mezcla dos productos y debía quedar sin pareja';
  ASSERT (SELECT merged_into_id IS NULL AND NOT is_active FROM legacy_archive.materials_pre_alm05 WHERE name = 'GUANTES NITRILO'),
         'T1 GUANTES NITRILO no dice talla y debía quedar sin pareja';
  ASSERT EXISTS (SELECT 1 FROM public.material_groups WHERE code = 'herramientas'), 'T2 falta el grupo Herramientas';
END $$;

-- T3 Almacén registra una herramienta con código, grupo y unidad (RN-ALM-02) -------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"0c1c7b06-22c7-4140-bf16-24e2837ceca5","email":"enrique.hernandez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'almacen');
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE n int;
BEGIN
  -- alm_05 borró las herramientas viejas: Almacén da de alta una nueva con código, unidad y grupo
  INSERT INTO public.materials (code, name, category, unit, group_code) VALUES ('HER-MAN-0999', 'Báscula de prueba', 'tool', 'pza', 'herramientas');
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, 'T3 Almacén no pudo darle código, unidad y grupo a una herramienta';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de alm_04 (parejas y grupo de herramientas) pasaron' AS resultado;

ROLLBACK;
