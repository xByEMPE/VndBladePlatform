# Nivelación de producción con pruebas (Supabase)

**Fecha:** 2026-12-02
**Pruebas:** `tddtfhmkjlpbcqtahcgf` → **Producción:** `yhmhpxwnxcbpouyoxarr`
**Resultado:** producción quedó con la misma estructura y los mismos datos de Salvacon que pruebas. Se verificó tabla por tabla.

---

## 1. Objetivo

Llevar a producción todo lo hecho en el Supabase de pruebas:

- el nuevo esquema de roles (`admin` → `management` + sub-roles),
- las tablas de los módulos Salvacon y sus políticas RLS,
- las columnas y funciones nuevas en tablas existentes,
- **los datos** de pruebas que no existían en producción.

## 2. Cómo se trabajó

### Reglas que seguimos
1. **Un paso a la vez.** Plan → un paso → revisión → aprobación del usuario → siguiente paso.
2. **SQL primero como borrador** en `supabase/proposals/` y se aplicaba solo con aprobación.
3. **Ensayo antes de producción:** cada borrador se probó en Docker local (copia del estado de producción) con RLS real, y los cambios de prueba se revertían.
4. **Sin llaves ni contraseñas por chat.** Todo se hizo con el conector de Supabase, que ve **un proyecto a la vez**. El usuario lo cambiaba entre pruebas y producción y lo reautorizaba cuando hacía falta.
5. **La auditoría nunca se apagó.** Los triggers de auditoría (`audit_capture_row_changes`) siguieron activos durante toda la carga.

### Fase A: estructura (borradores `prod_01` a `prod_05`)

| Orden | Archivo | Qué hace | Migración en prod |
|---|---|---|---|
| 1 | `prod_01_role_enum.sql` | Agrega el valor `management` al enum de roles (va solo, por regla de Postgres) | `role_management_enum` |
| 2 | `prod_02_roles_subroles.sql` | Sub-roles y reasignación de usuarios que eran `admin` | `role_management_subroles` |
| 3 | `prod_03_salvacon_structure.sql` | 16 tablas de los módulos Salvacon | `salvacon_modules_structure` |
| 4 | `prod_04_registry_policies.sql` | Políticas RLS de escritura (31 políticas nuevas) | `registry_write_policies` |
| 5 | `prod_05_existing_tables_and_functions.sql` | Columnas nuevas en companies/projects/wind_farms, auditoría, prefijos de storage | `existing_tables_columns_audit_storage_prefixes` |

Después de cada paso se verificó en producción: roles, conteos, políticas y una prueba con RLS real que luego se revertía.

**Decisiones de usuarios:**
- `demo2@vindgroup.com` → `client` (nunca `dev`).
- Kevin → `management` / sub-rol `administrative`.
- José y Osmar → `technician`.

### Fase B: datos (unas 45 mil filas)

**Vía descartada:** el script `prod_06_load_salvacon_data.sh`, que necesitaba cadenas de conexión en un archivo local. El usuario prefirió no usarlo.

**Vía usada:**
1. **Extraer** los datos de pruebas con el conector apuntando a pruebas. Las llaves foráneas se guardaron como *posición* (row_number por id) en lugar del UUID.
2. **Generar bloques SQL** de 16 KB o menos (scripts en Python). Cada bloque decodifica un arreglo JSON compacto con `json_array_elements` + `json_populate_record` y traduce cada posición al UUID real de producción.
3. **Aplicar en producción** un bloque por llamada (`apply_migration`, nombre `salvacon_data_NN_<tabla>_<n>`). En paralelo chocan por la versión de la migración.
4. **Verificar** cada tabla con una huella `md5(string_agg(to_jsonb(fila)::text, '|' order by pk))` contra la misma huella calculada en pruebas.

Orden de carga (respeta dependencias):
companies → manufacturers → manufacturer_models → components → materials → job_positions → services → wind_farms → wind_farm_clients → company_contacts → wind_turbines → collaborators → projects_backoffice → project_teams → project_wind_farms → project_turbines → project_technicians → project_role_events.

**Datos personales:** los colaboradores se llevaron con CURP, NSS y RFC completos, por decisión del usuario.

## 3. Verificación final

| Tabla | Filas | Estado |
|---|---|---|
| companies | 40 | ✅ (sin `updated_at`*) |
| manufacturers | 8 | ✅ |
| manufacturer_models | 41 | ✅ |
| wind_farms | 79 | ✅ (sin `created_at`/`metadata`**) |
| wind_turbines | 3,445 | ✅ |
| wind_farm_clients | 113 | ✅ |
| company_contacts | 184 | ✅ |
| job_positions | 57 | ✅ |
| collaborators | 259 | ✅ (sin `updated_at`*) |
| components | 16 | ✅ |
| services | 117 | ✅ |
| materials | 68 | ✅ |
| projects_backoffice | 823 | ✅ |
| project_wind_farms | 871 | ✅ |
| project_turbines | 35,561 | ✅ |
| project_teams | 110 | ✅ |
| project_technicians | 2,388 | ✅ |
| project_role_events | 274 | ✅ |

\* `updated_at` cambia solo por el trigger de fecha al actualizar. Es esperado.
\** En `wind_farms` se conservó el `metadata` que ya tenía producción.

## 4. Problemas encontrados y cómo se resolvieron

| Problema | Solución |
|---|---|
| Decimales con distinta escala al extraer | Leer números como texto (`parse_float=str`) |
| Apagar triggers para cargar más rápido fue bloqueado (es la auditoría) | Se cargó con los triggers activos |
| Archivos SQL grandes no se podían leer completos | Bloques de 16 KB o menos |
| Migraciones en paralelo chocaban por la versión | Una migración por llamada |
| 95 notas de `project_role_events` tenían espacios especiales invisibles (U+00A0 y U+202F, antes de "p. m.") que se volvieron espacios normales al copiar | Migración `salvacon_data_71_fix_role_events_nbsp` con los textos en códigos `\uXXXX` (solo ASCII). La huella quedó igual a pruebas |

## 5. Pendientes y hallazgos (decisiones aparte)

- [x] Probar el acceso de Kevin (el usuario ya lo probó).
- [x] Borrar `C:\Users\Usuario\vnd-load.env` (hecho).
- [ ] *(Opcional)* Borrar `supabase/proposals/prod_06_load_salvacon_data.sh` (descartado).
- [ ] **Buckets públicos en producción** (images, certificates, lps, app-releases, pc_releases) y la política `permitir acceso S3 … SELECT true`. No se tocaron. Es una decisión aparte.
- [ ] Kevin (`administrative`) no puede editar empresas, recursos humanos, vehículos ni indicadores. Hay que confirmar si es lo deseado.
- [ ] En pruebas, `authenticated` tiene `TRUNCATE`/`TRIGGER` en las tablas nuevas. En producción se endureció (solo SELECT/INSERT/UPDATE/DELETE). Conviene endurecer también pruebas.

## 6. Recomendaciones para la próxima vez

- Mantener el esquema de pruebas en migraciones versionadas en el repo. Así no hay que reconstruir los borradores a mano.
- Para cargas de datos grandes, usar textos con escapes `\uXXXX` desde el inicio. Así se evitan los cambios invisibles de caracteres.
- Seguir verificando con huellas `md5` por tabla. Es lo que detectó el problema de los espacios.
