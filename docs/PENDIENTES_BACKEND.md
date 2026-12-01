# Pendientes de backend (notas para revisar con el equipo de base de datos)

Notas de la etapa «registros del Centro Administrativo» (2026-12-01). Todo lo de abajo requiere cambios en la base de
datos o en políticas y **no se hizo en el frontend** a propósito. Estado verificado contra el proyecto de pruebas de
Supabase (`tddtfhmkjlpbcqtahcgf`) y su réplica local en Docker (`docker/local-db`).

## 1. Parques eólicos (pizarra «Reg. Parque»)

| Pendiente | Hoy en la base | Hoy en la pantalla (`WindFarmsPage`) |
|---|---|---|
| **RFC** del parque | No hay columna (`companies.tax_id` es de la empresa, no del parque) | Campo con aviso «Pendiente en base de datos»; no se guarda |
| **Dirección fiscal** estructurada (calle, CP, país) | Solo `wind_farms.fiscal_location` (texto libre), vacío en los 79 parques | Campos con aviso «Pendiente»; no se guardan |
| **Componentes** (LV, Palas, Inspecciones) y su enlace con Indicadores | No existe la tabla; tampoco Procedimientos ni Indicadores (registros 3, 10 y 11 del menú) | Botones que no guardan; el registro «Componentes» está en estado vacío |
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

## 3. Migraciones que solo existen en la nube

Aplicadas en el proyecto de pruebas pero **no versionadas** en `supabase/migrations`: `salvacon_modules_schema`,
`add_projects_lat_lon`, `add_city_state_to_wind_farms` y `f1_salvacon_limpieza_catalogos` (2026-12-01: `companies.roles`,
`services.is_active`, `collaborators.contract_end_on`, `wind_farms.manufacturer_id` / `wtg_model_id` y la tabla
`wind_farm_clients`). Mientras tanto, `docker/local-db/cloud_replica/` las reconstruye solo para Docker.

## 4. Decisiones de producto abiertas

- **Editar `companies.roles`** (hoy solo se ven como chips y se filtran): requiere un selector múltiple y reglas (al
  menos un rol; combinaciones como fabricante + cliente).
- **Vehículos** y **Proyectos (ID. Proyecto)** siguen sin datos (`vehicles` y `projects_backoffice`, 0 filas): su
  pantalla se hará cuando haya información real.

## 5. Datos a vigilar

- En la limpieza de catálogos, 32 parques quedaron con el texto `wind_farms.manufacturer` distinto al nombre actual del
  fabricante (el `manufacturer_id` sí es correcto) y 15 con `wtg_model` distinto al modelo enlazado. La pantalla ya los
  maneja por id y no pierde datos, pero conviene normalizar los textos en la base.
