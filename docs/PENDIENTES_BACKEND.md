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

## 6. Separación de personal interno y clientes (2026-12-02, aplicado SOLO en Docker)

Borradores en `supabase/proposals/staff_01_split_staff_members.sql` + `staff_02_fix_single_identity.sql`, aplicados en
`avances-local-db` y probados con RLS real (transacciones revertidas). **No están en la nube ni en `supabase/migrations/`.**

- **Modelo nuevo:** `user_profiles` = solo clientes (CHECK `role = 'client'`). Personal interno (`dev`, `management` +
  `sub_role`, `technician`) en `public.staff_members` (PK `user_id` → `auth.users`). Altas de personal pendientes en
  `public.staff_invitations`. `project_access.user_id` ahora apunta a `auth.users` y queda como tabla de asignación.
- **Alta:** `handle_new_user` toma el rol de una invitación pendiente por correo o de `raw_app_meta_data.role`; nunca
  de `raw_user_meta_data` (lo controla el usuario). Sin coincidencia → cliente.
- **RLS:** `is_admin`, `is_dev`, `is_staff`, `can_access_registry`, lectura/escritura de proyectos, auditoría,
  `update_user_role` (ahora solo entre roles de personal), `list_selectable_staff` y triggers de `staff_list` leen
  `staff_members`. Nueva RPC `get_current_sub_role()`.
- **Pendiente D1 (decisión):** los clientes ven proyectos por `project_access`. Si esa tabla debe ser solo de personal
  (§9 comentado en `staff_01`), hace falta otra vía para clientes (p. ej. por empresa).
- **Pendientes:** enviar el correo de Auth al registrar personal (dashboard o Edge Function con service role); mover
  un cliente a personal (no cubierto); cancelar invitaciones (sin UPDATE/DELETE por la regla de no eliminar); índice
  único `lower(email)` en `staff_members`; `service_ai` ya no es rol de personal; función vieja
  `private.sync_staff_list_user` sin uso.
- **Para la nube:** convertir los dos borradores en una migración con marca de tiempo y repetir las pruebas allí.
- **Alta directa de personal (2026-12-03, `staff_03`, solo Docker):** el personal NO entra por invitación de
  Authentication; «Registrar Usuario» (en Gestión de Usuarios, `/settings`) crea la cuenta con contraseña inicial y su
  fila en `staff_members`, y la persona la cambia en su Perfil. En Docker lo hace la RPC `register_staff_member` (inserta
  en `auth.users`, bcrypt con `pgcrypto`) detrás de la ruta local `/functions/v1/admin-create-staff-user` del gateway.
  **En la nube falta la Edge Function `admin-create-staff-user`** (service role → `auth.admin.createUser` con
  `email_confirm: true`, `app_metadata: { role, sub_role }`, `user_metadata: { full_name }`), validando al que llama
  con las mismas reglas; `handle_new_user` ya crea la fila de `staff_members`. NO llevar `register_staff_member` a la
  nube. `staff_invitations` queda sin uso.
- **`project_access.role` sobra (2026-12-03):** es una copia del rol al momento de asignar y no se actualiza; ninguna
  regla de RLS la usa. El frontend ya NO la lee (el rol sale de `staff_members`/`user_profiles` vía
  `fetchPeopleByIds`). Pendiente decidir si se elimina la columna; mientras exista, `ProjectsPage` y `DataCapturePage`
  la siguen llenando al crear un proyecto.
- **Eliminar usuarios (2026-12-03, `staff_04`, solo Docker):** solo el Master Dev y gerencia RH; nadie se elimina a sí
  mismo, el Master no se elimina y RH no elimina cuentas dev. Borra la cuenta completa (cascada a ficha, accesos y
  sesiones; la bitácora se conserva). Un trigger quita a la persona del `staff_list` de sus proyectos. En Docker lo
  hace la RPC `delete_user_account` detrás de `/functions/v1/admin-delete-user` del gateway. **En la nube falta la
  Edge Function `admin-delete-user`:** llamar `admin_delete_user_precheck` con el JWT de quien elimina y después
  `auth.admin.deleteUser`. NO llevar `delete_user_account` a la nube.
- **Datos a corregir en `projects.staff_list` (detectado 2026-12-03 en la réplica de Docker):** el proyecto «DEMO»
  cita un `user_id` que ya no existe y «INSPECCION PALAS OAXACA 4» cita a un cliente. Desde `staff_01` el equipo solo
  admite personal, así que editar el equipo de esos proyectos falla hasta limpiarlos (y eliminar a alguien que
  comparta proyecto con ellos también fallaría). Revisar lo mismo en la nube antes de migrar.
- **Cambio de rol cliente ↔ personal:** no existe (la tabla de Gestión de Usuarios bloquea el rol de los clientes y
  `update_user_role` solo cambia roles de personal). Si algún día se necesita, es una operación aparte.

## 7. Tablas y datos que necesita el front-end por rol (2026-12-10, I0–I3 terminados)

El front-end de Proyectos y de «Mi panel» ya corre contra la base de Docker. Estas son las secciones que hoy dicen
«En desarrollo» y lo que les falta en la base para mostrar datos reales. Nada de esto está creado (el front-end no
toca la base); cada punto se revisa y aprueba antes de escribir SQL.

**Ya hay datos y se usan hoy:** `projects_backoffice` (lista, detalle, cola de aprobación comercial), `services`,
`wind_farms`, `companies`, `collaborators` (solo `id` y `full_name`), `project_technicians`, `repair_damages`
(avance de reparaciones), `collaborator_emails` («mis proyectos» del reparador).

| Pantalla (hoy «En desarrollo») | Qué falta en la base |
|---|---|
| Tickets urgentes e incidencias (panel de TI, `/ti/tickets`) | **APLICADO SOLO EN DOCKER (2026-12-10)** con `supabase/proposals/tickets_01_tickets_y_comentarios.sql` (tablas `tickets` y `ticket_comments`, `ticket_stats()`, RLS; 33 pruebas en `docker/local-db/tests/05_tickets.sql`). Front-end conectado (Reportar problema crea el ticket con respaldo local, panel de TI, `/ti/tickets` y `/ti/tickets/:id`). Faltan los adjuntos (necesitan Storage). Diseño original: tabla `tickets`: título, módulo, severidad, estado (Abierto, En proceso, Resuelto, Cerrado), reportante, ruta y rol capturados, `created_at`, `resolved_at`; comentarios y adjuntos. «Reportar problema» hoy guarda en el equipo (`vnd-problem-reports`) y se vaciaría a esta tabla. |
| Reportes diarios y semanales (pestañas del proyecto, panel de planners, `/operaciones/reportes`) | Cabecera del reporte por proyecto, equipo y fecha; horas por concepto y técnico; comentarios para el PDF; fuente (App o Clever); estado Pendiente, Revisado, Compartido; fotos. |
| Horas «ayer · semana» en la lista de Proyectos | Salen del punto anterior (horas por proyecto). |
| Avance por máquina (WTG concluidas ÷ asignadas) | Estado por aerogenerador dentro del proyecto. `project_turbines` (35 561 filas) no tiene estado. Hoy solo hay avance real para reparaciones (`repair_damages`). |
| Rendimiento por equipo (a tiempo o con retraso y su motivo) | Plan contra real por equipo y proyecto, y motivo de retraso. |
| Aprobar / Rechazar del gestor comercial | Transición validada (`commercial_approved_at`, motivo de rechazo en `rejection_*`) y registro de quién decidió. Hoy los botones solo avisan, no escriben. |
| Documentación del proyecto, pendientes y recordatorios del gestor documental | Checklist por requisito con evidencia, vigencia y confirmación de entrega al cliente; recordatorios a 30, 15 y 7 días. |
| Planeación (Gantt) | Planes y actividades por proyecto, y línea base. |
| Revisión de reparaciones (coordinador) | Estados Enviado, En revisión, Aprobado, Rechazado y Publicado por daño, con motivo y quién concluyó y envió. |
| HSE (cumplimiento del mes, calendario, extintores, kits, canastillas) | Modelo HSE: RS, PT, JSA y SV por día y proyecto (✓, I, NA, Stand by), estados del día, y los controles de extintores, kits y canastillas. |
| RH (cursos por vencer, «Esta semana») | Cursos y exámenes con fecha, lugar, enlace y asistentes; vencimientos de certificaciones. |
| Calidad (árbol Cliente, Año, Mes, WTG; KPI; control; encuestas) | Reportes de reparación por cliente, año, mes y WTG; KPI; encuestas; documentos controlados con versión. |
| Reparador y auxiliar («Mis proyectos y aerogeneradores») | Asignación de proyecto y WTG por persona. Hoy se resuelve por correo contra `collaborator_emails` (solo 4 cuentas coinciden). |
| Permisos por rol | Tabla `role_permissions` y `my_permissions()`. El front-end usa un catálogo temporal (`src/lib/permissions/catalog.js`, misma forma `string[]`). |

**Detalles que conviene resolver al conectar:**
- **Línea de servicio (Palas o Mantenimiento):** hoy se deriva de `services.category` (solo «Servicios de palas» es Palas;
  verticales, supervisión y proyectos sin servicio cuentan como Mantenimiento). Es una suposición: confirmar o guardar
  la línea en el servicio.
- **Proyectos migrados de Salvacon:** los 823 tienen `legacy_system='salvacon'`, así que «LEGADO» se decide por el formato
  del código (`PE-N-AA`; 604 no lo cumplen).
- **Estados reales:** `finalizado` 668, `en_ejecucion` 81, `programado` 59, `planificacion` 7, `cancelado` 6, `rechazado` 1,
  `pausado` 1. La cola comercial toma `workflow_state` `POR_APROBAR_COMERCIAL` (28) o `EN_PLANEACION` (3) sin aprobación.
- **WTG planeados:** se guardan como texto en `turbines_planned`; un trigger (`norm_00_sync_before`) calcula
  `turbines_planned_norm`. Escribir solo la columna normalizada se pierde.
- **Parques sin cliente:** algunos parques (p. ej. AMISTAD I) no tienen `client_id`; el proyecto nuevo queda sin cliente.
- **Encargado del parque:** no existe como dato; el asistente y el detalle muestran «—».
- **Código del proyecto:** el asistente sugiere `PE-NNNN-AA` (siguiente al máximo del año) y lo escribe al enviar; la
  generación definitiva y sin choques debería hacerla la base.
- **Auditoría:** crear y borrar un proyecto de prueba deja registros en `audit_logs` (comportamiento normal).
