-- Pruebas de supabase/proposals/per_06_proyectos_por_permiso.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/per_06_proyectos_por_permiso.sql; sed '' docker/local-db/tests/49_per_06_proyectos_por_permiso.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/49_per_06_proyectos_por_permiso.sql
-- DEV = TI (asigna roles) · KEVIN cambia de rol en cada caso

BEGIN;

SELECT set_config('t.equipo', (SELECT id::text FROM public.project_teams ORDER BY id LIMIT 1), true),
       set_config('t.tipo', (SELECT id::text FROM public.repair_damage_types ORDER BY id LIMIT 1), true),
       set_config('t.danio', (SELECT id::text FROM public.repair_damages ORDER BY id LIMIT 1), true);

-- T1 acciones nuevas, el registro «proyectos» por permiso y ninguna política con la matriz de sub-roles ---------------------
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.module_actions
           WHERE (module_code, action) IN (('repairs', 'configure'), ('field_reports', 'write'), ('warehouse', 'correct_consumption'))) = 3,
         'T1 faltan las acciones nuevas';
  ASSERT (SELECT array_agg(role_key ORDER BY role_key) FROM public.role_permissions WHERE module_code = 'repairs' AND action = 'configure')
       = ARRAY['coord_palas', 'ti_dev', 'ti_lead'], 'T1 configurar la app no es del coordinador de palas y TI';
  ASSERT (SELECT array_agg(role_key ORDER BY role_key) FROM public.role_permissions WHERE module_code = 'field_reports' AND action = 'write')
       = ARRAY['planner_mtto', 'planner_palas', 'ti_dev', 'ti_lead'], 'T1 corregir reportes no es de planners y TI';
  ASSERT (SELECT array_agg(role_key ORDER BY role_key) FROM public.role_permissions WHERE module_code = 'warehouse' AND action = 'correct_consumption')
       = ARRAY['almacen', 'coord_palas', 'ti_dev', 'ti_lead'], 'T1 corregir consumos no es de almacén, coordinador de palas y TI';
  ASSERT EXISTS (SELECT 1 FROM private.registry_write_permissions WHERE registry_id = 'proyectos' AND module_code = 'projects' AND action = 'write'),
         'T1 el registro proyectos no va por permiso';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_policies WHERE coalesce(qual, '') || coalesce(with_check, '') ~ 'can_access_registry\(''proyectos'''),
         'T1 quedó una política con el registro proyectos';
  -- lo que escribe la app por equipo sigue en sus políticas
  ASSERT (SELECT count(*) FROM pg_policies WHERE tablename = 'daily_reports' AND with_check ~ 'is_team_member') >= 1,
         'T1 el reporte diario perdió la regla del equipo';
  ASSERT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = 'repair_damages' AND policyname = 'repair_damages_app_finalize'),
         'T1 se perdió la finalización de daños desde la app';
END $$;

-- Ayudante: TI deja a KEVIN con el rol pedido; la sesión queda como KEVIN
CREATE FUNCTION pg_temp.como_kevin(p_rol text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', p_rol);
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
END $$;

-- T2 la base deja corregir (o no) según el grupo, con RLS real -----------------------------------------------------------------
DO $$
DECLARE r record; n int;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    -- C1 administración de proyectos
    ('supervisor',    'UPDATE public.project_teams SET id = id WHERE id = %L',       't.equipo', 1, 'C1 el supervisor administra equipos'),
    ('coord_palas',   'UPDATE public.project_teams SET id = id WHERE id = %L',       't.equipo', 0, 'C1 el coordinador de palas ya no administra equipos'),
    ('gestor_doc',    'UPDATE public.project_teams SET id = id WHERE id = %L',       't.equipo', 0, 'C1 el gestor documental ya no administra equipos'),
    -- C2 catálogos de la app
    ('coord_palas',   'UPDATE public.repair_damage_types SET id = id WHERE id = %L', 't.tipo',   1, 'C2 el coordinador de palas configura la app'),
    ('supervisor',    'UPDATE public.repair_damage_types SET id = id WHERE id = %L', 't.tipo',   0, 'C2 el supervisor ya no configura la app'),
    ('quality',       'UPDATE public.repair_damage_types SET id = id WHERE id = %L', 't.tipo',   0, 'C2 Calidad no configura la app'),
    -- C3 datos de reparación
    ('quality',       'UPDATE public.repair_damages SET id = id WHERE id = %L',      't.danio',  1, 'C3 Calidad corrige datos de reparación'),
    ('planner_palas', 'UPDATE public.repair_damages SET id = id WHERE id = %L',      't.danio',  1, 'C3 el planner de palas corrige datos de reparación'),
    ('supervisor',    'UPDATE public.repair_damages SET id = id WHERE id = %L',      't.danio',  0, 'C3 el supervisor ya no corrige datos de reparación')
  ) AS e(rol, sentencia, id_cfg, esperado, que) LOOP
    PERFORM pg_temp.como_kevin(r.rol);
    EXECUTE 'SET LOCAL ROLE authenticated';
    EXECUTE format(r.sentencia, current_setting(r.id_cfg));
    GET DIAGNOSTICS n = ROW_COUNT;
    EXECUTE 'RESET ROLE';
    ASSERT n = r.esperado, format('T2 %s (%s filas)', r.que, n);
  END LOOP;
END $$;

-- T3 grupos sin datos en Docker: el permiso que exige su política, por rol -------------------------------------------------------
DO $$
DECLARE r record; got boolean;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('planner_mtto', 'field_reports', 'write',               true,  'C4 el planner corrige reportes diarios'),
    ('supervisor',   'field_reports', 'write',               false, 'C4 el supervisor ya no corrige reportes diarios'),
    ('comercial',    'field_reports', 'write',               false, 'C4 comercial no corrige reportes diarios'),
    ('almacen',      'warehouse',     'correct_consumption', true,  'C5 almacén corrige consumos'),
    ('coord_palas',  'warehouse',     'correct_consumption', true,  'C5 el coordinador de palas corrige consumos'),
    ('supervisor',   'warehouse',     'correct_consumption', false, 'C5 el supervisor no corrige consumos')
  ) AS e(rol, modulo, accion, esperado, que) LOOP
    PERFORM pg_temp.como_kevin(r.rol);
    EXECUTE 'SET LOCAL ROLE authenticated';
    got := private.has_permission(r.modulo, r.accion);
    EXECUTE 'RESET ROLE';
    ASSERT got = r.esperado, format('T3 %s', r.que);
  END LOOP;
  ASSERT (SELECT count(*) FROM pg_policies WHERE tablename IN ('daily_reports', 'daily_report_crew', 'report_signatures')
           AND coalesce(qual, '') || coalesce(with_check, '') ~ 'has_permission\(''field_reports''::text, ''write''') >= 3,
         'T3 los reportes diarios no piden field_reports:write';
  ASSERT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = 'repair_material_consumptions'
                  AND coalesce(qual, '') || coalesce(with_check, '') ~ 'correct_consumption'), 'T3 los consumos no piden su permiso';
END $$;

-- T4 el Centro Administrativo: «Proyectos» solo para quien escribe proyectos ------------------------------------------------------
DO $$
DECLARE r record; got text[];
BEGIN
  FOR r IN SELECT * FROM (VALUES ('supervisor', true), ('planner_palas', true), ('coord_palas', false), ('gestor_doc', false)) AS e(rol, ve) LOOP
    PERFORM pg_temp.como_kevin(r.rol);
    EXECUTE 'SET LOCAL ROLE authenticated';
    got := public.my_registry_access();
    EXECUTE 'RESET ROLE';
    ASSERT ('proyectos' = ANY (got)) = r.ve, format('T4 %s y el registro proyectos', r.rol);
  END LOOP;
END $$;

SELECT 'OK: todas las pruebas de per_06 (proyectos por permiso) pasaron' AS resultado;

ROLLBACK;
