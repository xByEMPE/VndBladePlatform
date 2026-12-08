-- =====================================================================================
-- 41 · BACKFILL — Activos, empresas y Recursos Humanos (Normalización.xlsx: 1FN 15–23, 3FN 8–9 y 11, Catálogos F)
-- Llena columnas y tablas nuevas. No modifica columnas que la app usa, salvo completar nombres vacíos
-- (first/last/second_last_name de los 59 colaboradores que solo tenían full_name; 0 discrepancias en los 200 restantes).
-- Domicilios: parser heurístico → marcar para revisión antes de la Fase C (el texto original se conserva).
-- Requiere 10–35. Una transacción.
-- =====================================================================================
\set ON_ERROR_STOP 1
BEGIN;
SET LOCAL search_path = public;
SELECT FROM legacy_archive.set_audit(ARRAY['manufacturers','companies','company_roles','job_positions','collaborators','collaborator_phones',
    'collaborator_emails','emergency_contacts','collaborator_emergency_contacts','collaborator_health_restrictions',
    'collaborator_specialties','specialties'], false);

-- ───────────────────────────── fabricantes (1FN 23)
UPDATE manufacturers m SET address_street = a.street, address_city = a.city, address_state = a.state, address_postal_code = a.postal_code
FROM (SELECT id, (legacy_archive.split_address(location)).* FROM manufacturers) a
WHERE a.id = m.id AND NOT legacy_archive.is_nullish(m.location);
UPDATE manufacturers m SET
  contact_name  = (SELECT btrim(x) FROM unnest(string_to_array(m.contact, '·')) WITH ORDINALITY p(x, o)
                   WHERE x !~ '@' AND regexp_replace(x, '\D', '', 'g') !~ '^\d{7,}$' ORDER BY o LIMIT 1),
  contact_email = (SELECT lower(btrim(x)) FROM unnest(string_to_array(m.contact, '·')) x WHERE x ~ '@' LIMIT 1),
  contact_phone = (SELECT btrim(x) FROM unnest(string_to_array(m.contact, '·')) x
                   WHERE x !~ '@' AND length(regexp_replace(x, '\D', '', 'g')) >= 7 LIMIT 1)
WHERE NOT legacy_archive.is_nullish(m.contact);
SELECT FROM legacy_archive.log_step('rrhh.manufacturers_contacto', (SELECT count(*) FROM manufacturers WHERE contact_name IS NOT NULL OR contact_email IS NOT NULL));
SELECT FROM legacy_archive.log_step('rrhh.manufacturers_domicilio', (SELECT count(*) FROM manufacturers WHERE address_street IS NOT NULL), 'parser heurístico: revisar');

-- ───────────────────────────── empresas (1FN 21–22)
UPDATE companies c SET address_street = a.street, address_neighborhood = a.neighborhood, address_city = a.city,
                       address_state = a.state, address_postal_code = a.postal_code
FROM (SELECT id, (legacy_archive.split_address(address)).* FROM companies) a
WHERE a.id = c.id AND NOT legacy_archive.is_nullish(c.address);
SELECT FROM legacy_archive.log_step('rrhh.companies_domicilio', (SELECT count(*) FROM companies WHERE address_street IS NOT NULL), 'parser heurístico: revisar');
INSERT INTO company_roles (company_id, role) SELECT c.id, r FROM companies c, unnest(c.roles) r ON CONFLICT DO NOTHING;
SELECT FROM legacy_archive.log_step('rrhh.company_roles', (SELECT count(*) FROM company_roles));

-- ───────────────────────────── puestos → empresa (3FN 11, D5: VISUS sin empresa)
UPDATE job_positions j SET company_id = c.id
FROM legacy_archive.value_map m JOIN companies c ON c.name = m.canonical
WHERE m.domain = 'job_company' AND m.raw_key = legacy_archive.norm_key(j.company);
SELECT FROM legacy_archive.log_step('rrhh.job_positions_empresa', (SELECT count(*) FROM job_positions WHERE company_id IS NOT NULL),
  'sin empresa: ' || (SELECT count(*) FROM job_positions WHERE company_id IS NULL) || ' (VISUS, D5)');

-- ───────────────────────────── colaboradores: columnas atómicas (1FN 15, Catálogos F punto 5)
UPDATE collaborators c SET
  residence_street = a.street, residence_neighborhood = a.neighborhood, residence_city = a.city,
  residence_state = a.state, residence_postal_code = a.postal_code
FROM (SELECT id, (legacy_archive.split_address(residence)).* FROM collaborators) a
WHERE a.id = c.id AND NOT legacy_archive.is_nullish(c.residence);
SELECT FROM legacy_archive.log_step('rrhh.collaborators_domicilio', (SELECT count(*) FROM collaborators WHERE residence_street IS NOT NULL), 'parser heurístico: revisar');

UPDATE collaborators c SET staff_category = coalesce(
  (SELECT m.canonical FROM legacy_archive.value_map m WHERE m.domain = 'staff_category' AND m.raw_key = legacy_archive.norm_key(c.position_type)),
  (SELECT m.canonical FROM legacy_archive.value_map m WHERE m.domain = 'staff_category' AND m.raw_key = legacy_archive.norm_key(c.area)));
SELECT FROM legacy_archive.log_step('rrhh.staff_category', (SELECT count(*) FROM collaborators WHERE staff_category IS NOT NULL),
  'position_type con nombre de puesto y sin area: quedan NULL para revisión');

UPDATE collaborators c SET
  risk_class = (SELECT m.canonical FROM legacy_archive.value_map m WHERE m.domain = 'risk_class' AND m.raw_key = legacy_archive.norm_key(c.risk_premium)),
  risk_premium_rate = CASE WHEN c.risk_premium ~ '^\s*0*[0-9]*\.[0-9]+\s*%?\s*$' THEN legacy_archive.parse_num(c.risk_premium) END;
SELECT FROM legacy_archive.log_step('rrhh.risk', (SELECT count(*) FROM collaborators WHERE risk_class IS NOT NULL OR risk_premium_rate IS NOT NULL));

-- 59 colaboradores con solo full_name: orden nombre(s) + apellido + apellido (verificado en los 200 restantes).
-- Con partículas (DE, DEL, LA…) el corte es ambiguo: se dejan para revisión manual.
WITH t AS (
  SELECT id, regexp_split_to_array(btrim(full_name), '\s+') AS w FROM collaborators
  WHERE first_name IS NULL AND NOT legacy_archive.is_nullish(full_name)
    AND upper(full_name) !~ '\m(DE|DEL|LA|LAS|LOS|Y|MC|VAN|VON)\M'
    AND array_length(regexp_split_to_array(btrim(full_name), '\s+'), 1) BETWEEN 1 AND 4),
x AS (
  UPDATE collaborators c SET
    first_name = CASE array_length(t.w, 1) WHEN 4 THEN t.w[1] || ' ' || t.w[2] ELSE t.w[1] END,
    last_name = CASE array_length(t.w, 1) WHEN 4 THEN t.w[3] WHEN 1 THEN NULL ELSE t.w[2] END,
    second_last_name = CASE array_length(t.w, 1) WHEN 4 THEN t.w[4] WHEN 3 THEN t.w[3] END
  FROM t WHERE t.id = c.id RETURNING 1)
SELECT FROM legacy_archive.log_step('rrhh.nombres_separados', (SELECT count(*) FROM x));
SELECT FROM legacy_archive.log_step('rrhh.nombres_pendientes', (SELECT count(*) FROM collaborators WHERE first_name IS NULL),
  'full_name con partículas o >4 palabras: separar a mano antes de la Fase C (first_name NOT NULL)');

-- teléfonos (1FN 16): solo lo que es teléfono (≥ 8 dígitos); se guarda solo con dígitos
INSERT INTO collaborator_phones (collaborator_id, phone_number, phone_type)
SELECT c.id, regexp_replace(p.v, '\D', '', 'g'), p.t
FROM collaborators c
CROSS JOIN LATERAL (VALUES (1, c.personal_phone, 'personal'), (2, c.work_phone, 'trabajo'), (3, c.home_phone, 'casa')) p(o, v, t)
WHERE length(regexp_replace(coalesce(p.v, ''), '\D', '', 'g')) >= 8
ORDER BY c.id, p.o
ON CONFLICT DO NOTHING;
SELECT FROM legacy_archive.log_step('rrhh.phones', (SELECT count(*) FROM collaborator_phones));

-- correos (1FN 17)
INSERT INTO collaborator_emails (collaborator_id, email, email_type)
SELECT c.id, lower(btrim(e.v)), e.t
FROM collaborators c
CROSS JOIN LATERAL (VALUES (1, c.work_email, 'trabajo'), (2, c.personal_email, 'personal')) e(o, v, t)
WHERE e.v ~ '@'
ORDER BY c.id, e.o
ON CONFLICT DO NOTHING;
SELECT FROM legacy_archive.log_step('rrhh.emails', (SELECT count(*) FROM collaborator_emails));

-- contactos de emergencia (1FN 18, 3FN 8–9): persona única por CURP; relación al catálogo relationships
CREATE TEMP TABLE tmp_ec ON COMMIT DROP AS
SELECT c.id AS collaborator_id,
       CASE WHEN NOT legacy_archive.is_nullish(c.emergency_contact_name) THEN btrim(c.emergency_contact_name) END AS full_name,
       CASE WHEN NOT legacy_archive.is_nullish(c.emergency_contact_curp) THEN upper(btrim(c.emergency_contact_curp)) END AS curp,
       CASE WHEN length(regexp_replace(coalesce(c.emergency_contact_phone, ''), '\D', '', 'g')) >= 8 THEN btrim(c.emergency_contact_phone) END AS phone,
       (SELECT m.canonical FROM legacy_archive.value_map m WHERE m.domain = 'relationship'
          AND m.raw_key = legacy_archive.norm_key(c.emergency_contact_relationship)) AS relationship
FROM collaborators c;
ALTER TABLE tmp_ec ADD COLUMN contact_key text;
UPDATE tmp_ec SET contact_key = coalesce('curp:' || curp, 'col:' || collaborator_id);
CREATE TEMP TABLE tmp_ec_person ON COMMIT DROP AS
SELECT gen_random_uuid() AS id, contact_key,
       (SELECT x.full_name FROM tmp_ec x WHERE x.contact_key = k.contact_key AND x.full_name IS NOT NULL GROUP BY 1 ORDER BY count(*) DESC LIMIT 1) AS full_name,
       max(curp) AS curp,
       (SELECT x.phone FROM tmp_ec x WHERE x.contact_key = k.contact_key AND x.phone IS NOT NULL GROUP BY 1 ORDER BY count(*) DESC LIMIT 1) AS phone
FROM tmp_ec k GROUP BY contact_key;
INSERT INTO emergency_contacts (id, full_name, curp, phone)
SELECT id, full_name, curp, phone FROM tmp_ec_person WHERE full_name IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS emergency_contacts_curp_key ON emergency_contacts (curp) WHERE curp IS NOT NULL;
INSERT INTO collaborator_emergency_contacts (collaborator_id, emergency_contact_id, relationship)
SELECT e.collaborator_id, p.id, e.relationship
FROM tmp_ec e JOIN tmp_ec_person p USING (contact_key)
WHERE p.full_name IS NOT NULL
ON CONFLICT DO NOTHING;
SELECT FROM legacy_archive.log_step('rrhh.emergency_contacts', (SELECT count(*) FROM emergency_contacts));
SELECT FROM legacy_archive.log_step('rrhh.collaborator_emergency_contacts', (SELECT count(*) FROM collaborator_emergency_contacts),
  'sin nombre del contacto (no se crea persona): ' ||
  (SELECT count(*) FROM tmp_ec e JOIN tmp_ec_person p USING (contact_key) WHERE p.full_name IS NULL AND (e.curp IS NOT NULL OR e.phone IS NOT NULL)));

-- restricciones de salud (1FN 19): 'NINGUNA', 'NO'… = sin fila
INSERT INTO collaborator_health_restrictions (collaborator_id, restriction)
SELECT DISTINCT c.id, upper(btrim(r))
FROM collaborators c, regexp_split_to_table(c.health_restrictions, '\s*[,;/]\s*') r
WHERE NOT legacy_archive.is_nullish(r)
  AND legacy_archive.norm_key(r) !~ '^(NINGUNA|NINGUNO|NINGINO|NO|NADA|SIN RESTRICCION(ES)?)$';
SELECT FROM legacy_archive.log_step('rrhh.health_restrictions', (SELECT count(*) FROM collaborator_health_restrictions));

-- especialidades (1FN 20, Catálogos F): una por fila; catálogo con las grafías unificadas (mayúsculas/acentos)
CREATE TEMP TABLE tmp_spec ON COMMIT DROP AS
SELECT c.id AS collaborator_id, btrim(s) AS raw,
       btrim(regexp_replace(lower(legacy_archive.norm_key(s)), '[^a-z0-9ñ]+', '_', 'g'), '_') AS code
FROM collaborators c, regexp_split_to_table(c.specialty, '\s*/\s*') s
WHERE NOT legacy_archive.is_nullish(s);
INSERT INTO specialties (code, name)
SELECT code, (SELECT x.raw FROM tmp_spec x WHERE x.code = t.code GROUP BY 1 ORDER BY count(*) DESC, 1 LIMIT 1)
FROM tmp_spec t GROUP BY code
ON CONFLICT (code) DO NOTHING;
INSERT INTO collaborator_specialties (collaborator_id, specialty)
SELECT DISTINCT collaborator_id, code FROM tmp_spec ON CONFLICT DO NOTHING;
SELECT FROM legacy_archive.log_step('rrhh.specialties', (SELECT count(*) FROM specialties), 'agrupación fina a validar con Operaciones');
SELECT FROM legacy_archive.log_step('rrhh.collaborator_specialties', (SELECT count(*) FROM collaborator_specialties));

SELECT FROM legacy_archive.set_audit(ARRAY['manufacturers','companies','company_roles','job_positions','collaborators','collaborator_phones',
    'collaborator_emails','emergency_contacts','collaborator_emergency_contacts','collaborator_health_restrictions',
    'collaborator_specialties','specialties'], true);
COMMIT;
NOTIFY pgrst, 'reload schema';
