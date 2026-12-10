#!/usr/bin/env bash
# Copia roles + base `postgres` de avances-local-db (normalizada) a avances-norm-db. Solo LEE la base origen.
#   bash docker/local-db/clone_to_norm.sh
set -euo pipefail
export MSYS_NO_PATHCONV=1
src=avances-local-db
dst=avances-norm-db

docker exec "$dst" pg_isready -U postgres >/dev/null || { echo "Levanta primero: docker compose -f docker/local-db/docker-compose.norm.yml up -d" >&2; exit 1; }
if [ "$(docker exec "$dst" psql -U postgres -At -c "select count(*) from pg_namespace where nspname='legacy_archive'")" != "0" ]; then
  echo "$dst ya tiene datos. Para recrearlo: docker compose -f docker/local-db/docker-compose.norm.yml down -v && up -d" >&2; exit 1
fi

echo "== roles"
docker exec "$src" pg_dumpall -U postgres --roles-only \
  | grep -v -E '^(CREATE|ALTER) ROLE postgres( |;)' \
  | docker exec -i "$dst" psql -U postgres -q -v ON_ERROR_STOP=1 >/dev/null

echo "== datos (pg_dump -Fc de $src)"
docker exec "$src" pg_dump -U postgres -Fc -f /tmp/norm_clone.dump postgres
docker exec "$src" cat /tmp/norm_clone.dump | docker exec -i "$dst" sh -c 'cat > /tmp/norm_clone.dump'
docker exec "$src" rm -f /tmp/norm_clone.dump
# --clean no hace falta (base vacía); los avisos de esquema public ya existente son normales
docker exec "$dst" pg_restore -U postgres -d postgres /tmp/norm_clone.dump 2>&1 | grep -v -e 'already exists' || true
docker exec "$dst" rm -f /tmp/norm_clone.dump

echo "== verificación"
docker exec "$dst" psql -U postgres -At -c "select 'wind_turbine_blades=' || count(*) from public.wind_turbine_blades"
docker exec "$dst" psql -U postgres -At -c "notify pgrst, 'reload schema'"
docker restart avances-norm-postgrest >/dev/null
echo "Listo: API en http://127.0.0.1:54351 · app con: npx vite --mode norm --port 5175 --strictPort (http://localhost:5175)"
