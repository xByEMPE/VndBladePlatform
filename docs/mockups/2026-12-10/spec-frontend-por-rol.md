# Front-end por rol — especificación UX/UI

**Fecha:** 2026-12-09 · **Estado:** propuesta para revisión · **Plan maestro:** `docs/superpowers/plans/2026-12-09-roadmap-adecuacion-plataforma.md` (§3 matriz rol → módulos)

## Intención
Diseñar y construir **ya** la capa visual de cada sección según el rol, sin esperar a los cambios de base de datos (F1–F10). Las pantallas se alimentan de datos de ejemplo (fixtures) detrás de un repositorio por módulo; cuando cada fase de BD llega, se cambia la fuente a Supabase sin tocar la pantalla.

## Principios
1. **Un rol, un panel:** `/` muestra "Mi panel" del rol. Usuarios con varios roles ven pestañas, una por rol.
2. **Lo urgente arriba:** dentro del contenido definido para cada rol, lo pendiente de acción va primero (con acción directa) y después la información de seguimiento. No se agregan indicadores que el usuario no haya definido.
3. **Menú por departamento:** el menú se agrupa en hubs (Operaciones, Comercial, Documentación, Calidad, HSE, Recursos Humanos, Catálogos, TI). Solo aparecen hubs con al menos una sección permitida; con un solo hub el menú es plano.
4. **Permisos, no roles, en la UI:** cada sección declara un permiso `modulo:accion`; el rol solo determina el conjunto de permisos (espejo de la futura tabla `private.role_permissions`).
5. **Nada se pierde:** formularios largos con autosave local e indicador visible ("Guardado en este equipo · hace 3 s").
6. **Reusar el design system VINDGROUP** existente (tokens `surface/*`, `brand`, `info`, `status/*`, componentes `KpiGrid`, `BentoCard`, `StatusPill`, `RoleChip`, `EmptyState`, `Pagination`, `SearchField`, `RadialGauge`, `ProgressBar`, Radix `dialog/tabs/popover`).

## Accesibilidad (WCAG 2.1 AA, criterio de aceptación de cada pantalla)
- Contraste ≥ 4.5:1 texto normal sobre `surface-*`; estado nunca solo por color (icono o texto en `StatusPill`).
- Todo interactivo alcanzable por teclado con `FOCUS_RING`; diálogos con foco atrapado y `Esc`.
- Tablas con `<th scope>`; grids HSE con navegación por flechas y `aria-label` por celda ("RS, 5 feb, cumplido").
- Mensajes de autosave y errores en región `aria-live="polite"`.

## Estados obligatorios por pantalla
| Estado | Patrón |
|---|---|
| Cargando | Skeleton con la forma final (no spinner de página completa) |
| Vacío | `EmptyState` con explicación y acción primaria si el rol puede crear |
| Error | Banner `error-*` con reintentar; datos previos se conservan si existían |
| Sin permiso | Página 403 con el rol actual y "Reportar problema" |
| Sin conexión | Banner superior; formularios siguen guardando localmente |

## Plantillas de página (todas las secciones usan una)
| Plantilla | Estructura | Usada en |
|---|---|---|
| `DashboardTemplate` | Encabezado con `RoleChip` + línea de servicio · "Requiere tu atención" · `KpiGrid` · rejilla `BentoCard` | Paneles de todos los roles |
| `ListTemplate` | `PageHeader` con acción primaria · `FilterBar` · grupos colapsables (p. ej. Activos/Planeados/Concluidos) · tabla o tarjetas · `Pagination` | Proyectos, catálogos, colaboradores, vehículos, tickets |
| `DetailTemplate` | Encabezado con código, `StatusPill`, `LifecycleStepper` · pestañas Radix · panel lateral de metadatos | Proyecto, reporte, colaborador, ticket |
| `WizardTemplate` | Pasos numerados · `AutosaveIndicator` · resumen final · navegación Atrás/Siguiente | Nuevo proyecto, alta de colaborador, captura de reparación |
| `ReviewQueueTemplate` | Lista priorizada (izquierda) · vista previa (derecha) · `ApprovalBar` (Aprobar / Rechazar con motivo) | Aprobación comercial, revisión de reparaciones, reportes semanales, change requests |
| `GridTemplate` | Encabezado mes/semana · grid con filas fijas y columnas por día · leyenda | Cumplimiento HSE, inspección vehicular |
| `TreeBrowserTemplate` | Árbol navegable (migas) · contenido del nodo | Calidad Cliente→Año→Mes→WTG, Drive |

## Componentes nuevos
`FilterBar`, `ServiceLineBadge` (Palas / Mantenimiento), `LifecycleStepper` (Planeación → Aprobado → Carga documental → Movilización → En ejecución → Concluido; Pausado/Cancelado/Rechazado como estado lateral), `AutosaveIndicator`, `AttentionQueue` (items con prioridad, antigüedad y acción), `ApprovalBar` + `RejectReasonDialog`, `PhotoGallery` (lightbox, teclado), `FileDropzone`, `NotificationBell`, `ReportProblemButton` (modal de ticket, captura ruta), `RolePreviewSwitcher` (solo dev), `MonthGrid` (HSE), `HoursTable` (conceptos × días, totales × técnicos), `PermissionGuard`, `ForbiddenPage`.

## Secciones por rol

> **Regla:** el contenido de cada "Mi panel" es **exactamente el definido por el usuario** (documento de alcance y respuestas del 2026-12-09). Cualquier elemento adicional va en "Propuestas opcionales" al final de este documento y no se construye sin aprobación.

**Medida de avance de un proyecto** (usada por planners, supervisor y coordinador): `% avance = unidades concluidas / unidades asignadas al proyecto`. La unidad depende del proyecto: **por máquina** (WTG concluidas / WTG asignadas) o **por reparación** (reparaciones concluidas / reparaciones asignadas). Mapeo inicial propuesto: servicios de reparación de palas → por reparación; el resto → por máquina (confirmar en I3).

### Planner de palas / Planner de mantenimiento
- **Mi panel** (`DashboardTemplate`), solo proyectos de su línea:
  - Avance de los proyectos (medida de avance por proyecto).
  - Reportes diarios pendientes de cada proyecto, con su(s) equipo(s) asignado(s).
  - **Los lunes:** reportes semanales pendientes de revisión, para luego compartirlos con el equipo correspondiente.
- **Proyectos** (`ListTemplate`): grupos Activos → Planeados → Concluidos; tarjeta: código, nombre, cliente, parque, `ServiceLineBadge`, técnicos (avatares), horas día anterior y semana. Botón "Nuevo proyecto".
- **Nuevo proyecto** (`WizardTemplate`, 4 pasos): 1) Servicio y línea (servicio filtra líneas permitidas) 2) Ubicación (parque → ubicación, cliente, modelo y encargado se autocompletan) 3) Fechas y alcance (inicio, fin, # WTG) 4) Equipo (supervisor, planner, coordinador, técnicos). Resumen con código generado. Autosave.
- **Detalle de proyecto** (`DetailTemplate`): pestañas Información · Reportes diarios · Reporte semanal · Documentación · Planeación · Inspecciones (solo palas).
  - Diarios: lista por fecha → vista del reporte con `HoursTable`, fotos (`PhotoGallery`), comentarios que se imprimirán en el PDF, botón Descargar PDF.
  - Semanal: `HoursTable` semanal (concepto × día, total × técnicos), estado Pendiente/Revisado/Compartido, comentarios, PDF.
- **Planeación** (Gantt): selector de proyecto, barras por actividad/WTG, exportar PDF.
- **Portal de reportes diarios/semanales**: tabla con filtros proyecto, fecha, línea (Palas/Mtto); descarga individual y por lote.
- **Revisión inspección/reparación** (solo planner palas): `ReviewQueueTemplate`.
- **Catálogos**: Parques (+ importar Excel con vista previa y errores por fila), Fabricantes, Componentes, Clientes, Materiales (palas), Servicios.

### Supervisor
- **Mi panel** (`DashboardTemplate`): proyectos activos con el % de avance de cada uno (por máquina o por reparación, sobre el total asignado al proyecto). Similar al de los planners, **sin** reportes diarios ni semanales.
- Proyectos con escritura; Planeación en lectura; catálogos de parques/fabricantes/componentes/clientes/servicios.

### Coordinador de palas
- **Mi panel**:
  - **Prioridad:** reportes de reparación pendientes de su revisión y aprobación, indicando qué técnico concluyó y envió.
  - Estatus de avance de los proyectos activos.
  - KPI de avance y rendimiento de cada equipo en cada proyecto: si va a tiempo según lo planeado o con retraso, y el motivo del retraso.
  - Avance de los proyectos de reparación de palas y de inspecciones.
- **Revisión de reparaciones** (`ReviewQueueTemplate`): vista previa con procesos, fotos por proceso, materiales; Aprobar / Rechazar con motivo / Publicar al cliente.
- Inspecciones de palas (existente), Materiales, catálogos de operaciones.

### Gestor comercial
- **Mi panel / Aprobaciones** (`ReviewQueueTemplate`): proyectos en Planeación esperando aprobación; vista previa con cliente, parque, servicio, fechas, # WTG, equipo propuesto y Gantt si existe; Aprobar / Rechazar con motivo.

### Gestor documental
- **Mi panel**: proyectos pendientes de confirmar y cargar la evidencia de la carga documental con el cliente (para que el proyecto pase al siguiente estado); recordatorios de documentos que debe actualizar para evitar paralizaciones.
- **Proyecto → Documentación**: checklist por requisito (personal, vehículos, certificaciones) con evidencia (`FileDropzone`) y confirmación de entrega al cliente; al completar habilita "Pasar a movilización".
- **Vehículos**, **Colaboradores** (documentos por persona), **Drive** (`TreeBrowserTemplate` sobre carpetas compartidas).

### Calidad
- **Mi panel** (`TreeBrowserTemplate` + KPI): reportes de reparación Cliente → Año → Mes → WTG.
- **KPI**: 5 indicadores por cliente, parque y tipo de servicio; comparativa semana vs anterior con nota de causa; tablero mensual para Dirección (imprimible). "Cumplimiento SGI" muestra estado "Fuente por definir" hasta resolver P1.
- **Control de calidad por reparaciones**: tabla réplica del Excel (SEM, WTG, N° daño, pala, radio, cliente, parque, informe en Clever, inicio/término, número de informe, observaciones, equipo) con filtros del autofiltro original, chips de hallazgos y estado de sincronización con Sheets.
- **Documentos controlados**: lista con versión vigente, historial, descarga.
- **Encuestas**: resultados por proyecto.

### HSE
- **Mi panel**: lo que debe recabar y cargar de los proyectos activos del mes en curso (RS, PT, JSA, SV: ✓, I o NA, o Stand by), o crear el del mes siguiente.
- **Cumplimiento mensual** (`GridTemplate`): filas = proyecto/equipo; columnas = día × RS/PT/JSA/SV; celda cicla ✓ → I → NA (teclado: espacio); estado de día (Stand by con motivo, Pausado, Festivo) aplicable a la fila completa; columna final % y banda.
- Pestañas: Calendario SST · Vehículos e inspección vehicular (semana × F/E) · Extintores · Kits de salud y botiquines · Canastillas y accesorios · Control documental HSE (Drive).

### Recursos Humanos
- **Mi panel**: certificaciones/cursos por vencer; "Esta semana": quién tiene curso o examen médico (fecha, lugar, enlace).
- **Colaboradores** (`ListTemplate` + `DetailTemplate`): activos/bajas, datos personales (sección sensible separada visualmente), puesto (crear puesto en línea), documentos.
- **Capacitaciones y exámenes**: calendario + alta de evento (nombre, tipo, enlace, ubicación, fecha) y asistentes; indicador "notificado en app".
- Vehículos y Proyectos en solo lectura (sin botones de edición, badge "Solo lectura").

### Reparador / Auxiliar
- **Mi panel / Informes de reparación**: Proyecto → WTG asignadas (tarjetas con progreso) → Pala A/B/C → daños precargados (ubicación, tipo, severidad, estado). Detalle de daño (`WizardTemplate` por proceso): campos del proceso, fotos (mín. 10, contador visible), materiales; "Enviar a revisión" con confirmación. Estados del daño: Pendiente, En proceso, Enviado, Rechazado (con motivo visible), Aprobado.
- Diseño apto para tableta (objetivos táctiles ≥ 44 px).

### TI (líder y desarrollador)
- **Tickets** (`ListTemplate` + `DetailTemplate`): bandeja Abierto/En proceso/Resuelto/Cerrado, severidad, módulo, reportante, adjuntos, comentarios.
- **Aprobaciones** (solo líder, `ReviewQueueTemplate`): change requests con diff antes/después.
- **Auditoría** (existente `/dev/auditoria`).
- **Ver como rol** (`RolePreviewSwitcher`): banner fijo "Viendo como: Planner palas · Salir".

### Cliente
Sin cambios de alcance: Inspecciones de palas y reportes publicados (solo lectura y descarga).

### Global (todos excepto cliente)
`NotificationBell` en `Header` con lista y "marcar leído"; `ReportProblemButton` en el menú de usuario.

## Propuestas opcionales (no se construyen sin aprobación)
| Rol | Propuesta |
|---|---|
| Planners | Tarjetas: proyectos en ejecución, % de avance promedio, reportes atrasados, movilizaciones por vencer (≤ 15 días) |
| Coordinador de palas | Tarjetas: % de proyectos a tiempo, rechazos de la semana |
| Gestor comercial | Tarjetas: pendientes, aprobados del mes, tiempo promedio de respuesta |
| Gestor documental | Avisos de vencimiento a 30/15/7 días con color por urgencia |
| HSE | Tarjetas: % de cumplimiento del mes con banda 94/71/0, proyectos en banda roja, extintores y kits por vencer |

## Rutas
| Hub | Ruta | Permiso |
|---|---|---|
| — | `/` (Mi panel) | autenticado |
| Operaciones | `/operaciones/proyectos`, `/operaciones/proyectos/nuevo`, `/operaciones/proyectos/:id/:tab?` | `projects:read` / `projects:write` |
| Operaciones | `/operaciones/planeacion` | `planning:read` |
| Operaciones | `/operaciones/reportes` | `field_reports:read` |
| Operaciones | `/operaciones/revision` | `repair_reviews:approve` |
| Operaciones | `/progress`, `/projects`, `/reports-portal`, `/capture`, `/wtg-generator` (existentes) | `inspections:read` / `inspections:write` |
| Comercial | `/comercial/aprobaciones` | `projects:approve_commercial` |
| Documentación | `/documentacion/pendientes`, `/documentacion/vehiculos`, `/documentacion/colaboradores`, `/documentacion/drive` | `documents:read` / `documents:write` |
| Calidad | `/calidad/reportes`, `/calidad/kpi`, `/calidad/control-reparaciones`, `/calidad/documentos`, `/calidad/encuestas` | `quality:read` / `quality:write` |
| HSE | `/hse/cumplimiento`, `/hse/calendario`, `/hse/vehiculos`, `/hse/extintores`, `/hse/kits`, `/hse/canastillas`, `/hse/control-documental` | `hse:read` / `hse:write` |
| Recursos Humanos | `/rh/colaboradores`, `/rh/capacitaciones`, `/rh/vehiculos` | `hr:read` / `hr:write` |
| Campo | `/campo/reparaciones`, `/campo/reparaciones/:damageId` | `repairs:capture` |
| Catálogos | `/centro-admin/:registryId` (existente) | `catalogs:<id>:read` / `catalogs:<id>:write` |
| TI | `/ti/tickets`, `/ti/aprobaciones`, `/dev/auditoria` | `tickets:manage`, `changes:approve`, `audit:read` |

## No objetivos (esta etapa)
- Cambios en la base de datos o RLS (llegan en F1–F10 del plan maestro).
- La app Kotlin.
- Lógica real de sincronización con Drive/Sheets (se muestran estados simulados).

## Decisiones tomadas por el diseñador
- Datos de ejemplo en `src/data/fixtures/` detrás de repositorios por módulo; `VITE_DATA_SOURCE_<MODULO>=mock|supabase` (por defecto `mock` para módulos sin BD, `supabase` para los existentes).
- Permisos en el front son **temporales** (`src/lib/permissions/catalog.js`, espejo de §3) hasta que exista `my_permissions()`; la forma (`string[]`) no cambia al migrar.
- Mapeo temporal de roles actuales: `dev`→`ti_lead`; `management/administrative`→`supervisor`; `management/hr`→`hr_admin`; `management/quality`→`quality`; `technician`→`repairer`; `client`→`client`.
- "Ver como rol" solo para `ti_lead`/`ti_dev`; afecta solo la UI (la RLS sigue siendo la del usuario real).
