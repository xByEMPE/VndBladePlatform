-- hse_07_articulos_hse_en_el_inventario.sql  (APLICADO 2026-12-17 en avances-norm-db; regresión 18–72 en verde)
-- P-13 del documento de indicadores (17-dic): un solo inventario. Vehículos, extintores, botiquines y cuerdas viven en el
-- inventario del portal (vehicles y equipment); el artículo que da de alta la app (hse_assets, con id UUIDv5 de tipo y código)
-- apunta a ellos en lugar de ser una lista aparte. Así SEG-01 (checklists esperados por artículo) y SEG-09 (revisiones de
-- equipos de emergencia) hablan de los mismos artículos.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   1 Tipo de equipo nuevo «cuerda» (Cuerda de trabajo, área HSE, con vencimiento por vida útil y revisión mensual).
--   2 hse_assets.equipment_id → equipment (extintor, botiquín o cuerda); el vehículo sigue en hse_assets.vehicle_id.
--   3 Liga automática por código normalizado (mayúsculas, sin espacios ni guiones, la misma regla del id de la app):
--        VEHICULO → vehicles.license_plate · EXTINTOR → equipment de tipo extintor_pqs o extintor_co2 (código interno)
--        BOTIQUIN → botiquin o kit_salud (código interno) · CUERDA → cuerda (número de serie o código interno).
--      En los dos sentidos: al dar de alta el artículo desde la app, o al registrar después el equipo o el vehículo en el
--      portal. Si HSE liga a mano un artículo, la liga automática no lo cambia.
--   4 Vista hse_asset_inventory: cada artículo de la app con su equipo o vehículo del inventario y si ya está ligado
--      (para que HSE corrija los que no encontraron pareja).
--   La app no cambia: sigue mandando tipo y código.
--
-- Pruebas: docker/local-db/tests/72_hse_07_articulos_hse_en_el_inventario.sql

BEGIN;

DO $$ BEGIN
  IF to_regclass('public.hse_assets') IS NULL THEN RAISE EXCEPTION 'Falta hse_06'; END IF;
END $$;

-- 1) Tipo de equipo «cuerda» ----------------------------------------------------------------------------------------------------
INSERT INTO public.equipment_types (code, name, area, tracks_expiry, inspection_interval_months, service_interval_months)
VALUES ('cuerda', 'Cuerda de trabajo', 'hse', true, 1, NULL);

-- 2) Liga al inventario --------------------------------------------------------------------------------------------------------
ALTER TABLE public.hse_assets ADD COLUMN equipment_id uuid REFERENCES public.equipment (id) ON DELETE SET NULL;
ALTER TABLE public.hse_assets ADD CONSTRAINT hse_assets_equipment_not_vehicle CHECK (equipment_id IS NULL OR kind <> 'VEHICULO');
CREATE INDEX hse_assets_equipment_id_idx ON public.hse_assets (equipment_id);
CREATE INDEX hse_assets_vehicle_id_idx ON public.hse_assets (vehicle_id);
COMMENT ON COLUMN public.hse_assets.equipment_id IS 'Equipo del inventario (extintor, botiquín o cuerda). Se liga solo por código (hse_07); HSE puede ligarlo a mano.';

-- 3) Liga automática ----------------------------------------------------------------------------------------------------------
CREATE FUNCTION private.hse_code_norm(p text) RETURNS text
LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$ SELECT upper(regexp_replace(p, '[[:space:]-]', '', 'g')); $$;

-- Tipos del inventario que corresponden a cada tipo de artículo de la app
CREATE FUNCTION private.hse_kind_types(p_kind text) RETURNS text[]
LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT CASE p_kind WHEN 'EXTINTOR' THEN ARRAY['extintor_pqs', 'extintor_co2']
                     WHEN 'BOTIQUIN' THEN ARRAY['botiquin', 'kit_salud']
                     WHEN 'CUERDA' THEN ARRAY['cuerda'] ELSE ARRAY[]::text[] END;
$$;

-- Al dar de alta (o cambiar) un artículo de la app, busca su pareja en el inventario si no la tiene
CREATE FUNCTION private.hse_asset_link() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_code text := private.hse_code_norm(NEW.code);
BEGIN
  IF NEW.kind = 'VEHICULO' THEN
    IF NEW.vehicle_id IS NULL THEN
      NEW.vehicle_id := (SELECT v.id FROM public.vehicles v WHERE private.hse_code_norm(v.license_plate) = v_code ORDER BY v.id LIMIT 1);
    END IF;
  ELSIF NEW.equipment_id IS NULL THEN
    NEW.equipment_id := (SELECT e.id FROM public.equipment e
                          WHERE e.equipment_type_code = ANY (private.hse_kind_types(NEW.kind))
                            AND (private.hse_code_norm(e.internal_code) = v_code
                                 OR (NEW.kind = 'CUERDA' AND private.hse_code_norm(e.serial_number) = v_code))
                          ORDER BY e.id LIMIT 1);
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER hse_assets_link BEFORE INSERT OR UPDATE ON public.hse_assets
  FOR EACH ROW EXECUTE FUNCTION private.hse_asset_link();

-- Al registrar (o corregir) un equipo o un vehículo en el portal, liga los artículos de la app que esperaban pareja
CREATE FUNCTION private.hse_equipment_link() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  UPDATE public.hse_assets a SET equipment_id = NEW.id
   WHERE a.equipment_id IS NULL AND a.kind <> 'VEHICULO'
     AND NEW.equipment_type_code = ANY (private.hse_kind_types(a.kind))
     AND (a.code_normalized = private.hse_code_norm(NEW.internal_code)
          OR (a.kind = 'CUERDA' AND a.code_normalized = private.hse_code_norm(NEW.serial_number)));
  RETURN NULL;
END $$;
CREATE TRIGGER equipment_hse_link AFTER INSERT OR UPDATE OF internal_code, serial_number, equipment_type_code ON public.equipment
  FOR EACH ROW EXECUTE FUNCTION private.hse_equipment_link();

CREATE FUNCTION private.hse_vehicle_link() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  UPDATE public.hse_assets a SET vehicle_id = NEW.id
   WHERE a.vehicle_id IS NULL AND a.kind = 'VEHICULO' AND a.code_normalized = private.hse_code_norm(NEW.license_plate);
  RETURN NULL;
END $$;
CREATE TRIGGER vehicles_hse_link AFTER INSERT OR UPDATE OF license_plate ON public.vehicles
  FOR EACH ROW EXECUTE FUNCTION private.hse_vehicle_link();

REVOKE ALL ON FUNCTION private.hse_asset_link(), private.hse_equipment_link(), private.hse_vehicle_link() FROM PUBLIC, anon, authenticated;

-- Artículos que ya tenían código cuando se aplica esto (hoy no hay ninguno)
UPDATE public.hse_assets SET code = code WHERE (kind = 'VEHICULO' AND vehicle_id IS NULL) OR (kind <> 'VEHICULO' AND equipment_id IS NULL);

-- 4) Vista del inventario de la app con su pareja ----------------------------------------------------------------------------
CREATE VIEW public.hse_asset_inventory WITH (security_invoker = true) AS
SELECT a.id AS asset_id, a.kind, a.code, a.description, a.active, a.voided,
       a.vehicle_id, v.license_plate,
       a.equipment_id, e.equipment_type_code, e.internal_code, e.serial_number, e.expires_on,
       (a.vehicle_id IS NOT NULL OR a.equipment_id IS NOT NULL) AS linked
  FROM public.hse_assets a
  LEFT JOIN public.vehicles v ON v.id = a.vehicle_id
  LEFT JOIN public.equipment e ON e.id = a.equipment_id;
COMMENT ON VIEW public.hse_asset_inventory IS
  'Artículos HSE de la app con su vehículo o equipo del inventario (P-13). linked falso = HSE debe darlo de alta o ligarlo.';
REVOKE ALL ON public.hse_asset_inventory FROM anon;
GRANT SELECT ON public.hse_asset_inventory TO authenticated;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP VIEW public.hse_asset_inventory;
--   DROP TRIGGER vehicles_hse_link ON public.vehicles; DROP TRIGGER equipment_hse_link ON public.equipment;
--   DROP TRIGGER hse_assets_link ON public.hse_assets;
--   DROP FUNCTION private.hse_vehicle_link(), private.hse_equipment_link(), private.hse_asset_link(),
--     private.hse_kind_types(text), private.hse_code_norm(text);
--   ALTER TABLE public.hse_assets DROP COLUMN equipment_id;
--   DELETE FROM public.equipment_types WHERE code = 'cuerda';
-- COMMIT;
