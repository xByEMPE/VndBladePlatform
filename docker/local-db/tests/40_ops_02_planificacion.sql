-- Pruebas de supabase/proposals/ops_02_planificacion.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/ops_02_planificacion.sql; sed '' docker/local-db/tests/40_ops_02_planificacion.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/40_ops_02_planificacion.sql
-- ANNY = planner · DANY pasa a planner de palas · KEVIN pasa a coordinador de palas · PRUEBA = supervisor · JOSE = técnico

BEGIN;

SELECT set_config('t.proy', (SELECT id::text FROM public.projects_backoffice WHERE service_line = 'PALAS' ORDER BY id LIMIT 1), true),  -- su línea (per_07)
       set_config('t.prueba', (SELECT user_id::text FROM public.staff_members WHERE email = 'prueba.nuevo@example.com'), true);

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key('77443e72-4006-4a46-97b6-67c015761db9', 'planner_palas'),
       public.set_user_role_key('21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9', 'planner_palas'),
       public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'coord_palas');
RESET ROLE;

-- T1 estructura y privilegios ------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.planning_drafts'::regclass)
     AND (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.planning_versions'::regclass), 'T1 tablas sin RLS';
  ASSERT NOT has_table_privilege('anon', 'public.planning_versions', 'select'), 'T1 anon lee las versiones';
  ASSERT NOT has_table_privilege('authenticated', 'public.planning_versions', 'insert')
     AND NOT has_table_privilege('authenticated', 'public.planning_versions', 'update')
     AND NOT has_table_privilege('authenticated', 'public.planning_versions', 'delete'), 'T1 las versiones se tocan sin las funciones';
  ASSERT NOT has_function_privilege('authenticated', 'private.purge_planning_versions()', 'execute'), 'T1 cualquiera puede purgar versiones';
END $$;

-- T2 borrador de una sola persona; confirmar crea versiones ---------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE p uuid := current_setting('t.proy')::uuid; v integer;
BEGIN
  INSERT INTO public.planning_drafts (project_id, snapshot, saved_by) VALUES (p, '{"turbinas": 10}', '21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9');
  ASSERT (SELECT saved_by = (SELECT auth.uid()) FROM public.planning_drafts WHERE project_id = p), 'T2 no quedó de quién es el borrador';
  UPDATE public.planning_drafts SET snapshot = '{"turbinas": 12}' WHERE project_id = p;
  BEGIN UPDATE public.planning_drafts SET snapshot = '[1, 2]' WHERE project_id = p;
    ASSERT false, 'T2 un borrador que no es un objeto JSON';
  EXCEPTION WHEN check_violation THEN NULL; END;
  v := public.confirm_planning(p);
  ASSERT v = 1 AND NOT EXISTS (SELECT 1 FROM public.planning_drafts WHERE project_id = p)
     AND (SELECT snapshot ->> 'turbinas' FROM public.planning_versions WHERE project_id = p AND version_no = 1) = '12',
         'T2 confirmar no creó la versión 1 con el borrador';
  INSERT INTO public.planning_drafts (project_id, snapshot, saved_by) VALUES (p, '{"turbinas": 15}', (SELECT auth.uid()));
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE p uuid := current_setting('t.proy')::uuid;
BEGIN
  BEGIN UPDATE public.planning_drafts SET snapshot = '{"turbinas": 99}' WHERE project_id = p;
    ASSERT false, 'T2 otra planner cambió el borrador ajeno (RN-SRV-06)';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN INSERT INTO public.planning_drafts (project_id, snapshot, saved_by) VALUES (p, '{}', (SELECT auth.uid()));
    ASSERT false, 'T2 dos borradores del mismo proyecto';
  EXCEPTION WHEN unique_violation THEN NULL; END;
  BEGIN PERFORM public.confirm_planning(p);
    ASSERT false, 'T2 otra planner confirmó el borrador ajeno';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  DELETE FROM public.planning_drafts WHERE project_id = p;
  ASSERT EXISTS (SELECT 1 FROM public.planning_drafts WHERE project_id = p), 'T2 otra planner descartó un borrador reciente';
END $$;
RESET ROLE;

-- T3 restaurar: no con borrador abierto; crea versión nueva --------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN PERFORM public.restore_planning_version(current_setting('t.proy')::uuid, 1);
    ASSERT false, 'T3 se restauró con un borrador abierto';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.confirm_planning(current_setting('t.proy')::uuid);
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE p uuid := current_setting('t.proy')::uuid; v integer;
BEGIN
  v := public.restore_planning_version(p, 1);
  ASSERT v = 3 AND (SELECT restored_from = 1 AND snapshot ->> 'turbinas' = '12' AND created_by = (SELECT auth.uid())
                      FROM public.planning_versions WHERE project_id = p AND version_no = 3),
         'T3 restaurar no creó la versión 3 copiada de la 1';
  BEGIN PERFORM public.restore_planning_version(p, 9);
    ASSERT false, 'T3 se restauró una versión que no existe';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('t.prueba'), 'email', 'prueba.nuevo@example.com', 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN PERFORM public.restore_planning_version(current_setting('t.proy')::uuid, 1);
    ASSERT false, 'T3 el supervisor restauró (solo planners y coordinador de palas)';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  ASSERT (SELECT count(*) FROM public.planning_versions WHERE project_id = current_setting('t.proy')::uuid) = 3, 'T3 el supervisor no consulta las versiones';
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN INSERT INTO public.planning_drafts (project_id, snapshot, saved_by) VALUES (current_setting('t.proy')::uuid, '{}', (SELECT auth.uid()));
    ASSERT false, 'T3 un técnico abrió un borrador de planificación';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T4 borrador abandonado: después de 24 horas otro lo puede descartar ---------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
INSERT INTO public.planning_drafts (project_id, snapshot, saved_by) VALUES (current_setting('t.proy')::uuid, '{"turbinas": 20}', '21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9');
RESET ROLE;
UPDATE public.planning_drafts SET saved_at = now() - interval '25 hours' WHERE project_id = current_setting('t.proy')::uuid;
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  DELETE FROM public.planning_drafts WHERE project_id = current_setting('t.proy')::uuid;
  ASSERT NOT EXISTS (SELECT 1 FROM public.planning_drafts WHERE project_id = current_setting('t.proy')::uuid),
         'T4 no se pudo descartar un borrador abandonado';
END $$;
RESET ROLE;

-- T5 retención: se borran las versiones de más de 3 meses, nunca la vigente ---------------------------------------------------
UPDATE public.planning_versions SET created_at = now() - interval '4 months' WHERE project_id = current_setting('t.proy')::uuid;
DO $$
DECLARE n integer;
BEGIN
  n := private.purge_planning_versions();
  ASSERT (SELECT array_agg(version_no ORDER BY version_no) FROM public.planning_versions WHERE project_id = current_setting('t.proy')::uuid) = ARRAY[3],
         'T5 la retención no dejó solo la versión vigente';
END $$;

-- T6 el cliente no ve la planificación --------------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","email":"demo@vindgroup.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.planning_versions) + (SELECT count(*) FROM public.planning_drafts) = 0, 'T6 el cliente ve la planificación';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de ops_02 (planificación) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND c.table_name IN ('planning_drafts', 'planning_versions')),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f')
              AND con.conrelid IN ('public.planning_drafts'::regclass, 'public.planning_versions'::regclass)));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
