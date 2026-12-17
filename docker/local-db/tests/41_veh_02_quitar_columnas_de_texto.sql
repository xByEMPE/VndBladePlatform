-- Pruebas de supabase/proposals/veh_02_quitar_columnas_de_texto.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/veh_02_quitar_columnas_de_texto.sql; sed '' docker/local-db/tests/41_veh_02_quitar_columnas_de_texto.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/41_veh_02_quitar_columnas_de_texto.sql
-- KEVIN pasa a Gestor documental (escribe vehículos desde per_04) · JOSE = técnico

BEGIN;

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'gestor_doc');
RESET ROLE;

-- T1 las 5 columnas ya no están; las que siguen, sí ------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'vehicles'
                        AND column_name IN ('brand', 'model', 'insurance', 'maintenance', 'circulation_card')),
         'T1 siguen columnas de texto en vehicles';
  ASSERT (SELECT array_agg(column_name::text ORDER BY column_name) FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = 'vehicles')
       = ARRAY['created_at', 'drivetrain', 'id', 'license_plate', 'operational_status', 'rental_company_id', 'updated_at',
               'vehicle_model_id', 'year'], 'T1 vehicles no quedó con sus 9 columnas';
END $$;

-- T2 el registro de vehículos sigue funcionando con el modelo nuevo ----------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE m uuid; v uuid;
BEGIN
  INSERT INTO public.vehicle_models (brand, model, service_interval_km, service_interval_months) VALUES ('Nissan', 'NP300', 10000, 6) RETURNING id INTO m;
  INSERT INTO public.vehicles (license_plate, vehicle_model_id, year, drivetrain) VALUES ('PRB-101', m, 2023, '4x4') RETURNING id INTO v;
  ASSERT (SELECT model_brand = 'Nissan' AND model_name = 'NP300' AND available FROM public.vehicle_status WHERE vehicle_id = v),
         'T2 el estado del vehículo no muestra marca y modelo del catálogo';
END $$;
RESET ROLE;

SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  -- per_08: el técnico ve solo la camioneta asignada a su equipo; PRB-101 no está asignado
  ASSERT (SELECT count(*) FROM public.vehicle_status WHERE license_plate = 'PRB-101') = 0, 'T2 el técnico ve un vehículo que no es de su equipo';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de veh_02 (quitar columnas de texto) pasaron' AS resultado;

ROLLBACK;
