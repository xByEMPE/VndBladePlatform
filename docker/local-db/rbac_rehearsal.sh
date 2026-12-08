#!/usr/bin/env bash
# Ensayo del RBAC (rol 'management' + sub-roles): base `prodlike` (la de rehearsal.sh) + las migraciones 20261127180000 y 20261127181000 de
# supabase/migrations/ + pruebas 04 (las migraciones ya entran en la cadena de rehearsal.sh; aquí se reaplican tras la precondición, son idempotentes). Solo base local. Uso: bash docker/local-db/rbac_rehearsal.sh
# Requiere el contenedor arriba (docker compose -f docker/local-db/docker-compose.yml up -d).
set -euo pipefail
C=avances-local-db
DB=prodlike
here="$(cd "$(dirname "$0")" && pwd)"
mig="$here/../../supabase/migrations"
psqlx() { docker exec -i "$C" psql -U postgres -d "$DB" -v ON_ERROR_STOP=1 "$@"; }

echo "== base prodlike (rehearsal.sh)"; bash "$here/rehearsal.sh" | tail -3

# La propuesta exige que no haya usuarios admin (en producción no hay); en la base local el relleno sintético los trae.
echo "== precondición: pasar a client los admin de la base local"
psqlx -q -c "UPDATE public.user_profiles SET role='client' WHERE role='admin'; UPDATE public.project_access SET role='client' WHERE role='admin';"

echo "== migración del enum (en su propia transacción)"; psqlx -q -f - < "$mig/20261127180000_role_management_enum.sql"
echo "== rbac_02";                                  psqlx -q -f - < "$mig/20261127181000_role_management_subroles.sql"
echo "== pruebas 04"; psqlx -q -f - < "$here/tests/04_rbac_management.sql" 2>&1 | grep -v "^SET\|^ROLLBACK\|^BEGIN\|^CREATE\|^INSERT\|^DO$"
