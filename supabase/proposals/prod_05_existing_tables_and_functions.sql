-- prod_05 · BORRADOR (no aplicado) · columnas nuevas en tablas existentes, funciones y prefijos de almacenamiento.
-- Fuente: comparación solo lectura de PRODUCCIÓN (yhmhpxwnxcbpouyoxarr) contra PRUEBAS (tddtfhmkjlpbcqtahcgf), 2026-12-02.
-- Orden: prod_01, prod_02, prod_03 y prod_04 (seguidos) y después este. Requiere prod_03 (manufacturers y
-- manufacturer_models, que referencia wind_farms).
--
-- NO incluye (decisión pendiente del usuario, ver informe):
--   * cambios en buckets de Storage (hoy públicos en producción) ni en las políticas de storage.objects.
--   * datos de storage_prefixes: las funciones y la tabla quedan listas pero NINGUNA política de producción las usa
--     todavía, así que son inertes salvo que los triggers registran el prefijo de los proyectos NUEVOS.
-- Si alguna restricción UNIQUE/CHECK falla por datos existentes en producción, la transacción completa se revierte.

BEGIN;

-- ============================== 1) companies ==============================
ALTER TABLE public.companies
  ADD COLUMN IF NOT EXISTS legal_name text,
  ADD COLUMN IF NOT EXISTS tax_id text,
  ADD COLUMN IF NOT EXISTS address text,
  ADD COLUMN IF NOT EXISTS is_active boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS updated_at timestamp with time zone NOT NULL DEFAULT now(),
  ADD COLUMN IF NOT EXISTS roles text[] NOT NULL DEFAULT '{client}'::text[];

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.companies'::regclass AND conname = 'companies_roles_check') THEN
    ALTER TABLE public.companies ADD CONSTRAINT companies_roles_check
      CHECK (((roles <@ ARRAY['client'::text, 'oem'::text, 'developer'::text, 'group'::text, 'test'::text]) AND (cardinality(roles) > 0)));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.companies'::regclass AND conname = 'companies_name_key') THEN
    ALTER TABLE public.companies ADD CONSTRAINT companies_name_key UNIQUE (name);
  END IF;
END
$$;

CREATE TRIGGER update_companies_modtime BEFORE UPDATE ON public.companies
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

-- ============================== 2) projects ==============================
ALTER TABLE public.projects
  ADD COLUMN IF NOT EXISTS storage_prefix text,
  ADD COLUMN IF NOT EXISTS lat double precision,
  ADD COLUMN IF NOT EXISTS lon double precision;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.projects'::regclass AND conname = 'projects_lat_range') THEN
    ALTER TABLE public.projects ADD CONSTRAINT projects_lat_range
      CHECK (((lat IS NULL) OR ((lat >= ('-90'::integer)::double precision) AND (lat <= (90)::double precision))));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.projects'::regclass AND conname = 'projects_lon_range') THEN
    ALTER TABLE public.projects ADD CONSTRAINT projects_lon_range
      CHECK (((lon IS NULL) OR ((lon >= ('-180'::integer)::double precision) AND (lon <= (180)::double precision))));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.projects'::regclass AND conname = 'projects_name_key') THEN
    ALTER TABLE public.projects ADD CONSTRAINT projects_name_key UNIQUE (name);
  END IF;
END
$$;

CREATE UNIQUE INDEX IF NOT EXISTS projects_storage_prefix_key ON public.projects USING btree (storage_prefix) WHERE (storage_prefix IS NOT NULL);

-- ============================== 3) wind_farms ==============================
ALTER TABLE public.wind_farms
  ADD COLUMN IF NOT EXISTS lat double precision,
  ADD COLUMN IF NOT EXISTS lon double precision,
  ADD COLUMN IF NOT EXISTS fiscal_location text,
  ADD COLUMN IF NOT EXISTS turbine_count integer,
  ADD COLUMN IF NOT EXISTS manufacturer text,
  ADD COLUMN IF NOT EXISTS wtg_model text,
  ADD COLUMN IF NOT EXISTS construction_year smallint,
  ADD COLUMN IF NOT EXISTS commercial_operation_year smallint,
  ADD COLUMN IF NOT EXISTS operational_status text,
  ADD COLUMN IF NOT EXISTS wtg_capacity_mw numeric,
  ADD COLUMN IF NOT EXISTS total_capacity_mw numeric,
  ADD COLUMN IF NOT EXISTS client_id uuid,
  ADD COLUMN IF NOT EXISTS city text,
  ADD COLUMN IF NOT EXISTS state text,
  ADD COLUMN IF NOT EXISTS manufacturer_id uuid,
  ADD COLUMN IF NOT EXISTS wtg_model_id uuid,
  ADD COLUMN IF NOT EXISTS developer text,
  ADD COLUMN IF NOT EXISTS market_scheme text;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.wind_farms'::regclass AND conname = 'wind_farms_cod_year_check') THEN
    ALTER TABLE public.wind_farms ADD CONSTRAINT wind_farms_cod_year_check CHECK (((commercial_operation_year IS NULL) OR ((commercial_operation_year >= 1980) AND (commercial_operation_year <= 2100))));
    ALTER TABLE public.wind_farms ADD CONSTRAINT wind_farms_construction_year_check CHECK (((construction_year IS NULL) OR ((construction_year >= 1980) AND (construction_year <= 2100))));
    ALTER TABLE public.wind_farms ADD CONSTRAINT wind_farms_lat_range CHECK (((lat >= ('-90'::integer)::double precision) AND (lat <= (90)::double precision)));
    ALTER TABLE public.wind_farms ADD CONSTRAINT wind_farms_latlon_pair CHECK (((lat IS NULL) = (lon IS NULL)));
    ALTER TABLE public.wind_farms ADD CONSTRAINT wind_farms_lon_range CHECK (((lon >= ('-180'::integer)::double precision) AND (lon <= (180)::double precision)));
    ALTER TABLE public.wind_farms ADD CONSTRAINT wind_farms_operational_status_check CHECK (((operational_status IS NULL) OR (operational_status = ANY (ARRAY['operacion'::text, 'no_operativo'::text]))));
    ALTER TABLE public.wind_farms ADD CONSTRAINT wind_farms_turbine_count_check CHECK (((turbine_count IS NULL) OR (turbine_count >= 0)));
    ALTER TABLE public.wind_farms ADD CONSTRAINT wind_farms_wtg_capacity_check CHECK (((wtg_capacity_mw IS NULL) OR (wtg_capacity_mw > (0)::numeric)));
    ALTER TABLE public.wind_farms ADD CONSTRAINT wind_farms_client_id_fkey FOREIGN KEY (client_id) REFERENCES public.companies(id) ON DELETE SET NULL;
    ALTER TABLE public.wind_farms ADD CONSTRAINT wind_farms_manufacturer_id_fkey FOREIGN KEY (manufacturer_id) REFERENCES public.manufacturers(id) ON DELETE SET NULL;
    ALTER TABLE public.wind_farms ADD CONSTRAINT wind_farms_wtg_model_id_fkey FOREIGN KEY (wtg_model_id) REFERENCES public.manufacturer_models(id) ON DELETE SET NULL;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.wind_farms'::regclass AND conname = 'wind_farms_metadata_is_object') THEN
    ALTER TABLE public.wind_farms ADD CONSTRAINT wind_farms_metadata_is_object CHECK ((jsonb_typeof(metadata) = 'object'::text));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.wind_farms'::regclass AND conname = 'wind_farms_name_key') THEN
    ALTER TABLE public.wind_farms ADD CONSTRAINT wind_farms_name_key UNIQUE (name);
  END IF;
END
$$;

-- ============================== 4) Funciones de auditoría (versión de pruebas) ==============================
CREATE OR REPLACE FUNCTION private.audit_row_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_old        jsonb;
  v_new        jsonb;
  v_row        jsonb;
  v_pk         jsonb;
  v_record_id  text;
  v_user_id    uuid := auth.uid();
  v_user_role  text;
  v_user_email text;
  v_headers    jsonb;
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_old := NULL;
    v_new := to_jsonb(NEW);
  ELSIF TG_OP = 'UPDATE' THEN
    v_old := to_jsonb(OLD);
    v_new := to_jsonb(NEW);
  ELSE
    v_old := to_jsonb(OLD);
    v_new := NULL;
  END IF;

  v_row := coalesce(v_new, v_old);

  SELECT up.role::text, up.email
  INTO v_user_role, v_user_email
  FROM public.user_profiles AS up
  WHERE up.id = v_user_id;

  -- Resuelve la PK desde el catálogo, incluidas las claves compuestas.
  SELECT jsonb_object_agg(
           a.attname,
           v_row -> a.attname
           ORDER BY k.ordinality
         )
  INTO v_pk
  FROM pg_catalog.pg_index AS i
  JOIN LATERAL unnest(i.indkey) WITH ORDINALITY AS k(attnum, ordinality)
    ON k.ordinality <= i.indnkeyatts
  JOIN pg_catalog.pg_attribute AS a
    ON a.attrelid = i.indrelid
   AND a.attnum = k.attnum
   AND NOT a.attisdropped
  WHERE i.indrelid = TG_RELID
    AND i.indisprimary;

  -- jsonb_object_keys() cuenta las claves de la PK.
  IF v_pk IS NOT NULL
     AND (SELECT count(*) FROM jsonb_object_keys(v_pk)) = 1
  THEN
    SELECT e.value
    INTO v_record_id
    FROM jsonb_each_text(v_pk) AS e;
  ELSIF v_pk IS NOT NULL THEN
    v_record_id := v_pk::text;
  END IF;

  v_headers := NULLIF(current_setting('request.headers', true), '')::jsonb;

  INSERT INTO public.audit_logs (
    user_id,
    user_role,
    action,
    table_name,
    record_id,
    old_data,
    new_data,
    metadata
  )
  VALUES (
    v_user_id,
    v_user_role,
    TG_OP,
    TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME,
    v_record_id,
    v_old,
    v_new,
    jsonb_strip_nulls(
      jsonb_build_object(
        'ip',          split_part(v_headers ->> 'x-forwarded-for', ',', 1),
        'user_agent',  v_headers ->> 'user-agent',
        -- Contexto forense: sesión del login, correo del actor EN ESE MOMENTO,
        -- transacción (agrupa un borrado con sus cascadas) y usuario de BD si no hay sesión.
        'session_id',  (SELECT auth.jwt() ->> 'session_id'),
        'actor_email', coalesce((SELECT auth.jwt() ->> 'email'), v_user_email),
        'txid',        txid_current(),
        'db_user',     CASE WHEN v_user_id IS NULL THEN current_user::text END
      )
    )
  );

  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION private.audit_auth_event()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_user_id    uuid;
  v_role       text;
  v_email      text;
  v_action     text;
  v_record_id  text;
  v_old        jsonb;
  v_new        jsonb;
  v_meta       jsonb;
BEGIN
  IF TG_TABLE_NAME = 'sessions' THEN
    -- LOGIN = sesión nueva; LOGOUT = sesión terminada (cierre manual, expiración o limpieza).
    -- NUNCA se copian tokens ni claves (refresh_token_hmac_key): solo datos descriptivos.
    v_user_id   := coalesce(NEW.user_id, OLD.user_id);
    v_record_id := coalesce(NEW.id, OLD.id)::text;
    IF TG_OP = 'INSERT' THEN
      v_action := 'LOGIN';
      v_new  := jsonb_build_object('aal', NEW.aal, 'session_created_at', NEW.created_at);
      v_meta := jsonb_build_object('ip', host(NEW.ip), 'user_agent', NEW.user_agent, 'session_id', NEW.id);
    ELSE
      v_action := 'LOGOUT';
      v_old  := jsonb_build_object('aal', OLD.aal, 'session_created_at', OLD.created_at);
      v_meta := jsonb_build_object('ip', host(OLD.ip), 'user_agent', OLD.user_agent, 'session_id', OLD.id);
    END IF;
  ELSE
    -- Cambio de contraseña: solo el evento, jamás el hash.
    IF NEW.encrypted_password IS NOT DISTINCT FROM OLD.encrypted_password THEN
      RETURN NEW;
    END IF;
    v_user_id   := NEW.id;
    v_record_id := NEW.id::text;
    v_action    := 'PASSWORD_CHANGE';
    -- IP/navegador aproximados: los de la sesión más reciente del usuario.
    SELECT jsonb_build_object('ip', host(s.ip), 'user_agent', s.user_agent, 'session_id', s.id)
    INTO v_meta
    FROM auth.sessions s
    WHERE s.user_id = NEW.id
    ORDER BY coalesce(s.refreshed_at, s.updated_at, s.created_at) DESC
    LIMIT 1;
  END IF;

  SELECT up.role::text, up.email INTO v_role, v_email
  FROM public.user_profiles AS up WHERE up.id = v_user_id;

  INSERT INTO public.audit_logs (user_id, user_role, action, table_name, record_id, old_data, new_data, metadata)
  VALUES (
    v_user_id,
    v_role,
    v_action,
    'auth.' || TG_TABLE_NAME,
    v_record_id,
    v_old,
    v_new,
    jsonb_strip_nulls(coalesce(v_meta, '{}'::jsonb) || jsonb_build_object('actor_email', v_email, 'txid', txid_current()))
  );

  RETURN coalesce(NEW, OLD);
END;
$function$;

-- ============================== 5) Prefijos de almacenamiento por proyecto ==============================
CREATE TABLE IF NOT EXISTS private.storage_prefixes (
  prefix     text NOT NULL,
  prefix_lc  text GENERATED ALWAYS AS (lower(prefix)) STORED,
  project_id uuid NOT NULL,
  kind       text NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT storage_prefixes_pkey PRIMARY KEY (prefix, project_id),
  CONSTRAINT storage_prefixes_kind_check CHECK ((kind = ANY (ARRAY['legacy_park'::text, 'project'::text]))),
  CONSTRAINT storage_prefixes_project_id_fkey FOREIGN KEY (project_id) REFERENCES public.projects(id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS storage_prefixes_lc_idx ON private.storage_prefixes USING btree (prefix_lc, kind);
ALTER TABLE private.storage_prefixes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.storage_prefixes FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION private.is_active_user()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$ select exists (select 1 from public.user_profiles up
                     where up.id = (select auth.uid()) and coalesce(up.is_active, true)); $function$;

CREATE OR REPLACE FUNCTION private.can_read_storage_path(obj text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with p as (
    select lower((storage.foldername(obj))[1]) as p1,
           lower((storage.foldername(obj))[1] || '/' || (storage.foldername(obj))[2]) as p2)
  select exists (
    select 1 from p, private.storage_prefixes sp
    where private.can_read_project(sp.project_id)
      and ( (sp.kind = 'project' and sp.prefix_lc = p.p2)
         or (sp.kind = 'legacy_park' and sp.prefix_lc = p.p1
             and not exists (select 1 from private.storage_prefixes n
                             where n.kind = 'project' and n.prefix_lc = p.p2)))
  );
$function$;

CREATE OR REPLACE FUNCTION private.can_read_image(obj text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(
    (select bool_or(private.can_read_project(private.project_id_of_blade(c.blade_id)))
       from public.captures c where c.storage_path = obj),
    (select bool_or(private.can_read_project(t.project_id))
       from public.turbines t where t.id_image_path = obj),
    private.can_read_storage_path(obj));
$function$;

CREATE OR REPLACE FUNCTION private.set_project_storage_prefix()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if new.storage_prefix is null and coalesce(btrim(new.wind_farm), '') <> '' then
    new.storage_prefix := replace(btrim(new.wind_farm), '/', '-') || '/'
                          || to_char(coalesce(new.start_date, now()), 'YYYY') || '_' || left(new.id::text, 8);
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION private.register_project_storage_prefix()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.storage_prefix is not null then
    insert into private.storage_prefixes (prefix, project_id, kind)
    values (new.storage_prefix, new.id, 'project') on conflict do nothing;
  end if;
  return new;
end $function$;

CREATE TRIGGER trg_projects_storage_prefix BEFORE INSERT ON public.projects
  FOR EACH ROW EXECUTE FUNCTION private.set_project_storage_prefix();
CREATE TRIGGER trg_projects_register_prefix AFTER INSERT ON public.projects
  FOR EACH ROW EXECUTE FUNCTION private.register_project_storage_prefix();

-- Permisos (igual que pruebas: solo authenticated ejecuta estas cuatro)
REVOKE ALL ON FUNCTION private.is_active_user(), private.can_read_storage_path(text),
  private.set_project_storage_prefix(), private.register_project_storage_prefix() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.is_active_user(), private.can_read_storage_path(text),
  private.set_project_storage_prefix(), private.register_project_storage_prefix() TO authenticated;

COMMIT;
