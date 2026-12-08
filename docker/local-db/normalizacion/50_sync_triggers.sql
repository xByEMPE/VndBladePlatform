-- =====================================================================================
-- 50 · SINCRONIZACIÓN columnas viejas → estructura normalizada (Fase A/B, mientras la app no migra).
-- La app sigue escribiendo staff_list, coordinates, stitched, allowed_modules, brands, residence, roles, contractor…
-- Estos triggers recalculan, con las MISMAS reglas de 40–42, las columnas y tablas nuevas de la fila modificada.
-- Solo recalculan si cambió la columna de origen (o si la sesión tiene SET norm.force = 'on', usado por la prueba
-- de consistencia de 80_verificar). Se eliminan en la Fase C junto con las columnas viejas.
-- Nombres 'norm_00_*': los AFTER de projects corren antes que projects_sync_staff_access y trg_sync_project_relations
-- (orden alfabético), que en 60 pasan a leer project_members / wind_farm_id.
-- Reversa: 99_revertir_todo.sql. Requiere 10–42.
-- =====================================================================================
\set ON_ERROR_STOP 1
BEGIN;

-- ¿Cambió alguna de estas columnas? (o prueba forzada)
CREATE OR REPLACE FUNCTION legacy_archive.changed(p_old jsonb, p_new jsonb, VARIADIC p_cols text[]) RETURNS boolean
LANGUAGE sql STABLE AS $f$
  SELECT p_old IS NULL OR coalesce(current_setting('norm.force', true), '') = 'on'
      OR EXISTS (SELECT 1 FROM unnest(p_cols) c WHERE (p_old -> c) IS DISTINCT FROM (p_new -> c))
$f$;
-- Valor del mapa de la Hoja 5 y si existe la entrada (canonical NULL = «no es dato válido»)
CREATE OR REPLACE FUNCTION legacy_archive.map_has(p_domain text, p_raw text) RETURNS boolean LANGUAGE sql STABLE AS $f$
  SELECT EXISTS (SELECT 1 FROM legacy_archive.value_map WHERE domain = p_domain AND raw_key = legacy_archive.norm_key(p_raw))
$f$;
CREATE OR REPLACE FUNCTION legacy_archive.map_get(p_domain text, p_raw text) RETURNS text LANGUAGE sql STABLE AS $f$
  SELECT canonical FROM legacy_archive.value_map WHERE domain = p_domain AND raw_key = legacy_archive.norm_key(p_raw)
$f$;
-- Empresa a partir de texto: primero el mapa (VISUS → NULL, D5); si no hay entrada, por nombre exacto
CREATE OR REPLACE FUNCTION legacy_archive.resolve_company(p_domain text, p_raw text) RETURNS uuid LANGUAGE sql STABLE AS $f$
  SELECT CASE WHEN legacy_archive.is_nullish(p_raw) THEN NULL
              WHEN legacy_archive.map_has(p_domain, p_raw)
                THEN (SELECT c.id FROM public.companies c WHERE c.name = legacy_archive.map_get(p_domain, p_raw))
              ELSE (SELECT c.id FROM public.companies c WHERE upper(c.name) = upper(btrim(p_raw)) LIMIT 1) END
$f$;

-- ───────────────────────────── projects (app): wind_farm_id + project_members
CREATE OR REPLACE FUNCTION private.norm_sync_projects_before() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
BEGIN
  IF legacy_archive.changed(CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) END, to_jsonb(NEW), 'wind_farm') THEN
    NEW.wind_farm_id := (SELECT w.id FROM public.wind_farms w
                         WHERE upper(btrim(w.name)) = upper(btrim(coalesce(legacy_archive.map_get('wind_farm', NEW.wind_farm), NEW.wind_farm))) LIMIT 1);
  END IF;
  RETURN NEW;
END $f$;

CREATE OR REPLACE FUNCTION private.norm_refresh_project_members(p_id uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
BEGIN
  DELETE FROM public.project_members WHERE project_id = p_id;
  INSERT INTO public.project_members (project_id, member_seq, role, user_id, full_name, email)
  SELECT p.id, s.ord::smallint, coalesce(nullif(btrim(s.e->>'role'), ''), 'staff'),
         (SELECT u.id FROM auth.users u WHERE u.id::text IN (s.e->>'user_id', s.e->>'id') LIMIT 1),
         nullif(btrim(coalesce(s.e->>'full_name', s.e->>'fullName')), ''), nullif(lower(btrim(s.e->>'email')), '')
  FROM public.projects p
  CROSS JOIN LATERAL jsonb_array_elements(CASE WHEN jsonb_typeof(p.staff_list) = 'array' THEN p.staff_list ELSE '[]' END) WITH ORDINALITY s(e, ord)
  WHERE p.id = p_id;
  INSERT INTO public.project_members (project_id, member_seq, role, full_name, email)
  SELECT p.id, (coalesce((SELECT max(m.member_seq) FROM public.project_members m WHERE m.project_id = p.id), 0)
                + row_number() OVER (ORDER BY r.o))::smallint,
         r.role, nullif(btrim(r.n), ''), nullif(lower(btrim(r.e)), '')
  FROM public.projects p
  CROSS JOIN LATERAL (VALUES (1, 'park_manager', p.park_manager, p.park_manager_email),
                             (2, 'technical_lead', p.technical_lead, p.technical_lead_email),
                             (3, 'review_personnel', p.review_personnel, p.review_personnel_email)) r(o, role, n, e)
  WHERE p.id = p_id AND NOT (legacy_archive.is_nullish(r.n) AND legacy_archive.is_nullish(r.e));
END $f$;

CREATE OR REPLACE FUNCTION private.norm_sync_projects_after() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
BEGIN
  IF legacy_archive.changed(CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) END, to_jsonb(NEW), 'staff_list', 'park_manager', 'park_manager_email',
       'technical_lead', 'technical_lead_email', 'review_personnel', 'review_personnel_email') THEN
    PERFORM private.norm_refresh_project_members(NEW.id);
  END IF;
  RETURN NULL;
END $f$;

-- ───────────────────────────── turbines (app): lat/lon, alias de sección, stitched
CREATE OR REPLACE FUNCTION private.norm_sync_turbines_before() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE r text[];
BEGIN
  IF legacy_archive.changed(CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) END, to_jsonb(NEW), 'coordinates') THEN
    r := regexp_match(CASE jsonb_typeof(NEW.coordinates) WHEN 'string' THEN NEW.coordinates #>> '{}' ELSE NEW.coordinates->>'_raw' END,
                      '(-?[0-9]+\.[0-9]+)\s*,\s*(-?[0-9]+\.[0-9]+)');
    IF r IS NOT NULL AND r[1]::float8 BETWEEN -90 AND 90 AND r[2]::float8 BETWEEN -180 AND 180 THEN
      NEW.lat := r[1]::float8; NEW.lon := r[2]::float8;
    ELSE NEW.lat := NULL; NEW.lon := NULL;
    END IF;
  END IF;
  RETURN NEW;
END $f$;

CREATE OR REPLACE FUNCTION private.norm_refresh_turbine(p_id uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
BEGIN
  DELETE FROM public.turbine_section_aliases WHERE turbine_id = p_id;
  INSERT INTO public.turbine_section_aliases (turbine_id, section, maps_to)
  SELECT t.id, a.k::public.capture_section_enum, a.v::public.capture_section_enum
  FROM public.turbines t, jsonb_each_text(t.coordinates->'_section_aliases') a(k, v)
  WHERE t.id = p_id AND jsonb_typeof(t.coordinates) = 'object' AND jsonb_typeof(t.coordinates->'_section_aliases') = 'object';
  DELETE FROM public.turbine_stitched_images WHERE turbine_id = p_id;
  INSERT INTO public.turbine_stitched_images (turbine_id, blade_position, blade_side, storage_path)
  SELECT t.id, b.pos::public.blade_position_enum, s.side, s.path
  FROM public.turbines t
  CROSS JOIN LATERAL jsonb_each(CASE WHEN jsonb_typeof(t.stitched) = 'object' THEN t.stitched ELSE '{}' END) b(pos, obj)
  CROSS JOIN LATERAL jsonb_each_text(CASE WHEN jsonb_typeof(b.obj) = 'object' THEN b.obj ELSE '{}' END) s(side, path)
  WHERE t.id = p_id AND b.pos IN ('A', 'B', 'C') AND NOT legacy_archive.is_nullish(s.path);
END $f$;

CREATE OR REPLACE FUNCTION private.norm_sync_turbines_after() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
BEGIN
  IF legacy_archive.changed(CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) END, to_jsonb(NEW), 'coordinates', 'stitched') THEN
    PERFORM private.norm_refresh_turbine(NEW.id);
  END IF;
  RETURN NULL;
END $f$;

-- ───────────────────────────── allowed_modules (staff_members + user_profiles) → user_modules
CREATE OR REPLACE FUNCTION private.norm_refresh_user_modules(p_user uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
BEGIN
  DELETE FROM public.user_modules WHERE user_id = p_user;
  INSERT INTO public.user_modules (user_id, module_code)
  SELECT DISTINCT u.uid, m.code
  FROM (SELECT user_id AS uid, allowed_modules AS mods FROM public.staff_members WHERE user_id = p_user
        UNION ALL SELECT id, allowed_modules FROM public.user_profiles WHERE id = p_user) u
  CROSS JOIN LATERAL jsonb_array_elements_text(CASE WHEN jsonb_typeof(u.mods) = 'array' THEN u.mods ELSE '[]' END) m(code)
  WHERE EXISTS (SELECT 1 FROM auth.users a WHERE a.id = u.uid) AND NOT legacy_archive.is_nullish(m.code);
END $f$;

CREATE OR REPLACE FUNCTION private.norm_sync_modules() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE v_id uuid;
BEGIN
  v_id := CASE TG_TABLE_NAME WHEN 'staff_members' THEN coalesce((to_jsonb(NEW)->>'user_id'), (to_jsonb(OLD)->>'user_id'))::uuid
                             ELSE coalesce((to_jsonb(NEW)->>'id'), (to_jsonb(OLD)->>'id'))::uuid END;
  IF TG_OP = 'DELETE' OR legacy_archive.changed(CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) END, to_jsonb(NEW), 'allowed_modules') THEN
    PERFORM private.norm_refresh_user_modules(v_id);
  END IF;
  RETURN NULL;
END $f$;

-- ───────────────────────────── wtgmFile → wtgm_missing_fields, wtgm_photos
CREATE OR REPLACE FUNCTION private.norm_sync_wtgm() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
BEGIN
  IF legacy_archive.changed(CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) END, to_jsonb(NEW), 'missing_fields',
       'photo1_path', 'photo1_name', 'photo1_width', 'photo1_height', 'photo2_path', 'photo2_name', 'photo2_width', 'photo2_height') THEN
    DELETE FROM public.wtgm_missing_fields WHERE wtgm_file_id = NEW.id;
    INSERT INTO public.wtgm_missing_fields (wtgm_file_id, field_name)
    SELECT DISTINCT NEW.id, btrim(f) FROM unnest(NEW.missing_fields) f WHERE NOT legacy_archive.is_nullish(f);
    DELETE FROM public.wtgm_photos WHERE wtgm_file_id = NEW.id;
    INSERT INTO public.wtgm_photos (wtgm_file_id, photo_index, path, name, width, height)
    SELECT NEW.id, p.i, p.path, p.name, p.w, p.h
    FROM (VALUES (1::smallint, NEW.photo1_path, NEW.photo1_name, NEW.photo1_width, NEW.photo1_height),
                 (2::smallint, NEW.photo2_path, NEW.photo2_name, NEW.photo2_width, NEW.photo2_height)) p(i, path, name, w, h)
    WHERE coalesce(p.path, p.name) IS NOT NULL OR p.w IS NOT NULL OR p.h IS NOT NULL;
  END IF;
  RETURN NULL;
END $f$;

-- ───────────────────────────── materials.brands → material_brands (marca nueva → se agrega al catálogo)
CREATE OR REPLACE FUNCTION private.norm_sync_material_brands() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
BEGIN
  IF NEW.category <> 'fabric' AND legacy_archive.changed(CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) END, to_jsonb(NEW), 'brands', 'category') THEN
    INSERT INTO public.brands (id, name)
    SELECT (SELECT coalesce(max(id), 0) FROM public.brands) + row_number() OVER (ORDER BY x.n), x.n
    FROM (SELECT DISTINCT btrim(s) AS n
          FROM regexp_split_to_table(replace(NEW.brands, 'Sherwin, Williams', 'Sherwin-Williams'), '\s*,\s*') s
          WHERE NOT legacy_archive.is_nullish(s)) x
    WHERE NOT EXISTS (SELECT 1 FROM public.brands b WHERE lower(b.name) = lower(x.n));
    DELETE FROM public.material_brands WHERE material_id = NEW.id;
    INSERT INTO public.material_brands (material_id, brand)
    SELECT NEW.id, b.id
    FROM regexp_split_to_table(replace(NEW.brands, 'Sherwin, Williams', 'Sherwin-Williams'), '\s*,\s*') s
    JOIN public.brands b ON lower(b.name) = lower(btrim(s))
    WHERE NOT legacy_archive.is_nullish(NEW.brands)
    ON CONFLICT DO NOTHING;
  END IF;
  RETURN NULL;
END $f$;

-- ───────────────────────────── collaborators: columnas derivadas (BEFORE) + tablas hijas (AFTER)
CREATE OR REPLACE FUNCTION private.norm_sync_collaborators_before() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE o jsonb := CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) END; n jsonb := to_jsonb(NEW); a record; w text[];
BEGIN
  IF legacy_archive.changed(o, n, 'residence') THEN
    SELECT * INTO a FROM legacy_archive.split_address(NEW.residence);
    NEW.residence_street := a.street; NEW.residence_neighborhood := a.neighborhood; NEW.residence_city := a.city;
    NEW.residence_state := a.state; NEW.residence_postal_code := a.postal_code;
  END IF;
  IF legacy_archive.changed(o, n, 'position_type', 'area') THEN
    NEW.staff_category := coalesce(legacy_archive.map_get('staff_category', NEW.position_type), legacy_archive.map_get('staff_category', NEW.area));
  END IF;
  IF legacy_archive.changed(o, n, 'risk_premium') THEN
    NEW.risk_class := legacy_archive.map_get('risk_class', NEW.risk_premium);
    NEW.risk_premium_rate := CASE WHEN NEW.risk_premium ~ '^\s*0*[0-9]*\.[0-9]+\s*%?\s*$' THEN legacy_archive.parse_num(NEW.risk_premium) END;
  END IF;
  -- nombre: solo si first_name viene vacío (misma regla que 41)
  IF NEW.first_name IS NULL AND NOT legacy_archive.is_nullish(NEW.full_name)
     AND upper(NEW.full_name) !~ '\m(DE|DEL|LA|LAS|LOS|Y|MC|VAN|VON)\M' THEN
    w := regexp_split_to_array(btrim(NEW.full_name), '\s+');
    IF array_length(w, 1) BETWEEN 1 AND 4 THEN
      NEW.first_name := CASE array_length(w, 1) WHEN 4 THEN w[1] || ' ' || w[2] ELSE w[1] END;
      NEW.last_name := CASE array_length(w, 1) WHEN 4 THEN w[3] WHEN 1 THEN NULL ELSE w[2] END;
      NEW.second_last_name := CASE array_length(w, 1) WHEN 4 THEN w[4] WHEN 3 THEN w[3] END;
    END IF;
  END IF;
  RETURN NEW;
END $f$;

CREATE OR REPLACE FUNCTION private.norm_refresh_collaborator(p_id uuid, p_what text[]) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE c record; v_key text; v_person uuid;
BEGIN
  SELECT * INTO c FROM public.collaborators WHERE id = p_id;
  IF 'phones' = ANY (p_what) THEN
    DELETE FROM public.collaborator_phones WHERE collaborator_id = p_id;
    INSERT INTO public.collaborator_phones (collaborator_id, phone_number, phone_type)
    SELECT p_id, regexp_replace(x.v, '\D', '', 'g'), x.t
    FROM (VALUES (1, c.personal_phone, 'personal'), (2, c.work_phone, 'trabajo'), (3, c.home_phone, 'casa')) x(o, v, t)
    WHERE length(regexp_replace(coalesce(x.v, ''), '\D', '', 'g')) >= 8 ORDER BY x.o
    ON CONFLICT DO NOTHING;
  END IF;
  IF 'emails' = ANY (p_what) THEN
    DELETE FROM public.collaborator_emails WHERE collaborator_id = p_id;
    INSERT INTO public.collaborator_emails (collaborator_id, email, email_type)
    SELECT p_id, lower(btrim(x.v)), x.t FROM (VALUES (1, c.work_email, 'trabajo'), (2, c.personal_email, 'personal')) x(o, v, t)
    WHERE x.v ~ '@' ORDER BY x.o
    ON CONFLICT DO NOTHING;
  END IF;
  IF 'emergency' = ANY (p_what) THEN
    DELETE FROM public.collaborator_emergency_contacts WHERE collaborator_id = p_id;
    IF NOT legacy_archive.is_nullish(c.emergency_contact_name) THEN
      IF NOT legacy_archive.is_nullish(c.emergency_contact_curp) THEN
        SELECT id INTO v_person FROM public.emergency_contacts WHERE curp = upper(btrim(c.emergency_contact_curp));
      END IF;
      IF v_person IS NULL THEN
        INSERT INTO public.emergency_contacts (full_name, curp, phone)
        VALUES (btrim(c.emergency_contact_name),
                CASE WHEN NOT legacy_archive.is_nullish(c.emergency_contact_curp) THEN upper(btrim(c.emergency_contact_curp)) END,
                CASE WHEN length(regexp_replace(coalesce(c.emergency_contact_phone, ''), '\D', '', 'g')) >= 8 THEN btrim(c.emergency_contact_phone) END)
        RETURNING id INTO v_person;
      END IF;
      INSERT INTO public.collaborator_emergency_contacts (collaborator_id, emergency_contact_id, relationship)
      VALUES (p_id, v_person, legacy_archive.map_get('relationship', c.emergency_contact_relationship));
    END IF;
    DELETE FROM public.emergency_contacts e
    WHERE NOT EXISTS (SELECT 1 FROM public.collaborator_emergency_contacts x WHERE x.emergency_contact_id = e.id);
  END IF;
  IF 'health' = ANY (p_what) THEN
    DELETE FROM public.collaborator_health_restrictions WHERE collaborator_id = p_id;
    INSERT INTO public.collaborator_health_restrictions (collaborator_id, restriction)
    SELECT DISTINCT p_id, upper(btrim(r)) FROM regexp_split_to_table(c.health_restrictions, '\s*[,;/]\s*') r
    WHERE NOT legacy_archive.is_nullish(r)
      AND legacy_archive.norm_key(r) !~ '^(NINGUNA|NINGUNO|NINGINO|NO|NADA|SIN RESTRICCION(ES)?)$';
  END IF;
  IF 'specialties' = ANY (p_what) THEN
    DELETE FROM public.collaborator_specialties WHERE collaborator_id = p_id;
    INSERT INTO public.specialties (code, name)
    SELECT DISTINCT ON (k) k, btrim(s)
    FROM regexp_split_to_table(c.specialty, '\s*/\s*') s,
         LATERAL (SELECT btrim(regexp_replace(lower(legacy_archive.norm_key(s)), '[^a-z0-9ñ]+', '_', 'g'), '_') AS k) z
    WHERE NOT legacy_archive.is_nullish(s)
    ON CONFLICT (code) DO NOTHING;
    INSERT INTO public.collaborator_specialties (collaborator_id, specialty)
    SELECT DISTINCT p_id, btrim(regexp_replace(lower(legacy_archive.norm_key(s)), '[^a-z0-9ñ]+', '_', 'g'), '_')
    FROM regexp_split_to_table(c.specialty, '\s*/\s*') s WHERE NOT legacy_archive.is_nullish(s);
  END IF;
END $f$;

CREATE OR REPLACE FUNCTION private.norm_sync_collaborators_after() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE o jsonb := CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) END; n jsonb := to_jsonb(NEW); w text[] := '{}';
BEGIN
  IF legacy_archive.changed(o, n, 'personal_phone', 'work_phone', 'home_phone') THEN w := array_append(w, 'phones'); END IF;
  IF legacy_archive.changed(o, n, 'work_email', 'personal_email') THEN w := array_append(w, 'emails'); END IF;
  IF legacy_archive.changed(o, n, 'emergency_contact_name', 'emergency_contact_curp', 'emergency_contact_phone', 'emergency_contact_relationship') THEN w := array_append(w, 'emergency'); END IF;
  IF legacy_archive.changed(o, n, 'health_restrictions') THEN w := array_append(w, 'health'); END IF;
  IF legacy_archive.changed(o, n, 'specialty') THEN w := array_append(w, 'specialties'); END IF;
  IF cardinality(w) > 0 THEN PERFORM private.norm_refresh_collaborator(NEW.id, w); END IF;
  RETURN NULL;
END $f$;

-- ───────────────────────────── companies, manufacturers, job_positions, projects_backoffice (BEFORE) + roles (AFTER)
CREATE OR REPLACE FUNCTION private.norm_sync_companies_before() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE a record;
BEGIN
  IF legacy_archive.changed(CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) END, to_jsonb(NEW), 'address') THEN
    SELECT * INTO a FROM legacy_archive.split_address(NEW.address);
    NEW.address_street := a.street; NEW.address_neighborhood := a.neighborhood; NEW.address_city := a.city;
    NEW.address_state := a.state; NEW.address_postal_code := a.postal_code;
  END IF;
  RETURN NEW;
END $f$;
CREATE OR REPLACE FUNCTION private.norm_sync_companies_after() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
BEGIN
  IF legacy_archive.changed(CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) END, to_jsonb(NEW), 'roles') THEN
    DELETE FROM public.company_roles WHERE company_id = NEW.id;
    INSERT INTO public.company_roles (company_id, role) SELECT NEW.id, r FROM unnest(NEW.roles) r ON CONFLICT DO NOTHING;
  END IF;
  RETURN NULL;
END $f$;

CREATE OR REPLACE FUNCTION private.norm_sync_manufacturers_before() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE o jsonb := CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) END; a record;
BEGIN
  IF legacy_archive.changed(o, to_jsonb(NEW), 'location') THEN
    SELECT * INTO a FROM legacy_archive.split_address(NEW.location);
    NEW.address_street := a.street; NEW.address_city := a.city; NEW.address_state := a.state; NEW.address_postal_code := a.postal_code;
  END IF;
  IF legacy_archive.changed(o, to_jsonb(NEW), 'contact') THEN
    NEW.contact_name := (SELECT btrim(x) FROM unnest(string_to_array(NEW.contact, '·')) WITH ORDINALITY p(x, k)
                         WHERE x !~ '@' AND regexp_replace(x, '\D', '', 'g') !~ '^\d{7,}$' AND NOT legacy_archive.is_nullish(x) ORDER BY k LIMIT 1);
    NEW.contact_email := (SELECT lower(btrim(x)) FROM unnest(string_to_array(NEW.contact, '·')) x WHERE x ~ '@' LIMIT 1);
    NEW.contact_phone := (SELECT btrim(x) FROM unnest(string_to_array(NEW.contact, '·')) x
                          WHERE x !~ '@' AND length(regexp_replace(x, '\D', '', 'g')) >= 7 LIMIT 1);
  END IF;
  RETURN NEW;
END $f$;

CREATE OR REPLACE FUNCTION private.norm_sync_job_positions_before() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
BEGIN
  IF legacy_archive.changed(CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) END, to_jsonb(NEW), 'company') THEN
    NEW.company_id := legacy_archive.resolve_company('job_company', NEW.company);
  END IF;
  RETURN NEW;
END $f$;

CREATE OR REPLACE FUNCTION private.norm_sync_projects_backoffice_before() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
DECLARE o jsonb := CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) END;
BEGIN
  IF legacy_archive.changed(o, to_jsonb(NEW), 'contractor') THEN
    NEW.contractor_company_id := legacy_archive.resolve_company('contractor', NEW.contractor);
  END IF;
  IF legacy_archive.changed(o, to_jsonb(NEW), 'turbines_planned') THEN
    NEW.turbines_planned_norm := CASE WHEN NEW.turbines_planned ~ '^\s*[0-9]+\s*$' THEN NEW.turbines_planned::integer END;
  END IF;
  IF legacy_archive.changed(o, to_jsonb(NEW), 'legacy_source') THEN
    NEW.legacy_system := split_part(NEW.legacy_source, ':', 1);
    NEW.legacy_table := CASE WHEN NEW.legacy_source ~ '^[^:]+:[^:]+:' THEN split_part(NEW.legacy_source, ':', 2) END;
    NEW.legacy_id := CASE WHEN NEW.legacy_source ~ '^[^:]+:[^:]+:' THEN split_part(NEW.legacy_source, ':', 3)
                          ELSE nullif(split_part(NEW.legacy_source, ':', 2), '') END;
    IF NEW.legacy_source IS NULL THEN NEW.legacy_system := NULL; END IF;
  END IF;
  RETURN NEW;
END $f$;

CREATE OR REPLACE FUNCTION private.norm_sync_role_events() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $f$
BEGIN
  IF legacy_archive.changed(CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) END, to_jsonb(NEW),
       'principal_id', 'helper_id', 'principal_substitute_id', 'helper_substitute_id') THEN
    DELETE FROM public.project_role_event_members WHERE event_id = NEW.id;
    INSERT INTO public.project_role_event_members (event_id, role, is_substitute, collaborator_id)
    SELECT NEW.id, m.role, m.sub, m.cid
    FROM (VALUES ('principal', false, NEW.principal_id), ('helper', false, NEW.helper_id),
                 ('principal', true, NEW.principal_substitute_id), ('helper', true, NEW.helper_substitute_id)) m(role, sub, cid)
    WHERE m.cid IS NOT NULL;
  END IF;
  RETURN NULL;
END $f$;

-- ───────────────────────────── triggers
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('projects', 'norm_00_sync_before', 'BEFORE INSERT OR UPDATE', 'private.norm_sync_projects_before'),
    ('projects', 'norm_00_sync_after', 'AFTER INSERT OR UPDATE', 'private.norm_sync_projects_after'),
    ('turbines', 'norm_00_sync_before', 'BEFORE INSERT OR UPDATE', 'private.norm_sync_turbines_before'),
    ('turbines', 'norm_00_sync_after', 'AFTER INSERT OR UPDATE', 'private.norm_sync_turbines_after'),
    ('staff_members', 'norm_00_sync_modules', 'AFTER INSERT OR UPDATE OR DELETE', 'private.norm_sync_modules'),
    ('user_profiles', 'norm_00_sync_modules', 'AFTER INSERT OR UPDATE OR DELETE', 'private.norm_sync_modules'),
    ('wtgmFile', 'norm_00_sync_after', 'AFTER INSERT OR UPDATE', 'private.norm_sync_wtgm'),
    ('materials', 'norm_00_sync_after', 'AFTER INSERT OR UPDATE', 'private.norm_sync_material_brands'),
    ('collaborators', 'norm_00_sync_before', 'BEFORE INSERT OR UPDATE', 'private.norm_sync_collaborators_before'),
    ('collaborators', 'norm_00_sync_after', 'AFTER INSERT OR UPDATE', 'private.norm_sync_collaborators_after'),
    ('companies', 'norm_00_sync_before', 'BEFORE INSERT OR UPDATE', 'private.norm_sync_companies_before'),
    ('companies', 'norm_00_sync_after', 'AFTER INSERT OR UPDATE', 'private.norm_sync_companies_after'),
    ('manufacturers', 'norm_00_sync_before', 'BEFORE INSERT OR UPDATE', 'private.norm_sync_manufacturers_before'),
    ('job_positions', 'norm_00_sync_before', 'BEFORE INSERT OR UPDATE', 'private.norm_sync_job_positions_before'),
    ('projects_backoffice', 'norm_00_sync_before', 'BEFORE INSERT OR UPDATE', 'private.norm_sync_projects_backoffice_before'),
    ('project_role_events', 'norm_00_sync_after', 'AFTER INSERT OR UPDATE', 'private.norm_sync_role_events')) t(tab, name, ev, fn)
  LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS %I ON public.%I', r.name, r.tab);
    EXECUTE format('CREATE TRIGGER %I %s ON public.%I FOR EACH ROW EXECUTE FUNCTION %s()', r.name, r.ev, r.tab, r.fn);
  END LOOP;
END $$;

-- las funciones de sincronización no se exponen por la API
DO $$ DECLARE f record; BEGIN
  FOR f IN SELECT p.oid::regprocedure AS sig FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname = 'private' AND p.proname LIKE 'norm\_%' LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC', f.sig);
  END LOOP; END $$;
COMMIT;
