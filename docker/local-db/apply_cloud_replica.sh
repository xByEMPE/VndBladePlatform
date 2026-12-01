#!/usr/bin/env bash
# Reconstruye la base LOCAL con el mismo esquema que el proyecto de pruebas de Supabase:
# stub -> prod_baseline -> migraciones <= 20261125220000 -> cloud_replica/1x y 2x -> migraciones restantes -> seeds
# -> cloud_replica/9x (políticas que dependen de las migraciones de RBAC).
# Uso (base vacía): docker compose -f docker/local-db/docker-compose.yml down -v && docker compose -f docker/local-db/docker-compose.yml up -d
#                   bash docker/local-db/apply_cloud_replica.sh        (NO toca la nube)
# Para ponerse al día SIN vaciar la base (cambios nuevos de la nube ya replicados en 20_ y 90_):
#                   bash docker/local-db/apply_cloud_replica.sh --incremental
set -euo pipefail
C=avances-local-db
psqlx() { docker exec -i "$C" psql -U postgres -d postgres -v ON_ERROR_STOP=1 -q "$@"; }
docker exec "$C" rm -rf /tmp/cloud_replica /tmp/prod_baseline   # si ya existen, docker cp anidaría la carpeta
docker cp "$(dirname "$0")/cloud_replica" "$C":/tmp/cloud_replica
docker cp "$(dirname "$0")/prod_baseline" "$C":/tmp/prod_baseline

if [[ "${1:-}" == "--incremental" ]]; then
  for f in $(docker exec "$C" sh -c 'ls /tmp/cloud_replica/2*.sql /tmp/cloud_replica/9*.sql' | sort); do
    echo "== $(basename "$f")"; psqlx -f "$f"
  done
  echo "== listo (incremental)"; exit 0
fi

echo "== stub de Supabase"; psqlx -f /work/bootstrap/00_supabase_stub.sql
CUT=20261125220000
for f in $(docker exec "$C" sh -c 'ls /work/migrations/*.sql' | sort); do
  b=$(basename "$f"); v=${b%%_*}
  if [[ "$v" > "$CUT" && ! -f /tmp/.replica_done_$$ ]]; then
    for r in $(docker exec "$C" sh -c 'ls /tmp/cloud_replica/1*.sql /tmp/cloud_replica/2*.sql' | sort); do
      echo "== cloud_replica $(basename "$r")"; psqlx -f "$r"
    done
    touch /tmp/.replica_done_$$
  fi
  echo "== migración $b"; psqlx -f "$f"
  [[ "$b" == 20261024120000_* ]] && { echo "== prod_baseline"; psqlx -f /tmp/prod_baseline/10_prod_layer.sql; }
done
rm -f /tmp/.replica_done_$$
for f in $(docker exec "$C" sh -c 'ls /work/seeds/*.sql' | sort); do echo "== seed $(basename "$f")"; psqlx -f "$f"; done
for r in $(docker exec "$C" sh -c 'ls /tmp/cloud_replica/9*.sql' | sort); do
  echo "== cloud_replica $(basename "$r")"; psqlx -f "$r"
done
echo "== listo"
