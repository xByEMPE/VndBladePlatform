-- =====================================================================================
-- 35 · Funciones de limpieza usadas por 40_backfill_*.sql y 50_sync_triggers.sql (esquema legacy_archive).
-- Reglas de Normalización.xlsx (1FN/2FN): 'n/a' deja de ser un valor; números con coma de miles o decimal;
-- longitudes a mm (cm ×10, m ×1000); lotes múltiples en una celda → una fila por lote.
-- Nada aquí modifica datos. Reversa: 99_revertir_todo.sql (DROP de las funciones).
-- =====================================================================================
\set ON_ERROR_STOP 1
BEGIN;

-- Valor vacío o marcador de «sin dato» ('', 'n/a', 'NA', 'N/A N/A', '---', 'SD', 'SN', '0000-00-00')
CREATE OR REPLACE FUNCTION legacy_archive.is_nullish(v text) RETURNS boolean LANGUAGE sql IMMUTABLE AS $f$
  SELECT v IS NULL
      OR btrim(v) = ''
      OR btrim(v) ~ '^0000-00-00'
      OR regexp_replace(upper(v), '[^A-Z0-9]', '', 'g') ~ '^((NA)+|N|SN|SD|NAN)?$'
$f$;

-- Primer número del texto. '50,000' → 50000 (coma de miles); '64,5' → 64.5; '- 25' → -25; '17, 000' → NULL (ambiguo)
CREATE OR REPLACE FUNCTION legacy_archive.parse_num(v text) RETURNS numeric LANGUAGE plpgsql IMMUTABLE AS $f$
DECLARE m text;
BEGIN
  IF legacy_archive.is_nullish(v) THEN RETURN NULL; END IF;
  IF v ~ '[0-9],\s+[0-9]{3}' THEN RETURN NULL; END IF;                        -- '17, 000': ambiguo
  m := substring(v FROM '(-?\s*[0-9]+(?:[.,][0-9]+)*)');
  IF m IS NULL THEN RETURN NULL; END IF;
  m := replace(m, ' ', '');
  IF m ~ '^-?[0-9]{1,3}(,[0-9]{3})+$' THEN m := replace(m, ',', '');          -- miles con coma
  ELSIF m ~ '^-?[0-9]{1,3}(\.[0-9]{3}){2,}$' THEN m := replace(m, '.', '');    -- miles con punto (1.200.000)
  ELSE m := replace(m, ',', '.');
  END IF;
  IF m ~ '\..*\.' THEN RETURN NULL; END IF;
  RETURN m::numeric;
EXCEPTION WHEN others THEN RETURN NULL;
END $f$;

-- Factor a mm según la unidad escrita junto al número (sin unidad → p_default)
CREATE OR REPLACE FUNCTION legacy_archive.unit_factor_mm(u text, p_default numeric DEFAULT 1) RETURNS numeric LANGUAGE sql IMMUTABLE AS $f$
  SELECT CASE
    WHEN u ~* '^\s*(mm|mil[ií]m)' THEN 1
    WHEN u ~* '^\s*(cm|cent[ií]m)' THEN 10
    WHEN u ~* '^\s*(m|mts?|metros?)(\W|$)' THEN 1000
    ELSE p_default END
$f$;

-- Longitud en mm de un texto con un solo valor ('5 MM', '0.3 MM.', '2 cm'); sin unidad → p_default_factor
CREATE OR REPLACE FUNCTION legacy_archive.len_mm(v text, p_default_factor numeric DEFAULT 1) RETURNS numeric LANGUAGE sql IMMUTABLE AS $f$
  SELECT legacy_archive.parse_num(v)
         * legacy_archive.unit_factor_mm(substring(v FROM '[0-9]\s*([A-Za-zÍí]+)'), p_default_factor)
$f$;

-- Medida 'A × B' (x, X, *, ×) con unidades opcionales → (a_mm, b_mm). La unidad escrita en un lado aplica al otro.
CREATE OR REPLACE FUNCTION legacy_archive.dims_mm(v text, OUT a_mm numeric, OUT b_mm numeric)
LANGUAGE plpgsql IMMUTABLE AS $f$
DECLARE r text[]; fa numeric; fb numeric;
BEGIN
  IF legacy_archive.is_nullish(v) THEN RETURN; END IF;
  r := regexp_match(upper(v),
    '([0-9]+(?:[.,][0-9]+)?)\s*(MM|CM|MTS|M)?\.?[^0-9X*×]*?\s*[X*×]\s*[^0-9]*?([0-9]+(?:[.,][0-9]+)?)\s*(MM|CM|MTS|M)?');
  IF r IS NULL THEN RETURN; END IF;
  fa := legacy_archive.unit_factor_mm(r[2], NULL);
  fb := legacy_archive.unit_factor_mm(r[4], NULL);
  a_mm := legacy_archive.parse_num(r[1]) * coalesce(fa, fb, 1);
  b_mm := legacy_archive.parse_num(r[3]) * coalesce(fb, fa, 1);
END $f$;

-- Fecha segura (ISO o dd/mm/aaaa); '0000-00-00' y textos → NULL
CREATE OR REPLACE FUNCTION legacy_archive.parse_date(v text) RETURNS date LANGUAGE plpgsql IMMUTABLE AS $f$
BEGIN
  IF legacy_archive.is_nullish(v) THEN RETURN NULL; END IF;
  IF v ~ '^\s*\d{4}-\d{2}-\d{2}' THEN RETURN substring(v FROM '\d{4}-\d{2}-\d{2}')::date; END IF;
  IF v ~ '^\s*\d{1,2}/\d{1,2}/\d{4}' THEN RETURN to_date(substring(v FROM '\d{1,2}/\d{1,2}/\d{4}'), 'DD/MM/YYYY'); END IF;
  RETURN NULL;
EXCEPTION WHEN others THEN RETURN NULL;
END $f$;

-- Varios lotes en una celda → una fila por lote (1FN). 'A:301/B:302', 'A/301-B/302', '301-302' (dos números ≥4 dígitos),
-- '301/302', '301//302'. Un código con letras y guion ('F127-037') es UN lote.
CREATE OR REPLACE FUNCTION legacy_archive.split_lots(v text)
RETURNS TABLE (lot_seq smallint, component text, lot text) LANGUAGE plpgsql IMMUTABLE AS $f$
DECLARE s text; part text; sub text; n smallint := 0; m text[];
BEGIN
  IF legacy_archive.is_nullish(v) THEN RETURN; END IF;
  s := upper(btrim(v));
  s := regexp_replace(s, '\*', '', 'g');
  s := regexp_replace(s, '[.\s]+$', '');
  IF s ~ '(^|[^A-Z0-9])[AB]\s*[:/-]\s*[0-9A-Z]' THEN                       -- lotes por componente A / B
    FOR m IN SELECT regexp_matches(s, '(?:^|[^A-Z0-9])([AB])\s*[:/-]\s*([0-9A-Z]+)', 'g') LOOP
      n := n + 1; lot_seq := n; component := m[1]; lot := m[2]; RETURN NEXT;
    END LOOP;
    RETURN;
  END IF;
  FOREACH part IN ARRAY regexp_split_to_array(s, '\s*(/+|,|;|\s+Y\s+)\s*') LOOP
    CONTINUE WHEN legacy_archive.is_nullish(part);
    IF part ~ '^[0-9]{4,}\s*-\s*[0-9]{4,}$' THEN
      FOREACH sub IN ARRAY regexp_split_to_array(part, '\s*-\s*') LOOP
        n := n + 1; lot_seq := n; component := NULL; lot := sub; RETURN NEXT;
      END LOOP;
    ELSE
      n := n + 1; lot_seq := n; component := NULL; lot := part; RETURN NEXT;
    END IF;
  END LOOP;
END $f$;

-- Unidad de cantidad normalizada ('GRS' → g, 'PZAS' → pza, 'CARTUCHOS' → cartucho…); NULL si no hay unidad
CREATE OR REPLACE FUNCTION legacy_archive.norm_qty_unit(u text) RETURNS text LANGUAGE sql IMMUTABLE AS $f$
  SELECT CASE
    WHEN w IS NULL THEN NULL
    WHEN w ~ '^(G|GR|GRS|GRN|GN|GRAMOS?)$' THEN 'g'
    WHEN w ~ '^(KG|KGS|KILOS?)$' THEN 'kg'
    WHEN w ~ '^(PZ|PZA|PZAS|PZS|PIEZAS?)$' THEN 'pza'
    WHEN w ~ '^(ML|MILILITROS?)$' THEN 'ml'
    WHEN w ~ '^(L|LT|LTS|LITROS?)$' THEN 'l'
    WHEN w ~ '^CARTUCHOS?$' THEN 'cartucho'
    WHEN w ~ '^TUBOS?$' THEN 'tubo'
    WHEN w ~ '^BOTES?$' THEN 'bote'
    WHEN w ~ '^ROLLOS?$' THEN 'rollo'
    WHEN w ~ '^PAR(ES)?$' THEN 'par'
    WHEN w ~ '^(MM|MIL[IÍ]METROS?)$' THEN 'mm'
    ELSE lower(w) END
  FROM (SELECT nullif(upper(substring(u FROM '([A-Za-zÍí]+)')), '') AS w) s
$f$;

-- Tiempo de curado en minutos: '1:30 HRS' → 90, '2 HORAS' → 120, '1.5 HRS' → 90, '45 MIN' → 45; número sin unidad → NULL
CREATE OR REPLACE FUNCTION legacy_archive.cure_minutes(v text) RETURNS integer LANGUAGE plpgsql IMMUTABLE AS $f$
DECLARE r text[]; n numeric;
BEGIN
  IF legacy_archive.is_nullish(v) THEN RETURN NULL; END IF;
  r := regexp_match(v, '(\d+)\s*:\s*(\d{1,2})');
  IF r IS NOT NULL THEN RETURN r[1]::int * 60 + r[2]::int; END IF;
  n := legacy_archive.parse_num(v);
  IF n IS NULL THEN RETURN NULL; END IF;
  IF v ~* '[0-9]\s*(min|minutos?|m\.?$)' THEN RETURN round(n); END IF;
  IF v ~* '[0-9]\s*(h|hr|hrs|horas?)\M' THEN RETURN round(n * 60); END IF;
  RETURN NULL;
END $f$;

-- Domicilio completo → partes (1FN 15, 21, 23: «el parser es heurístico y la migración requiere revisión»).
-- C.P. = 5 dígitos; colonia tras 'Col.'/'Colonia'/'Fracc.'; estado de la lista de entidades de México;
-- ciudad = segmento anterior al del estado; calle = primer segmento. El texto original NO se toca.
CREATE OR REPLACE FUNCTION legacy_archive.split_address(v text,
  OUT street text, OUT neighborhood text, OUT city text, OUT state text, OUT postal_code text)
LANGUAGE plpgsql IMMUTABLE AS $f$
DECLARE parts text[]; u text; i int; st record; idx int;
BEGIN
  IF legacy_archive.is_nullish(v) THEN RETURN; END IF;
  u := upper(translate(v, 'áéíóúÁÉÍÓÚüÜ', 'aeiouAEIOUuU'));
  postal_code := substring(v FROM '(?:^|[^0-9#])([0-9]{5})(?:[^0-9]|$)');
  neighborhood := nullif(btrim(substring(v FROM '(?i)(?:^|[\s,.])(?:col\.?|colonia|fracc\.?|fraccionamiento)\s+([^,]+?)(?:\s*,|\s+c\.?\s?p\.?|\s+d\.\s?f\.?|\s+[0-9]{5}|$)')), '');
  FOR st IN SELECT * FROM (VALUES
      ('CIUDAD DE MEXICO', '\m(CIUDAD DE MEXICO|CDMX|C\.?D\.?M\.?X\.?|D\.\s?F\.?|DISTRITO FEDERAL|CUIDAD DE MEXICO)\M'),
      ('AGUASCALIENTES', '\mAGUASCALIENTES\M'), ('BAJA CALIFORNIA SUR', '\mBAJA CALIFORNIA SUR\M'),
      ('BAJA CALIFORNIA', '\mBAJA CALIFORNIA\M'), ('CAMPECHE', '\mCAMPECHE\M'), ('CHIAPAS', '\mCHIAPAS\M'),
      ('CHIHUAHUA', '\mCHIHUAHUA\M'), ('COAHUILA', '\mCOAHUILA\M'), ('COLIMA', '\mCOLIMA\M'), ('DURANGO', '\mDURANGO\M'),
      ('GUANAJUATO', '\mGUANAJUATO\M'), ('GUERRERO', '\mGUERRERO\M'), ('HIDALGO', '(?<!MIGUEL )\mHIDALGO\M'),
      ('JALISCO', '\mJALISCO\M'), ('MICHOACAN', '\mMICHOACAN\M'), ('MORELOS', '\mMORELOS\M'), ('NAYARIT', '\mNAYARIT\M'),
      ('NUEVO LEON', '\mNUEVO LEON\M'), ('OAXACA', '\mOAXACA\M'), ('PUEBLA', '\mPUEBLA\M'), ('QUERETARO', '\mQUERETARO\M'),
      ('QUINTANA ROO', '\mQUINTANA ROO\M'), ('SAN LUIS POTOSI', '\mSAN LUIS POTOSI\M'), ('SINALOA', '\mSINALOA\M'),
      ('SONORA', '\mSONORA\M'), ('TABASCO', '\mTABASCO\M'), ('TAMAULIPAS', '\mTAMAULIPAS\M'), ('TLAXCALA', '\mTLAXCALA\M'),
      ('VERACRUZ', '\mVERACRUZ\M'), ('YUCATAN', '\mYUCATAN\M'), ('ZACATECAS', '\mZACATECAS\M'),
      ('ESTADO DE MEXICO', '\m(ESTADO DE MEXICO|EDO\.?\s?(DE\s)?MEX\.?|EDOMEX)\M')) s(name, re)
  LOOP
    -- el estado se busca fuera del primer segmento (calle): 'Boulevard Tamaulipas 3191' no es el estado
    IF array_length(regexp_split_to_array(btrim(v), '\s*,\s*'), 1) > 1
       AND substring(u FROM position(',' IN u) + 1) ~ st.re THEN state := st.name; EXIT; END IF;
  END LOOP;
  parts := regexp_split_to_array(btrim(v), '\s*,\s*');
  street := nullif(btrim(regexp_replace(parts[1], '(?i)\s*(col\.?|colonia|fracc\.?)\s.*$', '')), '');
  IF array_length(parts, 1) > 1 AND parts[2] ~* '^(no\.?\s*|#\s*)?[0-9]+[a-z]?$' THEN street := street || ' ' || parts[2]; END IF;
  IF state IS NOT NULL AND array_length(parts, 1) > 1 THEN
    FOR i IN 2 .. array_length(parts, 1) LOOP
      IF upper(translate(parts[i], 'áéíóúÁÉÍÓÚ', 'aeiouAEIOU')) ~ (SELECT re FROM (VALUES (1)) x(y),
         LATERAL (SELECT '\m' || split_part(state, ' ', 1)) z(re)) THEN idx := i; EXIT; END IF;
    END LOOP;
    IF idx IS NOT NULL AND idx > 2 THEN
      city := nullif(btrim(regexp_replace(parts[idx - 1], '(?i)(c\.?\s?p\.?:?\s*)?[0-9]{5}', '')), '');
      IF city ~* '^(col\.?|colonia|fracc)' OR city ~ '^[0-9]' THEN city := NULL; END IF;
    END IF;
  END IF;
END $f$;

-- Apaga/enciende TODOS los triggers de usuario (auditoría, updated_at…) de las tablas del backfill:
-- la migración no debe tocar updated_at ni llenar audit_logs fila a fila. Las FK siguen activas (son triggers internos).
CREATE OR REPLACE FUNCTION legacy_archive.set_audit(p_tables text[], p_enable boolean) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY p_tables LOOP
    EXECUTE format('ALTER TABLE public.%I %s TRIGGER USER', t, CASE WHEN p_enable THEN 'ENABLE' ELSE 'DISABLE' END);
  END LOOP;
END $f$;

-- Bitácora de cada paso del backfill (filas afectadas): la lee 80_verificar.sql
CREATE TABLE IF NOT EXISTS legacy_archive.backfill_log (
  step text PRIMARY KEY,
  rows_affected bigint NOT NULL,
  note text,
  logged_at timestamptz NOT NULL DEFAULT now());
CREATE OR REPLACE FUNCTION legacy_archive.log_step(p_step text, p_rows bigint, p_note text DEFAULT NULL) RETURNS void
LANGUAGE sql AS $f$
  INSERT INTO legacy_archive.backfill_log (step, rows_affected, note) VALUES (p_step, p_rows, p_note)
  ON CONFLICT (step) DO UPDATE SET rows_affected = EXCLUDED.rows_affected, note = EXCLUDED.note, logged_at = now();
$f$;

COMMIT;
