-- Pruebas de supabase/proposals/hse_07_articulos_hse_en_el_inventario.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/hse_07_articulos_hse_en_el_inventario.sql; sed '' docker/local-db/tests/72_hse_07_articulos_hse_en_el_inventario.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/72_hse_07_articulos_hse_en_el_inventario.sql
-- JOSE = técnico de un equipo (da de alta artículos desde la app). El inventario se registra como postgres (portal).

BEGIN;

SELECT set_config('t.p', (SELECT t.project_id::text FROM public.project_teams t WHERE t.is_active ORDER BY t.project_id LIMIT 1), true);
SELECT set_config('t.eq', (SELECT id::text FROM public.project_teams WHERE project_id = current_setting('t.p')::uuid AND is_active ORDER BY id LIMIT 1), true),
       set_config('t.jose', (SELECT id::text FROM public.collaborators WHERE user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64'), true);
INSERT INTO public.project_technicians (project_id, collaborator_id, team_id, is_active)
VALUES (current_setting('t.p')::uuid, current_setting('t.jose')::uuid, current_setting('t.eq')::uuid, true)
ON CONFLICT (project_id, collaborator_id) DO UPDATE SET team_id = EXCLUDED.team_id, is_active = true;

-- Inventario del portal antes de que la app reporte: un extintor y una camioneta
INSERT INTO public.equipment (id, equipment_type_code, internal_code, expires_on)
VALUES ('aaaaaaaa-0000-5000-8000-0000000072e1', 'extintor_pqs', 'EXT-001', current_date + 200);
INSERT INTO public.vehicles (id, license_plate) VALUES ('aaaaaaaa-0000-5000-8000-0000000072c1', 'ABC-123');

-- T1 estructura ------------------------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT EXISTS (SELECT 1 FROM public.equipment_types WHERE code = 'cuerda' AND area = 'hse'), 'T1 falta el tipo cuerda';
  ASSERT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_name = 'hse_assets' AND column_name = 'equipment_id'),
         'T1 falta hse_assets.equipment_id';
END $$;

-- T2 la app da de alta artículos: los que ya están en el inventario se ligan solos ------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
INSERT INTO public.hse_assets (id, kind, code) VALUES (NULL, 'EXTINTOR', 'ext 001'), (NULL, 'VEHICULO', 'abc123'),
                                                      (NULL, 'CUERDA', 'CU-77'), (NULL, 'BOTIQUIN', 'BOT-9');
DO $$ BEGIN
  ASSERT (SELECT equipment_id FROM public.hse_assets WHERE kind = 'EXTINTOR' AND code = 'ext 001') = 'aaaaaaaa-0000-5000-8000-0000000072e1',
         'T2 el extintor de la app no se ligó al del inventario';
  ASSERT (SELECT vehicle_id FROM public.hse_assets WHERE kind = 'VEHICULO' AND code = 'abc123') = 'aaaaaaaa-0000-5000-8000-0000000072c1',
         'T2 la camioneta de la app no se ligó por sus placas';
  ASSERT (SELECT equipment_id IS NULL FROM public.hse_assets WHERE kind = 'CUERDA'), 'T2 la cuerda no debía tener pareja todavía';
  ASSERT (SELECT count(*) FILTER (WHERE linked) || '/' || count(*) FROM public.hse_asset_inventory
           WHERE code IN ('ext 001', 'abc123', 'CU-77', 'BOT-9')) = '2/4', 'T2 la vista debía mostrar 2 ligados de 4';
END $$;
RESET ROLE;

-- T3 el portal registra después la cuerda (por su serie) y el botiquín: se ligan solos ---------------------------------------
INSERT INTO public.equipment (id, equipment_type_code, internal_code, serial_number)
VALUES ('aaaaaaaa-0000-5000-8000-0000000072e2', 'cuerda', 'CUE-INT-1', 'cu77'),
       ('aaaaaaaa-0000-5000-8000-0000000072e3', 'botiquin', 'BOT 9', NULL);
DO $$ BEGIN
  ASSERT (SELECT equipment_id FROM public.hse_assets WHERE kind = 'CUERDA' AND code = 'CU-77') = 'aaaaaaaa-0000-5000-8000-0000000072e2',
         'T3 la cuerda no se ligó por su número de serie';
  ASSERT (SELECT equipment_id FROM public.hse_assets WHERE kind = 'BOTIQUIN' AND code = 'BOT-9') = 'aaaaaaaa-0000-5000-8000-0000000072e3',
         'T3 el botiquín no se ligó por su código interno';
  ASSERT (SELECT bool_and(linked) FROM public.hse_asset_inventory WHERE code IN ('ext 001', 'abc123', 'CU-77', 'BOT-9')),
         'T3 quedaron artículos sin ligar';
END $$;

-- T4 un vehículo no se liga a un equipo; un extintor no se liga a un equipo de otro tipo ------------------------------------
DO $$ BEGIN
  BEGIN
    UPDATE public.hse_assets SET equipment_id = 'aaaaaaaa-0000-5000-8000-0000000072e1' WHERE kind = 'VEHICULO' AND code = 'abc123';
    ASSERT false, 'T4 un vehículo quedó ligado a un equipo';
  EXCEPTION WHEN check_violation THEN NULL; END;
  INSERT INTO public.equipment (id, equipment_type_code, internal_code) VALUES ('aaaaaaaa-0000-5000-8000-0000000072e4', 'eslinga', 'ESL-5');
  INSERT INTO public.hse_assets (id, kind, code) VALUES (NULL, 'EXTINTOR', 'ESL-5');
  ASSERT (SELECT equipment_id IS NULL FROM public.hse_assets WHERE kind = 'EXTINTOR' AND code = 'ESL-5'),
         'T4 un extintor se ligó a una eslinga';
END $$;

SELECT 'OK: todas las pruebas de hse_07 (artículos HSE en el inventario) pasaron' AS resultado;

ROLLBACK;
