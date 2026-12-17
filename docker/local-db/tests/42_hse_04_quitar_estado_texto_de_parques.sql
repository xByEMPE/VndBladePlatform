-- Pruebas de supabase/proposals/hse_04_quitar_estado_texto_de_parques.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/hse_04_quitar_estado_texto_de_parques.sql; sed '' docker/local-db/tests/42_hse_04_quitar_estado_texto_de_parques.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/42_hse_04_quitar_estado_texto_de_parques.sql
-- DEV = TI (registro de parques) · FER simula un HSE sin registro (paso 4) · JOSE = técnico

BEGIN;

SELECT set_config('t.parque', (SELECT id::text FROM public.wind_farms ORDER BY id LIMIT 1), true);

-- T1 la columna de texto y la sincronización ya no están ---------------------------------------------------------------------
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'wind_farms'
                        AND column_name = 'state'), 'T1 sigue wind_farms.state';
  ASSERT to_regprocedure('private.mx_state_code(text)') IS NULL, 'T1 sigue la función de sincronización';
  -- hse_05: la guarda del parque solo servía para que HSE ligara el hospital; se fue con los hospitales
  ASSERT NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = 'public.wind_farms'::regclass
                      AND tgname IN ('wind_farms_guard', 'wind_farms_guard_state')), 'T1 sigue una guarda vieja de parques';
  ASSERT NOT EXISTS (SELECT 1 FROM public.wind_farms WHERE state_code IS NULL), 'T1 un parque quedó sin estado';
END $$;

-- T2 el registro de parques cambia el estado por clave (el hospital del parque se quitó en hse_05) --------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE w uuid := current_setting('t.parque')::uuid;
BEGIN
  UPDATE public.wind_farms SET state_code = 'OAX', city = 'Juchitán' WHERE id = w;
  ASSERT (SELECT state_code = 'OAX' FROM public.wind_farms WHERE id = w), 'T2 TI no pudo cambiar el estado del parque';
END $$;
RESET ROLE;


-- T3 la zona del proyecto sigue saliendo del estado del parque ----------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT private.project_zone(p.id) FROM public.projects_backoffice p
           WHERE p.wind_farm_id = current_setting('t.parque')::uuid LIMIT 1) IS NOT DISTINCT FROM
         (CASE WHEN EXISTS (SELECT 1 FROM public.projects_backoffice p WHERE p.wind_farm_id = current_setting('t.parque')::uuid)
               THEN 'sur' END), 'T3 la zona del proyecto no sale del estado del parque (Oaxaca = Sur)';
END $$;

SELECT 'OK: todas las pruebas de hse_04 (quitar estado en texto de parques) pasaron' AS resultado;

ROLLBACK;
