-- Pruebas de supabase/proposals/per_03_mis_permisos.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/per_03_mis_permisos.sql; sed '' docker/local-db/tests/46_per_03_mis_permisos.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/46_per_03_mis_permisos.sql
-- DEV = TI (ti_dev) · FER = técnico · CLI = cliente

BEGIN;

-- Lo esperado, leído como postgres directo del catálogo
SELECT set_config('t.esperado_dev', (SELECT array_agg(module_code || ':' || action ORDER BY module_code || ':' || action)::text
                                       FROM public.role_permissions WHERE role_key = 'ti_dev'), true),
       set_config('t.esperado_tec', (SELECT array_agg(module_code || ':' || action ORDER BY module_code || ':' || action)::text
                                       FROM public.role_permissions WHERE role_key = 'repairer'), true);

-- T1 forma y permisos de la función ----------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT to_regprocedure('public.my_permissions()') IS NOT NULL, 'T1 falta my_permissions()';
  ASSERT NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public.my_permissions()'::regprocedure), 'T1 debe ser SECURITY INVOKER';
  ASSERT has_function_privilege('authenticated', 'public.my_permissions()', 'execute'), 'T1 authenticated no la puede llamar';
  ASSERT NOT has_function_privilege('anon', 'public.my_permissions()', 'execute'), 'T1 anon la puede llamar';
END $$;

-- T2 TI recibe exactamente los permisos de su rol, y lo mismo que dice has_permission --------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE r record;
BEGIN
  ASSERT public.my_permissions()::text = current_setting('t.esperado_dev'), 'T2 TI no recibe los permisos de ti_dev';
  FOR r IN SELECT module_code, action FROM public.module_actions LOOP
    ASSERT private.has_permission(r.module_code, r.action) = ((r.module_code || ':' || r.action) = ANY (public.my_permissions())),
           format('T2 my_permissions y has_permission no coinciden en %s:%s', r.module_code, r.action);
  END LOOP;
END $$;
RESET ROLE;

-- T3 técnico y cliente ----------------------------------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT public.my_permissions()::text = current_setting('t.esperado_tec'), 'T3 el técnico no recibe los permisos de su rol';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT public.my_permissions() = ARRAY['inspections:read', 'repair_reviews:read_published'], 'T3 el cliente no recibe solo lo suyo';
END $$;
RESET ROLE;

-- T4 sin sesión: arreglo vacío (falla cerrado) -----------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT public.my_permissions() = '{}'::text[], 'T4 sin sesión devolvió permisos';
END $$;
RESET ROLE;

-- T5 cambiar un permiso es cambiar datos: aparece al instante (RN-PER-08) --------------------------------------------------------
INSERT INTO public.role_permissions (role_key, module_code, action) VALUES ('ti_dev', 'repair_reviews', 'read_published');
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT 'repair_reviews:read_published' = ANY (public.my_permissions()), 'T5 el permiso nuevo no llegó';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de per_03 (my_permissions) pasaron' AS resultado;

ROLLBACK;
