-- Pruebas de supabase/proposals/alm_03_catalogo_de_almacen.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/alm_03_catalogo_de_almacen.sql; sed '' docker/local-db/tests/52_alm_03_catalogo_de_almacen.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/52_alm_03_catalogo_de_almacen.sql
-- JOSE = técnico (lee el catálogo como la app)

BEGIN;

-- T1 el catálogo del Excel, tal como viene ------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.materials WHERE code IS NOT NULL AND is_active AND merged_into_id IS NULL) = 71,
         'T1 no hay 71 materiales del catálogo activos';
  ASSERT (SELECT name = 'Tela Triaxial 900g/m²' AND unit = 'm' AND category = 'fabric' AND group_code = 'fibras_refuerzos'
                 AND commercial_presentation = 'Rollo 25 m/1.25m'
            FROM public.materials WHERE code = 'MAT-QUÍ-0009'), 'T1 la Tela Triaxial no quedó como en el Excel';
  ASSERT (SELECT unit = 'kg' AND category = 'substance' FROM public.materials WHERE code = 'MAT-CON-0265'),
         'T1 el catalizador 818 L07 granel no quedó en kg como sustancia';
  ASSERT (SELECT category = 'consumable' AND group_code = 'masillas_acabados' FROM public.materials WHERE code = 'MAT-QUÍ-0014'),
         'T1 el mixer quedó como sustancia';
  ASSERT EXISTS (SELECT 1 FROM public.materials WHERE code = 'MAT-CON-01232') AND EXISTS (SELECT 1 FROM public.materials WHERE code = 'MAT-001'),
         'T1 faltan los códigos de cinco dígitos o los MAT-00x';
  ASSERT (SELECT array_agg(DISTINCT unit ORDER BY unit) FROM public.materials WHERE code IS NOT NULL)
       = ARRAY['caja', 'kg', 'lts', 'm', 'pza', 'rollos'], 'T1 unidades distintas a las del Excel';
END $$;

-- T2 gramajes: solo los del Excel en el catálogo -------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT array_agg(m.code || ':' || w.weight_gsm ORDER BY m.code) FROM public.material_fabric_weights w
            JOIN public.materials m ON m.id = w.material_id WHERE m.code IS NOT NULL)
       = ARRAY['MAT-CON-0013:1200', 'MAT-QUÍ-0009:900', 'MAT-QUÍ-0010:600'], 'T2 los gramajes no son los del Excel';
END $$;

-- T3 los materiales de la app apuntaban al catálogo (alm_05 los borró: se leen de su respaldo) ------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT t.code FROM legacy_archive.materials_pre_alm05 m JOIN public.materials t ON t.id = m.merged_into_id WHERE m.name = 'TINNER') = 'MAT-QUÍ-0020',
         'T3 TINNER no apunta al Thinner del catálogo';
  ASSERT (SELECT t.code FROM legacy_archive.materials_pre_alm05 m JOIN public.materials t ON t.id = m.merged_into_id WHERE m.name = 'BIAX') = 'MAT-QUÍ-0010',
         'T3 BIAX no apunta directo a la Tela Biaxial';
  ASSERT (SELECT NOT is_active AND merged_into_id IS NULL FROM legacy_archive.materials_pre_alm05 WHERE name = 'KIT RESINA'),
         'T3 KIT RESINA (varios productos en el Excel) debía quedar inactivo y sin pareja';
  ASSERT (SELECT count(*) FROM public.materials WHERE code IS NULL AND category <> 'tool' AND is_active) = 0,
         'T3 se sigue ofreciendo un consumible de la app sin código';
  ASSERT (SELECT count(*) FROM legacy_archive.materials_pre_alm05 WHERE category = 'tool' AND is_active) = 25,
         'T3 cambiaron las herramientas';
  ASSERT (SELECT count(*) FROM public.repair_material_usage) > 0
     AND NOT EXISTS (SELECT 1 FROM public.repair_material_usage u JOIN legacy_archive.materials_pre_alm05 m ON m.id = u.material_id),
         'T3 la historia apunta a un material borrado';
END $$;

-- T4 la regla del código sigue rechazando lo que no es un código de Almacén --------------------------------------------------------
DO $$ BEGIN
  BEGIN INSERT INTO public.materials (code, name, category, unit) VALUES ('MAT-12', 'Prueba', 'consumable', 'pza');
    ASSERT false, 'T4 entró el código MAT-12';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.materials (code, name, category, unit) VALUES ('mat-con-0001', 'Prueba', 'consumable', 'pza');
    ASSERT false, 'T4 entró un código en minúsculas';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;

-- T5 lo que ve el técnico en la app: materiales con código y unidad (RN-APP-05) ---------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.materials WHERE code IS NOT NULL AND unit IS NOT NULL AND is_active) = 71,
         'T5 el técnico no ve los 71 materiales del catálogo';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de alm_03 (catálogo de Almacén) pasaron' AS resultado;

ROLLBACK;
