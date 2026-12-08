#!/usr/bin/env bash
# Aplica la normalización (Fases A y B) a un contenedor Postgres local, en orden y deteniéndose en el primer error.
#   bash docker/local-db/apply_normalizacion.sh avances-norm-clone      # clon de prueba
#   bash docker/local-db/apply_normalizacion.sh avances-local-db        # base real (pide confirmación escrita)
# Antes: el Paso 0 (00_paridad_f5.sql + 01_cargar_supabase_test.mjs) debe estar aplicado en ese contenedor.
# Hace: respaldo pg_dump → 10, 20, 21, 30, 35, 40, 41, 42, 50, 60 → 80_verificar (aborta si hay FALLA) → 81_prueba_sync.
# Reversa: docker exec -i <contenedor> psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < normalizacion/99_revertir_todo.sql
set -euo pipefail
export MSYS_NO_PATHCONV=1
here="$(cd "$(dirname "$0")" && pwd)"
dir="$here/normalizacion"
target="${1:-}"
case "$target" in
  avances-norm-clone|avances-local-db) ;;
  *) echo "Uso: $0 avances-norm-clone|avances-local-db" >&2; exit 1 ;;
esac
psqlx() { docker exec -i "$target" psql -U postgres -d postgres -v ON_ERROR_STOP=1 "$@"; }

docker exec "$target" pg_isready -U postgres >/dev/null || { echo "El contenedor $target no responde" >&2; exit 1; }

# Paso 0 presente
n=$(psqlx -At -c "select case when to_regclass('public.repair_damages') is null then -1 else (select count(*) from public.repair_damages) end")
if [ "$n" -le 0 ]; then
  echo "Falta el Paso 0 en $target: aplica normalizacion/00_paridad_f5.sql y corre 01_cargar_supabase_test.mjs $target" >&2; exit 1
fi
if [ "$(psqlx -At -c "select to_regnamespace('legacy_archive') is not null and to_regclass('public.wind_turbine_blades') is not null")" = "t" ]; then
  echo "La normalización ya está aplicada en $target (existe wind_turbine_blades). Usa 99_revertir_todo.sql antes de repetir." >&2; exit 1
fi

if [ "$target" = "avances-local-db" ]; then
  read -r -p "Vas a modificar la BASE REAL avances-local-db. Escribe APLICAR para continuar: " ok
  [ "$ok" = "APLICAR" ] || { echo "Cancelado."; exit 1; }
fi

stamp=$(date +%Y%m%d_%H%M%S)
mkdir -p "$here/backups"
echo "== respaldo pre-normalización"
docker exec "$target" pg_dump -U postgres -Fc -f "/tmp/pre_fase_ab_$stamp.dump" postgres
dest="$here/backups/pre_fase_ab_${target}_$stamp.dump"
command -v cygpath >/dev/null && dest="$(cygpath -w "$dest")"      # Git Bash en Windows: docker necesita C:\…
docker cp "$target:/tmp/pre_fase_ab_$stamp.dump" "$dest"
echo "   backups/pre_fase_ab_${target}_$stamp.dump"

for f in 10_legacy_archive 20_catalogos 21_seed_catalogos 30_tablas_nuevas 35_funciones_migracion \
         40_backfill_reparaciones 41_backfill_activos_rrhh 42_backfill_proyectos_app 50_sync_triggers 60_funciones; do
  echo "== $f"
  psqlx -q -f - < "$dir/$f.sql" 2>&1 | grep -v -e "does not exist, skipping" -e "^$" -e "^--$" -e "^(1 row)$" || true
  test "${PIPESTATUS[0]}" -eq 0 || { echo "FALLÓ $f: la transacción se revirtió; lo anterior quedó aplicado. Revisa y usa 99 si quieres volver." >&2; exit 1; }
done

echo "== 80_verificar"
psqlx -q -A -F ' | ' -f - < "$dir/80_verificar.sql"
echo "== 81_prueba_sync"
psqlx -q -A -f - < "$dir/81_prueba_sync.sql"
echo "Listo: Fases A y B aplicadas en $target."
