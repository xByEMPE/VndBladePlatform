-- Réplica LOCAL de lo que el proyecto de pruebas de Supabase tiene y el repo no versiona (2026-12-01, solo lectura):
--   * migración f1_salvacon_limpieza_catalogos: companies.roles, services.is_active, collaborators.contract_end_on,
--     wind_farms.manufacturer_id / wtg_model_id y la tabla wind_farm_clients
--   * columnas de wind_farms y projects que mi réplica inicial (10_salvacon_modules.sql) no había creado
--     (sin ellas Parques Eólicos se veía en blanco en Docker y los valores se perdían al cargar los datos)
-- Idempotente. Va junto con 10_salvacon_modules.sql (antes de las migraciones de RBAC). SOLO base local.
-- Las políticas de wind_farm_clients dependen de private.can_access_registry (migración 20261127181000) y por eso
-- viven en 90_f1_policies.sql, que se aplica al final.

-- ----- wind_farms: ficha del parque (columnas de la nube) -----
ALTER TABLE public.wind_farms ADD COLUMN IF NOT EXISTS lat double precision;
ALTER TABLE public.wind_farms ADD COLUMN IF NOT EXISTS lon double precision;
ALTER TABLE public.wind_farms ADD COLUMN IF NOT EXISTS fiscal_location text;
ALTER TABLE public.wind_farms ADD COLUMN IF NOT EXISTS turbine_count integer;
ALTER TABLE public.wind_farms ADD COLUMN IF NOT EXISTS manufacturer text;
ALTER TABLE public.wind_farms ADD COLUMN IF NOT EXISTS wtg_model text;
ALTER TABLE public.wind_farms ADD COLUMN IF NOT EXISTS construction_year smallint;
ALTER TABLE public.wind_farms ADD COLUMN IF NOT EXISTS commercial_operation_year smallint;
ALTER TABLE public.wind_farms ADD COLUMN IF NOT EXISTS operational_status text;
ALTER TABLE public.wind_farms ADD COLUMN IF NOT EXISTS wtg_capacity_mw numeric;
ALTER TABLE public.wind_farms ADD COLUMN IF NOT EXISTS total_capacity_mw numeric;
ALTER TABLE public.wind_farms ADD COLUMN IF NOT EXISTS manufacturer_id uuid REFERENCES public.manufacturers(id) ON DELETE SET NULL;
ALTER TABLE public.wind_farms ADD COLUMN IF NOT EXISTS wtg_model_id uuid REFERENCES public.manufacturer_models(id) ON DELETE SET NULL;

DO $$
DECLARE c record;
BEGIN
  FOR c IN SELECT * FROM (VALUES
    ('wind_farms_cod_year_check', 'CHECK (commercial_operation_year IS NULL OR (commercial_operation_year >= 1980 AND commercial_operation_year <= 2100))'),
    ('wind_farms_construction_year_check', 'CHECK (construction_year IS NULL OR (construction_year >= 1980 AND construction_year <= 2100))'),
    ('wind_farms_lat_range', 'CHECK (lat >= -90 AND lat <= 90)'),
    ('wind_farms_lon_range', 'CHECK (lon >= -180 AND lon <= 180)'),
    ('wind_farms_latlon_pair', 'CHECK ((lat IS NULL) = (lon IS NULL))'),
    ('wind_farms_operational_status_check', 'CHECK (operational_status IS NULL OR operational_status = ANY (ARRAY[''operacion'', ''no_operativo'']))'),
    ('wind_farms_turbine_count_check', 'CHECK (turbine_count IS NULL OR turbine_count >= 0)'),
    ('wind_farms_wtg_capacity_check', 'CHECK (wtg_capacity_mw IS NULL OR wtg_capacity_mw > 0)')
  ) AS t(name, def) LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = c.name AND conrelid = 'public.wind_farms'::regclass) THEN
      EXECUTE format('ALTER TABLE public.wind_farms ADD CONSTRAINT %I %s', c.name, c.def);
    END IF;
  END LOOP;
END $$;

-- ----- columnas nuevas de otras tablas -----
-- companies.roles: NOT NULL con DEFAULT '{client}' y un CHECK de valores permitidos (la app no lo envía: usa el DEFAULT)
ALTER TABLE public.companies ADD COLUMN IF NOT EXISTS roles text[] NOT NULL DEFAULT ARRAY['client']::text[];
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'companies_roles_check' AND conrelid = 'public.companies'::regclass) THEN
    ALTER TABLE public.companies ADD CONSTRAINT companies_roles_check
      CHECK (roles <@ ARRAY['client', 'oem', 'developer', 'group', 'test']::text[] AND cardinality(roles) > 0);
  END IF;
END $$;

ALTER TABLE public.services ADD COLUMN IF NOT EXISTS is_active boolean NOT NULL DEFAULT true;
ALTER TABLE public.collaborators ADD COLUMN IF NOT EXISTS contract_end_on date;
ALTER TABLE public.projects ADD COLUMN IF NOT EXISTS storage_prefix text;

-- ----- migraciones f2 / f2b / f3 / f3b de la nube (2026-12-01): parques y aerogeneradores, catálogos de soporte, personas -----
ALTER TABLE public.wind_farms ADD COLUMN IF NOT EXISTS developer text;
ALTER TABLE public.wind_farms ADD COLUMN IF NOT EXISTS market_scheme text;
ALTER TABLE public.services ADD COLUMN IF NOT EXISTS category text;

-- components: catálogo plano de componentes del aerogenerador (origen Salvacon CATALOGO_COMPONENTES). Sin vínculo con parques.
-- Igual que en la nube, solo tiene el trigger de auditoría (updated_at no se mantiene solo al actualizar).
CREATE TABLE IF NOT EXISTS public.components (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL UNIQUE,
  sort_order integer,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.components IS 'Componentes del aerogenerador (palas, torre, nacelle…). Origen: Salvacon CATALOGO_COMPONENTES';
ALTER TABLE public.components ENABLE ROW LEVEL SECURITY;
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.components;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.components
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
GRANT SELECT, INSERT, UPDATE, DELETE ON public.components TO authenticated, service_role;

-- ----- wind_farm_clients: clientes de un parque (N:M) -----
CREATE TABLE IF NOT EXISTS public.wind_farm_clients (
  wind_farm_id uuid NOT NULL REFERENCES public.wind_farms(id) ON DELETE CASCADE,
  company_id uuid NOT NULL REFERENCES public.companies(id) ON DELETE CASCADE,
  is_active boolean NOT NULL DEFAULT true,
  source text NOT NULL DEFAULT 'supabase',
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (wind_farm_id, company_id)
);
ALTER TABLE public.wind_farm_clients ENABLE ROW LEVEL SECURITY;
DROP TRIGGER IF EXISTS audit_capture_row_changes ON public.wind_farm_clients;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.wind_farm_clients
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
GRANT SELECT, INSERT, UPDATE, DELETE ON public.wind_farm_clients TO authenticated, service_role;
