-- per_03_mis_permisos.sql  (APLICADO en avances-norm-db 2026-12-16; pruebas 18 a 46 en verde)
-- Paso 2 de §1.4 (docs/REGLAS_DE_NEGOCIO.md): una sola fuente de permisos. El portal deja de calcular los permisos con la
-- lista de src/lib/permissions/catalog.js y los pide a la base con my_permissions(), que usa el mismo cruce que
-- private.has_permission (user_roles × role_permissions): la base y el portal dicen exactamente lo mismo (RN-PER-01) y
-- cambiar un permiso es cambiar datos, no código (RN-PER-08).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- • Devuelve los permisos «módulo:acción» de TODOS los roles de quien está conectado (hoy uno por cuenta, RN-PER-02; si se
--   abren varios, ya es la unión). Sin sesión o sin rol: arreglo vacío (el portal no muestra nada, RN-CTA-11).
-- • SECURITY INVOKER: quien llama solo puede leer sus propias filas de user_roles (RLS) y el catálogo, que es público.
-- • El portal conserva catalog.js como respaldo SOLO para bases que aún no tienen esta función (nube, Docker viejo).
--
-- Pruebas: docker/local-db/tests/46_per_03_mis_permisos.sql

BEGIN;

CREATE FUNCTION public.my_permissions() RETURNS text[]
LANGUAGE sql STABLE SECURITY INVOKER SET search_path TO '' AS $$
  SELECT coalesce(array_agg(DISTINCT rp.module_code || ':' || rp.action ORDER BY rp.module_code || ':' || rp.action), '{}')
    FROM public.user_roles ur
    JOIN public.role_permissions rp ON rp.role_key = ur.role_key
   WHERE ur.user_id = (SELECT auth.uid());
$$;
COMMENT ON FUNCTION public.my_permissions() IS
  'Permisos módulo:acción de quien está conectado (unión de sus roles); el portal los usa en lugar de catalog.js (§1.4 paso 2)';
REVOKE ALL ON FUNCTION public.my_permissions() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_permissions() TO authenticated;

COMMIT;

-- Reversa (solo Docker): DROP FUNCTION public.my_permissions();  (el portal vuelve solo al respaldo de catalog.js)
