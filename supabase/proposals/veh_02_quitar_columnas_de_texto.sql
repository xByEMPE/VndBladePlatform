-- veh_02_quitar_columnas_de_texto.sql  (APLICADO en avances-norm-db el 2026-12-16; pruebas 18 a 41 en verde)
-- Limpieza, paso 1 de 3: quitar de vehicles las 5 columnas de texto que reemplazó veh_01. docs/MODELO_DATOS_PORTAL.md §4
-- (vehicles: − brand, model, insurance, maintenance, circulation_card) y final_spec.mjs (DROP_COLUMNS).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • Quita vehicles.brand y vehicles.model (ahora vehicle_model_id → vehicle_models), vehicles.insurance (ahora
--     vehicle_insurance_policies), vehicles.maintenance (ahora vehicle_services) y vehicles.circulation_card (ahora
--     vehicle_documents con tipo tarjeta_circulacion).
--   • Antes de quitarlas confirma que siguen vacías (hoy hay 0 vehículos) y que nada en la base depende de ellas.
--
-- Por qué ya se puede: el front no las usa (el registro «Vehículos» del portal todavía muestra el estado vacío), ninguna
-- vista, función, política ni función edge las menciona, y no tienen datos que migrar.
--
-- Pruebas: docker/local-db/tests/41_veh_02_quitar_columnas_de_texto.sql

BEGIN;

-- 1) Seguro: sin datos y sin dependencias -------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.vehicles
                      WHERE num_nonnulls(brand, model, insurance, maintenance, circulation_card) > 0),
         'Hay vehículos con datos en las columnas de texto: migrarlos antes de quitarlas';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_depend d JOIN pg_attribute a ON a.attrelid = d.refobjid AND a.attnum = d.refobjsubid
                      WHERE d.refobjid = 'public.vehicles'::regclass AND d.deptype = 'n'
                        AND a.attname IN ('brand', 'model', 'insurance', 'maintenance', 'circulation_card')),
         'Algo en la base depende de las columnas de texto de vehicles';
END $$;

-- 2) Quitar las columnas ----------------------------------------------------------------------------------------------
ALTER TABLE public.vehicles
  DROP COLUMN brand,
  DROP COLUMN model,
  DROP COLUMN insurance,
  DROP COLUMN maintenance,
  DROP COLUMN circulation_card;

COMMIT;

-- Reversa (solo Docker; las columnas vuelven vacías):
-- BEGIN;
--   ALTER TABLE public.vehicles ADD COLUMN brand text, ADD COLUMN model text, ADD COLUMN insurance text,
--     ADD COLUMN maintenance text, ADD COLUMN circulation_card text;
-- COMMIT;
