-- alm_04_parejas_y_grupo_herramientas.sql  (APLICADO 2026-12-17 en avances-norm-db; regresión 18–60 en verde)
-- Respuestas del usuario (17-dic) sobre lo que quedó pendiente en alm_03:
--   • «Tubo de vacío» y «Sonda de vacío» son lo mismo → TUBO DE VACIO apunta a MAT-CON-0057. La «T de vacío» es un
--     conector distinto.
--   • «Disco de velcro para radial» es lo mismo que «Disco de goma con Velcro» → DISCOS DE BELCRO PARA RADIAL apunta a
--     MAT-CON-0044.
--   • «Sika 800 Red (Filler)» y «Sika 7800 filler» son productos distintos: FILLER (7800 U 800) de la app mezcla los dos y se
--     queda sin pareja (con su historia, ya inactivo).
--   • Los guantes de nitrilo se manejan por talla (M, G o XL): GUANTES NITRILO de la app no dice talla y se queda sin pareja.
--   • El catálogo de herramientas con código y unidad lo registrará Almacén en el portal (Materiales): se agrega el grupo
--     «Herramientas» para clasificarlas.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Pruebas: docker/local-db/tests/60_alm_04_parejas_y_grupo_herramientas.sql

BEGIN;

UPDATE public.materials m SET merged_into_id = n.id, is_active = false
  FROM (VALUES ('TUBO DE VACIO', 'MAT-CON-0057'), ('DISCOS DE BELCRO PARA RADIAL', 'MAT-CON-0044')) v(nombre, code)
  JOIN public.materials n ON n.code = v.code
 WHERE m.name = v.nombre AND m.code IS NULL;

INSERT INTO public.material_groups (code, name) VALUES ('herramientas', 'Herramientas');

DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.materials WHERE code IS NULL AND merged_into_id IS NOT NULL) = 33,
         'alm_04: no quedaron 33 materiales de la app ligados al catálogo (31 de alm_03 + 2)';
END $$;

COMMIT;

-- Reversa (solo Docker): UPDATE public.materials SET merged_into_id = NULL WHERE name IN ('TUBO DE VACIO',
-- 'DISCOS DE BELCRO PARA RADIAL'); DELETE FROM public.material_groups WHERE code = 'herramientas';
