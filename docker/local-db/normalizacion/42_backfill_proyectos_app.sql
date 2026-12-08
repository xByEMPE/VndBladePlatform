-- =====================================================================================
-- 42 · BACKFILL — Proyectos back-office y app de inspección (Normalización.xlsx: 1FN 24–35, 3FN 10, Catálogos E–F)
-- Decisiones del usuario: D3 ('OAXACA 2' → OAXACA II, 'OAXACA 3' → OAXACA III, se borra el proyecto vacío 'prueba'),
-- D5 (contratista VISUS → NULL), D2 (personas → auth.users).
-- Vínculos manuales que NO se adivinan: turbines.wind_turbine_id y blades.physical_blade_id quedan NULL.
-- Requiere 10–35. Una transacción.
-- =====================================================================================
\set ON_ERROR_STOP 1
BEGIN;
SET LOCAL search_path = public;
SELECT FROM legacy_archive.set_audit(ARRAY['projects_backoffice','project_role_events','project_role_event_members','projects',
  'project_members','turbines','turbine_stitched_images','turbine_section_aliases','user_modules','wtgm_photos','wtgm_missing_fields'], false);

-- ───────────────────────────── back-office (1FN 24, 3FN 10, Catálogos F)
UPDATE projects_backoffice p SET
  legacy_system = split_part(p.legacy_source, ':', 1),
  legacy_table  = CASE WHEN p.legacy_source ~ '^[^:]+:[^:]+:' THEN split_part(p.legacy_source, ':', 2) END,
  legacy_id     = CASE WHEN p.legacy_source ~ '^[^:]+:[^:]+:' THEN split_part(p.legacy_source, ':', 3) ELSE split_part(p.legacy_source, ':', 2) END,
  turbines_planned_norm = CASE WHEN p.turbines_planned ~ '^\s*[0-9]+\s*$' THEN p.turbines_planned::integer END,
  contractor_company_id = (SELECT c.id FROM legacy_archive.value_map m JOIN companies c ON c.name = m.canonical
                           WHERE m.domain = 'contractor' AND m.raw_key = legacy_archive.norm_key(p.contractor))
WHERE p.legacy_source IS NOT NULL OR p.turbines_planned IS NOT NULL OR p.contractor IS NOT NULL;
SELECT FROM legacy_archive.log_step('pry.contractor_company', (SELECT count(*) FROM projects_backoffice WHERE contractor_company_id IS NOT NULL),
  'contratista sin empresa (VISUS u otro): ' || (SELECT count(*) FROM projects_backoffice WHERE contractor IS NOT NULL AND contractor_company_id IS NULL));
SELECT FROM legacy_archive.log_step('pry.turbines_planned', (SELECT count(*) FROM projects_backoffice WHERE turbines_planned_norm IS NOT NULL),
  'texto no numérico: ' || (SELECT count(*) FROM projects_backoffice WHERE NOT legacy_archive.is_nullish(turbines_planned) AND turbines_planned_norm IS NULL));

-- titular / suplente × rol → una fila por persona (1FN 25–26)
INSERT INTO project_role_event_members (event_id, role, is_substitute, collaborator_id)
SELECT e.id, m.role, m.sub, m.cid
FROM project_role_events e
CROSS JOIN LATERAL (VALUES ('principal', false, e.principal_id), ('helper', false, e.helper_id),
                           ('principal', true, e.principal_substitute_id), ('helper', true, e.helper_substitute_id)) m(role, sub, cid)
WHERE m.cid IS NOT NULL;
SELECT FROM legacy_archive.log_step('pry.role_event_members', (SELECT count(*) FROM project_role_event_members));

-- ───────────────────────────── app de inspección: proyectos (D3)
WITH d AS (
  DELETE FROM projects p WHERE p.name = 'prueba'
    AND NOT EXISTS (SELECT 1 FROM turbines t WHERE t.project_id = p.id)
    AND NOT EXISTS (SELECT 1 FROM project_access a WHERE a.project_id = p.id)
    AND NOT EXISTS (SELECT 1 FROM project_farms f WHERE f.project_id = p.id)
  RETURNING 1)
SELECT FROM legacy_archive.log_step('pry.prueba_borrado', (SELECT count(*) FROM d), 'D3: proyecto vacío; copia en legacy_archive.projects');

UPDATE projects p SET wind_farm_id = w.id                      -- mapa D3 (OAXACA 2/3) y, si no hay entrada, nombre exacto
FROM wind_farms w
WHERE upper(btrim(w.name)) = upper(btrim(coalesce(
        (SELECT m.canonical FROM legacy_archive.value_map m WHERE m.domain = 'wind_farm' AND m.raw_key = legacy_archive.norm_key(p.wind_farm)),
        p.wind_farm)));
SELECT FROM legacy_archive.log_step('pry.projects_parque', (SELECT count(*) FROM projects WHERE wind_farm_id IS NOT NULL),
  'sin parque: ' || (SELECT count(*) FROM projects WHERE wind_farm_id IS NULL));

-- miembros: staff_list (en su orden) + pares (nombre, correo) de cada rol (1FN 27–28)
INSERT INTO project_members (project_id, member_seq, role, user_id, full_name, email)
SELECT p.id, s.ord::smallint, coalesce(nullif(btrim(s.e->>'role'), ''), 'staff'),
       (SELECT u.id FROM auth.users u WHERE u.id::text IN (s.e->>'user_id', s.e->>'id') LIMIT 1),
       nullif(btrim(coalesce(s.e->>'full_name', s.e->>'fullName')), ''),
       nullif(lower(btrim(s.e->>'email')), '')
FROM projects p
CROSS JOIN LATERAL jsonb_array_elements(CASE WHEN jsonb_typeof(p.staff_list) = 'array' THEN p.staff_list ELSE '[]' END)
  WITH ORDINALITY s(e, ord);
INSERT INTO project_members (project_id, member_seq, role, full_name, email)
SELECT p.id, (coalesce((SELECT max(m.member_seq) FROM project_members m WHERE m.project_id = p.id), 0)
              + row_number() OVER (PARTITION BY p.id ORDER BY r.o))::smallint,
       r.role, nullif(btrim(r.n), ''), nullif(lower(btrim(r.e)), '')
FROM projects p
CROSS JOIN LATERAL (VALUES (1, 'park_manager', p.park_manager, p.park_manager_email),
                           (2, 'technical_lead', p.technical_lead, p.technical_lead_email),
                           (3, 'review_personnel', p.review_personnel, p.review_personnel_email)) r(o, role, n, e)
WHERE NOT (legacy_archive.is_nullish(r.n) AND legacy_archive.is_nullish(r.e));
SELECT FROM legacy_archive.log_step('pry.project_members', (SELECT count(*) FROM project_members), '39 en la auditoría − 4 del proyecto prueba (D3)');

-- turbinas de la app: coordenadas → lat/lon + alias de sección; stitched → una fila por pala y lado (1FN 29–30)
UPDATE turbines t SET lat = x.lat, lon = x.lon
FROM (SELECT id, r[1]::double precision AS lat, r[2]::double precision AS lon
      FROM (SELECT id, regexp_match(CASE jsonb_typeof(coordinates) WHEN 'string' THEN coordinates #>> '{}' ELSE coordinates->>'_raw' END,
                                    '(-?[0-9]+\.[0-9]+)\s*,\s*(-?[0-9]+\.[0-9]+)') AS r
            FROM turbines) s WHERE r IS NOT NULL) x
WHERE x.id = t.id AND x.lat BETWEEN -90 AND 90 AND x.lon BETWEEN -180 AND 180;
SELECT FROM legacy_archive.log_step('pry.turbines_latlon', (SELECT count(*) FROM turbines WHERE lat IS NOT NULL));

INSERT INTO turbine_section_aliases (turbine_id, section, maps_to)
SELECT t.id, a.k::capture_section_enum, a.v::capture_section_enum
FROM turbines t, jsonb_each_text(t.coordinates->'_section_aliases') a(k, v)
WHERE jsonb_typeof(t.coordinates) = 'object' AND jsonb_typeof(t.coordinates->'_section_aliases') = 'object';
SELECT FROM legacy_archive.log_step('pry.turbine_section_aliases', (SELECT count(*) FROM turbine_section_aliases));

INSERT INTO turbine_stitched_images (turbine_id, blade_position, blade_side, storage_path)
SELECT t.id, b.pos::blade_position_enum, s.side, s.path
FROM turbines t
CROSS JOIN LATERAL jsonb_each(CASE WHEN jsonb_typeof(t.stitched) = 'object' THEN t.stitched ELSE '{}' END) b(pos, obj)
CROSS JOIN LATERAL jsonb_each_text(CASE WHEN jsonb_typeof(b.obj) = 'object' THEN b.obj ELSE '{}' END) s(side, path)
WHERE b.pos IN ('A', 'B', 'C') AND NOT legacy_archive.is_nullish(s.path);
SELECT FROM legacy_archive.log_step('pry.turbine_stitched_images', (SELECT count(*) FROM turbine_stitched_images));

-- módulos permitidos (1FN 31–32; staff_members es la adaptación Docker) → auth.users (D2)
INSERT INTO user_modules (user_id, module_code)
SELECT DISTINCT u.uid, m.code
FROM (SELECT user_id AS uid, allowed_modules AS mods FROM staff_members
      UNION ALL SELECT id, allowed_modules FROM user_profiles) u
CROSS JOIN LATERAL jsonb_array_elements_text(CASE WHEN jsonb_typeof(u.mods) = 'array' THEN u.mods ELSE '[]' END) m(code)
WHERE EXISTS (SELECT 1 FROM auth.users a WHERE a.id = u.uid) AND NOT legacy_archive.is_nullish(m.code);
SELECT FROM legacy_archive.log_step('pry.user_modules', (SELECT count(*) FROM user_modules));

-- wtgmFile (1FN 33–35)
INSERT INTO wtgm_missing_fields (wtgm_file_id, field_name)
SELECT DISTINCT w.id, btrim(f) FROM "wtgmFile" w, unnest(w.missing_fields) f WHERE NOT legacy_archive.is_nullish(f);
INSERT INTO wtgm_photos (wtgm_file_id, photo_index, path, name, width, height)
SELECT w.id, p.i, p.path, p.name, p.w, p.h FROM "wtgmFile" w
CROSS JOIN LATERAL (VALUES (1::smallint, w.photo1_path, w.photo1_name, w.photo1_width, w.photo1_height),
                           (2::smallint, w.photo2_path, w.photo2_name, w.photo2_width, w.photo2_height)) p(i, path, name, w, h)
WHERE coalesce(p.path, p.name) IS NOT NULL OR p.w IS NOT NULL OR p.h IS NOT NULL;
SELECT FROM legacy_archive.log_step('pry.wtgm_missing_fields', (SELECT count(*) FROM wtgm_missing_fields));
SELECT FROM legacy_archive.log_step('pry.wtgm_photos', (SELECT count(*) FROM wtgm_photos));

SELECT FROM legacy_archive.set_audit(ARRAY['projects_backoffice','project_role_events','project_role_event_members','projects',
  'project_members','turbines','turbine_stitched_images','turbine_section_aliases','user_modules','wtgm_photos','wtgm_missing_fields'], true);
COMMIT;
NOTIFY pgrst, 'reload schema';
