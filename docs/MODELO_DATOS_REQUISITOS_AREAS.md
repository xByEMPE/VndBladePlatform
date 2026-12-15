# Modelo de datos para los requisitos de RH, Calidad, HSE y Operaciones

> **Reemplazado (2026-12-15)** por [`MODELO_DATOS_PORTAL.md`](MODELO_DATOS_PORTAL.md), hecho con los requisitos, respuestas y
> comentarios finales. Se conserva como historial.

Fecha: 2026-12-14 · Base de referencia: `avances-norm-db` (Docker, ya con rh_05 y rh_06) · Estado: **propuesta, nada aplicado**.

Fuentes: CRONOGRAMA RH, CRONOGRAMA CALIDAD, CRONOGRAMA HSE y CRONOGRAMA_OPERACIONES (hojas «Matriz de Requisitos» y
«Preguntas abiertas»). Operaciones aún agregará requisitos.

## 1. Respuesta corta

- **Sí se necesitan tablas nuevas.** Horas, requisiciones, vacaciones, capacitaciones, no conformidades, control
  documental, checklists e informes con versiones no existen hoy en VND (lo confirman las propias matrices).
- **Se reutilizan más de 20 tablas existentes** (colaboradores, puestos, proyectos, clientes, parques, reparaciones,
  vehículos, materiales, notificaciones, auditoría…).
- **Tablas nuevas: 65** (+3 que dependen de decisiones pendientes de Operaciones), incluidas las 5 del rol Almacén
  ([`ROL_ALMACEN.md`](ROL_ALMACEN.md)).
- **Seis estructuras se comparten entre áreas** para no capturar el mismo dato dos veces:
  1. `daily_reports` (reporte diario): horas de Operaciones, asistencia de técnicos para RH y evidencias diarias de HSE.
  2. `nonconformities` + `corrective_actions`: no conformidades de Calidad y de HSE.
  3. `controlled_documents` + versiones: control documental del SGI (Calidad) y de HSE.
  4. `equipment` + asignaciones: equipo de TI que entrega RH y equipo de emergencia que inspecciona HSE.
  5. `service_reports` + versiones: el entregable que arma Operaciones es el informe que revisa y libera Calidad.
  6. `stored_files`: un solo registro de archivos (con huella SHA-256 para no duplicar) para todos los módulos.

## 2. Reglas de normalización aplicadas a todo lo nuevo

| Regla | Cómo se aplica |
|---|---|
| 1FN: valores atómicos | Nada de listas ni JSON con datos consultables; cada lista es una tabla hija (ítems, causas, evidencias). |
| 2FN/3FN: cada dato depende solo de su llave | Un hecho vive en una sola tabla; lo que depende de otra entidad se toma por FK (cliente, parque y mes del informe salen del proyecto). |
| No se guardan datos calculables | «Vigente», «vencido», «faltante», «saldo de vacaciones», «horas trabajadas», «total de la requisición», «avance», «versión vigente» y «fecha original de una acción» se calculan (vista o función), no se guardan. |
| Catálogos en vez de texto libre | Tipos de documento, cursos, tipos de permiso, motivos de tiempo muerto, orígenes de NC, plantillas de checklist… |
| Datos sensibles separados por sensibilidad | Identificación (CURP/RFC/NSS), salud y lesiones en tablas propias con RLS solo para RH/HSE y Dirección (RD2 de RH). `collaborators` se queda con lo laboral (rh_05). |
| Historial | Las tablas con flujo guardan su estado actual; el historial (quién, cuándo, valor anterior y nuevo) lo da `audit_logs`, que ya tiene trigger en 72 tablas. Cuando la decisión es un dato de negocio (quién liberó, quién aprobó cada paso), va en columnas o en una tabla de aprobaciones propia. |
| Integridad real | FK reales (nada de «tabla + id» genérico sin FK). Llaves únicas para folios, códigos y archivos; restricciones de exclusión para fechas traslapadas. |

**Excepciones controladas (documentadas):** `kpi_monthly_snapshots` guarda el valor de un indicador al cerrar el mes,
porque los requisitos piden que un mes cerrado no cambie (QA5.1c Calidad, QA5.2b HSE). Es una foto histórica, no una
copia del dato vivo.

## 3. Tablas existentes que se reutilizan

| Tabla existente | Para qué requisitos |
|---|---|
| `collaborators` (13 col.) | Base del expediente (RH RU1); `manager_id` = jefe directo que autoriza vacaciones (RH RU4); `hire_date` = antigüedad para el saldo (RH RF4.2). |
| `job_positions`, `job_position_roles`, `departments` | Requisición de personal (RH RU6), roles por puesto, área. |
| `technician_roles`, `collaborator_technician_roles` | Validación de técnicos (RH RF2.3, HSE RF1.3). |
| `staff_members` | Cuentas y rol fino (`role_key`). **Se le agrega `collaborator_id`** (ver §4.0). |
| `companies`, `company_contacts` | Clientes; requisitos de acceso por cliente (HSE RU1); contacto del cliente que valida (HSE RF4.3). |
| `projects_backoffice` (servicio) | Servicio al que se asignan técnicos, reportes, evidencias, requisiciones, informes y NC. |
| `project_technicians` | Asignación de técnicos; **se le agrega el estatus de liberación de acceso** (HSE RF1.4). |
| `project_teams`, `project_turbines`, `project_wind_farms`, `services` | Planificación (Operaciones RU4) y agrupación de informes por parque y tipo de servicio (Calidad RF2.1). |
| `wind_farms`, `wind_turbines`, `wind_turbine_blades` | Estructura física para filtrar informes (Calidad RF2.2). |
| `repair_damages`, `repair_damage_sections`, `repair_photos`, `repair_process_runs` y demás `repair_*` | **Contenido** del informe de reparación (Calidad RU1/RU2): el informe no copia estos datos, los referencia. |
| `vehicles` | Checklist de vehículo (HSE RU3). |
| `materials` | Ítems de requisición que sean materiales (Operaciones RU2), opcional. Almacén (RF2.5): **se le agrega `unit_code`** y las categorías EPP y EPC (ver [`ROL_ALMACEN.md`](ROL_ALMACEN.md)). |
| `notifications` | Avisos de vencimiento, recordatorios, aviso a HSE de servicio activado. |
| `audit_logs` | Trazabilidad (QA1.1d Calidad, QA1.4f y QA2.3e Operaciones, QA1.2d RH mediante RPC de consulta). |
| `legacy_archive.collaborators_pre_rh05` | Origen para cargar CURP/RFC/NSS/sangre en las tablas nuevas del expediente (no vuelven a `collaborators`). |

## 4. Tablas nuevas

Notación: **PK** llave primaria · **FK** foránea · **UQ** única · *calculado* = no se guarda.

### 4.0 Base compartida

| Tabla | Columnas clave | Notas |
|---|---|---|
| `stored_files` | **PK** id · bucket · path (**UQ** con bucket) · original_name · mime_type · size_bytes · sha256 (**UQ** con bucket) · uploaded_by → staff_members · uploaded_at | Un solo registro de archivos. La huella evita subir dos veces la misma constancia (QA2.1b RH). |
| `holidays` | **PK** holiday_date · name · region | Festivos (Operaciones RF1.3, nómina RH). |
| *(columna)* `staff_members.collaborator_id` | **UQ FK** → collaborators | Hoy cuenta y colaborador se cruzan por correo (8 de 11). Sin este vínculo no hay autoservicio (vacaciones, evidencias, checklists). |

Pendiente técnico relacionado: `staff_members.allowed_modules` (JSON) viola 1FN; pasar a `user_modules`.

### 4.1 Recursos Humanos

**RU1 Expediente digital** (sin volver a poner todo en una tabla):

| Tabla | Columnas clave | Notas |
|---|---|---|
| `collaborator_identity` | **PK FK** collaborator_id · curp **UQ** · rfc **UQ** · nss **UQ** | Solo RH y Dirección. Fecha de nacimiento y sexo *se calculan* de la CURP (hoy 8 fechas y 12 sexos no coincidían). |
| `collaborator_health` | **PK FK** collaborator_id · blood_type (CHECK) | Dato de salud: exige consentimiento (RD2). |
| `document_types` | **PK** code · name · is_mandatory_for_hire · requires_expiry · is_health | Acta, CURP, RFC, INE, comprobante de domicilio, contrato, estudios médicos, certificado médico. |
| `collaborator_documents` | **PK** id · collaborator_id · document_type_code · file_id → stored_files · issued_on · expires_on | «Faltante» y «vencido» *se calculan*. Renovar = fila nueva; la vigente es la más reciente. |
| `collaborator_consents` | **PK** (collaborator_id, consent_type) · granted_on · file_id | Aviso de privacidad y datos de salud; sin consentimiento no se sube un documento de salud (QA1.2c). |

El domicilio se guarda como **documento** (comprobante), no como columnas: así no aparece la dependencia código
postal → ciudad/estado. Si después se necesita estructurado, se hace con catálogo SEPOMEX.

**RF1.3 Equipo y uniforme** (compartido con HSE):

| Tabla | Columnas clave | Notas |
|---|---|---|
| `equipment_types` | **PK** code · name · area (ti / hse) · tracks_expiry | Laptop, teléfono, disco duro, extintor, botiquín, detector de humo. |
| `facilities` | **PK** id · name · address | Oficinas e instalaciones (HSE RF3.5). |
| `equipment` | **PK** id · equipment_type_code · serial_number **UQ** · brand · model · expires_on · vehicle_id / facility_id (a lo más uno) | Caducidad/recarga del equipo de emergencia (HSE RF3.3). |
| `equipment_assignments` | **PK** id · equipment_id · collaborator_id · assigned_on · returned_on · return_condition | **UQ** equipment_id donde returned_on es nulo: un equipo no está con dos personas (QA1.3b). Pendientes de devolver en la baja = *calculado*. |
| `uniform_items` / `uniform_deliveries` | item: **PK** code · name · entrega: collaborator_id · item_code · size · quantity · delivered_on | El uniforme no tiene número de serie: se registra la entrega. |

**RU2 Capacitaciones y DC-3:**

| Tabla | Columnas clave | Notas |
|---|---|---|
| `courses` | **PK** code · name · is_height_work · default_validity_months | Cursos DC-3; trabajo en altura (NOM-009). |
| `collaborator_trainings` | **PK** id · collaborator_id · course_code · completed_on · expires_on · dc3_folio · file_id | **UQ** (collaborator_id, course_code, completed_on). La constancia es el archivo de este registro: no se repite en documentos. Vigencia y aviso *calculados* → `notifications`, **30 días antes** (Enrique, RF2.2). Al asignar un técnico vencido el sistema **advierte** (RF2.3). |
| `training_plans` / `training_plan_items` | plan: **PK** plan_year · approved_by · approved_at · ítem: plan_year · course_code · collaborator_id · planned_month | Programa anual desde la DNC; el cumplimiento *se calcula* contra `collaborator_trainings`. |

**RU3 Plataformas de clientes:** solo exportar a Excel (respuesta de RH) → **sin tabla**. Opcional: catálogo
`client_platforms` y FK en `companies` si cada cliente usa una plataforma.

**RU4 Vacaciones y permisos:**

| Tabla | Columnas clave | Notas |
|---|---|---|
| `leave_types` | **PK** code · name · counts_against_vacation | Vacaciones, permiso con/sin goce… |
| `vacation_entitlements` | **PK** (from_year, to_year) · days | Tabla de la LFT art. 76 como datos, no como código. |
| `leave_requests` | **PK** id · collaborator_id · leave_type_code · start_date · end_date · reason · status · is_urgent | Exclusión de fechas traslapadas (QA4.1c). Días y saldo *calculados* (antigüedad + festivos). |
| `leave_request_approvals` | **PK** (request_id, approver_id) · approver_role (jefe directo, RH, planner, supervisor) · decision · decided_at · comment | Enrique (RF4.1): si no está el jefe, autorizan **RH en conjunto con planners**; urgentes, **supervisor y RH en conjunto**. Varias decisiones por solicitud → tabla propia. |

**RU5 Asistencia y nómina:** técnicos = reporte diario firmado (`daily_reports` de Operaciones); oficina = BioCheck,
que ya cumple. Nueva: `payroll_periods` (**PK** period_start · period_end · closed_at · closed_by) para cerrar la
quincena (QA5.2c). Las incidencias *se calculan*.

**RU6 Requisición de personal:**

| Tabla | Columnas clave | Notas |
|---|---|---|
| `staffing_requests` | **PK** id · requested_by → collaborators · job_position_id · department_code · headcount · justification · status · decided_by · decided_at · decision_comment | Puesto y área obligatorios (QA6.1b). |
| `candidates` | **PK** id · staffing_request_id · first_name · last_name · email · phone · stage (CHECK) · collaborator_id (al contratarse) | Datos personales: solo RH. Historial de etapas en `audit_logs`. |

Lista de pendientes del alta (RF6.3): *calculada* (documentos obligatorios + equipo asignado).

### 4.2 Calidad

**RU1/RU2 Informe de reparación** (el mismo entregable de Operaciones RF5.3):

| Tabla | Columnas clave | Notas |
|---|---|---|
| `service_reports` | **PK** id · project_id → projects_backoffice · report_type · folio **UQ** | Cliente, parque, tipo de servicio y mes (por fecha de servicio) *salen del proyecto*. |
| `service_report_versions` | **PK** (report_id, version_no) · status (enviado a revisión, revisión coordinador, enviado a Calidad, revisión Calidad, aceptado, rechazado) · file_id · created_by · released_by · released_at | Liberado = inmutable; corregir crea versión nueva (QA1.3c). |
| `service_report_observations` | **PK** id · report_id · version_no · comment · raised_by · raised_at · resolved_at | Enrique (RF1.2): observaciones **a nivel de informe** (sin daño ni aspa). La corrección crea versión nueva; se muestra la corregida y la anterior queda archivada. No se valida con observaciones abiertas (QA1.2b). |

El contenido (daños, secciones, fotos inicial y final, procesos) se toma de las tablas `repair_*`. El control de
revisión (RF1.4) es una vista.

**RU3 Control documental** (y HSE RU5):

| Tabla | Columnas clave | Notas |
|---|---|---|
| `sgi_processes` | **PK** code · name · area · code_prefix · approver_job_position_id | Regla de codificación y aprobador por proceso (pendiente de que Calidad la comparta). |
| `controlled_documents` | **PK** id · area (calidad / hse) · process_code · code **UQ** · title · kind | HSE pidió módulos separados: misma estructura, pantallas y permisos separados por `area`. |
| `controlled_document_versions` | **PK** (document_id, revision_no) · file_id · status · submitted_at · approved_by · approved_at · rejection_comment | «Vigente» y «obsoleta» *se calculan*: nunca hay dos vigentes (QA3.2b). Listado maestro = vista. |

**RU4 No conformidades** (compartido con HSE RU4):

| Tabla | Columnas clave | Notas |
|---|---|---|
| `nonconformity_origins` | **PK** code · name · area | Cliente, interna, auditoría, inspección HSE… |
| `nonconformities` | **PK** id · area · folio (**UQ** con area) · origin_code · project_id · company_id (solo si no hay proyecto) · description · detected_on · containment · root_cause_method · verified_by · verified_on · client_validated_by → company_contacts · closed_at | CHECK: no se cierra sin verificación (QA4.2b). |
| `nonconformity_causes` | **PK** (nonconformity_id, seq) · category (6M, opcional) · cause_text | Sirve para 5 porqués (orden) e Ishikawa (categoría). |
| `corrective_actions` | **PK** id · nonconformity_id · description · responsible → collaborators · due_on · completed_on | |
| `corrective_action_files` | **PK** (action_id, file_id) | Evidencias. |
| `corrective_action_reschedules` | **PK** id · action_id · previous_due_on · new_due_on · justification · authorized_by | La fecha original *se calcula* (QA4.3c). |
| `customer_complaints` | **PK** id · company_id · project_id · received_on · description · nonconformity_id (opcional) | No toda queja abre NC (respuesta de Calidad). |

**RU5 Indicadores:** *calculados* + `kpi_monthly_snapshots` (excepción controlada, §2).
Enrique (RF5.1): habrá una sección nueva en el portal para que el cliente califique, y un retrabajo cuenta como
puntuación negativa → `service_ratings` (**PK** id · project_id · rated_by → company_contacts · score · rated_on ·
comment). Falta definir dónde se registra un retrabajo (propuesta: NC con origen «retrabajo»).

Otros comentarios de Enrique en Calidad: libera **Calidad** (RF1.3); el mes se toma de la **fecha del servicio**
(RF2.1); el listado maestro se exporta también a **Word** (RF3.3); una queja abre NC solo si no se cumplió lo pactado o
hay faltas graves de seguridad o de proceso (RF4.1); causa raíz con **formato guiado** (RF4.2, confirma
`nonconformity_causes`); la NC se notifica **el mismo día** y **Calidad autoriza reprogramar** (RF4.3).

### 4.3 HSE

| Requisito | Tabla | Columnas clave / notas |
|---|---|---|
| RF1.2 Requisitos por cliente | `client_access_requirements` | **PK** id · company_id · service_id (opcional) · course_code **o** document_type_code (exactamente uno). Apto/no apto *calculado* con expediente y DC-3 de RH. |
| RF1.4 Estatus de acceso | *(columnas en `project_technicians`)* | access_status (pendiente de documentos, enviado al cliente, liberado, rechazado) · access_status_note. Misma llave (servicio, técnico): no hace falta tabla nueva. |
| RF1.1 Aviso de servicio activado | *(reusa `notifications`)* | Trigger al activar el servicio o cambiar el personal. |
| RF1.5 Reemplazos | `personnel_replacements` | **PK** id · project_id · replaced_collaborator_id · replacement_collaborator_id · requested_by · status · authorized_by (Gerencia) · authorized_at |
| RU2 Evidencias diarias | `safety_evidence_types` + `daily_report_evidences` | Tipos: signos vitales, permiso de trabajo. Evidencia: **PK** (daily_report_id, evidence_type_code, file_id) · captured_at. Pendientes a las 5 pm *calculados*. |
| RU3 Checklists | `checklist_templates`, `checklist_template_items`, `checklist_submissions`, `checklist_answers` | Plantilla (EPP, botiquín, extintor, vehículo, instalaciones) → ítems → envío (técnico, mes, vehículo/equipo/instalación, firma, client_uuid **UQ**) → respuestas (cumple/no cumple/no aplica, foto). No conforme *calculado* (respuesta o caducidad vencida). |
| RF3.4 Llamadas de atención (se comparten con RH) | `disciplinary_notices` | **PK** id · collaborator_id · issued_on · issued_by · area · reason · checklist_submission_id (opcional) |
| RF4.4 Incidentes y accidentes | `safety_incidents`, `safety_incident_people`, `safety_incident_injuries` | Incidente (folio, tipo, fecha, servicio/instalación, NC ligada) → personas involucradas → lesiones (**solo HSE y Dirección**). |
| RU4 Observaciones/NC | *(reusa `nonconformities`, area = hse)* | El cliente no valida en el portal: HSE registra la validación (`client_validated_by`). |
| RU5 Documentos HSE | *(reusa `controlled_documents`, area = hse)* | Aprobadora: jefa de QHSE. |

### 4.4 Operaciones

| Requisito | Tabla | Columnas clave / notas |
|---|---|---|
| RU1 Reporte diario (compartido) | `daily_reports` | **PK** id · project_id · collaborator_id · report_date · started_at · ended_at · signed_by_name · signature_file_id · client_uuid **UQ** · device_recorded_at · synced_at · **UQ** (project_id, collaborator_id, report_date). Horas *calculadas*. |
| RF1.4 Tiempos muertos | `downtime_reasons` + `daily_report_downtimes` | Motivo (con «Otro» que exige comentario) · started_at · ended_at; exclusión para traslapes (QA1.4c). Enrique: incluir **stand by por cliente** seguido de **stand by por clima** → dos motivos del catálogo, en tramos consecutivos. |
| RF1.3 Festivos | *(usa `holidays`)* | |
| RF1.2 Reglas por cliente | `client_hour_rules` (**pendiente**) | Con vigencia (`valid_from`) para no alterar lo ya conciliado (QA1.2e). Falta que Operaciones defina las reglas. |
| RF1.1 Conciliación | *vista* (+ `weekly_timesheets` **solo si** el semanal es captura independiente) | Si el semanal es suma del diario, no hay nada que conciliar ni tabla que crear. |
| RF2.5 y RF2.6 Almacén (rol nuevo) | `measurement_units`, `team_material_movements` + `_items`, `team_material_consumptions` + `_items` | Comentario de Enrique en v2: Almacén asigna material por equipo, la app registra el consumo diario, el portal descuenta el semanal y se exporta a ODOO; sobrante al pasar a otro proyecto. Herramientas, EPP y EPC por el mismo camino. Saldos *calculados*. Detalle, rol y vista: [`ROL_ALMACEN.md`](ROL_ALMACEN.md). |
| RU2 Requisiciones | `purchase_requisitions`, `purchase_requisition_items`, `purchase_requisition_approvals` | Folio **UQ** asignado por la base al guardar (Enrique, RF2.1: si dos personas ven el mismo folio, el sistema no permite repetirlo y avisa que pasa al consecutivo); alcance pendiente; arranca después del último de Clever. Ítems: line_no · material_id (opcional) · description · quantity · unit · unit_price · tax_rate; total *calculado*. Aprobaciones por paso (Finanzas al final). |
| RF2.4 Archivos del proyecto | `project_documents` + `project_document_versions` | Mismo nombre = versión nueva (QA2.4c); visibilidad por área. |
| RU3 Captura sin conexión | *(columnas)* | client_uuid **UQ** + hora del dispositivo y del servidor en cada tabla capturada en campo. |
| RU4 Planificación | *(reusa proyectos y asignaciones)* | Historial de versiones: pendiente (fotos `planning_snapshots` o reconstrucción desde `audit_logs`). |
| RF4.3 Permisos por rol | `role_module_access` (role_key, module_code) | Reemplaza reglas fijas; agrega roles `direccion` y `hse_aux` al catálogo de `role_key`. |
| RU5 Avance y entregables | *calculado* + `service_reports` (de Calidad) | Enrique (RF5.2): el avance se mide **contra la planeación y el avance por máquina** (reparaciones a la fecha), **no por horas planeadas** → sale de `project_turbines` y las tablas `repair_*`; no hace falta tabla de horas planeadas. Falta definir si se muestran horas conciliadas u horas totales (RF5.1). |

## 5. Conteo

| Área | Tablas nuevas | Reutiliza / comparte |
|---|---|---|
| Base | 2 + 1 columna | — |
| RH | 22 | collaborators, puestos, `daily_reports`, `equipment` (con HSE) |
| Calidad | 15 | proyectos, `repair_*`, `stored_files` |
| HSE | 12 | `nonconformities` y `controlled_documents` (Calidad), `equipment` (RH), `daily_reports` (Ops), `project_technicians` |
| Operaciones | 14 (+3 pendientes) | `service_reports` (Calidad), proyectos, equipos de proyecto, materiales |
| **Total** | **65 (+3)** | |

Operaciones incluye las 5 de Almacén (rol nuevo, comentario RF2.5 de Enrique en v2).

Sin las estructuras compartidas serían unas 15 a 20 tablas más, con los mismos datos capturados en dos o tres lugares.

## 6. Decisiones pendientes que cambian el modelo

Revisado contra los comentarios de celda de Jesús Enrique García Hernández (RH 5, Calidad 8, Operaciones 5; HSE no
tiene) y las respuestas de la hoja «Preguntas abiertas».

| # | Decisión | Estado |
|---|---|---|
| 1 | Operaciones: ¿el semanal es suma del diario o captura independiente? | **Pendiente.** Nadie lo responde. Si es suma, no hay tabla de conciliación. |
| 2 | Operaciones: reglas de horas por cliente, tolerancia y cierre de conciliación | **Parcial.** Enrique pide stand by por cliente y por clima (motivos de tiempo muerto). Reglas, tolerancia y cierre siguen sin definir. |
| 3 | Operaciones: folio de requisición | **Parcial.** Enrique: único y consecutivo, sin repetir aunque dos personas creen a la vez. Falta el alcance (año, sociedad, proyecto) y los pasos de aprobación. |
| 4 | Calidad: ¿informe por servicio o por turbina? Codificación del SGI y aprobadores | **Pendiente.** Enrique definió observaciones, versiones, quién libera y fecha de agrupación, pero no esto. Codificación «pendiente» en la hoja. |
| 5 | Calidad/HSE: causa raíz guiada o texto libre | **Resuelto:** formato guiado (Enrique, RF4.2) → tabla `nonconformity_causes`. |
| 6 | HSE: requisitos de acceso por cliente o por cliente y servicio | **Pendiente.** El archivo de HSE no tiene comentarios; Joveline solo dice que «varía del servicio». |
| 7 | RH: ¿se importa BioCheck o se captura la asistencia de oficina? | **Parcial.** Enrique: los técnicos no checan; vale el reporte diario firmado en la app. Oficina: BioCheck o bitácora con RH. No dice si se importa. |
| 8 | Todos: vínculo cuenta ↔ colaborador | **Pendiente de confirmar** (técnico, no de negocio). |
| 9 | RH: Enrique escribió que la solicitud de vacaciones en línea «no sustituye el formato enviado por correo» | **Nueva duda:** ¿conviven ambos o se quiso decir otra cosa? No cambia las tablas, sí el alcance. |
| 10 | Calidad: ¿dónde se registra un retrabajo para restarlo en la calificación? | **Nueva duda** a partir del comentario de RF5.1. |

### 6.1 Comentarios nuevos de Operaciones v2 (14/12) por revisar cuando Enrique termine

Ya se atendió RF2.5/RF2.6 (Almacén). Los demás se revisarán juntos; algunos quitan tablas:

| RF | Comentario de Enrique | Efecto probable en el modelo |
|---|---|---|
| RF2.1, RF2.3, RF2.4 | Requisiciones fuera de VND: se llevan en ODOO. El portal solo guarda la captura de pantalla y el número de requisición. | Se quitarían las 3 tablas de requisiciones; quedaría una referencia (número + archivo). |
| RF4.5 | La solicitud operativa se hace en ODOO, fuera de VND. | Nada que crear. |
| RF1.2 | Las reglas se aplican al capturar; un cambio no toca el histórico; la carga en plataformas de clientes queda fuera. | `client_hour_rules` con vigencia sigue valiendo. |
| RF1.3, RF1.5 | Jornada de 9.36 h; extras por día que se suman en la semana; un festivo que cruza medianoche solo cuenta extras ese día. | Reglas de cálculo, sin tablas nuevas. |
| RF1.4 | Tiempo muerto como entidad propia capturada en tiempo real y ligada después al diario; nuevo RF de ajuste de horas con motivo y justificación, sin sobrescribir el dato de la app. | Tiempo muerto deja de ser hijo del diario; falta una tabla de ajustes de horas. |
| RF1.6 | El técnico líder carga las horas para todo el equipo; los planners corrigen en el portal. | Las horas se ligan al equipo del proyecto. |
| RF1.7 | El semanal no sustituye el Drive: se descarga y se sube. Corte el domingo, control por número de semana. | Vista; sin tabla. |
| RF1.8 | El diario lo firma en campo el encargado del parque o el cliente (canvas); el semanal lo firma el cliente en el portal con su acceso. | Firma del diario como archivo; firma del semanal con usuario del cliente. |
| RF4.1, RF4.2 | Borrador que sobrescribe al confirmar; sin edición simultánea; registro único; restauran planners y coordinador de palas; retención de 3 meses. | Define el historial de planificación pendiente. |
| RF4.3 | Permisos por módulo y acción, según la matriz de encuestas. | Confirma `role_module_access`. |

## 7. Orden sugerido de borradores SQL

Base (`stored_files`, `staff_members.collaborator_id`) → RH RU1 expediente → RH RU6 → RH RU2 → Operaciones RU1
(`daily_reports`, que destraba RH RU5 y HSE RU2) → Calidad RU1–RU3 → NC compartidas (Calidad RU4 + HSE RU4) →
HSE RU1 → HSE RU3 → requisiciones de Operaciones → indicadores. Cada bloque: borrador en `supabase/proposals/`,
ensayo con RLS real en `avances-norm-db`, aprobación y prueba en `docker/local-db/tests/`.
