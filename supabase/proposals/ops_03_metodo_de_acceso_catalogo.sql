-- ops_03_metodo_de_acceso_catalogo.sql  (APLICADO 2026-12-17 en avances-norm-db; regresión 18–75 en verde)
-- Decisión del usuario (17-dic): el método de acceso del proyecto se liga al catálogo access_methods (cuerdas, grua, piso,
-- interno, canastilla) en lugar de texto libre. SEG-06 decide con él si espera cabecera (proyectos en cuerdas).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace (respaldo en legacy_archive.projects_access_method_pre_ops03):
--   • Pasa el texto al código del catálogo por nombre o código («Cuerdas» → cuerdas, «Grúa» → grua…): 49 proyectos.
--   • Lo que no es un método del catálogo («Mantenimiento», «Segun se indique»: 2 proyectos) queda vacío.
--   • projects_backoffice.access_method → FK a access_methods(code).
--
-- Pruebas: docker/local-db/tests/75_ops_03_metodo_de_acceso_catalogo.sql

BEGIN;

CREATE TABLE legacy_archive.projects_access_method_pre_ops03 AS
  SELECT id, access_method FROM public.projects_backoffice WHERE access_method IS NOT NULL;

UPDATE public.projects_backoffice p
   SET access_method = (SELECT m.code FROM public.access_methods m
                         WHERE lower(btrim(p.access_method)) IN (lower(m.code), lower(m.name)))
 WHERE p.access_method IS NOT NULL;

ALTER TABLE public.projects_backoffice ADD CONSTRAINT projects_backoffice_access_method_fkey
  FOREIGN KEY (access_method) REFERENCES public.access_methods (code) ON UPDATE CASCADE;
COMMENT ON COLUMN public.projects_backoffice.access_method IS 'Método de acceso del catálogo access_methods (ops_03). En cuerdas, SEG-06 espera una cabecera por torre.';

DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.projects_backoffice WHERE access_method = 'cuerdas') = 40, 'ops_03: no quedaron los 40 proyectos en cuerdas';
  ASSERT (SELECT count(*) FROM public.projects_backoffice WHERE access_method IS NOT NULL) = 49, 'ops_03: no quedaron 49 proyectos con método';
END $$;

COMMIT;

-- Reversa (solo Docker): ALTER TABLE public.projects_backoffice DROP CONSTRAINT projects_backoffice_access_method_fkey; y
--   UPDATE public.projects_backoffice p SET access_method = b.access_method FROM legacy_archive.projects_access_method_pre_ops03 b WHERE b.id = p.id;
