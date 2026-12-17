-- hse_05_zonas_norte_y_sin_hospital.sql  (APLICADO en avances-norm-db 2026-12-17; pruebas 18 a 58 en verde)
-- Dos decisiones del usuario (16 y 17-dic):
--   • Jalisco, Querétaro y Guanajuato son zona Norte (RN-HSE-14, P4). Estaban en Sur por la regla provisional de la
--     latitud de la capital. Cambia la zona de sus 4 parques (Jalisco 2, Querétaro 1, Guanajuato 1): visitas del Calendario
--     SST y asignación de vehículos.
--   • El hospital IMSS por parque queda fuera de alcance (RN-HSE-15 «no aplica», validación del 17-dic): se borran la tabla
--     hospitals (sin datos), wind_farms.nearest_hospital_id y lo que dejaba a HSE ligarlo (política y guarda del parque).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Pruebas: docker/local-db/tests/58_hse_05_zonas_norte_y_sin_hospital.sql

BEGIN;

-- 1) Zonas -------------------------------------------------------------------------------------------------------------
UPDATE public.mx_states SET zone_code = 'norte' WHERE code IN ('GUA', 'JAL', 'QUE');

-- 2) Hospital IMSS fuera de alcance -----------------------------------------------------------------------------------
DROP POLICY wind_farms_hospital_update ON public.wind_farms;   -- HSE solo podía tocar el hospital del parque
DROP TRIGGER wind_farms_guard ON public.wind_farms;
DROP FUNCTION private.guard_wind_farm();
ALTER TABLE public.wind_farms DROP COLUMN nearest_hospital_id;
DROP TABLE public.hospitals;

-- 3) Seguro -----------------------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.mx_states WHERE code IN ('GUA', 'JAL', 'QUE') AND zone_code = 'norte') = 3,
         'hse_05: los tres estados no quedaron en Norte';
  ASSERT to_regclass('public.hospitals') IS NULL, 'hse_05: sigue la tabla de hospitales';
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'wind_farms'
                      AND column_name = 'nearest_hospital_id'), 'hse_05: sigue el hospital del parque';
END $$;

COMMIT;

-- Reversa (solo Docker): UPDATE public.mx_states SET zone_code = 'sur' WHERE code IN ('GUA', 'JAL', 'QUE'); y recrear
-- hospitals, wind_farms.nearest_hospital_id, private.guard_wind_farm con su disparador y la política
-- wind_farms_hospital_update desde hse_02.
