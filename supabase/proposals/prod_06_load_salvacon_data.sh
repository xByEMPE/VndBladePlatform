#!/usr/bin/env bash
# prod_06 · BORRADOR · carga de datos Salvacon (F1–F4) de PRUEBAS a un destino (producción o la base local de ensayo).
#
# Los datos NO pasan por el chat: se copian directamente de la base origen a la destino con psql (\copy).
# Las cadenas de conexión se leen de variables de entorno (nunca se escriben aquí ni se imprimen):
#   SRC_DB_URL = pruebas      (Supabase > Connect > Session pooler, rol postgres.tddtfhmkjlpbcqtahcgf)
#   DST_DB_URL = destino      (ensayo local: postgresql://postgres:postgres@localhost:5432/prodstate
#                              producción:   Session pooler, rol postgres.yhmhpxwnxcbpouyoxarr)
# Uso (PowerShell o Git Bash; psql se ejecuta DENTRO del contenedor avances-local-db, que debe estar arriba):
#   bash supabase/proposals/prod_06_load_salvacon_data.sh            # ENSAYO: carga, verifica y hace ROLLBACK
#   bash supabase/proposals/prod_06_load_salvacon_data.sh --commit   # igual, pero confirma
#
# Cómo funciona (todo en el destino, sin tocar nada hasta el final):
#   1) Copia cada tabla de pruebas a un esquema temporal stg_load (CSV por tubería, columnas por nombre).
#   2) UNA transacción: informe de solapamientos, abort si hay nombres iguales con id distinto, desactiva SOLO los
#      triggers de auditoría de las tablas cargadas (evita ~45 mil filas de audit_logs), inserta en orden de
#      dependencias, verifica conteos, registra UNA fila resumen en audit_logs, reactiva los triggers y
#      COMMIT (--commit) o ROLLBACK (por defecto).
#   3) Borra stg_load.
# Tablas que ya existen en producción (companies, wind_farms, wind_turbines): se conservan sus filas; solo se
# completan las columnas nuevas (companies, wind_farms) o se agregan los aerogeneradores que falten.
# Requiere prod_01..prod_05 aplicados en el destino.
set -euo pipefail
export MSYS_NO_PATHCONV=1

# Las cadenas pueden venir del entorno o de un archivo LOCAL fuera del repo (por defecto ~/.vnd-load.env, con dos líneas:
#   SRC_DB_URL='postgresql://...'   y   DST_DB_URL='postgresql://...').  Nunca se imprimen. Bórralo al terminar.
ENV_FILE="${LOAD_ENV_FILE:-$HOME/.vnd-load.env}"
# tr quita los \r de Windows y la marca BOM (EF BB BF) que mete el Bloc de notas.
if [[ -f "$ENV_FILE" ]]; then set -a; source <(tr -d '\r\357\273\277' < "$ENV_FILE"); set +a; fi

: "${SRC_DB_URL:?Define SRC_DB_URL (base de pruebas)}"
: "${DST_DB_URL:?Define DST_DB_URL (base destino)}"
C="${PSQL_CONTAINER:-avances-local-db}"
FINISH="ROLLBACK"; [[ "${1:-}" == "--commit" ]] && FINISH="COMMIT"

src() { docker exec -i -e SRC_DB_URL "$C" sh -c 'psql "$SRC_DB_URL" -v ON_ERROR_STOP=1 -q "$@"' _ "$@"; }
dst() { docker exec -i -e DST_DB_URL "$C" sh -c 'psql "$DST_DB_URL" -v ON_ERROR_STOP=1 -q "$@"' _ "$@"; }

# Orden de dependencias (FK).
TABLES=(companies manufacturers manufacturer_models wind_farms wind_turbines wind_farm_clients company_contacts
        job_positions collaborators components services materials vehicles projects_backoffice
        project_wind_farms project_turbines project_teams project_technicians project_role_events)

echo "== destino: comprobando que prod_01..prod_05 están aplicados"
dst -At -c "select case when to_regclass('public.projects_backoffice') is not null
                         and exists (select 1 from information_schema.columns where table_schema='public' and table_name='wind_farms' and column_name='client_id')
                         and exists (select 1 from information_schema.columns where table_schema='public' and table_name='companies' and column_name='roles')
                    then 'ok' else 'FALTA' end" | grep -qx ok || { echo "El destino no tiene la estructura (aplica prod_01..prod_05 primero)"; exit 1; }

echo "== destino: esquema temporal stg_load"
dst -c "drop schema if exists stg_load cascade; create schema stg_load;"
for t in "${TABLES[@]}"; do
  dst -c "create table stg_load.${t} (like public.${t});"
done

echo "== copiando de pruebas a stg_load"
for t in "${TABLES[@]}"; do
  cols=$(dst -At -c "select string_agg(quote_ident(column_name), ',' order by ordinal_position) from information_schema.columns where table_schema='stg_load' and table_name='${t}'")
  src -c "\\copy (select ${cols} from public.${t}) to stdout with (format csv)" \
    | dst -c "\\copy stg_load.${t} (${cols}) from stdin with (format csv)"
  n=$(dst -At -c "select count(*) from stg_load.${t}")
  printf '   %-22s %8s filas\n' "$t" "$n"
done

echo "== fusionando en el destino (${FINISH})"
dst -v finish="$FINISH" -f - <<'SQL'
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL statement_timeout = '15min';

-- ---------- Informe de solapamientos ----------
SELECT 'companies: ya existen por id' AS informe, count(*) FROM stg_load.companies s JOIN public.companies p ON p.id = s.id
UNION ALL SELECT 'wind_farms: ya existen por id', count(*) FROM stg_load.wind_farms s JOIN public.wind_farms p ON p.id = s.id
UNION ALL SELECT 'wind_turbines: ya existen por id', count(*) FROM stg_load.wind_turbines s JOIN public.wind_turbines p ON p.id = s.id
UNION ALL SELECT 'companies: mismo nombre, OTRO id', count(*) FROM stg_load.companies s JOIN public.companies p ON p.name = s.name AND p.id <> s.id
UNION ALL SELECT 'wind_farms: mismo nombre, OTRO id', count(*) FROM stg_load.wind_farms s JOIN public.wind_farms p ON p.name = s.name AND p.id <> s.id
UNION ALL SELECT 'companies en destino que NO vienen de pruebas', count(*) FROM public.companies p WHERE NOT EXISTS (SELECT 1 FROM stg_load.companies s WHERE s.id = p.id)
UNION ALL SELECT 'wind_farms en destino que NO vienen de pruebas', count(*) FROM public.wind_farms p WHERE NOT EXISTS (SELECT 1 FROM stg_load.wind_farms s WHERE s.id = p.id)
UNION ALL SELECT 'wind_turbines en destino que NO vienen de pruebas', count(*) FROM public.wind_turbines p WHERE NOT EXISTS (SELECT 1 FROM stg_load.wind_turbines s WHERE s.id = p.id);

DO $$
DECLARE n int;
BEGIN
  SELECT (SELECT count(*) FROM stg_load.companies s JOIN public.companies p ON p.name = s.name AND p.id <> s.id)
       + (SELECT count(*) FROM stg_load.wind_farms s JOIN public.wind_farms p ON p.name = s.name AND p.id <> s.id) INTO n;
  IF n > 0 THEN
    RAISE EXCEPTION 'Hay % registros con el mismo nombre pero distinto id (companies/wind_farms): revisar antes de cargar', n
      USING ERRCODE = '23505';
  END IF;
  IF EXISTS (SELECT 1 FROM public.projects_backoffice) OR EXISTS (SELECT 1 FROM public.collaborators) THEN
    RAISE EXCEPTION 'El destino ya tiene datos en projects_backoffice o collaborators: esta carga es solo para tablas vacías'
      USING ERRCODE = '23505';
  END IF;
END $$;

-- ---------- Sin auditoría fila a fila durante la carga ----------
ALTER TABLE public.companies            DISABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.wind_farms           DISABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.wind_turbines        DISABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.manufacturers        DISABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.manufacturer_models  DISABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.wind_farm_clients    DISABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.company_contacts     DISABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.job_positions        DISABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.components           DISABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.services             DISABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.materials            DISABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.vehicles             DISABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.projects_backoffice  DISABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.project_wind_farms   DISABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.project_turbines     DISABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.project_teams        DISABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.project_technicians  DISABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.project_role_events  DISABLE TRIGGER audit_capture_row_changes;
-- (collaborators no tiene trigger de auditoría)

-- ---------- Tablas que ya existen: se conservan sus filas, se completan columnas nuevas ----------
INSERT INTO public.companies SELECT * FROM stg_load.companies
ON CONFLICT (id) DO UPDATE SET
  legal_name = EXCLUDED.legal_name, tax_id = EXCLUDED.tax_id, address = EXCLUDED.address,
  is_active = EXCLUDED.is_active, roles = EXCLUDED.roles;

INSERT INTO public.manufacturers       SELECT * FROM stg_load.manufacturers;
INSERT INTO public.manufacturer_models SELECT * FROM stg_load.manufacturer_models;

INSERT INTO public.wind_farms SELECT * FROM stg_load.wind_farms
ON CONFLICT (id) DO UPDATE SET
  lat = EXCLUDED.lat, lon = EXCLUDED.lon, fiscal_location = EXCLUDED.fiscal_location,
  turbine_count = EXCLUDED.turbine_count, manufacturer = EXCLUDED.manufacturer, wtg_model = EXCLUDED.wtg_model,
  construction_year = EXCLUDED.construction_year, commercial_operation_year = EXCLUDED.commercial_operation_year,
  operational_status = EXCLUDED.operational_status, wtg_capacity_mw = EXCLUDED.wtg_capacity_mw,
  total_capacity_mw = EXCLUDED.total_capacity_mw, client_id = EXCLUDED.client_id, city = EXCLUDED.city,
  state = EXCLUDED.state, manufacturer_id = EXCLUDED.manufacturer_id, wtg_model_id = EXCLUDED.wtg_model_id,
  developer = EXCLUDED.developer, market_scheme = EXCLUDED.market_scheme;

INSERT INTO public.wind_turbines SELECT * FROM stg_load.wind_turbines ON CONFLICT (id) DO NOTHING;

-- ---------- Tablas nuevas (vacías): inserción simple, falla fuerte ante cualquier choque ----------
INSERT INTO public.wind_farm_clients   SELECT * FROM stg_load.wind_farm_clients;
INSERT INTO public.company_contacts    SELECT * FROM stg_load.company_contacts;
INSERT INTO public.job_positions       SELECT * FROM stg_load.job_positions;
INSERT INTO public.collaborators       SELECT * FROM stg_load.collaborators;
INSERT INTO public.components          SELECT * FROM stg_load.components;
INSERT INTO public.services            SELECT * FROM stg_load.services;
INSERT INTO public.materials           SELECT * FROM stg_load.materials;
INSERT INTO public.vehicles            SELECT * FROM stg_load.vehicles;
INSERT INTO public.projects_backoffice SELECT * FROM stg_load.projects_backoffice;
INSERT INTO public.project_wind_farms  SELECT * FROM stg_load.project_wind_farms;
INSERT INTO public.project_turbines    SELECT * FROM stg_load.project_turbines;
INSERT INTO public.project_teams       SELECT * FROM stg_load.project_teams;
INSERT INTO public.project_technicians SELECT * FROM stg_load.project_technicians;
INSERT INTO public.project_role_events SELECT * FROM stg_load.project_role_events;

-- ---------- Verificación: todo lo preparado está en el destino ----------
DO $$
DECLARE
  t text; missing bigint; bad text := '';
BEGIN
  FOREACH t IN ARRAY ARRAY['wind_farm_clients','company_contacts','job_positions','collaborators','components','services',
                           'materials','vehicles','projects_backoffice','project_wind_farms','project_turbines',
                           'project_teams','project_technicians','project_role_events','manufacturers','manufacturer_models'] LOOP
    EXECUTE format('SELECT (SELECT count(*) FROM stg_load.%1$I) - (SELECT count(*) FROM public.%1$I)', t) INTO missing;
    IF missing <> 0 THEN bad := bad || format('%s (dif %s) ', t, missing); END IF;
  END LOOP;
  SELECT count(*) INTO missing FROM stg_load.companies s WHERE NOT EXISTS (SELECT 1 FROM public.companies p WHERE p.id = s.id);
  IF missing <> 0 THEN bad := bad || format('companies faltan %s ', missing); END IF;
  SELECT count(*) INTO missing FROM stg_load.wind_farms s WHERE NOT EXISTS (SELECT 1 FROM public.wind_farms p WHERE p.id = s.id);
  IF missing <> 0 THEN bad := bad || format('wind_farms faltan %s ', missing); END IF;
  SELECT count(*) INTO missing FROM stg_load.wind_turbines s WHERE NOT EXISTS (SELECT 1 FROM public.wind_turbines p WHERE p.id = s.id);
  IF missing <> 0 THEN bad := bad || format('wind_turbines faltan %s ', missing); END IF;
  IF bad <> '' THEN RAISE EXCEPTION 'Verificacion fallida: %', bad USING ERRCODE = '23514'; END IF;
END $$;

-- ---------- Una sola fila de auditoría para toda la carga ----------
INSERT INTO public.audit_logs (user_id, user_role, action, table_name, record_id, metadata)
VALUES (NULL, NULL, 'BULK_IMPORT', 'salvacon_data_load', NULL,
        jsonb_build_object('source', 'pruebas', 'note', 'Carga F1-F4 de Salvacon (script prod_06)',
                           'projects_backoffice', (SELECT count(*) FROM public.projects_backoffice),
                           'collaborators', (SELECT count(*) FROM public.collaborators),
                           'project_turbines', (SELECT count(*) FROM public.project_turbines),
                           'txid', txid_current()));

-- ---------- Triggers de auditoría de vuelta ----------
ALTER TABLE public.companies            ENABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.wind_farms           ENABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.wind_turbines        ENABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.manufacturers        ENABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.manufacturer_models  ENABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.wind_farm_clients    ENABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.company_contacts     ENABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.job_positions        ENABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.components           ENABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.services             ENABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.materials            ENABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.vehicles             ENABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.projects_backoffice  ENABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.project_wind_farms   ENABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.project_turbines     ENABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.project_teams        ENABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.project_technicians  ENABLE TRIGGER audit_capture_row_changes;
ALTER TABLE public.project_role_events  ENABLE TRIGGER audit_capture_row_changes;

SELECT 'triggers de auditoría deshabilitados que quedaron' AS informe, count(*)
FROM pg_trigger WHERE tgname = 'audit_capture_row_changes' AND tgenabled = 'D';

:finish;
SQL

echo "== limpiando stg_load"
dst -c "drop schema if exists stg_load cascade;"
if [[ "$FINISH" == "COMMIT" ]]; then
  echo "== ANALYZE"
  dst -c "analyze;"
  echo "Carga CONFIRMADA."
else
  echo "Ensayo terminado: se hizo ROLLBACK (no quedó nada). Repite con --commit para confirmar."
fi
