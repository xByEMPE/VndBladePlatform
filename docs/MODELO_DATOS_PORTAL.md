# Modelo de datos del portal: tablas nuevas y tablas que se reutilizan

Fecha: 2026-12-15 · Base de referencia: `avances-norm-db` (Docker, con rh_05 y rh_06 aplicados) · Estado: **propuesta, nada
aplicado**.

**Fuentes:** CRONOGRAMA RH, CRONOGRAMA CALIDAD, CRONOGRAMA HSE y CRONOGRAMA_OPERACIONES v2. De cada uno se usaron:

- la hoja «Matriz de Requisitos»;
- la hoja «Preguntas abiertas», con sus respuestas;
- los comentarios de celda de Jesús Enrique García Hernández (RH 5, Calidad 8, HSE 12, Operaciones 34).

Este documento **reemplaza** a [`MODELO_DATOS_REQUISITOS_AREAS.md`](MODELO_DATOS_REQUISITOS_AREAS.md), que se basó en versiones
anteriores. El rol y la vista de Almacén siguen en [`ROL_ALMACEN.md`](ROL_ALMACEN.md); su modelo de datos se actualiza aquí
(§6.7).

**Diagrama relacional:**
[diagrama relacional V6.drawio](https://app.diagrams.net/#G1pUci1AvxZCtt_V1Mf8OmWad-CL7IOqiH),
en la carpeta *Normalizado* de Drive: 169 tablas y 305 relaciones, con todas las columnas. Incluye el ajuste de roles, el
libro de KPI, las respuestas de Enrique, las definiciones del 15-dic, el Excel de Almacén 2027, el Calendario SST, el
formato del reporte mensual, el tablero semanal de Operaciones, las **tablas de la app de campo** y, desde el 16-dic, la
liga de la cuenta del cliente con su contacto (`company_contacts.user_id`, cal_01). Conserva el título y las notas que se
acomodaron a mano en la V2. Se genera desde `docker/local-db/modelo/` (spec + generador). La V5 queda obsoleta.

**Reglas de negocio:** [`REGLAS_DE_NEGOCIO.md`](REGLAS_DE_NEGOCIO.md) (roles, flujo del servicio, Almacén y app de campo).

**Alcance:** las tablas del **portal** y las de la **app de campo** que ya definió el equipo de la app («Tablas que usa la
app de campo», Enrique, 15-dic): reporte diario, horas, firma, procesos, fotos y consumo (§6.8 y §8). Van **tal como las define el PDF**, con sus
mismas tablas y columnas (decisión del 15-dic); las de reparación que ya existen quedan como histórico. Los checklists, las
evidencias de seguridad y el combustible de la app todavía no están definidos.

## 1. Respuesta corta

- **Sí se necesitan tablas nuevas: 90**, de las cuales **22 son catálogos**. Nada de esto existe hoy en VND: expediente,
  capacitaciones, vacaciones, informes con versiones, control documental, no conformidades, accesos, vehículos, almacén y
  lo que captura la app de campo (10 tablas del PDF, §6.8).
- **Se reutilizan más de 25 tablas existentes** (§4):
  - **29 columnas nuevas.**
  - **2 columnas pasan a ser FK** a un catálogo.
  - **8 columnas se reemplazan** por estructuras normalizadas. `vehicles` tiene 0 registros, así que no hay nada que migrar.
- **Las respuestas finales quitaron 9 tablas** del análisis anterior (§2; 2 de ellas eran pendientes): requisiciones y
  solicitud operativa se quedan en ODOO, los festivos salen de una librería y las reglas de horas están en la app.
- **Seis estructuras se comparten entre áreas**, para no capturar el mismo dato dos veces:

| Estructura | Áreas |
|---|---|
| `nonconformities` + causas + acciones | Calidad y HSE |
| `controlled_documents` + versiones | Calidad y HSE (módulos separados por `area`) |
| `equipment` + asignaciones | RH (laptop, teléfono) y HSE (extintor, botiquín) |
| `document_types` | Expediente del colaborador (RH) y documentos del vehículo |
| `kpi_definitions` + `kpi_monthly_snapshots` | Indicadores de Calidad y de HSE |
| `stored_files` | Todos los archivos, con huella SHA-256 para no duplicar |

## 2. Qué cambió con las respuestas finales

| Respuesta o comentario | Fuente | Efecto en el modelo |
|---|---|---|
| Requisiciones fuera de VND: solo número de requisición y captura de pantalla | Ops P11, RF2.1, RF2.3, RF2.4 | Salen `purchase_requisitions`, `_items` y `_approvals`. Entra `odoo_requisitions` (folio + captura). |
| La solicitud operativa queda en ODOO | Ops P27, RF4.5 | Nada que crear. |
| RF2.4 se reduce a la confirmación de la requisición de ODOO | Ops RF2.4 | Salen `project_documents` y `project_document_versions`. |
| Festivos con la librería `holidays` (país MX) | Ops P9 | Sale `holidays`. |
| Reglas de horas en el código de la app de campo; jornada de 9.36 h; extras por día que se suman en la semana | Ops P8, P22, RF1.2, RF1.5 | Sale `client_hour_rules`. Las horas son de la app (§8). |
| La semana va de lunes a domingo; el semanal es agregado del diario | Ops P7, P10 | Sale `weekly_timesheets` (vista). Queda la **firma del semanal** (`weekly_report_signoffs`). |
| Almacén registra entradas y existencias y descuenta el consumo de cada servicio para exportar a Excel | Ops P26 | Entran `warehouse_receipts` + renglones. Existencias *calculadas*. |
| Excel de Almacén 2027: catálogo con código interno, grupo, unidad y presentación; entregas con quién entrega, quién recibe y lote; consumo **por reparación** (fecha, reparador, parque, turbina, tipo de daño, informe); saldo = entregado − consumido | `PROYECTO ALMACEN 2027.xlsx` | `materials` con código, grupo y presentación; `material_groups`; quien recibe y lote en cada entrega; el consumo sale de lo que manda la app por reparación (`repair_material_consumptions`, §6.8), sin tabla de consumo aparte. |
| Calendario SST 2026: equipo con código interno y componentes (extintores, botiquines, kits de salud, canastillas, izaje) con revisiones y servicios; calendario anual de actividades SST; hospital por parque; cumplimiento diario RS/PT/JSA/SV con bandas; inspección vehicular semanal (HSE la captura mensual: ver la fila de los 8 puntos) | `GS-F05-PLN-SST-02 CALENDARIO SST.xlsx` | `equipment` con código, componentes y capacidad; `equipment_checks`; `sst_activity_types` + `sst_calendar_events`; `hospitals`; tipo de llamada de atención; estado operativo del vehículo. |
| Un solo almacén; conteo físico con ajuste y motivo; EPP con certificado **por pieza**; herramientas por cantidad, ligadas al equipo si tiene más de 2 técnicos y a cada técnico si no; la exportación sigue el Excel de control que ya usan (el formato de ODOO queda fuera) | Enrique, 15-dic | Ajustes de inventario (3 tablas), piezas por movimiento y `equipment` con material y certificado. |
| Candidatos en SIGLAD; aprobado comercial = OC validada y OV generada | Enrique, 15-dic | Sale `candidates`; entran `staffing_request_hires` y `projects_backoffice.sales_order_folio`. |
| Incidencias de nómina en ODOO, fuera de alcance | Enrique, 15-dic («lo que falta definir», D6) | Sale `payroll_periods`. |
| Reporte mensual de indicadores con formato propio, dirigido a Dirección | Formato «Reporte mensual de indicadores – Calidad y Seguridad (HSE)», 15-dic | Entran `kpi_monthly_reports` y `kpi_report_signoffs`; comentario por indicador en la foto mensual; la NC se liga al indicador que la originó. |
| La codificación del SGI la define Calidad; migración de Clever: fotos, proyectos, reparaciones e inspecciones de palas, abiertos o cerrados, y lo demás como histórico | Enrique, 15-dic (D4, D5) | El portal deja configurar la codificación. La migración se planea con esa lista. |
| 8 puntos del Excel de Almacén y del Calendario SST (todos respondidos):<br>• consumo por reparación, extraído de la app;<br>• saldo por equipo, con detalle por técnico;<br>• inspección vehicular mensual (del 1 al 6);<br>• zonas Norte y Sur;<br>• bandas de cumplimiento vigentes;<br>• LOTO y maniobras solo en trabajos con energía o izaje;<br>• near miss como incidente, fuera del TRIR;<br>• la columna «DV» se excluye y no cuenta para el cumplimiento. | Enrique, 15-dic (8 puntos) | **Ninguna tabla nueva ni columna nueva.** Se confirma lo modelado (el consumo por reparación es la única fuente, hoy `repair_material_consumptions` de la app; saldo calculado por equipo). `operating_zones` queda con Norte y Sur; `safety_incidents.kind` incluye near miss. Las evidencias y el checklist vehicular mensual van a las tablas de la app (§8). |
| Tablero semanal de Operaciones (6 respondidos):<br>• un renglón por equipo; un proyecto puede tener varios («Equipo 1» o «Equipo + líder»);<br>• la columna «Coordinador / Planner» no es el técnico líder: puede ir cualquiera de las coordinadoras o planners;<br>• cada equipo lleva su camioneta, sin compartir;<br>• movilización y desmovilización por equipo;<br>• un informe por reparación (un WTG puede tener n daños);<br>• nota semanal por equipo escrita por la planner. | Operaciones, 15-dic (tablero) | Entra `team_weekly_notes`. `project_teams` + `mobilized_on`, `demobilized_on`. `vehicle_assignments` apunta al **equipo** en lugar del proyecto. `service_reports` + `repair_damage_id` (exactamente uno: proyecto o reparación). El coordinador y la planner ya están en `projects_backoffice`. |
| Tablas que usa la app de campo: 26 tablas (lee 19, escribe 9). Respuestas a sus pendientes:<br>• el daño lo marca **finalizado el técnico reparador desde la app**;<br>• se agregan las 3 columnas propuestas (comentario y encendidos del teléfono en la foto, hora de la foto del consumo);<br>• las firmas van en un **bucket aparte** (`signatures`), que falta crear en Supabase. | «Tablas que usa la app de campo», Enrique, 15-dic | Entran las **10 tablas del PDF tal cual** (§6.8, decisión del 15-dic) y los días no laborables del proyecto (§6.5). Las observaciones de normalización quedan anotadas en §8, sin aplicar. La liga cuenta ↔ persona pasa a `collaborators.user_id` (base_02, aplicado). `repair_material_consumptions` sustituye a `repair_material_usage` como fuente única de consumo. `repair_damages` + quién y cuándo se finalizó. |
| Libro de KPI: 21 indicadores (Calidad y HSE), cada uno numerador ÷ denominador, con meta y umbral | KPI_Calidad_y_Seguridad_Eolico.xlsx, 15-dic | `kpi_definitions` con fórmula, meta y umbral; fotos mensuales con los dos datos; fechas nuevas en NC, accesos e informes; `business_parameters`. |
| Vehículos: asignación semanal por zona, rentados incluidos, mantenimiento por km o meses según el modelo, aviso de póliza un mes antes | Ops RU6, P29 | Bloque nuevo de **Vehículos** (7 tablas). |
| Borrador que se guarda en un registro único; restauran planners y coordinador de palas; retención de 3 meses | Ops RF4.1, RF4.2 | `planning_drafts` + `planning_versions`. |
| Permisos por módulo y por acción | Ops RF4.3 | `app_modules`, `module_actions`, `role_permissions`, catálogo `role_keys` y `user_roles` (varios roles por cuenta). La base y el portal leen los mismos permisos (`REGLAS_DE_NEGOCIO.md` §1.4). |
| Accesos: solo los gestiona el Gestor documental | Ops P28 | `project_technicians.access_status` lo edita el Gestor documental; HSE lo consulta. |
| El cliente no entra al portal para HSE; todo por correo | HSE RF5.3 | Sin acceso de cliente a HSE. |
| Reemplazos los autoriza el supervisor | HSE RF1.5 | `personnel_replacements.authorized_by`. |
| Informes validados por Calidad y firmados por el cliente en la plataforma | Ops RF5.3, Cal P2 | Firma del cliente en `service_report_versions`. |
| Auditorías ISO 45001/14001, proveedores y calibración se quedan en Drive | HSE P12 | Nada que crear. |

## 3. Reglas de normalización aplicadas

| Regla | Cómo se aplica |
|---|---|
| 1FN: valores atómicos | Nada de listas ni JSON con datos consultables; cada lista es una tabla hija. |
| 2FN/3FN: cada dato depende solo de su llave | Un hecho vive en una sola tabla. |
| No se guardan datos calculables | Saldo, vigencia, vencido, horas, avance, existencias, próximo servicio: vistas o funciones (§7). |
| Catálogo vs CHECK | **Catálogo** (tabla) si la lista la mantiene el usuario o tiene atributos propios. **CHECK** si es un estado fijo del flujo del que depende el código. |
| Datos sensibles aparte | Identificación y salud en tablas 1:1 con RLS solo para RH y Dirección. Lesiones: solo HSE y Dirección. |
| Historial | El estado actual vive en su tabla. Quién, cuándo, valor anterior y nuevo los da `audit_logs` (ya existe). Las decisiones de negocio (aprobaciones, liberación, firma) van en columnas o tablas propias. |
| Encabezado + renglones | Entradas, movimientos de almacén y aprobaciones: el evento no se repite en cada renglón. |
| Integridad real | FK reales, UNIQUE para folios y códigos, exclusión para fechas traslapadas. |

**Ejemplos de dependencias transitivas que se evitan:**

- **Zona:** depende del estado del parque. Va en el catálogo `mx_states`, no en cada parque ni en cada asignación.
- **Intervalo de mantenimiento:** depende del modelo del vehículo, no del vehículo.
- **Área del indicador:** depende del indicador (`kpi_definitions`), no de cada foto mensual.
- **Unidad de control:** depende del material, no de cada movimiento.

**Excepciones documentadas (fotos históricas, no copias del dato vivo):**

- `kpi_monthly_snapshots`: un mes cerrado no cambia (QA5.1c Calidad, QA5.2b HSE).
- `planning_drafts` y `planning_versions` guardan la planificación en **un solo registro JSON**, porque así lo decidió Enrique
  («registro único»). El dato vivo sigue normalizado en proyectos, turbinas, equipos y técnicos.

## 4. Tablas existentes que se reutilizan

| Tabla | Para qué | Cambio |
|---|---|---|
| `collaborators` (13 col.) | Expediente, jefe directo (vacaciones), responsables de acciones, técnicos | **+ `user_id`** (UQ FK `auth.users`): **la única liga** entre la cuenta y la persona. La app la exige (`collaborators.user_id = auth.uid()`) y sustituye a `staff_members.collaborator_id` y al cruce por correo. |
| `job_positions`, `departments` | Requisición de personal, aprobador del SGI | — |
| `job_position_roles` | Rol fino por puesto | `role_key` → **FK** `role_keys` |
| `technician_roles`, `collaborator_technician_roles` | Validación de técnicos (rh_06) | — |
| `staff_members` | Cuentas de personal | Sin liga propia al colaborador: va en `collaborators.user_id` (base_01 la creó como `staff_members.collaborator_id`; base_02 la movió) · **− `role_key`** (pasa a `user_roles`, varios roles por cuenta) · **− `allowed_modules`** (JSON, viola 1FN; se reemplaza por `user_modules`) |
| `user_modules` | Módulos extra por usuario | `module_code` → **FK** `app_modules` |
| `companies` | Clientes, aseguradoras y arrendadoras | **+ `client_platform_code`** |
| `company_roles` | Tipo de empresa | Valores nuevos: `insurer`, `vehicle_rental` (hoy: client, group, oem) |
| `company_contacts` | Quien califica el servicio; validación del cliente en NC; cuenta del cliente | **+ `user_id`** (UQ FK `auth.users`): liga la cuenta del cliente con su contacto y, por él, con su empresa: el cliente ve y firma los informes aceptados de los proyectos de su empresa (cal_01, 16-dic). Solo TI la cambia y solo hacia cuentas con rol cliente. `project_access` sigue siendo el acceso a los proyectos de drones (`projects`). |
| `projects_backoffice` | Servicio: informes, NC, firmas, requisiciones, planificación, vehículos | **+ `sales_order_folio`** (UQ): folio de la OV de ODOO. **Aprobado comercial = OC validada y OV generada** (Enrique). El flujo de confirmación (RF4.6) usa su `workflow_state`. **+ `service_line`, `daily_work_minutes`, `work_weekdays`** (smallint[], ISO 1–7), **`time_zone`** (por omisión `America/Mexico_City`) y **`field_app`** (`NUEVA` marca los proyectos de la app), como los pide la app. **+ `requires_lockout`, `involves_loads`, `has_branded_elevator`** (kpi_01): condiciones del proyecto; las capacitaciones con condición BLOQUEO, CARGAS o MARCA_ELEVADOR se exigen solo si el proyecto las marca (SEG-08). |
| `project_teams` | Equipo de técnicos de un proyecto: renglón del tablero semanal, material (Almacén), camioneta y nota semanal | **+ `mobilized_on`, `demobilized_on`**: fechas de movilización y desmovilización del equipo, aparte del inicio y término del servicio (Operaciones, 15-dic). `name` ya guarda «Equipo 1» o «Equipo + líder»; el líder sale de `project_technicians.is_leader`. |
| `project_technicians` | Asignación de técnicos | **+ `access_status`, `access_status_note`, `access_requested_at`, `access_released_at`, `access_docs_complete_at_request`** (los edita el Gestor documental; las fechas miden SEG-04 y SEG-05). **+ `client_docs_due_on`** (kpi_01): fecha límite del cliente para la documentación, solo la cambia el Gestor documental; SEG-04 la compara con `access_requested_at`. **+ `is_assigned_driver`** (kpi_01): conductor asignado en el proyecto (condición CONDUCTOR de SEG-08). |
| `project_turbines`, `project_wind_farms` | Avance por máquina, agrupación de informes; torres que baja la app | — |
| `services` | Requisitos por servicio | — El flujo de la app (`MANTENIMIENTO` / `REPARACION_PALAS`) va en `service_profiles` (§6.8), como lo pide la app. |
| `wind_farms` | Parque del servicio | **+ `state_code`** (FK `mx_states`), **`nearest_hospital_id`** (FK `hospitals`, Calendario SST) · **− `state`** (texto; quitado en Docker con hse_04, 16-dic) |
| `wind_turbines`, `blades`, `repair_*` | Contenido del informe de reparación: se referencia, no se copia. **Un informe por reparación** (`repair_damages`); un WTG puede tener n daños, cada uno con su informe (Operaciones, 15-dic). La app lee `blades` (PDF), pero en el portal `blades` es de la app de drones y apunta a sus propias torres; las palas de las torres del proyecto, a las que apuntan los daños, son `wind_turbine_blades` (pregunta en §10). Los ids de `repair_processes` (1–12) y `repair_photo_types` no cambian. | `repair_damages` **+ `finalized_by`** (FK `collaborators`) y **`finalized_at`**: el técnico reparador lo marca finalizado desde la app; desde ahí no admite cambios. |
| Tablas de inspección con dron | Avance del vuelo: máquinas inspeccionadas vs total (RF5.1) | — |
| `materials` | Almacén y app de campo | **+ `unit`** (FK `measurement_units`: los 7 códigos de la app), **`blade_category`** (la pide la app; su significado está pendiente, §10), **`code`** (UQ, código interno del catálogo de Almacén: MAT-CON-0013, HER-MAN-0183…), **`group_code`** (FK `material_groups`) y **`commercial_presentation`** · categorías **+ `ppe`** (EPP durable) y **`cpe`** (EPC). El catálogo del Excel de Almacén (73 materiales) es el maestro; los materiales heredados se fusionan con `merged_into_id`. La app baja solo materiales con código y unidad. |
| `repair_material_usage` (+ `_lots`), `repair_process_runs` (+ hijas), `repair_photos` (+ `repair_damage_photos`, `repair_blade_photos`) | Histórico de Clever y Salvacon (18,736 consumos, 4,988 procesos, 46,907 fotos) | **Se reemplazan** por las tablas de la app: `repair_material_consumptions`, `process_runs` y `photos` (§6.8). El histórico se migra con origen «histórico» y las legadas se retiran al final (contraer). Mientras tanto no se capturan. Los campos de cada proceso ya existen en `repair_parameters` + `repair_process_parameters`. |
| `vehicles` | Vehículos propios y rentados | **+ `vehicle_model_id`, `rental_company_id`, `operational_status`** (activo, en taller, fuera de servicio; Calendario SST) · **− `brand`, `model`, `insurance`, `maintenance`, `circulation_card`** |
| `notifications` | Avisos de flujo, vencimientos y asignaciones | **+ `emailed_at`**: respaldo por correo (Ops RF4.6, HSE RF1.1) |
| `audit_logs` | Trazabilidad de cambios | — |
| `legacy_archive.collaborators_pre_rh05` | Origen de CURP, RFC, NSS y sangre para el expediente | — |

## 5. Catálogos

**Nuevos (22):**

| Catálogo | Contenido |
|---|---|
| `role_keys` | Roles con su área. Reemplaza las listas fijas en CHECK y en funciones y, al terminar la migración, al rol grueso y al sub-rol. Se agregan `almacen`, `direccion` y `hse_aux`; `compras`, cuando use el portal. |
| `app_modules` · `module_actions` | Módulos del portal y sus acciones (leer, escribir, aprobar…). Lo que hoy está fijo en `catalog.js`. |
| `client_platforms` | Plataformas de clientes (Vendor, External, KPMG…): accesos y reporte mensual. |
| `document_types` | Documentos del colaborador **y** del vehículo (`applies_to`). |
| `equipment_types` | Laptop, teléfono, disco duro, extintor PQS y CO2, botiquín, kit de salud y sus equipos, detector de humo, canastilla y accesorios de izaje; con sus intervalos de revisión y servicio. |
| `uniform_items` | Prendas del uniforme. |
| `courses` | Cursos DC-3; trabajo en altura. |
| `leave_types` | Vacaciones y permisos con o sin goce. |
| `vacation_entitlements` | Tabla de la LFT art. 76 como datos. |
| `sgi_processes` | Procesos del SGI con prefijo de código y aprobador. |
| `nonconformity_origins` | Cliente, interna, auditoría, inspección HSE, **retrabajo**. |
| `kpi_definitions` | Los 21 indicadores de Calidad y HSE del libro de KPI, con fórmula, meta y umbral. |
| `business_parameters` | Días de anticipación y de aviso, escala de calificación y demás valores que el negocio ajusta. |
| `inventory_adjustment_reasons` | Motivos de ajuste de inventario. |
| `material_groups` | Grupos del catálogo de Almacén (fibras, consumibles de vacío, adhesivos…). |
| `sst_activity_types` | Actividades del Calendario SST (simulacro, visitas, recorridos, inspecciones…). |
| `hospitals` | Hospital IMSS más cercano a cada parque. |
| `operating_zones` · `mx_states` | Zona norte/sur y estado → zona. |
| `vehicle_models` | Marca, modelo e intervalo de servicio (km, meses). |
| `measurement_units` | Unidades de control del almacén. |

**Existentes que se siguen usando:** `departments`, `job_positions`, `technician_roles`, `materials`, `services`, `companies` +
`company_roles`, `access_methods`, catálogos de reparación (`repair_*`).

**Listas fijas con CHECK, no tabla:**

- Estados del informe, de la NC, de la solicitud de vacaciones y del candidato.
- Estatus de acceso, tipo de movimiento de almacén y tipo de incidente.
- Área (`calidad`/`hse`) y tipo de informe.

## 6. Tablas nuevas por área

Notación: **PK** llave primaria · **FK** foránea · **UQ** única · *calculado* = no se guarda.

### 6.1 Base (Sistema) — 8

| Tabla | Columnas | Notas |
|---|---|---|
| `stored_files` | **PK** id · bucket · path (**UQ** con bucket) · original_name · mime_type · size_bytes · sha256 (**UQ** con bucket) · uploaded_by · uploaded_at | Un solo registro de archivos. Las constancias van al bucket de certificados, en carpetas (RH P3). |
| `role_keys` | **PK** key · name **UQ** · area | Catálogo de roles. Sin rol grueso ni sub-rol: se retiran al terminar la migración (`REGLAS_DE_NEGOCIO.md` §1.4). |
| `user_roles` | **PK** (user_id, role_key) · assigned_by · assigned_at | Una cuenta puede tener **varios roles** (QA4.3d). Reemplaza a `staff_members.role_key`. Asignar es un permiso de RH y TI. |
| `app_modules` | **PK** code · name · hub | |
| `module_actions` | **PK** (module_code, action) · description | Permiso = módulo + acción (Enrique, RF4.3). |
| `role_permissions` | **PK** (role_key, module_code, action) | Matriz rol × módulo × acción. Un usuario con varios roles ve la unión (QA4.3d). |
| `client_platforms` | **PK** code · name **UQ** · url | Cada cliente maneja su plataforma (HSE RF1.2). El reporte mensual se exporta a Excel (RH P5). |
| `business_parameters` | **PK** code · name · value · unit · area · note | Valores que el negocio ajusta sin tocar código: 7 días hábiles de anticipación para accesos y reemplazos, 48 h mínimo del cliente, 15 días para movilizar, avisos de 30 y 7 días, escala de calificación 1–5, mínimo de técnicos (más de 2) para ligar herramientas al equipo. Uno por fila. |

### 6.2 Recursos Humanos — 21

**Expediente (RU1):**

| Tabla | Columnas | Notas |
|---|---|---|
| `collaborator_identity` | **PK FK** collaborator_id · curp **UQ** · rfc **UQ** · nss **UQ** | Solo RH y Dirección (RF1.2). Fecha de nacimiento y sexo *se calculan* de la CURP. |
| `collaborator_health` | **PK FK** collaborator_id · blood_type | Dato de salud: exige consentimiento. |
| `collaborator_consents` | **PK** (collaborator_id, consent_type) · granted_on · file_id | Sin consentimiento no se sube un estudio médico (QA1.2c). |
| `document_types` | **PK** code · name · applies_to · is_mandatory_for_hire · requires_expiry · is_health | |
| `collaborator_documents` | **PK** id · collaborator_id · document_type_code · file_id · issued_on · expires_on · created_at | «Faltante» y «vencido» *calculados*. El domicilio se guarda como documento (comprobante), no en columnas. |

**Equipo y uniforme (RF1.3; Enrique: el equipo se devuelve):**

| Tabla | Columnas | Notas |
|---|---|---|
| `equipment_types` | **PK** code · name · area · tracks_expiry · inspection_interval_months · service_interval_months | Compartido con HSE. Extintor PQS y CO2, botiquín, kit de salud, termómetro, oxímetro, baumanómetro, canastilla, cabrestante, freno secundario, cable de acero, grillete, eslinga… La próxima revisión y el próximo servicio salen de estos intervalos. |
| `facilities` | **PK** id · name **UQ** · address | Oficinas e instalaciones. |
| `equipment` | **PK** id · equipment_type_code · internal_code **UQ** · material_id · parent_equipment_id · serial_number **UQ** · brand · model · capacity · capacity_unit_code · expires_on · certificate_file_id · vehicle_id · facility_id | Pieza con código interno (VND-001, BOT-VND-001, T-VND-001, C-001, G1) y número de serie: equipo de TI (RH), equipo de emergencia y de izaje (HSE) y **EPP con certificado** (Almacén). `parent_equipment_id` = componente de otra pieza (termómetro del kit de salud, cabrestante de la canastilla). `capacity` en su unidad (6 kg, 500 kg, 3 t). |
| `equipment_assignments` | **PK** id · equipment_id · collaborator_id · project_id · assigned_on · returned_on · return_condition | A una persona (laptop) o a un proyecto con su responsable (extintor, botiquín, kit de salud). **UQ** parcial: una pieza no está asignada dos veces a la vez (QA1.3b). Lo pendiente de devolver en la baja es *calculado*. |
| `uniform_items` / `uniform_deliveries` | prenda: **PK** code · name · entrega: **PK** id · collaborator_id · item_code · size · quantity · delivered_on | |

**Capacitaciones (RU2):**

| Tabla | Columnas | Notas |
|---|---|---|
| `courses` | **PK** code · name · is_height_work · default_validity_months | |
| `collaborator_trainings` | **PK** id · collaborator_id · course_code · completed_on · expires_on · dc3_folio · file_id | **UQ** (colaborador, curso, fecha). Aviso **30 días** antes; al asignar a alguien vencido el sistema **advierte** (RH P4). |
| `training_plans` / `training_plan_items` | plan: **PK** plan_year · approved_by · approved_at · approval_comment (cómo autorizó Dirección si lo registra RH; per_01, RN-RH-15) · ítem: **PK** id · plan_year · course_code · collaborator_id · planned_month | Programa anual desde la DNC; cumplimiento *calculado*. |

**Vacaciones y permisos (RU4):**

| Tabla | Columnas | Notas |
|---|---|---|
| `leave_types` | **PK** code · name · counts_against_vacation | |
| `vacation_entitlements` | **PK** (from_year, to_year) · days | |
| `leave_requests` | **PK** id · collaborator_id · leave_type_code · start_date · end_date · reason · status · is_urgent · requested_at | Exclusión de fechas traslapadas (QA4.1c). Saldo *calculado*. **Convive con el formato por correo** (Enrique). |
| `leave_request_approvals` | **PK** (request_id, approver_id) · approver_role · decision · decided_at · comment | Sin jefe directo autorizan RH y planners; las urgentes, supervisor y RH (RH P6). |

**Alta (RU6):**

| Tabla | Columnas | Notas |
|---|---|---|
| `staffing_requests` | **PK** id · requested_by · job_position_id · department_code · headcount · justification · status · decided_by · decided_at · decision_comment | La autoriza Dirección. |
| `staffing_request_hires` | **PK FK** collaborator_id · staffing_request_id | Los candidatos se quedan en **SIGLAD** (Enrique); el portal solo liga a cada contratado con la requisición que cubrió. Una requisición puede cubrir varias plazas. |

**Sin tabla:**

- **Asistencia:** los técnicos la acreditan con el reporte diario firmado (app); la oficina usa BioCheck, que ya cumple
  (RH P7 y P8).
- **Reporte para plataformas de clientes (RU3):** exportación a Excel.
- **Pendientes del alta (RF6.3):** se calculan.
- **Incidencias de nómina (RF5.2):** fuera de alcance; se manejan en ODOO (Enrique, 15-dic). Sale `payroll_periods`.

### 6.3 Calidad — 18

| Tabla | Columnas | Notas |
|---|---|---|
| `service_reports` | **PK** id · project_id · repair_damage_id **UQ** · report_type · folio **UQ** · due_on · created_at | Informe de reparación, de inspección o checklist de mantenimiento (Enrique, RF5.3). **Exactamente uno** de `project_id` o `repair_damage_id` (CHECK): en reparación de palas hay **un informe por reparación** y el proyecto, el WTG y el equipo salen de `repair_damages`; en los demás servicios, uno por proyecto (Operaciones, 15-dic). Así el proyecto no se guarda dos veces. Cliente, parque y mes **por fecha del servicio** salen del proyecto. `due_on` = fecha comprometida de entrega (CAL-05). |
| `service_report_versions` | **PK** (report_id, version_no) · status · file_id · created_by · created_at · released_by · released_at · client_signed_by · client_signed_at · client_signature_file_id | Estados (Cal P2): enviado a revisión, revisión del coordinador de palas, enviado a Calidad, revisión de Calidad, aceptado o rechazado. **Libera Calidad.** El cliente firma en la plataforma con `sign_service_report` (una vez por versión aceptada). Liberado = inmutable; una corrección crea versión nueva, solo después de un rechazo. Archivos en el bucket `service-reports/{informe}/{versión}/…`. La organización por cliente, año y mes es la función `service_report_index()`. **Aplicado** en Docker (cal_01, 16-dic). |
| `service_report_observations` | **PK** id · (report_id, version_no) · comment · raised_by · raised_at · resolved_at | Observaciones a nivel de informe. No se valida con observaciones abiertas. |
| `service_ratings` | **PK** id · project_id · rated_by → company_contacts · score · rated_on · comment | Sección nueva del portal para la calificación del cliente. |
| `sgi_processes` | **PK** code · name · area · code_prefix **UQ** · approver_job_position_id | La **codificación la define Calidad** (Cristalina) en el portal: configura el prefijo de cada proceso o captura el código. El sistema solo valida que no se repita y respeta los códigos existentes (Enrique, 15-dic). |
| `controlled_documents` | **PK** id · area · process_code · code **UQ** · title · kind | Calidad y HSE en módulos separados (HSE P9). |
| `controlled_document_versions` | **PK** (document_id, revision_no) · file_id · status · submitted_at · approved_by · approved_at · rejection_comment | Borrador → en revisión → aprobada o rechazada (con comentario). Aprueba el puesto aprobador del proceso o, sin puesto, el rol quality o hse (hse_aux no aprueba). «Vigente» y «obsoleta» *calculados* en la vista `controlled_document_revisions`; listado maestro = sus vigentes, exportable a Excel, PDF y Word. Archivos en `sgi-documents/{documento}/{revisión}/…`. **Aplicado** en Docker (cal_02, 16-dic). Tipos de documento por confirmar con Calidad. |
| `nonconformity_origins` | **PK** code · name · area | Incluye **retrabajo**: un retrabajo cuenta negativo en la calificación (Enrique, RF5.1). |
| `nonconformities` | **PK** id · area · folio (**UQ** con area) · origin_code · project_id · company_id · description · detected_on · reported_by · containment · root_cause_method · response_due_on · evidence_sent_at · verified_by · verified_on · client_validated_by · client_validated_on · kpi_code · closed_at | Calidad y HSE. `kpi_code` liga la NC al indicador en rojo que la originó (RN-KPI-07) y alimenta las «acciones abiertas» del reporte mensual. No se cierra sin verificación. HSE **solo registra** la validación del cliente. Se notifica el mismo día. Las tres fechas nuevas miden la NC del cliente en dos tramos: `response_due_on` + `evidence_sent_at` = plazo propio (SEG-02); `evidence_sent_at` → `client_validated_on` = días del cliente (SEG-10). |
| `nonconformity_causes` | **PK** (nonconformity_id, seq) · category · cause_text | Formato guiado: 5 porqués (orden) e Ishikawa (categoría). |
| `corrective_actions` | **PK** id · nonconformity_id · description · responsible_id → collaborators · due_on · completed_on | |
| `corrective_action_files` | **PK** (action_id, file_id) | Evidencias. |
| `corrective_action_reschedules` | **PK** id · action_id · previous_due_on · new_due_on · justification · authorized_by · created_at | Reprograma la cabeza del área (Calidad en las NC de Calidad, la jefa de QHSE en las de HSE) con justificación; mueve la fecha de la acción. La fecha original *se calcula* (vista `corrective_action_status`). |
| `customer_complaints` | **PK** id · company_id · project_id · received_on · description · nonconformity_id | No toda queja abre NC; si la abre, se liga a una NC de origen cliente del mismo cliente. **Aplicado** en Docker con todas las tablas de NC (cal_04, 16-dic): folio `NC-CAL-AAAA-NNN` / `NC-HSE-AAAA-NNN`, etapa en la vista `nonconformity_status`, aviso en la campana, evidencias en `nc-evidence`. |
| `kpi_definitions` | **PK** code · area · name · unit · direction · multiplier · capture_mode · target · warning_threshold · standard_ref | 21 indicadores del libro de KPI (15-dic-2026): CAL-01 a CAL-11 y SEG-01 a SEG-10. Todos son numerador ÷ denominador (× `multiplier`: 100 en quejas por cada 100 servicios, 200,000 h en TRIR). `direction`: mayor o menor es mejor. `capture_mode`: calculado del portal o capturado a mano. Meta = verde, umbral = límite del amarillo; los editan Calidad y HSE. Metas confirmadas el 15-dic: 100% donde más es mejor, 0 donde menos es mejor, 5 en la calificación (escala 1–5). Los porcentajes llevan multiplicador 100 (meta y umbral como en el libro: 100 y 90). El multiplicador de SEG-03 sigue a `business_parameters.trir_base_hours`, para no guardar la base del TRIR dos veces. **Aplicado** en Docker (cal_03, 16-dic). |
| `kpi_monthly_snapshots` | **PK** id · kpi_code · period_month · company_id · wind_farm_id · service_id · numerator · denominator · multiplier · target · warning_threshold · comment · captured_by · computed_at | **UQ** (indicador, mes, cliente, parque, servicio). Foto del mes cerrado: guarda los dos datos y la meta y el umbral de ese mes, para que el color no cambie si después se mueve la meta. El valor se calcula de la foto. Los indicadores manuales se capturan aquí. `comment` = «Comentario / acción» del reporte mensual. |
| `kpi_monthly_reports` | **PK** period_month · key_message · relevant_facts · file_id · created_at | Reporte mensual a Dirección con el formato que mandaron (15-dic): resumen ejecutivo, tablas de Calidad y HSE, hechos relevantes, acciones abiertas y firmas. Los conteos, resultados y acumulados se calculan de las fotos; aquí solo va lo que se escribe. |
| `kpi_report_signoffs` | **PK** (period_month, role) · signed_by · signed_at | Firmas del reporte: elaboró Calidad, elaboró HSE, revisó y aprobó Dirección (`role`). Dirección firma al final; con su firma el mes queda cerrado y ni las fotos ni el reporte cambian por el portal. Valor, semáforo y acumulado: vista `kpi_monthly_results`. |

### 6.4 HSE — 10

| Tabla | Columnas | Notas |
|---|---|---|
| `client_access_requirements` | **PK** id · company_id · service_id · course_code **o** document_type_code (exactamente uno) | Varía por cliente y servicio (HSE P2). Apto/no apto *calculado* con el expediente y las DC-3 en `technician_access_fitness(proyecto)`, sin exponer el expediente. **Aplicado** en Docker (hse_01, 16-dic). |
| `personnel_replacements` | **PK** id · project_id · replaced_collaborator_id · replacement_collaborator_id · requested_by · requested_at · docs_complete_at_request · status · authorized_by · authorized_at | Lo analizan planners y supervisor; **autoriza el supervisor del proyecto**, y no con documentos incompletos. `docs_complete_at_request` guarda si los documentos estaban completos al pedirlo; no se puede recalcular después (SEG-05). Autorizado = el sistema cambia al técnico en el equipo. `authorized_by/at` = quién decidió y cuándo. **Aplicado** en Docker (hse_01, 16-dic). |
| `disciplinary_notices` | **PK** id · collaborator_id · kind · issued_on · issued_by · area · reason | Compartidas con RH. `kind`: llamada de atención verbal o acta administrativa (bandas de cumplimiento del Calendario SST). El vínculo al checklist entregado tarde se agrega con las tablas de la app. |
| `equipment_checks` | **PK** id · equipment_id · kind · performed_on · result · performed_by · notes · file_id | Revisiones, servicios (recarga) y verificaciones de cada pieza. `result`: operable, descargado, sobrecargado, en mantenimiento, no operable; completo o incompleto. El estado actual de la pieza es el de su última revisión (*calculado*). |
| `sst_activity_types` | **PK** code · name | Simulacro, visita a proyectos por zona, recorrido de comisión mixta, inspección de extintores, mantenimiento de extintores, curso, reunión, reporte trimestral. |
| `sst_calendar_events` | **PK** id · activity_type_code · planned_on · zone_code · project_id · responsible_id · completed_on · notes | Calendario SST anual (formato GS-F05-PLN-SST-02). Cumplimiento = realizadas ÷ programadas (*calculado*). |
| `hospitals` | **PK** id · name · address · maps_url | Hospital IMSS más cercano a cada parque (Calendario SST); `wind_farms.nearest_hospital_id`. |
| `safety_incidents` | **PK** id · folio **UQ** · kind · occurred_at · project_id · facility_id · description · nonconformity_id | `kind`: accidente, incidente o near miss. El near miss se registra pero **no cuenta en el TRIR** (SEG-03, Enrique 15-dic). |
| `safety_incident_people` | **PK** (incident_id, collaborator_id) · involvement | |
| `safety_incident_injuries` | **PK** (incident_id, collaborator_id) · injury_description · medical_attention · days_lost | Solo HSE (y hse_aux) y Dirección; TI no (datos de salud). Solo de una persona anotada como lesionada. **Aplicado** en Docker con revisiones de equipo, incidentes y llamadas de atención (hse_03, 16-dic): folio `INC-AAAA-NNN`, estado de cada pieza en la vista `equipment_condition`, bucket `equipment-checks`. |

**Lo que HSE reutiliza:**

- No conformidades, documentos e indicadores de Calidad (`area = hse`).
- El equipo con caducidad, de RH.
- `project_technicians.access_status` para el estatus de acceso.
- `notifications` para el aviso de servicio activado, que no sustituye al correo.

### 6.5 Operaciones — 6

| Tabla | Columnas | Notas |
|---|---|---|
| `odoo_requisitions` | **PK** id · folio **UQ** · project_id · screenshot_file_id · registered_by · registered_at | Solo el número de requisición de ODOO y la captura (Enrique). |
| `weekly_report_signoffs` | **PK** (project_id, week_start) · signer_name · signed_by → auth.users · signature_file_id · signed_at | **La firma el cliente desde el portal**, con su propia cuenta (decisión 2026-12-15). Facturación solo procesa semanas firmadas (RD8). El semanal en sí es *calculado* (lunes a domingo). |
| `hour_adjustment_reasons` | **PK** code · name (UQ) · is_active · sort_order | Motivos del ajuste de horas (hrs_01, 17-dic). Empieza vacío; lo llena Operaciones; se desactivan, no se borran. |
| `daily_report_adjustments` | **PK** id · report_id → daily_reports · seq · field · old_value · new_value · reason_code → hour_adjustment_reasons · justification · adjusted_by → staff_members · adjusted_at | **Ajuste de horas de las planners** (RN-HRS-05, P-16): por renglón (FK (report_id, seq) → daily_report_segments); `field`: minutes, is_rework o kind. Solo se agregan. Vistas `daily_report_segments_effective` y `daily_report_time_totals_effective`: reclasifican con las reglas de horas de la app y recalculan el total y los minutos-hombre (× technician_count). |
| `planning_drafts` | **PK FK** project_id · snapshot (JSON) · saved_by · saved_at | Un borrador por proyecto; sobrescribe el original solo al confirmar. Sin edición simultánea. |
| `planning_versions` | **PK** (project_id, version_no) · snapshot (JSON) · created_by · created_at · restored_from | Restauran planners y coordinador de palas; retención de 3 meses. Restaurar crea una versión nueva. **Aplicado** en Docker con `planning_drafts` (ops_02, 16-dic): el borrador es de quien lo abrió, `confirm_planning` y `restore_planning_version`; la retención la corre `private.purge_planning_versions` desde un trabajo programado. |
| `project_non_working_days` | **PK** (project_id, non_working_on) · reason | Días no laborables del proyecto con su motivo; los baja la app. |
| `team_weekly_notes` | **PK** (team_id, week_start) · note · stops_work · written_by · written_at | Columna «Incidencias» del tablero semanal: **una nota por equipo y semana**, la escribe la planner y se conservan las anteriores. Si `stops_work`, se avisa al supervisor (`notifications`). Lo que el portal ya sabe (firma del semanal pendiente, fecha de término) se muestra solo, sin escribirlo (Operaciones, 15-dic). **Aplicado** en Docker con `weekly_report_signoffs` (ops_01, 16-dic): el cliente firma con `sign_weekly_report` cuando todos los diarios de la semana están firmados; vistas `weekly_report_status`, `project_activation_checklist` y `project_closing_checklist`; aviso de activación. |

**Sin tabla:**

- **Flujo al confirmar un servicio (RF4.6):** usa `projects_backoffice.workflow_state`, `notifications` (+ `emailed_at`) y
  `audit_logs`. La confirmación del Gestor documental es un paso del flujo.
- **Tareas por área:** se calculan.
- **Notificación al técnico (RF4.7):** `notifications` + correo empresarial.
- **Avance (RF5.1):** se calcula.
  - Servicios de reparación: por máquina y reparación contra la planeación.
  - Servicios por hora: horas por semana de cada técnico.
  - Vuelo: máquinas inspeccionadas contra el total.
  - El avance fotográfico ya no cuenta.
- **Tablero (RF5.4):** vista, con base en el tablero semanal de Operaciones («Control operativo – Tablero semanal con
  verificación de hitos»). Hay **un renglón por equipo** (`project_teams`); un proyecto puede tener varios equipos. Cada
  renglón muestra:
  - el coordinador y la planner del proyecto (`coordinator_id`, `planner_id`): puede ir cualquiera de ellos;
  - la camioneta de la semana (`vehicle_assignments`);
  - la movilización y desmovilización (`project_teams`);
  - el avance y los folios de los informes por reparación (`service_reports`);
  - la nota semanal (`team_weekly_notes`).

### 6.6 Vehículos — 7

| Tabla | Columnas | Notas |
|---|---|---|
| `operating_zones` | **PK** code · name **UQ** | Norte y Sur (confirmado el 15-dic). Las visitas que el Calendario SST marca en «Istmo» se registran en Sur. |
| `mx_states` | **PK** code · name **UQ** · zone_code | La zona sale del estado del parque (`wind_farms.state_code`). Claves ISO (OAX, TAM…). Norte = capital arriba de 21.5° N; Jalisco, Querétaro y Guanajuato quedaron en Sur (a confirmar). **Aplicado** en Docker junto con `operating_zones` (hse_02, 16-dic): HSE las necesitó antes que Vehículos. |
| `vehicle_models` | **PK** id · brand · model · service_interval_km · service_interval_months | **UQ** (marca, modelo). Ejemplo: cada 10,000 km o 6 meses, lo que ocurra primero (Ops P29). |
| `vehicle_assignments` | **PK** id · vehicle_id · team_id · week_start · assigned_by · created_at | **Se asigna al equipo**, no al proyecto: cada equipo lleva su camioneta y no se comparte (Operaciones, 15-dic). **UQ** (vehículo, semana): no está en dos equipos la misma semana (QA6.1b). **UQ** (equipo, semana) cuando hay equipo. El proyecto y la zona salen del equipo. Incluye rentados. Sin equipo = uso de oficina (Calendario SST). |
| `vehicle_insurance_policies` | **PK** id · vehicle_id · insurer_company_id → companies · policy_number · starts_on · expires_on · file_id | Aviso **un mes antes**, que se repite hasta atenderse. Con póliza vencida, el vehículo no está disponible (*calculado*). |
| `vehicle_services` | **PK** id · vehicle_id · serviced_on · odometer_km · notes · file_id | El próximo servicio *se calcula* con el último servicio, el intervalo del modelo y el odómetro que manda la app. |
| `vehicle_documents` | **PK** id · vehicle_id · document_type_code · file_id · issued_on · expires_on | Tarjeta de circulación y demás. Compras entrega y el Gestor documental carga. **Aplicado** en Docker con modelos, pólizas, servicios y asignación semanal (veh_01, 16-dic): estado de cada vehículo en la vista `vehicle_status`; póliza vencida = tiene pólizas y ninguna cubre la fecha; el km del próximo servicio espera el odómetro de la app. |

El propio vehículo deja sus columnas de texto. Arrendadora = `rental_company_id`; propio = nulo.

### 6.7 Almacén — 10

Un solo almacén (Enrique, 15-dic).

| Tabla | Columnas | Notas |
|---|---|---|
| `measurement_units` | **PK** code · name **UQ** | Las 7 unidades fijas de la app: `pza`, `m`, `kg`, `lts`, `galones`, `rollos` y `caja`. Los códigos son los de la app (no `l` ni `rollo`) para que no haya traducción. |
| `material_groups` | **PK** code · name **UQ** | Grupos del catálogo de Almacén: fibras y refuerzos, consumibles de vacío, adhesivos estructurales, masillas y acabados, resinas e infusión, pinturas y topcoats, solventes y limpiadores, abrasivos, consumibles. |
| `warehouse_receipts` | **PK** id · received_on · requisition_id → odoo_requisitions · recorded_by · notes · created_at | **Entradas** al almacén (Ops P26). |
| `warehouse_receipt_items` | **PK** (receipt_id, material_id) · quantity | |
| `team_material_movements` | **PK** id · kind · from_team_id · to_team_id · received_by_collaborator_id · moved_on · recorded_by · notes · created_at | `asignacion` y `adicional` (almacén → equipo), `sobrante` (equipo → equipo de otro proyecto), `devolucion` (equipo → almacén). `recorded_by` = quien entrega (Almacén) y `received_by_collaborator_id` = técnico que recibe, como «Entregado» y «Recibido» del Excel. En un equipo de 1 o 2 técnicos, las herramientas quedan a cargo de quien las recibe; con más de 2, del equipo (Enrique). |
| `team_material_movement_items` | **PK** (movement_id, line_no) · material_id · lot_number · quantity | Herramientas y consumibles van **por cantidad** (Enrique). `lot_number` = lote del Excel («Num de serie/Lote»); el número de serie del EPP va por pieza. **UQ** (movement_id, material_id, lot_number). |
| `team_material_movement_pieces` | **PK** (movement_id, equipment_id) | El **EPP con certificado se controla por pieza** (Enrique): qué piezas, con su número de serie, viajan en cada movimiento. Su número debe coincidir con la cantidad del renglón. Dónde está hoy cada pieza = su último movimiento (*calculado*). **Aplicado** en Docker con los movimientos y sus renglones (alm_02, 16-dic): saldos por equipo y técnico, control semanal, ubicación de piezas y pendientes de devolver en vistas; aviso del consumo excedido; parámetro `inventory_overdraw_blocked` (0 durante la carga inicial). |
| `inventory_adjustment_reasons` | **PK** code · name **UQ** | Merma, daño, extravío, diferencia de conteo… |
| `inventory_adjustments` | **PK** id · adjusted_on · reason_code · recorded_by · notes · created_at | **Conteo físico** con ajuste y motivo, registrado por Almacén (Enrique). |
| `inventory_adjustment_items` | **PK** (adjustment_id, material_id) · quantity_delta (≠ 0, con signo) | No deja existencias negativas. **Aplicado** en Docker con grupos, requisiciones de ODOO, entradas y ajustes (alm_01, 16-dic): permiso nuevo `warehouse`, existencias en la vista `material_stock`. |

**Calculado:**

- **Existencias** = entradas − entregado a equipos + devoluciones ± ajustes.
- **Saldo por equipo** = recibido − enviado − consumido (el consumo llega de la app).
- **Semanal** con corte el domingo, exportable a Excel.
- **Excedidos:** se marcan, no se bloquean.
- **Pendientes de devolver:** herramientas, EPP y EPC.

### 6.8 App de campo — 10

Tablas y columnas **tal como las define el PDF** «Tablas que usa la app de campo» (decisión del 15-dic). El teléfono genera
los ids (UUID) y envía todo como upsert, así que reenviar no duplica. Solo se agregan las 3 columnas aceptadas (en
negritas). Observaciones de normalización, sin aplicar, en §8.

| Tabla | Columnas | Notas |
|---|---|---|
| `daily_reports` | **PK** id · project_id · team_id · report_date · flow · status · planned_minutes · technician_count · is_non_working_day · opened_by → collaborators · opened_at · closed_at · closed_offline · device_id · app_version | Uno por equipo y fecha: **UQ** (project_id, team_id, report_date). El id es UUIDv5 de proyecto + equipo + fecha. `flow`: MANTENIMIENTO o REPARACION_PALAS. `status`: OPEN, CLOSED o INCOMPLETE. `planned_minutes` es la jornada congelada. Sale antes que sus hijos. |
| `daily_report_crew` | **PK** (report_id, collaborator_id) · day_role · is_leader · name_snapshot · position_snapshot | Integrantes del día. `day_role`: PRINCIPAL, AYUDANTE o INTEGRANTE. Nombre y puesto como salen en el PDF. |
| `photos` | **PK** id · context · project_id · report_id · turbine_id · photo_kind · blade_position · damage_id · process_id · photo_type_id · taken_by → collaborators · taken_by_role · captured_at · capture_elapsed_ms · **capture_boot_count** · gps_lat · gps_lon · gps_accuracy_m · storage_path · sha256 · width_px · height_px · size_bytes · watermark_applied · watermark_text · turbine_name_snapshot · replaces_photo_id → photos · is_active · review_status · reviewed_by · reviewed_at · rejection_comment · **comment** | Fotos de jornada y de reparación (`context`: DAILY_REPORT, REPAIR o HELPER_ASSIST), en el bucket `field-photos`. Las del Ayudante quedan PENDING hasta que se aprueban o rechazan. |
| `daily_report_milestones` | **PK** id · report_id · seq · milestone · turbine_id · photo_id **UQ** → photos · occurred_at · standby_reason · recorded_by → collaborators · counts_for_hours · wtg_concluded | Hitos de la jornada. **UQ** (report_id, seq). `counts_for_hours` es falso si lo registra el Ayudante. |
| `daily_report_segments` | **PK** (report_id, seq) · pdf_row · kind · detail · activity_label · turbine_id · standby_reason · started_at · ended_at · minutes · bucket · **is_rework** | Renglones de horas del PDF. `is_rework` (kpi_01, CAL-08): tramo de trabajo marcado como retrabajo, falso por omisión. `kind`: TRASLADO, TRABAJO, STANDBY o COMIDA. `bucket`: ORDINARIA, HORAS_EXTRAS, STANDBY_FUERA_JORNADA o NO_COMPUTABLE. |
| `daily_report_time_totals` | **PK FK** report_id · base, travel, work, standby, overtime, offworkday_standby, non_computable y total_minutes · start_at · ordinary_end_at · end_at | Totales del día. |
| `report_signatures` | **PK FK** report_id · signer_role · signer_name · signature_sha256 · signature_path · signed_at · unsynced_items_count | Firma del técnico líder o del encargado del parque. El archivo va al **bucket `signatures`**, aparte (decisión 15-dic). |
| `process_runs` | **PK** id · damage_id · process_id · collaborator_id · status · params (JSON) · submitted_at · attempt · quality_reviewed_by · quality_reviewed_at · quality_comment · updated_at | Un proceso por daño: **UQ** (damage_id, process_id). `status`: BORRADOR, NO_REALIZADO, ENVIADO_A_CALIDAD, APROBADO o RECHAZADO. Cada reenvío tras un rechazo suma un intento. |
| `repair_material_consumptions` | **PK** id · project_id · turbine_id · damage_id · material_id · quantity · unit · lot_serial · comment · photo_id · photo_storage_path · **photo_captured_at** · recorded_by · recorded_at · voided · voided_at · voided_by · source · updated_at | **Fuente única de consumo** (Almacén y Calidad). `quantity` > 0; `unit` en pza, m, kg, lts, galones, rollos o caja. **Nunca se borra: se anula** (`voided` exige `voided_at`). `source`: app, o `excel_almacen` para el histórico. |
| `damage_day_progress` | **PK** id · project_id · turbine_id · damage_id · report_id · report_date · process_id_at_close → repair_processes · done_count_at_close · state · comment · no_photo_reason · photo_id · photo_sha256 · storage_path · photo_captured_at · photo_capture_elapsed_ms · photo_capture_boot_count · photo_watermark_text · gps_lat · gps_lon · gps_accuracy_m · recorded_by → collaborators · recorded_at · updated_at | **Avance diario de cada daño** (app_04, 17-dic): un renglón por daño y reporte, **UQ** (damage_id, report_id); el id es UUIDv5(damage_id, report_id). `state`: EN_CURSO, ESPERANDO_CURADO, DETENIDO_CLIMA, DETENIDO_MATERIAL, OTRO (con comentario) o CONCLUIDO (sin proceso). Sin foto solo si concluyó o con motivo de 10 caracteres o más. Si cambia la foto, queda la última. |
| `role_assignments` | **PK** id · project_id · team_id · role · collaborator_id → collaborators · assumed_at · released_at · release_reason · released_by → collaborators · device_id · app_version · created_at | **Rol del día** (app_05, 17-dic): PRINCIPAL o AYUDANTE. Solo los vigentes (released_at vacío) cuentan para: un titular por rol y equipo, y un rol por persona en cada proyecto. Al liberar, motivo CAMBIO_ROL, ADMIN o PROYECTO_CERRADO. |
| `process_form_fields` | **PK** (process_id → repair_processes, field_key) · label · data_type · unit · is_required · sort_order | **Campos de cada proceso de reparación** (app_05): field_key es la clave en process_runs.params; data_type text, number, date o textarea; unidad solo en números. Empieza vacía: la app pasa sus campos. |
| Control HSE (15 tablas `hse_*`) | `hse_form_templates`, `hse_checklist_items`, `hse_assets`, `hse_team_assets`, `hse_submissions`, `hse_checklist_answers`, `hse_vital_signs`, `hse_safety_talks`, `hse_safety_talk_attendees`, `hse_anchor_installations`, `hse_vehicle_inspections`, `hse_extinguisher_inspections`, `hse_rope_inspections`, `hse_ppe_replacement_items`, `hse_submission_photos` | **Registros HSE de la app** (hse_06, 17-dic), columna por columna como en «Tablas que usa la app de campo» (versión 17-dic) y las migraciones de feat/hse-base. 12 formatos y 150 preguntas con ids UUIDv5 de la app. La base calcula retardo (día 6 / 20:00 en la zona del proyecto), duplicados y reloj sospechoso. Signos vitales: solo HSE (hse:read_health) y RH (personal_data:read). **P-13 (hse_07, 17-dic):** `hse_assets.equipment_id` → `equipment` y `vehicle_id` → `vehicles`, ligados solos por código (vehículo por placas, extintor y botiquín por código interno, cuerda por serie; tipo de equipo nuevo `cuerda`); vista `hse_asset_inventory` con los que falta ligar. Pendiente: dibujarlas en el diagrama. |
| `service_profiles` | **PK FK** service_id · flow | El flujo de la app por servicio (MANTENIMIENTO o REPARACION_PALAS). |

## 7. Lo que se calcula (no se guarda)

| Dato | De dónde sale |
|---|---|
| Faltante, vencido y aviso de 30 días (DC-3) | `collaborator_documents`, `collaborator_trainings` + fecha |
| Apto / no apto por servicio | `client_access_requirements` + expediente + DC-3 |
| Saldo de vacaciones | `hire_date` + `vacation_entitlements` + solicitudes aprobadas + festivos (librería) |
| Versión vigente de un informe o documento | Última versión aprobada o liberada |
| Mes del informe | Fecha del servicio |
| Fecha original de una acción | Primera reprogramación o `due_on` |
| Indicadores del mes en curso | Tablas de origen (el mes cerrado queda en la foto) |
| Avance, tablero y semanal de horas | Proyecto, turbinas, reparaciones, inspección y horas de la app |
| Existencias, saldo, excedidos y pendientes de devolver | Entradas, movimientos, ajustes y consumo |
| Dónde está cada pieza de EPP | Su último movimiento |
| Saldo por técnico (la vista que hoy da el Excel de Almacén) | Lo que recibió menos lo consumido en sus reparaciones |
| Próxima revisión o servicio de cada pieza y su estado actual | Última revisión o servicio + intervalo de su tipo; resultado de la última revisión |
| Kit de salud o canastilla completos | Componentes presentes contra los esperados |
| Cumplimiento HSE diario y mensual (RS, PT, JSA, SV) y su banda | Evidencias de la app, sin contar días en stand by o con el proyecto en pausa |
| Cumplimiento del Calendario SST | Actividades realizadas ÷ programadas |
| Efectividad del servicio (RF5.2) | Máquinas o reparaciones terminadas por día ÷ planeadas por día, sin días en stand by por clima o por el cliente (Enrique, 15-dic) |
| Resumen ejecutivo del reporte mensual | Indicadores que cumplen, en atención, fuera de meta y sin dato, según las fotos del mes |
| Valor de un indicador y su color | numerador × multiplicador ÷ denominador, contra meta y umbral |
| Próximo servicio, póliza vencida, disponibilidad del vehículo | Servicios, modelo, pólizas y odómetro |
| Urgente por menos de 48 h | Fecha de inicio del servicio |

## 8. App de campo: tablas del PDF

Fuente: «Tablas que usa la app de campo» (Enrique, 15-dic). La app lee 19 tablas y escribe en 9. **Se siguen sus tablas y
columnas tal cual** (decisión del 15-dic): lo que la app ya espera, sin traducir nombres al conectarla.

**Observaciones de normalización (anotadas, no aplicadas).** Son datos que se guardan dos veces porque ya salen de otra
fila. No frenan nada; quedan para revisarlas con el equipo de la app si más adelante se quiere quitar la repetición:

| Dato que guarda la app | De dónde ya sale |
|---|---|
| `projects_backoffice.service_line` | Categoría del servicio (RN-PRY-05) |
| `service_profiles` (1:1 con `services`) | Podría ser una columna del servicio |
| `projects_backoffice.daily_work_minutes` | `work_hours_per_week` ÷ `work_days_per_week` |
| `projects_backoffice.work_weekdays` (arreglo) | Un arreglo no es 1FN; su tamaño repite `work_days_per_week` |
| `projects_backoffice.time_zone` | Es del lugar (parque), no del proyecto |
| `daily_reports.project_id` | El equipo ya es de un solo proyecto |
| `daily_reports.flow` | El servicio del proyecto (`service_profiles`) |
| `daily_reports.technician_count` | Cuántos hay en `daily_report_crew` |
| `daily_report_milestones.counts_for_hours` | Si quien lo registró es Ayudante ese día |
| `photos.project_id`, `turbine_id`, `blade_position` | El reporte, el hito o el daño |
| `photos` y `report_signatures`: ruta, huella y tamaño del archivo | `stored_files`, el registro de archivos del bloque Base |
| `repair_material_consumptions.project_id`, `turbine_id`, `unit` | El daño y el material |
| `process_runs.params` (JSON) | Ya existen `repair_parameters`, `repair_process_parameters` y mediciones normalizadas |
| `photos`, `process_runs`, `repair_material_consumptions` | Conviven con `repair_photos`, `repair_process_runs` y `repair_material_usage` (histórico de Clever y Salvacon). **Decisión del usuario (17-dic): el histórico no se migra** a las tablas de la app; se queda en sus tablas como consulta |

**Respuestas a los pendientes del PDF (15-dic):**

| Pendiente | Decisión | En el modelo |
|---|---|---|
| Quién marca un daño como finalizado, y cuándo | El **técnico reparador, desde la app** | `repair_damages.finalized_by` y `finalized_at`; desde ahí el daño no admite cambios (RN-APP-04) |
| Tres columnas para datos que la app ya registra | **Se agregan** | `photos.comment`, `photos.capture_boot_count` y `repair_material_consumptions.photo_captured_at` |
| Si las firmas van en un bucket propio | **Sí: bucket `signatures`**, aparte de `field-photos` | `report_signatures.signature_path` apunta a `signatures`; los dos buckets ya existen en Docker (base_02) y falta crearlos en Supabase |

**Lo que la app todavía no define** (sigue pendiente; no estaba en el PDF):

| Lo que captura la app | Requisitos | Se liga con el portal en |
|---|---|---|
| Evidencias diarias: **RS**, **PT**, **JSA** y **SV**, con 1, 0 o NA por día; corte a las 5 pm. **LOTO** y **maniobras y control de energía** solo en trabajos con energía o izaje | HSE RU2, Calendario SST, Enrique 15-dic | Tabla propia cuando la app la defina; cumplimiento *calculado* |
| Checklists (EPP, botiquín, extintor y **vehículo** del 1 al 6 de cada mes) | HSE RU3, Calendario SST | `equipment`, `vehicles`, `facilities`; `disciplinary_notices` se liga al checklist tardío |
| Cargas de combustible (foto del odómetro y factura) y check del vehículo | Ops RF6.2, RF6.3 | `vehicles`; el km recorrido se marca, no se rechaza |
| Ajustes de horas de planners y supervisor, sin sobrescribir el dato de la app | Ops RF1.4, RF1.6 | Apuntan a `daily_report_segments` |
| `role_assignments` (rol del día PRINCIPAL / AYUDANTE) y `process_form_fields` (campos de cada proceso) | PDF de la app | La app los lee, pero el PDF no da sus columnas |

Las tablas del borrador anterior (`downtime_reasons`, `daily_report_downtimes`, `safety_evidence_types`,
`daily_report_evidences`, `checklist_*`, `team_material_consumptions` y `team_material_consumption_items`) no van.

## 9. Conteo

| Área | Tablas nuevas | Catálogos entre ellas |
|---|---|---|
| Base (Sistema) | 8 | 5 |
| RH | 21 | 6 |
| Calidad | 18 | 3 |
| HSE | 10 | 2 |
| Operaciones | 6 | 0 |
| App de campo | 10 | 0 |
| Vehículos | 7 | 3 |
| Almacén | 10 | 3 |
| **Total** | **90** | **22** |

**Columnas en tablas existentes:** 29 nuevas, 2 pasan a FK y 8 se reemplazan.

**Cambio de conteo frente al borrador anterior (65 + 3 pendientes):**

- Salen 7 por las respuestas, más las 2 pendientes `client_hour_rules` y `weekly_timesheets`.
- Pasan a la app 11.
- `candidates` se cambia por `staffing_request_hires` (candidatos en SIGLAD).
- Sale `payroll_periods` (incidencias de nómina en ODOO, fuera de alcance).
- Entran 44:
  - App de campo: las 10 tablas del PDF, tal cual (§6.8 y §8).
  - Calendario del proyecto: días no laborables (1).
  - Reporte mensual de indicadores: reporte y firmas (2).
  - Tablero semanal de Operaciones: nota semanal por equipo (1).
  - Calendario SST: revisiones de equipo, catálogo y eventos del calendario, hospitales (4).
  - Excel de Almacén: grupos de materiales (1).
  - Parámetros de negocio: `business_parameters` (libro de KPI y reglas).
  - Vehículos: 7.
  - Roles y permisos: `role_keys`, `user_roles`, `app_modules`, `module_actions` y `role_permissions`, en lugar de
    `role_module_access`.
  - Planificación: 2.
  - Almacén: entradas (2), piezas de EPP por movimiento (1) y ajustes de inventario (3).
  - `odoo_requisitions`, `weekly_report_signoffs`, `client_platforms` y `kpi_definitions`.

## 10. Pendientes que no frenan los borradores

| Pendiente | Fuente |
|---|---|
| Formato del control de revisión de informes que lleva hoy Calidad, y migración del listado maestro | Cal P5, P7 |
| RLS «aún no se aplica como es debido» | Ops P20: revisar antes de abrir módulos con datos sensibles |
| App: ¿lee `blades` (de la app de drones, apunta a sus propias torres) o `wind_turbine_blades` (palas de las torres del proyecto, a las que apuntan los daños)? Hoy solo 40 de 3,445 torres tienen sus 3 palas en `wind_turbine_blades` | PDF de la app |
| App: ¿qué columnas llevan `role_assignments` (rol del día) y `process_form_fields` (campos de cada proceso)? Ya existen `repair_parameters` y `repair_process_parameters` con los campos de cada proceso: ¿son lo mismo? | Documento de la app |
| App: ¿a qué se liga una foto HELPER_ASSIST (daño, hito u otro)? | Documento de la app |
| App: `daily_report_time_totals` es «por técnico» pero su llave es el reporte; ¿un renglón por reporte o por técnico? Si cada total es la suma de los renglones de horas, se calcula y no se guarda | Documento de la app |
| App: `report_signatures` tiene llave reporte pero dos firmantes posibles (técnico líder, encargado del parque); ¿firma uno o los dos? | Documento de la app |
| App: ¿qué es `materials.blade_category`? Hoy `materials.category` ya distingue consumible, sustancia, herramienta y tela | Documento de la app |
| App: ¿son 10 u 11 tipos de foto? El documento dice 10 y en Docker hay 11 (el 11 es «Bote: lote y caducidad») | Documento de la app |
| Si Calidad rechaza un proceso de un daño ya finalizado, ¿quién reabre el daño? | Documento de la app |
| Front: pantalla para que TI ligue la cuenta del cliente con su contacto (en Docker, 5 de 9 cuentas de cliente no se ligaron por correo) | cal_01 (D8) |

## 11. Observaciones sobre tablas existentes (ya contempladas en Normalización.xlsx)

En Docker siguen columnas que el plan de normalización ya quita:

- `companies.roles` (arreglo, duplica `company_roles`).
- `companies.address` (duplica `address_*`).
- `wind_farms.manufacturer` y `wind_farms.wtg_model` (texto, duplican sus FK) y `wind_farms.client_id` junto a `company_id`.

El diagrama ya las muestra normalizadas.

Además, `update_user_role` deja que cualquier `management` cambie el rol de otras cuentas. Con `role_permissions` conviene
restringirlo por acción.

## 12. Orden sugerido de borradores SQL

1. **Base:** `stored_files`, `role_keys` y permisos. **Aplicado** en `avances-norm-db` (base_01, 15-dic). **base_02 aplicado**
   (15-dic): la liga cuenta ↔ persona está en `collaborators.user_id` y existen los buckets privados `field-photos` y `signatures`.
2. **App de campo:** lo que la app necesita para conectarse (columnas en proyectos, servicios, parques, daños y
   materiales; días no laborables; las 10 tablas del PDF, §6.8). Va antes porque el equipo de la app ya lo espera.
3. **RH** en el orden de RH (P11): RU1 expediente → RU6 → RU2 → RU5 → RU3 → RU4.
4. **Calidad** en 4 borradores: cal_01 informes y su organización (**aplicado** 16-dic) → cal_02 SGI y documentos HSE
   (**aplicado** 16-dic) → cal_03 indicadores (**aplicado** 16-dic) →
   cal_04 NC (**aplicado** 16-dic; los indicadores van antes que NC por la FK `kpi_code`). **Bloque Calidad completo.**
5. **HSE** (P13): RU1 accesos → RU4 NC (reusa Calidad) → RU5. En 3 borradores: hse_01 accesos (**aplicado** 16-dic) →
   hse_02 Calendario SST, zonas, estados y hospitales (**aplicado** 16-dic; los 79 parques con su estado, hospitales por
   capturar) → hse_03 equipo e incidentes (**aplicado** 16-dic). **Bloque HSE completo.** Las NC y los documentos de HSE ya
   quedaron en cal_02 y cal_04.
6. **Almacén**, en 2 borradores: alm_01 catálogo, requisiciones de ODOO, entradas y ajustes (**aplicado** 16-dic) → alm_02
   movimientos a equipos, EPP por pieza, saldos, pendientes y semanal (**aplicado** 16-dic). **Bloque Almacén completo.**
   El consumo sale de `repair_material_consumptions`
   (sin anuladas): las tablas de consumo del PDF aún no las define la app. Los 73 materiales siguen sin unidad.
7. **Vehículos**, en un borrador: veh_01 (**aplicado** 16-dic). **Bloque Vehículos completo.**
8. **Operaciones**, en 2 borradores: ops_01 semanal firmado por el cliente, nota semanal, movilización, OV, aviso de
   activación y listas para activar y cerrar (**aplicado** 16-dic) → ops_02 planificación (borrador, versiones,
   restaurar y retención; **aplicado** 16-dic). **Bloque Operaciones completo.**

**Estado al 16-dic:** las 90 tablas nuevas y las 29 columnas nuevas del diagrama V6 están en `avances-norm-db`, con las
pruebas 18 a 40 en verde. **Después (16-dic):** ya se quitaron las 8 columnas que se reemplazan (veh_02, hse_04, rol_01), se
aplicaron los permisos validados por Operaciones y Enrique (per_01, con `training_plans.approval_comment`) y se borraron los
144 colaboradores inactivos, los 24 puestos que ya no existen y VISUS (per_02); pruebas 18 a 45 en verde. Pendiente:
el paso 2 de roles (el portal lee `role_permissions` en lugar de `catalog.js`), el paso 4 de roles (cada rol solo con sus permisos, sin el perfil administrativo de la transición); las tablas de la app
que aún no define su equipo (checklists, evidencias diarias, combustible y consumo); las funciones que calculan los KPI y
el envío de correos con trabajo programado.

Cada bloque sigue el mismo camino:

1. Borrador en `supabase/proposals/`.
2. Ensayo con RLS real en `avances-norm-db`.
3. Aprobación.
4. Prueba en `docker/local-db/tests/`.

Las tablas de la app que faltan (evidencias, checklists, combustible) se integran cuando el equipo de la app las defina.
