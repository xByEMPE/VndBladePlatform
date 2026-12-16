-- Pruebas de supabase/proposals/per_04_registros_por_permiso.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/per_04_registros_por_permiso.sql; sed '' docker/local-db/tests/47_per_04_registros_por_permiso.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/47_per_04_registros_por_permiso.sql
-- DEV = TI (asigna roles) · KEVIN cambia de rol en cada bloque · FER = técnico

BEGIN;

-- Docker no tiene vehículos capturados: uno de prueba
INSERT INTO public.vehicles (license_plate, year) VALUES ('PRB-047', 2024);
SELECT set_config('t.veh', (SELECT id::text FROM public.vehicles WHERE license_plate = 'PRB-047'), true),
       set_config('t.cia', (SELECT id::text FROM public.companies ORDER BY id LIMIT 1), true),
       set_config('t.comp', (SELECT id::text FROM public.components ORDER BY id LIMIT 1), true),
       set_config('t.mat', (SELECT id::text FROM public.materials ORDER BY id LIMIT 1), true);

-- T1 la tabla registro → permiso --------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM private.registry_write_permissions) = 10, 'T1 deben ser 10 registros por permiso';
  ASSERT NOT EXISTS (SELECT 1 FROM private.registry_write_permissions WHERE registry_id = 'proyectos'),
         'T1 proyectos no va en esta parte';
  ASSERT NOT has_table_privilege('authenticated', 'private.registry_write_permissions', 'select'), 'T1 la tabla se lee por API';
END $$;

-- Ayudante de la prueba: TI deja a KEVIN con el rol pedido y devuelve sus registros, ya con su sesión
CREATE FUNCTION pg_temp.como_kevin(p_rol text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', p_rol);
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
END $$;

-- T2 el Centro Administrativo muestra lo que dicen los permisos (proyectos sigue con el sub-rol) ----------------------------
DO $$
DECLARE r record; got text[];
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('supervisor',  ARRAY['cliente', 'componentes', 'fabricantes', 'pe', 'proyectos', 'servicios']),
    ('coord_palas', ARRAY['componentes', 'fabricantes', 'materiales', 'pe', 'proyectos', 'servicios']),
    ('gestor_doc',  ARRAY['proyectos', 'vehiculos']),
    ('almacen',     ARRAY['materiales', 'proyectos']),
    ('hse',         ARRAY['proyectos']),
    ('hr_admin',    ARRAY['rh']),
    ('quality',     ARRAY['indicadores', 'procedimientos'])
  ) AS e(rol, registros) LOOP
    PERFORM pg_temp.como_kevin(r.rol);
    EXECUTE 'SET LOCAL ROLE authenticated';
    got := public.my_registry_access();
    EXECUTE 'RESET ROLE';
    ASSERT got = r.registros, format('T2 %s ve %s y debería ver %s', r.rol, got, r.registros);
  END LOOP;
END $$;

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT cardinality(public.my_registry_access()) = 11, 'T2 TI debe ver los 11 registros';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT public.my_registry_access() = '{}'::text[], 'T2 el técnico ve registros';
END $$;
RESET ROLE;

-- T3 la base deja escribir (o no) según el permiso, con RLS real ------------------------------------------------------------
DO $$
DECLARE r record; n int;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('gestor_doc',  'UPDATE public.vehicles SET id = id WHERE id = %L',   't.veh',  1, 'el gestor documental escribe vehículos (RN-VEH-02)'),
    ('hr_admin',    'UPDATE public.vehicles SET id = id WHERE id = %L',   't.veh',  0, 'RH ya no escribe vehículos'),
    ('supervisor',  'UPDATE public.companies SET id = id WHERE id = %L',  't.cia',  1, 'el supervisor escribe clientes'),
    ('hr_admin',    'UPDATE public.companies SET id = id WHERE id = %L',  't.cia',  0, 'RH ya no escribe clientes'),
    ('coord_palas', 'UPDATE public.components SET id = id WHERE id = %L', 't.comp', 1, 'el coordinador escribe componentes (su registro)'),
    ('comercial',   'UPDATE public.components SET id = id WHERE id = %L', 't.comp', 0, 'comercial ya no escribe componentes'),
    ('almacen',     'UPDATE public.materials SET id = id WHERE id = %L',  't.mat',  1, 'almacén escribe materiales'),
    ('supervisor',  'UPDATE public.materials SET id = id WHERE id = %L',  't.mat',  0, 'el supervisor ya no escribe materiales')
  ) AS e(rol, sentencia, id_cfg, esperado, que) LOOP
    PERFORM pg_temp.como_kevin(r.rol);
    EXECUTE 'SET LOCAL ROLE authenticated';
    EXECUTE format(r.sentencia, current_setting(r.id_cfg));
    GET DIAGNOSTICS n = ROW_COUNT;
    EXECUTE 'RESET ROLE';
    ASSERT n = r.esperado, format('T3 %s (%s filas)', r.que, n);
  END LOOP;
END $$;

SELECT 'OK: todas las pruebas de per_04 (registros por permiso) pasaron' AS resultado;

ROLLBACK;
