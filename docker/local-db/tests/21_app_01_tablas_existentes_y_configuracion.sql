-- Pruebas de supabase/proposals/app_01_tablas_existentes_y_configuracion.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/app_01_tablas_existentes_y_configuracion.sql; sed '' docker/local-db/tests/21_app_01_tablas_existentes_y_configuracion.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/21_app_01_tablas_existentes_y_configuracion.sql
-- TEC = fernando (técnico) · PLAN = anny (planner, registro «proyectos») · GER = kevin (gerencia) · DEV = dev.local

BEGIN;

-- T1 estructura, RLS y privilegios -------------------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['measurement_units', 'service_profiles', 'project_non_working_days'] LOOP
    ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = ('public.' || t)::regclass), format('T1 %s sin RLS', t);
    ASSERT NOT has_table_privilege('anon', 'public.' || t, 'select'), format('T1 anon lee %s', t);
    ASSERT NOT has_table_privilege('authenticated', 'public.' || t, 'truncate'), format('T1 authenticated puede truncar %s', t);
  END LOOP;
  ASSERT (SELECT array_agg(code ORDER BY code) FROM public.measurement_units) = ARRAY['caja', 'galones', 'kg', 'lts', 'm', 'pza', 'rollos'],
         'T1 las unidades no son las 7 de la app';
END $$;

-- T2 datos llenados ------------------------------------------------------------------------------------------------------
DO $$
BEGIN
  ASSERT (SELECT array_agg(s.name ORDER BY s.name) FROM public.service_profiles sp JOIN public.services s ON s.id = sp.service_id
           WHERE sp.flow = 'REPARACION_PALAS') = ARRAY['Reparación de palas', 'Reparación de tapa de pala', 'Reparación interna de palas'],
         'T2 los servicios de reparación de palas no son los esperados';
  ASSERT (SELECT count(*) FROM public.projects_backoffice p LEFT JOIN public.services s ON s.id = p.service_id
           WHERE (coalesce(s.category, p.service_category) = 'Servicios de palas') <> (p.service_line = 'PALAS')) = 0,
         'T2 la línea de servicio no sigue la categoría (RN-PRY-05)';
  ASSERT (SELECT bool_and(work_weekdays = '{1,2,3,4,5}') FROM public.projects_backoffice WHERE work_days_per_week = 5),
         'T2 un proyecto de 5 días no quedó de lunes a viernes';
  ASSERT NOT EXISTS (SELECT 1 FROM public.projects_backoffice WHERE work_days_per_week IS NULL AND work_weekdays IS NOT NULL),
         'T2 se inventaron días de trabajo';
  ASSERT NOT EXISTS (SELECT 1 FROM public.projects_backoffice
                      WHERE work_hours_per_week > 0 AND work_days_per_week > 0
                        AND daily_work_minutes <> round(work_hours_per_week * 60 / work_days_per_week)), 'T2 jornada diaria mal calculada';
  ASSERT NOT EXISTS (SELECT 1 FROM public.projects_backoffice p JOIN public.wind_farms f ON f.id = p.wind_farm_id
                      WHERE f.state_code = 'BCN' AND p.time_zone <> 'America/Tijuana'), 'T2 zona horaria de Baja California';
  ASSERT NOT EXISTS (SELECT 1 FROM public.projects_backoffice p LEFT JOIN public.wind_farms f ON f.id = p.wind_farm_id
                      WHERE coalesce(f.state_code, '') NOT IN ('BCN', 'BCS') AND p.time_zone <> 'America/Mexico_City'),
         'T2 zona horaria del resto';
END $$;

-- Resumen de lo llenado (para el reporte)
SELECT service_line, count(*) AS proyectos, count(work_weekdays) AS con_dias, count(daily_work_minutes) AS con_jornada
  FROM public.projects_backoffice GROUP BY 1 ORDER BY 1;
SELECT time_zone, count(*) AS proyectos FROM public.projects_backoffice GROUP BY 1 ORDER BY 1;

-- T3 restricciones -------------------------------------------------------------------------------------------------------
DO $$ DECLARE p uuid := (SELECT id FROM public.projects_backoffice ORDER BY id LIMIT 1); m uuid := (SELECT id FROM public.materials ORDER BY id LIMIT 1);
BEGIN
  BEGIN UPDATE public.projects_backoffice SET time_zone = 'hora de méxico' WHERE id = p; ASSERT false, 'T3 aceptó una zona horaria inválida';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.projects_backoffice SET work_weekdays = '{1,8}' WHERE id = p; ASSERT false, 'T3 aceptó el día 8';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.projects_backoffice SET field_app = 'VIEJA' WHERE id = p; ASSERT false, 'T3 aceptó field_app desconocido';
  EXCEPTION WHEN check_violation THEN NULL; END;
  UPDATE public.projects_backoffice SET field_app = 'NUEVA' WHERE id = p;
  BEGIN UPDATE public.materials SET unit = 'zz' WHERE id = m; ASSERT false, 'T3 aceptó una unidad fuera del catálogo';
  EXCEPTION WHEN foreign_key_violation THEN NULL; END;
  UPDATE public.materials SET unit = 'kg', code = 'MAT-CON-9999' WHERE id = m;   -- alm_03: MAT-CON-0013 ya es la Tela UD
  BEGIN UPDATE public.materials SET code = 'mat 13' WHERE id = m; ASSERT false, 'T3 aceptó un código con otro formato';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.service_profiles (service_id, flow) VALUES ((SELECT id FROM public.services LIMIT 1), 'OTRO');
    ASSERT false, 'T3 aceptó un flujo desconocido';
  EXCEPTION WHEN check_violation OR unique_violation THEN NULL; END;
END $$;

-- T4 el técnico lee la configuración pero no la cambia ------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.measurement_units) = 7, 'T4 el técnico no lee las unidades';
  ASSERT (SELECT count(*) FROM public.service_profiles) = (SELECT count(*) FROM public.services), 'T4 el técnico no lee los perfiles';
  BEGIN INSERT INTO public.project_non_working_days VALUES ((SELECT id FROM public.projects_backoffice LIMIT 1), '2026-12-25', 'Navidad');
    ASSERT false, 'T4 el técnico capturó un día no laborable';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T5 la planner captura días no laborables -------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; BEGIN
  INSERT INTO public.project_non_working_days VALUES ((SELECT id FROM public.projects_backoffice ORDER BY id LIMIT 1), '2026-12-25', 'Navidad');
  ASSERT (SELECT count(*) FROM public.project_non_working_days) = 1, 'T5 la planner no ve el día que capturó';
  BEGIN INSERT INTO public.project_non_working_days VALUES ((SELECT id FROM public.projects_backoffice ORDER BY id LIMIT 1), '2026-12-25', 'Otra vez');
    ASSERT false, 'T5 aceptó el mismo día dos veces';
  EXCEPTION WHEN unique_violation THEN NULL; END;
END $$;
RESET ROLE;

-- T6 daño finalizado: sello, reapertura y candado ------------------------------------------------------------------------
-- Hoy los técnicos no escriben daños (llega en app_02): un permiso temporal, revertido con la prueba, deja probar el candado.
CREATE POLICY prueba_tecnico_escribe ON public.repair_damages FOR UPDATE TO authenticated USING (true) WITH CHECK (true);
-- desde per_07 el técnico solo lee los daños de su equipo: la prueba también le deja leer este (temporal, revertido)
CREATE POLICY prueba_tecnico_lee ON public.repair_damages FOR SELECT TO authenticated USING (true);
SELECT set_config('t.abierto', (SELECT id::text FROM public.repair_damages WHERE status = 'en_proceso' ORDER BY id LIMIT 1), true),
       set_config('t.cerrado', (SELECT id::text FROM public.repair_damages WHERE status = 'finalizado' ORDER BY id LIMIT 1), true);

SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ DECLARE d uuid := current_setting('t.abierto')::uuid; BEGIN
  UPDATE public.repair_damages SET status = 'finalizado' WHERE id = d;
  ASSERT (SELECT finalized_by FROM public.repair_damages WHERE id = d)
       = (SELECT id FROM public.collaborators WHERE user_id = (SELECT auth.uid())), 'T6 no se selló quién lo finalizó';
  ASSERT (SELECT finalized_at IS NOT NULL FROM public.repair_damages WHERE id = d), 'T6 no se selló cuándo';
  BEGIN UPDATE public.repair_damages SET description = 'cambio' WHERE id = d; ASSERT false, 'T6 el técnico cambió un daño finalizado';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE public.repair_damages SET status = 'en_proceso' WHERE id = current_setting('t.cerrado')::uuid;
    ASSERT false, 'T6 el técnico reabrió un daño finalizado';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- Reabrir un daño finalizado: desde per_07 solo el coordinador de palas (pregunta 8 de la app); KEVIN lo es dentro de la prueba
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'coord_palas');
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ DECLARE d uuid := current_setting('t.abierto')::uuid; BEGIN
  UPDATE public.repair_damages SET status = 'en_proceso' WHERE id = d;
  ASSERT (SELECT finalized_by IS NULL AND finalized_at IS NULL FROM public.repair_damages WHERE id = d), 'T6 al reabrir no se borró el sello';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{}', true);
DO $$ BEGIN
  UPDATE public.repair_damages SET finalized_at = now() WHERE id = current_setting('t.abierto')::uuid;
  ASSERT (SELECT finalized_at IS NULL FROM public.repair_damages WHERE id = current_setting('t.abierto')::uuid), 'T6 un daño abierto quedó con sello';
END $$;

SELECT 'OK: todas las pruebas de app_01 (tablas existentes y configuración) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public'
              AND (c.table_name IN ('measurement_units', 'service_profiles', 'project_non_working_days')
                   OR (c.table_name = 'materials' AND c.column_name IN ('unit', 'code', 'blade_category'))
                   OR (c.table_name = 'projects_backoffice' AND c.column_name IN ('service_line', 'daily_work_minutes', 'work_weekdays', 'time_zone', 'field_app'))
                   OR (c.table_name = 'repair_damages' AND c.column_name IN ('finalized_by', 'finalized_at')))),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f')
              AND con.conrelid IN ('public.measurement_units'::regclass, 'public.service_profiles'::regclass,
                                   'public.project_non_working_days'::regclass, 'public.materials'::regclass,
                                   'public.projects_backoffice'::regclass, 'public.repair_damages'::regclass)));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
