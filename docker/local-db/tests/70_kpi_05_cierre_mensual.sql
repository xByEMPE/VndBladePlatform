-- Pruebas de supabase/proposals/kpi_05_cierre_mensual.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/kpi_05_cierre_mensual.sql; sed '' docker/local-db/tests/70_kpi_05_cierre_mensual.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/70_kpi_05_cierre_mensual.sql
-- Mes de prueba: enero de 2001 (sin datos reales). dev.local = TI (quality:write y hse:write) · KEVIN = Calidad (solo quality)
-- · JOSE = técnico.

BEGIN;

-- Un proyecto que terminó tarde en enero de 2001 (CAL-01 = 0 %, fuera de meta) y CAL-02 capturado en 50 % (fuera de meta)
SELECT set_config('t.p', (SELECT id::text FROM public.projects_backoffice ORDER BY id LIMIT 1), true);
SET LOCAL session_replication_role = replica;
UPDATE public.projects_backoffice SET status = 'finalizado', start_date = '2000-12-01', actual_start_date = '2000-12-01',
       end_date = '2001-01-10', actual_end_date = '2001-01-15' WHERE id = current_setting('t.p')::uuid;
SET LOCAL session_replication_role = origin;
INSERT INTO public.kpi_monthly_snapshots (kpi_code, period_month, numerator, denominator, computed_at)
VALUES ('CAL-02', '2001-01-01', 10, 20, now());
SELECT set_config('request.jwt.claims', '{"sub":"0c1c7b06-22c7-4140-bf16-24e2837ceca5","email":"enrique.hernandez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'quality');
RESET ROLE;

-- T1 TI cierra enero de Calidad: foto de los 8 calculados y NC en borrador por los 2 fuera de meta ---------------------------
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE cierre1 AS SELECT * FROM public.kpi_close_month('2001-01-01', 'calidad');
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM cierre1) = 9, 'T1 deben salir los 8 calculados de Calidad y CAL-02 capturado';
  ASSERT (SELECT status = 'FUERA_DE_META' AND value = 0 AND nc_folio LIKE 'NC-CAL-%' FROM cierre1 WHERE indicator = 'CAL-01'),
         'T1 CAL-01 en 0 % no generó su NC';
  ASSERT (SELECT status = 'FUERA_DE_META' AND value = 50 AND nc_folio IS NOT NULL FROM cierre1 WHERE indicator = 'CAL-02'),
         'T1 CAL-02 capturado en 50 % no generó su NC';
  ASSERT (SELECT count(*) FROM cierre1 WHERE nc_folio IS NOT NULL) = 2, 'T1 solo los fuera de meta llevan NC';
  ASSERT (SELECT status FROM cierre1 WHERE indicator = 'CAL-04') = 'SIN_DATOS', 'T1 CAL-04 sin calificaciones dice sin datos';
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.kpi_monthly_snapshots s JOIN public.kpi_definitions d ON d.code = s.kpi_code
           WHERE s.period_month = '2001-01-01' AND d.area = 'calidad' AND d.capture_mode = 'calculado'
             AND s.company_id IS NULL AND s.wind_farm_id IS NULL AND s.service_id IS NULL) = 8, 'T1 faltan fotos de los calculados';
  ASSERT (SELECT target = 100 AND warning_threshold = 90 AND multiplier = 100 AND captured_by = '00000000-0000-4000-8000-00000000d001'
            AND comment IS NULL
            FROM public.kpi_monthly_snapshots WHERE kpi_code = 'CAL-01' AND period_month = '2001-01-01'
             AND company_id IS NULL AND wind_farm_id IS NULL AND service_id IS NULL), 'T1 la foto no congeló meta, umbral y quién cerró';
  ASSERT (SELECT area = 'calidad' AND origin_code = 'interna' AND description LIKE '[CAL-01 2001-01]%' AND closed_at IS NULL
            FROM public.nonconformities WHERE kpi_code = 'CAL-01'), 'T1 la NC no quedó en borrador del área ligada al indicador';
END $$;

-- T2 cerrar otra vez es recálculo: pide motivo y no duplica la NC ---------------------------------------------------------
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN
    PERFORM * FROM public.kpi_close_month('2001-01-01', 'calidad');
    ASSERT false, 'T2 se recalculó sin motivo';
  EXCEPTION WHEN check_violation THEN NULL; END;
  PERFORM * FROM public.kpi_close_month('2001-01-01', 'calidad', 'Se corrigió la fecha de término del proyecto');
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.nonconformities WHERE description LIKE '[CAL-01 2001-01]%') = 1, 'T2 el recálculo duplicó la NC';
  ASSERT (SELECT comment LIKE 'Recálculo: Se corrigió%' FROM public.kpi_monthly_snapshots WHERE kpi_code = 'CAL-01'
           AND period_month = '2001-01-01' AND company_id IS NULL AND wind_farm_id IS NULL AND service_id IS NULL),
         'T2 el recálculo no dejó su motivo';
END $$;

-- T3 reglas: mes que aún no se habilita, área ajena y técnico -------------------------------------------------------------
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN
    PERFORM * FROM public.kpi_close_month(date_trunc('month', current_date)::date, 'calidad');
    ASSERT false, 'T3 se cerró el mes en curso antes del día 7 del siguiente';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN
    PERFORM * FROM public.kpi_close_month('2001-01-01', 'hse');
    ASSERT false, 'T3 Calidad cerró los indicadores de HSE';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN
    PERFORM * FROM public.kpi_close_month('2001-01-01', 'calidad', 'Intento de un técnico');
    ASSERT false, 'T3 un técnico cerró el mes';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de kpi_05 (cierre mensual) pasaron' AS resultado;

ROLLBACK;
