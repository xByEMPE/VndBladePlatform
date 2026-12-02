# Pendientes de backend (notas para revisar con el equipo de base de datos)

Notas de la etapa «registros del Centro Administrativo» (2026-12-01). Todo lo de abajo requiere cambios en la base de
datos o en políticas y **no se hizo en el frontend** a propósito. Estado verificado contra el proyecto de pruebas de
Supabase (`tddtfhmkjlpbcqtahcgf`) y su réplica local en Docker (`docker/local-db`).

## 1. Parques eólicos (pizarra «Reg. Parque»)

| Pendiente | Hoy en la base | Hoy en la pantalla (`WindFarmsPage`) |
|---|---|---|
| **RFC** del parque | No hay columna (`companies.tax_id` es de la empresa, no del parque) | Campo con aviso «Pendiente en base de datos»; no se guarda |
| **Dirección fiscal** estructurada (calle, CP, país) | Solo `wind_farms.fiscal_location` (texto libre), vacío en los 79 parques | Campos con aviso «Pendiente»; no se guardan |
| **Componentes de un parque** (LV, Palas, Inspecciones) | Existe el catálogo `components` (16 filas) pero **no hay vínculo** con parques (ni tabla de unión ni columna) | Botones que no guardan |
| **Longitud de pala** (registro Componentes → «Palas») | Modelo y fabricante ya se leen de `manufacturer_models` → `manufacturers` (FK existentes). Falta la longitud: agregar `manufacturer_models.blade_length_m` (numeric, nula). Hoy solo hay `turbines.blade_length` (por turbina de proyecto) y `wtgmFile.blade_length_m` (con fabricante y modelo como texto, sin FK) | La tarjeta «Palas» lista fabricante y modelo, y la longitud sale «—»; al existir la columna basta con pedirla en `related.select` y mapearla a `length` |
| **Procedimientos** e **Indicadores** (registros 10 y 11 del menú; Indicadores se enlaza con el parque en la pizarra) | No existen las tablas | Registros en estado vacío |
| **Fecha completa de construcción** | Solo `construction_year` (año) | Campo de fecha; se guarda únicamente el año |
| **No. ID** del parque | Solo el `id` uuid | No existe el campo |
| Rol **proveedor** de la regla «Cat. Cliente» | `companies_roles_check` solo admite `client`, `oem`, `developer`, `group`, `test` | — |

Además, **el alta de parques sigue siendo solo «Vista previa»** (no escribe): conviene activarla cuando existan las
columnas de arriba.

## 2. Seguridad y permisos

- **`collaborators` solo para el sub-rol RH.** Hoy `collaborators_select` usa `private.is_staff()`: cualquier personal
  (incluido técnico) puede leer CURP, NSS, RFC, datos de salud y contactos de emergencia. La interfaz ya pide únicamente
  columnas laborales (select explícito, nunca `*`), pero la protección real debe estar en la base.
- `collaborators.contract_end_on` (nueva) no se muestra: es dato contractual.
- **Permiso de escritura de `components`.** La política `components_admin_write` usa
  `private.can_access_registry('servicios')`, es decir, el sub-rol del registro **Servicios**, no uno propio de
  «componentes». Un usuario con sub-rol solo para Componentes no podría escribir, y quien administra Servicios sí
  podría editar el catálogo de componentes. Confirmar si es intencional o si debe existir el registro `componentes` en
  `private.can_access_registry` / `my_registry_access`.
- `components` solo tiene el trigger de auditoría: **`updated_at` no se actualiza solo** al editar (a diferencia de
  `services`, `materials`, etc., que tienen su trigger `update_*_modtime`).

## 3. Migraciones que solo existen en la nube

Aplicadas en el proyecto de pruebas pero **no versionadas** en `supabase/migrations`:

| Migración | Notas |
|---|---|
| `salvacon_modules_schema`, `add_projects_lat_lon`, `add_city_state_to_wind_farms` | Tablas de los registros (fabricantes, materiales, RH…) y columnas de parques y proyectos |
| `f1_salvacon_limpieza_catalogos` (2026-12-01 17:04 UTC) | `companies.roles`, `services.is_active`, `collaborators.contract_end_on`, `wind_farms.manufacturer_id` / `wtg_model_id`, tabla `wind_farm_clients` |
| `f2_salvacon_parques_aerogeneradores` (2026-12-01 20:02 UTC) | Carga de parques y aerogeneradores (`wind_turbines`: 3,445 filas) |
| `f2b_salvacon_aerogeneradores_lote2` (2026-12-01 20:09 UTC) | Segundo lote de aerogeneradores |
| `f3_salvacon_catalogos_soporte` (2026-12-01 20:58 UTC) | Tabla `components`, `services.category`, `wind_farms.developer` / `market_scheme` (inferido de los cambios de esquema) |
| `f3b_salvacon_personas_unificadas` (2026-12-01 21:19 UTC) | Personas unificadas (`collaborators` pasó de 240 a 259; `wind_farm_clients` de 9 a 113) |

Mientras tanto, `docker/local-db/cloud_replica/` las reconstruye solo para Docker.

## 4. Decisiones de producto abiertas

- **Editar `companies.roles`** (hoy solo se ven como chips y se filtran): requiere un selector múltiple y reglas (al
  menos un rol; combinaciones como fabricante + cliente).
- **Vehículos** y **Proyectos (ID. Proyecto)** siguen sin datos (`vehicles` y `projects_backoffice`, 0 filas): su
  pantalla se hará cuando haya información real.
- **`wind_turbines` (3,445 filas) y `wind_farm_clients` (113)** están replicadas en Docker pero **no tienen pantalla**.
  Conviene decidir si la tarjeta del parque debe mostrar la cantidad real de aerogeneradores junto a `turbine_count`
  (declarado), y cómo se presentan los clientes de un parque (hoy solo se usa `wind_farms.client_id`).

## 5. Datos a vigilar

- En la limpieza de catálogos, 32 parques quedaron con el texto `wind_farms.manufacturer` distinto al nombre actual del
  fabricante (el `manufacturer_id` sí es correcto) y 15 con `wtg_model` distinto al modelo enlazado. La pantalla ya los
  maneja por id y no pierde datos, pero conviene normalizar los textos en la base.
- **Texto libre que podría ser catálogo:** `services.category` (4 valores: Mantenimiento, Servicios de palas, Servicios de
  verticales, Supervisión), `wind_farms.market_scheme` (9 valores, p. ej. Autoabastecimiento, LIE, PEE) y
  `wind_farms.developer` (36 valores distintos). La pantalla los captura como texto con **sugerencias de los valores
  existentes** para evitar variantes por error; si se vuelven catálogos (tabla o enum con CHECK), el formulario pasaría
  a un selector.
