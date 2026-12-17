-- Pruebas de supabase/proposals/hse_05_zonas_norte_y_sin_hospital.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/hse_05_zonas_norte_y_sin_hospital.sql; sed '' docker/local-db/tests/58_hse_05_zonas_norte_y_sin_hospital.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/58_hse_05_zonas_norte_y_sin_hospital.sql

BEGIN;

-- T1 los parques de Jalisco, Querétaro y Guanajuato quedan en Norte ---------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT bool_and(zone_code = 'norte') FROM public.mx_states WHERE code IN ('GUA', 'JAL', 'QUE')), 'T1 un estado no está en Norte';
  ASSERT (SELECT count(*) FROM public.wind_farms w JOIN public.mx_states s ON s.code = w.state_code
           WHERE s.code IN ('GUA', 'JAL', 'QUE') AND s.zone_code = 'norte') = 4, 'T1 no son 4 los parques que pasan a Norte';
  ASSERT (SELECT zone_code FROM public.mx_states WHERE code = 'OAX') = 'sur', 'T1 se movió un estado que no tocaba';
END $$;

-- T2 los proyectos de Jalisco quedan en Norte (de ahí toman su zona las visitas del Calendario SST y los vehículos) -----------
DO $$
DECLARE p uuid;
BEGIN
  SELECT pb.id INTO p FROM public.projects_backoffice pb JOIN public.wind_farms w ON w.id = pb.wind_farm_id
   WHERE w.state_code = 'JAL' ORDER BY pb.id LIMIT 1;
  ASSERT p IS NOT NULL, 'T2 no hay proyectos en Jalisco para probar';
  ASSERT private.project_zone(p) = 'norte', 'T2 un proyecto de Jalisco no quedó en Norte';
END $$;

-- T3 ya no hay hospital por parque ---------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT to_regclass('public.hospitals') IS NULL, 'T3 sigue la tabla de hospitales';
  ASSERT to_regprocedure('private.guard_wind_farm()') IS NULL, 'T3 sigue la guarda del hospital';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = 'wind_farms' AND policyname = 'wind_farms_hospital_update'),
         'T3 sigue la política del hospital';
END $$;

SELECT 'OK: todas las pruebas de hse_05 (zonas Norte y sin hospital) pasaron' AS resultado;

ROLLBACK;
