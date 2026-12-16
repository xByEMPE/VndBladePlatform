-- Pruebas de supabase/proposals/cal_03_indicadores.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/cal_03_indicadores.sql; sed '' docker/local-db/tests/31_cal_03_indicadores.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/31_cal_03_indicadores.sql
-- DANY = Calidad · PRUEBA pasa a HSE · KEVIN pasa a hse_aux · ANNY pasa a Dirección · JOSE = personal · DEV = TI

BEGIN;

SELECT set_config('t.prueba', (SELECT user_id::text FROM public.staff_members WHERE email = 'prueba.nuevo@example.com'), true);

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key(current_setting('t.prueba')::uuid, 'hse'),
       public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'hse_aux'),
       public.set_user_role_key('77443e72-4006-4a46-97b6-67c015761db9', 'direccion');
RESET ROLE;

-- T1 estructura, privilegios y los 21 indicadores -------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['kpi_definitions', 'kpi_monthly_snapshots', 'kpi_monthly_reports', 'kpi_report_signoffs'] LOOP
    ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = ('public.' || t)::regclass), format('T1 %s sin RLS', t);
    ASSERT NOT has_table_privilege('anon', 'public.' || t, 'select'), format('T1 anon lee %s', t);
    ASSERT NOT has_table_privilege('authenticated', 'public.' || t, 'delete'), format('T1 se puede borrar en %s', t);
    ASSERT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = ('public.' || t)::regclass AND tgname = 'audit_capture_row_changes'),
           format('T1 %s sin auditoría', t);
  END LOOP;
  ASSERT NOT has_table_privilege('authenticated', 'public.kpi_report_signoffs', 'update'), 'T1 una firma se puede editar';
  ASSERT (SELECT reloptions::text FROM pg_class WHERE oid = 'public.kpi_monthly_results'::regclass) LIKE '%security_invoker=true%',
         'T1 la vista no respeta la RLS de quien consulta';
  ASSERT EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'kpi-reports' AND NOT public), 'T1 falta el bucket privado';
  ASSERT (SELECT count(*) FROM public.kpi_definitions) = 21, 'T1 no están los 21 indicadores';
  ASSERT (SELECT array_agg(code ORDER BY code) FROM public.kpi_definitions WHERE capture_mode = 'manual') = ARRAY['CAL-02', 'CAL-10', 'CAL-11'],
         'T1 los manuales no son CAL-02, CAL-10 y CAL-11 (RN-KPI-09)';
  ASSERT (SELECT multiplier FROM public.kpi_definitions WHERE code = 'SEG-03')
       = (SELECT value FROM public.business_parameters WHERE code = 'trir_base_hours'), 'T1 SEG-03 no usa la base del TRIR';
  ASSERT NOT EXISTS (SELECT 1 FROM public.kpi_definitions WHERE direction = 'mayor_mejor' AND unit = '%' AND target <> 100)
     AND NOT EXISTS (SELECT 1 FROM public.kpi_definitions WHERE code IN ('CAL-03', 'CAL-07', 'CAL-08', 'SEG-03') AND target <> 0)
     AND (SELECT target FROM public.kpi_definitions WHERE code = 'CAL-04') = 5, 'T1 las metas no son las confirmadas (RN-KPI-08)';
END $$;

-- T2 Calidad edita metas de los CAL; no código ni dirección; HSE no toca los CAL; la base del TRIR se cambia en parámetros ----
SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  UPDATE public.kpi_definitions SET warning_threshold = 80 WHERE code = 'CAL-02';
  ASSERT (SELECT warning_threshold FROM public.kpi_definitions WHERE code = 'CAL-02') = 80, 'T2 Calidad no pudo mover un umbral';
  BEGIN UPDATE public.kpi_definitions SET direction = 'menor_mejor' WHERE code = 'CAL-01';
    ASSERT false, 'T2 se cambió la dirección de un indicador';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE public.kpi_definitions SET warning_threshold = 101 WHERE code = 'CAL-01';
    ASSERT false, 'T2 un umbral por encima de la meta donde más es mejor';
  EXCEPTION WHEN check_violation THEN NULL; END;
  UPDATE public.kpi_definitions SET target = 50 WHERE code = 'SEG-04';
  ASSERT (SELECT count(*) FROM public.kpi_definitions WHERE code LIKE 'SEG-%') = 0, 'T2 Calidad ve los indicadores de HSE';
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT target FROM public.kpi_definitions WHERE code = 'SEG-04') = 100, 'T2 Calidad cambió una meta de HSE';
END $$;

SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('t.prueba'), 'email', 'prueba.nuevo@example.com', 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN UPDATE public.kpi_definitions SET multiplier = 1000000 WHERE code = 'SEG-03';
    ASSERT false, 'T2 la base del TRIR se cambió fuera de business_parameters';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  UPDATE public.kpi_definitions SET warning_threshold = 85 WHERE code = 'SEG-05';
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
UPDATE public.business_parameters SET value = 1000000 WHERE code = 'trir_base_hours';
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT multiplier FROM public.kpi_definitions WHERE code = 'SEG-03') = 1000000, 'T2 SEG-03 no siguió la base del TRIR';
  ASSERT (SELECT warning_threshold FROM public.kpi_definitions WHERE code = 'SEG-05') = 85, 'T2 HSE no pudo mover su umbral';
END $$;
UPDATE public.business_parameters SET value = 200000 WHERE code = 'trir_base_hours';

-- T3 fotos de noviembre: Calidad captura los manuales; los calculados los guarda el sistema --------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE s uuid;
BEGIN
  INSERT INTO public.kpi_monthly_snapshots (kpi_code, period_month, numerator, denominator, multiplier, target)
  VALUES ('CAL-02', '2026-11-01', 17, 20, 1, 999) RETURNING id INTO s;
  PERFORM set_config('t.snap', s::text, false);
  ASSERT (SELECT multiplier = 100 AND target = 100 AND warning_threshold = 80 AND captured_by = (SELECT auth.uid())
            FROM public.kpi_monthly_snapshots WHERE id = s), 'T3 la foto no copió meta, umbral y multiplicador del indicador';
  BEGIN INSERT INTO public.kpi_monthly_snapshots (kpi_code, period_month, numerator, denominator) VALUES ('CAL-01', '2026-11-01', 9, 10);
    ASSERT false, 'T3 se capturó a mano un indicador que se calcula';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN INSERT INTO public.kpi_monthly_snapshots (kpi_code, period_month, numerator, denominator) VALUES ('CAL-10', '2026-11-15', 1, 1);
    ASSERT false, 'T3 una foto con fecha que no es el primer día del mes';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.kpi_monthly_snapshots (kpi_code, period_month, numerator, denominator) VALUES ('CAL-02', '2026-11-01', 1, 1);
    ASSERT false, 'T3 dos fotos del mismo indicador, mes y desglose';
  EXCEPTION WHEN unique_violation THEN NULL; END;
  BEGIN UPDATE public.kpi_monthly_snapshots SET target = 50 WHERE id = s;
    ASSERT false, 'T3 se movió la meta guardada en la foto';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  UPDATE public.kpi_monthly_snapshots SET comment = 'Faltan 3 auditorías de proceso' WHERE id = s;
  INSERT INTO public.kpi_monthly_snapshots (kpi_code, period_month, numerator, denominator) VALUES ('CAL-11', '2026-11-01', 0, 0);
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN INSERT INTO public.kpi_monthly_snapshots (kpi_code, period_month, numerator, denominator) VALUES ('CAL-10', '2026-11-01', 1, 1);
    ASSERT false, 'T3 hse_aux capturó un indicador de Calidad';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- El sistema guarda los calculados (cierre del mes); octubre para el acumulado
INSERT INTO public.kpi_monthly_snapshots (kpi_code, period_month, numerator, denominator)
VALUES ('CAL-01', '2026-10-01', 10, 10), ('CAL-01', '2026-11-01', 9, 10), ('CAL-03', '2026-11-01', 0, 10),
       ('CAL-07', '2026-11-01', 1, 20), ('SEG-03', '2026-11-01', 0, 0), ('SEG-10', '2026-11-01', 24, 2);

-- T4 resultados: valor, semáforo y acumulado, cada quien su área ------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT value = 85 AND status = 'EN_ATENCION' FROM public.kpi_monthly_results WHERE kpi_code = 'CAL-02'),
         'T4 CAL-02: 17 de 20 con umbral 80 debe ser 85 en atención';
  ASSERT (SELECT value = 90 AND status = 'EN_ATENCION' AND ytd_value = 95 AND ytd_status = 'EN_ATENCION'
            FROM public.kpi_monthly_results WHERE kpi_code = 'CAL-01' AND period_month = '2026-11-01'),
         'T4 CAL-01: noviembre 90 y acumulado (10+9)/(10+10) = 95 (RN-KPI-04)';
  ASSERT (SELECT status FROM public.kpi_monthly_results WHERE kpi_code = 'CAL-03') = 'CUMPLE', 'T4 CAL-03: 0 retrabajos cumple';
  ASSERT (SELECT value = 5 AND status = 'FUERA_DE_META' FROM public.kpi_monthly_results WHERE kpi_code = 'CAL-07'),
         'T4 CAL-07: 1 queja en 20 servicios = 5 por cada 100, fuera de meta';
  ASSERT (SELECT value IS NULL AND status = 'SIN_DATOS' FROM public.kpi_monthly_results WHERE kpi_code = 'CAL-11'),
         'T4 CAL-11 sin denominador debe decir sin datos, nunca 0 (RN-KPI-03)';
  ASSERT (SELECT count(*) FROM public.kpi_monthly_results WHERE area = 'hse') = 0, 'T4 Calidad ve resultados de HSE';
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('t.prueba'), 'email', 'prueba.nuevo@example.com', 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT status FROM public.kpi_monthly_results WHERE kpi_code = 'SEG-03') = 'SIN_DATOS', 'T4 TRIR sin horas debe decir sin datos';
  ASSERT (SELECT value = 12 AND status = 'EN_ATENCION' FROM public.kpi_monthly_results WHERE kpi_code = 'SEG-10'),
         'T4 SEG-10: 24 días en 2 validaciones = 12, en atención (≤ 10 / 15)';
  ASSERT (SELECT count(*) FROM public.kpi_monthly_results WHERE area = 'calidad') = 0, 'T4 HSE ve resultados de Calidad';
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.kpi_definitions) = 0 AND (SELECT count(*) FROM public.kpi_monthly_results) = 0,
         'T4 el personal en general ve indicadores';
END $$;
RESET ROLE;

-- T5 reporte de noviembre y sus firmas: Calidad, HSE y al final Dirección --------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  INSERT INTO public.kpi_monthly_reports (period_month, key_message, relevant_facts)
  VALUES ('2026-11-01', 'Quejas fuera de meta por un cliente', 'Se abrió NC por CAL-07');
  INSERT INTO storage.objects (bucket_id, name) VALUES ('kpi-reports', '2026-11/reporte.pdf');
  INSERT INTO public.kpi_report_signoffs (period_month, role, signed_by) VALUES ('2026-11-01', 'elaboro_calidad', '77443e72-4006-4a46-97b6-67c015761db9');
  ASSERT (SELECT signed_by = (SELECT auth.uid()) FROM public.kpi_report_signoffs WHERE role = 'elaboro_calidad'),
         'T5 la firma no quedó a nombre de quien firmó';
  BEGIN INSERT INTO public.kpi_report_signoffs (period_month, role) VALUES ('2026-11-01', 'elaboro_hse');
    ASSERT false, 'T5 Calidad firmó por HSE';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN INSERT INTO public.kpi_report_signoffs (period_month, role) VALUES ('2026-11-01', 'aprobo_direccion');
    ASSERT false, 'T5 Dirección aprobó antes de que firmara HSE';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN INSERT INTO public.kpi_report_signoffs (period_month, role) VALUES ('2026-11-01', 'elaboro_hse');
    ASSERT false, 'T5 hse_aux firmó el reporte por HSE';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('t.prueba'), 'email', 'prueba.nuevo@example.com', 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
INSERT INTO public.kpi_report_signoffs (period_month, role) VALUES ('2026-11-01', 'elaboro_hse');
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  INSERT INTO public.kpi_report_signoffs (period_month, role) VALUES ('2026-11-01', 'aprobo_direccion');
  BEGIN INSERT INTO public.kpi_report_signoffs (period_month, role) VALUES ('2026-11-01', 'aprobo_direccion');
    ASSERT false, 'T5 Dirección firmó dos veces';
  EXCEPTION WHEN unique_violation THEN NULL; END;
  -- Dirección ve los dos lados, el reporte y el mes cerrado
  ASSERT (SELECT count(DISTINCT area) FROM public.kpi_monthly_results) = 2, 'T5 Dirección no ve Calidad y HSE';
  ASSERT (SELECT bool_and(month_closed) FROM public.kpi_monthly_results WHERE period_month = '2026-11-01'), 'T5 noviembre no quedó cerrado';
  ASSERT (SELECT count(*) FROM public.kpi_report_signoffs WHERE period_month = '2026-11-01') = 3, 'T5 Dirección no ve las tres firmas';
  ASSERT (SELECT count(*) FROM storage.objects WHERE bucket_id = 'kpi-reports') = 1, 'T5 Dirección no ve el PDF del reporte';
END $$;
RESET ROLE;

-- T6 mes cerrado: ni fotos ni reporte cambian por el portal; el sistema sí puede recalcular -----------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN UPDATE public.kpi_monthly_snapshots SET comment = 'otro' WHERE id = current_setting('t.snap')::uuid;
    ASSERT false, 'T6 se cambió una foto de un mes cerrado (RN-KPI-06)';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN INSERT INTO public.kpi_monthly_snapshots (kpi_code, period_month, numerator, denominator) VALUES ('CAL-10', '2026-11-01', 1, 1);
    ASSERT false, 'T6 se agregó una foto a un mes cerrado';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN UPDATE public.kpi_monthly_reports SET key_message = 'otro' WHERE period_month = '2026-11-01';
    ASSERT false, 'T6 se cambió el reporte de un mes cerrado';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  -- diciembre sigue abierto
  INSERT INTO public.kpi_monthly_snapshots (kpi_code, period_month, numerator, denominator) VALUES ('CAL-10', '2026-12-01', 1, 2);
END $$;
RESET ROLE;
UPDATE public.kpi_monthly_snapshots SET numerator = 18 WHERE id = current_setting('t.snap')::uuid;
DO $$ BEGIN
  ASSERT (SELECT numerator FROM public.kpi_monthly_snapshots WHERE id = current_setting('t.snap')::uuid) = 18,
         'T6 el sistema no pudo hacer el recálculo explícito';
END $$;

SELECT 'OK: todas las pruebas de cal_03 (indicadores) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND c.table_name IN ('kpi_definitions', 'kpi_monthly_snapshots', 'kpi_monthly_reports',
                                                                 'kpi_report_signoffs')),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f')
              AND con.conrelid IN ('public.kpi_definitions'::regclass, 'public.kpi_monthly_snapshots'::regclass,
                                   'public.kpi_monthly_reports'::regclass, 'public.kpi_report_signoffs'::regclass)));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
