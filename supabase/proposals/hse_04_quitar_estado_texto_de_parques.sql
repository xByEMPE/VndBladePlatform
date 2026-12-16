-- hse_04_quitar_estado_texto_de_parques.sql  (APLICADO en avances-norm-db 2026-12-16; pruebas 18 a 42 en verde)
-- Limpieza, paso 2 de 3: quitar wind_farms.state (texto). El estado del parque vive en wind_farms.state_code → mx_states
-- desde hse_02. docs/MODELO_DATOS_PORTAL.md §4 (wind_farms: − state) y final_spec.mjs (DROP_COLUMNS).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • Quita la sincronización texto ↔ clave que puso hse_02 mientras el front escribía el texto: la guarda de wind_farms se
--     queda solo con su otra regla (quien solo escribe en HSE solo cambia el hospital del parque).
--   • Quita private.mx_state_code (solo la usaba esa sincronización) y la columna wind_farms.state.
--
-- Por qué ya se puede: el front de parques ya guarda state_code (lista de los 32 estados) y lee el nombre del catálogo
-- (...mx_states(state:name)); la app de campo solo lee el nombre del parque; ninguna vista, función ni función edge usa
-- el texto; los 79 parques tienen su clave.
--
-- Pruebas: docker/local-db/tests/42_hse_04_quitar_estado_texto_de_parques.sql (y la 34, que ya no usa el texto)

BEGIN;

-- 1) Seguro: ningún parque se queda sin estado y nada depende del texto ------------------------------------------------
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.wind_farms WHERE state IS NOT NULL AND state_code IS NULL),
         'Hay parques con estado en texto sin clave: ligarlos antes de quitar la columna';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_depend d JOIN pg_attribute a ON a.attrelid = d.refobjid AND a.attnum = d.refobjsubid
                      WHERE d.refobjid = 'public.wind_farms'::regclass AND d.deptype = 'n' AND a.attname = 'state'),
         'Algo en la base depende de wind_farms.state';
END $$;

-- 2) La guarda de wind_farms ya sin sincronización ---------------------------------------------------------------------
DROP TRIGGER wind_farms_guard_state ON public.wind_farms;

CREATE OR REPLACE FUNCTION private.guard_wind_farm() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  -- Quien solo escribe en HSE (sin el registro de parques) solo liga el hospital del parque (hse_02, D3)
  IF current_user = 'authenticated' AND NOT (SELECT private.can_access_registry('pe'))
     AND (to_jsonb(NEW) - 'nearest_hospital_id') IS DISTINCT FROM (to_jsonb(OLD) - 'nearest_hospital_id') THEN
    RAISE EXCEPTION 'HSE solo liga el hospital del parque' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER wind_farms_guard BEFORE UPDATE ON public.wind_farms
  FOR EACH ROW EXECUTE FUNCTION private.guard_wind_farm();

DROP FUNCTION private.mx_state_code(text);

-- 3) Quitar la columna --------------------------------------------------------------------------------------------------
ALTER TABLE public.wind_farms DROP COLUMN state;

COMMIT;

-- Reversa (solo Docker): volver a crear la columna y llenarla del catálogo; la sincronización es la de hse_02.
-- BEGIN;
--   ALTER TABLE public.wind_farms ADD COLUMN state text;
--   UPDATE public.wind_farms w SET state = s.name FROM public.mx_states s WHERE s.code = w.state_code;
-- COMMIT;
