#!/usr/bin/env bash
# Reconstruye la base LOCAL con el mismo esquema que el proyecto de pruebas de Supabase:
# stub -> prod_baseline -> migraciones <= 20261125220000 -> cloud_replica -> migraciones restantes -> seeds.
# Uso (base vacía): docker compose -f docker/local-db/docker-compose.yml down -v && docker compose -f docker/local-db/docker-compose.yml up -d
#                   bash docker/local-db/apply_cloud_replica.sh        (NO toca la nube)
set -euo pipefail
C=avances-local-db
psqlx() { docker exec -i "$C" psql -U postgres -d postgres -v ON_ERROR_STOP=1 -q "$@"; }
docker cp "$(dirname "$0")/cloud_replica" "$C":/tmp/cloud_replica
docker cp "$(dirname "$0")/prod_baseline" "$C":/tmp/prod_baseline

echo "== stub de Supabase"; psqlx -f /work/bootstrap/00_supabase_stub.sql
CUT=20261125220000
for f in $(docker exec "$C" sh -c 'ls /work/migrations/*.sql' | sort); do
  b=$(basename "$f"); v=${b%%_*}
  if [[ "$v" > "$CUT" && ! -f /tmp/.replica_done_$$ ]]; then
    echo "== cloud_replica"; psqlx -f /tmp/cloud_replica/10_salvacon_modules.sql; touch /tmp/.replica_done_$$
  fi
  echo "== migración $b"; psqlx -f "$f"
  [[ "$b" == 20261024120000_* ]] && { echo "== prod_baseline"; psqlx -f /tmp/prod_baseline/10_prod_layer.sql; }
done
rm -f /tmp/.replica_done_$$
for f in $(docker exec "$C" sh -c 'ls /work/seeds/*.sql' | sort); do echo "== seed $(basename "$f")"; psqlx -f "$f"; done
echo "== listo"
