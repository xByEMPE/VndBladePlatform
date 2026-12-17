-- Pruebas de supabase/proposals/ops_03_metodo_de_acceso_catalogo.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/ops_03_metodo_de_acceso_catalogo.sql; sed '' docker/local-db/tests/75_ops_03_metodo_de_acceso_catalogo.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada:
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/75_ops_03_metodo_de_acceso_catalogo.sql

BEGIN;

DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.projects_backoffice p WHERE p.access_method IS NOT NULL
                       AND NOT EXISTS (SELECT 1 FROM public.access_methods m WHERE m.code = p.access_method)),
         'T1 quedó un método de acceso fuera del catálogo';
  ASSERT (SELECT count(*) FROM legacy_archive.projects_access_method_pre_ops03) = 51, 'T1 el respaldo no tiene los 51 proyectos';
  BEGIN
    UPDATE public.projects_backoffice SET access_method = 'Cuerdas' WHERE id = (SELECT id FROM public.projects_backoffice ORDER BY id LIMIT 1);
    ASSERT false, 'T2 se aceptó texto libre como método de acceso';
  EXCEPTION WHEN foreign_key_violation THEN NULL; END;
END $$;

SELECT 'OK: todas las pruebas de ops_03 (método de acceso del catálogo) pasaron' AS resultado;

ROLLBACK;
