# Normalización de la BD local (Docker)

Esquema destino: `Normalización.xlsx` (1FN → 2FN → 3FN → Catálogos). Auditoría y decisiones D1–D7 en
`Auditoria_Docker_Normalizacion.xlsx` / `Plan_adecuacion_Docker.md`.

| Orden | Script | Qué hace |
|---|---|---|
| Paso 0 | `00_paridad_f5.sql` | Tablas `repair_*` de f5, telas, `legacy_source`, CHECK y precisión iguales a Supabase de pruebas |
| Paso 0 | `01_cargar_supabase_test.mjs <contenedor>` | Copia los datos de reparación desde Supabase de pruebas (solo lectura). Pide la llave oculta |
| A | `10_legacy_archive.sql` | Copia íntegra de las 22 tablas que cambian (esquema `legacy_archive`) |
| A | `20_catalogos.sql`, `21_seed_catalogos.sql` | Catálogos de la Hoja 5 y sus valores; mapas «valor capturado → canónico» |
| A | `30_tablas_nuevas.sql` | 27 tablas nuevas y columnas nuevas (RLS, auditoría, índices) |
| A | `35_funciones_migracion.sql` | Funciones de limpieza (números, medidas, lotes, fechas, domicilios) |
| A | `40_…`, `41_…`, `42_…` | Backfill: reparaciones · activos y RRHH · proyectos y app |
| A/B | `50_sync_triggers.sql` | Mientras la app escriba las columnas viejas, mantiene al día la estructura nueva |
| B | `60_funciones.sql` | Las 7 funciones de H24: las 3 que leían columnas eliminadas pasan a `project_members` / `wind_farm_id` |
| ✔ | `80_verificar.sql`, `81_prueba_sync.sql` | Conciliación (aborta si hay FALLA) y prueba de que los triggers = backfill. Solo lectura |
| ↺ | `99_revertir_todo.sql` | Reversa de 60 → 10 (deja la base como tras el Paso 0) |

Aplicar: `bash docker/local-db/apply_normalizacion.sh avances-norm-clone` (o `avances-local-db`, pide confirmación).

Reglas: no se borra ninguna columna (eso es la Fase C, cuando el frontend use las tablas nuevas); los tipos que
cambian con el mismo nombre viven en `<columna>_norm`; las FK a catálogo sobre columnas que la app escribe hoy y los
CHECK de dominio se agregan en la Fase C; los pendientes de negocio quedan en NULL (nature, telas 86, 120/600 g/m²,
registros patronales).
