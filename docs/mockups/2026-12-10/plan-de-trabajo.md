# Plan de trabajo — Adecuación de Blade Platform

**Fecha:** 9 de diciembre de 2026 · **Versión:** 1.0 · **Estado:** para revisión

**Documentos de detalle:**
- Alcance original: `PLAN DE TRABAJO PARA ADECUACION DE PLATAFORMA WEB.md`
- Plan maestro técnico (BD, back-end, app): `docs/superpowers/plans/2026-12-09-roadmap-adecuacion-plataforma.md`
- Especificación UX por rol: `docs/superpowers/specs/2026-12-09-frontend-por-rol-design.md`
- Plan front-end por iteraciones: `docs/superpowers/plans/2026-12-09-frontend-por-rol.md`

---

## 1. Objetivo

Evolucionar Blade Platform de un portal de inspección de palas a un **ERP interno asistido por IA** en el que cada departamento y rol ve únicamente su información. El sistema tendrá:
- proyectos unificados;
- reportes diarios y semanales alimentados por una **app Android en Kotlin** que funciona sin conexión;
- módulos de Operaciones, Comercial, Gestión documental, Calidad, HSE, RH y TI.

Todo esto **sin perder la información migrada** del sistema anterior (Salvacon).

## 2. Estado actual (resumen del análisis)

| Área | Situación |
|---|---|
| Base de datos | Supabase, 188 MB, 39 migraciones. El núcleo operativo real es `projects_backoffice`: 823 proyectos de 2021–2026, con equipos, técnicos y 35 561 relaciones proyecto-aerogenerador. Contiene además 1 208 daños de reparación con sus procesos, materiales y 46 907 registros de fotos. |
| Inspección drone | El módulo vigente usa su propio modelo (`projects`, `turbines`, `captures`, `findings`) y está desconectado del back-office. |
| Fotos migradas | Las 46 907 fotos **no están en Storage**: siguen en el almacenamiento del proveedor anterior. |
| Usuarios | Las cuentas de acceso (`user_profiles`) **no están enlazadas** con el personal (`collaborators`: 259 personas). |
| Roles | Solo existen dev, management, technician y client, más 3 sub-roles. Faltan 10 roles del nuevo alcance. |
| Seguridad | Hay 1 hallazgo crítico: la tabla `legacy.id_map` no tiene RLS. Además, 6 funciones privilegiadas están expuestas y los buckets con reportes de clientes son públicos. |
| Portal web | React + Vite con un design system propio. No hay autoguardado, ni librerías de Excel o Gantt, ni notificaciones in-app. El código hace referencia a una tabla y a 2 funciones que no existen en la BD. |
| App Kotlin | No hay código todavía. Existen el análisis de la app del proveedor y un esquema `rollout` propuesto, que no está aplicado y no tiene políticas de acceso. |

## 3. Decisiones tomadas

| # | Decisión |
|---|---|
| D1 | El desarrollador de TI requiere aprobación del líder **tanto en cambios de datos como en despliegues**. |
| D2 | Un servicio puede ser de Palas, de Mantenimiento o de ambas líneas; cada proyecto elige una. |
| D3 | HSE: RS = Reunión de Inicio de Jornada (RIJ), PT = Permiso de Trabajo, JSA = Análisis de Seguridad en el Trabajo, SV = Signos Vitales. |
| D4 | Google Workspace corporativo. El Excel de Calidad se sincroniza **en ambos sentidos**; para hacerlo posible se convierte a Google Sheets. |
| D5 | Nuevo rol **Gestor comercial**: aprueba o rechaza los proyectos que están en planeación. |
| D6 | La calificación del cliente se obtiene **por encuesta**, enviada al concluir cada proyecto. |
| D7 | Las fotos legadas se copiarán desde el storage del proveedor anterior. |
| D8 | El sistema Clever se reemplaza gradualmente; mientras tanto conviven los reportes de Clever y los nuevos. |
| D9 | La app no maneja "tareas": descarga todo del proyecto según su línea de servicio. |
| D10 | HSE: las 19 hojas del Excel se agrupan en 6 pestañas, más una de Control documental HSE. |
| D11 | HSE: la ✗ y la I significan lo mismo, **incumplimiento**. |

**Principios de arquitectura**
- **Fuente de verdad y proyectos.** Supabase es la única fuente de verdad y `projects_backoffice` es el proyecto canónico. El módulo de inspección se enlaza a él; ninguna tabla se renombra.
- **Cambios no destructivos.** Toda modificación de la BD sigue el patrón *expandir → rellenar → contraer*. Los datos legados nunca se modifican, y los conteos por tabla se verifican antes y después de cada cambio.
- **Permisos.** Los permisos tienen la forma `modulo:accion` y se resuelven en la BD con RLS; la interfaz solo los refleja. Un usuario puede tener varios roles.
- **Ciclo de vida de los proyectos nuevos.** Planeación → Aprobado comercial → Carga documental → Movilización (máximo 15 días después de la aprobación) → En ejecución → Concluido. Las salidas posibles son Pausado (con motivo), Rechazado y Cancelado. Los proyectos legados conservan sus estados originales.

## 4. Roles y módulos

| Módulo | TI líder | TI dev | Planner palas | Planner mtto | Supervisor | Coord. palas | Comercial | Gestor doc. | Calidad | HSE | RH | Reparador / Aux. | Cliente |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Tickets / Auditoría | W | W* | — | — | — | — | — | — | — | — | — | — | — |
| Reportar problema | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | — |
| Proyectos | W | W* | W palas | W mtto | W | R | R planeados | R | R | R | R | R asignados | — |
| Aprobación comercial | W | W* | — | — | — | — | W | — | — | — | — | — | — |
| Planeación (Gantt) | W | W* | W palas | W mtto | R | R | R | — | — | — | — | — | — |
| Inspecciones de palas | W | W* | W | — | W | W | — | — | — | — | — | — | R + descarga |
| Reportes diarios/semanales | W | W* | palas | mtto | — | — | — | — | — | — | — | — | — |
| Revisión de inspección/reparación | W | W* | W | — | — | W | — | — | R | — | — | — | R publicados |
| Parques, Fabricantes, Componentes | W | W* | W | W | W | W | — | — | — | — | — | — | — |
| Clientes, Servicios | W | W* | W | W | W | — | — | — | — | — | — | — | — |
| Materiales | W | W* | W | — | — | W | — | — | R | — | — | — | — |
| Vehículos / Colaboradores | W | W* | — | — | — | — | — | W | — | R | W / R | — | — |
| Calidad (KPI, control de reparaciones, documentos, encuestas) | W | W* | — | — | — | — | — | — | W | — | — | — | — |
| HSE | W | W* | — | — | — | — | — | — | — | W | — | — | — |
| Cursos y exámenes | W | W* | — | — | — | — | — | — | — | — | W | R propios | — |
| Informes de reparación (captura) | W | W* | — | — | — | R | — | — | R | — | — | W propios | — |

W = lectura y escritura · R = solo lectura · W* = el desarrollador propone el cambio y el líder lo aprueba. Los planners y el supervisor ven solo los proyectos de su línea de servicio.

## 5. Estrategia: tres pistas en paralelo

1. **Pista Front-end.** Se diseña y construye ya cada sección por rol con **datos de ejemplo**, detrás de un repositorio por módulo. Cuando la fase de BD correspondiente está lista, se cambia la fuente a Supabase sin rehacer la pantalla. El usuario revisa cada iteración en el portal real con la función **"Ver como rol"**.
2. **Pista BD / Back-end.** Saneamiento, identidad, permisos, normalización y las tablas de cada módulo. Cada fase "conecta" las pantallas que ya existen.
3. **Pista App Kotlin.** Comienza en cuanto existen la identidad y el núcleo operativo.

## 6. Cronograma integrado (semanas)

Equipo supuesto: líder de desarrollo + desarrollador web, y un desarrollador Android a partir de la semana 6.

| Semana | Front-end | BD / Back-end | App Kotlin |
|---|---|---|---|
| 1–2 | I0 Fundaciones | F0 Saneamiento y seguridad | — |
| 2–3 | I1 Kit de componentes | F1 Identidad, roles y tickets | — |
| 4–5 | I2 Proyectos | F1 (cierre) · F2 Núcleo y catálogos | — |
| 6–7 | I3 Paneles por rol | F2 (cierre) | Inicio: esquema `rollout` y base del proyecto |
| 8–9 | I4 Reportes, revisiones, aprobación comercial y reparador | F3 Proyectos, ciclo de vida y autoguardado (conexión de I2) | Reporte diario de palas y de mantenimiento |
| 10–11 | I5 Calidad y HSE | F5 Reportes diarios/semanales · F7 Planeación | Sincronización sin conexión y fotos |
| 12–13 | I6 RH, Documentación, TI · I7 Gantt | F6 Reparaciones y panel del coordinador | Captura de reparaciones · MVP interno (sem. 13) |
| 14–17 | Ajustes de UX tras la conexión de datos | F8 Gestión documental, RH, recordatorios y Drive | Notificaciones de cursos y exámenes |
| 18–21 | — | F9 Calidad (encuesta y sincronización con Sheets) | Ajustes de campo |
| 22–24 | — | F10 HSE | — |
| 25–26 | Pruebas E2E por rol | F11 Copia de fotos, contracción de columnas, salida a producción | Versión 1.0 |

**Duración estimada:** unas 26 semanas si las pistas corren en paralelo y unas 30 en el escenario conservador. Las fechas se ajustan al terminar I0 y F0.

## 7. Pista Front-end

| It. | Entrega | Criterio de aceptación |
|---|---|---|
| **I0** | Permisos por módulo, menú agrupado por departamento, protección de rutas, "Ver como rol", rutas de todas las secciones, 7 plantillas de página y "Mi panel" que cambia según el rol | Cada uno de los 14 roles ve exactamente su menú según la sección 4 |
| I1 | Componentes nuevos: filtros, distintivo de línea, ciclo de vida, autoguardado, cola de atención, aprobar/rechazar, galería de fotos, carga de archivos, notificaciones, reportar problema, cuadrícula mensual y tabla de horas. Incluye una galería para revisarlos | El usuario aprueba la apariencia |
| I2 | Proyectos: lista en orden Activos → Planeados → Concluidos, asistente de 4 pasos con autoguardado y detalle con pestañas (Información, Diarios, Semanal, Documentación, Planeación, Inspecciones) | Recargar a mitad de la captura no pierde datos |
| I3 | "Mi panel" de cada rol; el de los planners muestra un bloque extra los lunes con los semanales pendientes | Un panel aprobado por rol |
| I4 | Portal de reportes diarios/semanales con filtro Palas/Mantenimiento, detalle con horas × técnicos, comentarios y PDF; revisión de reparaciones; aprobación comercial; flujo del reparador Proyecto → WTG → Pala → Daño | Flujos completos con datos de ejemplo |
| I5 | Calidad: árbol Cliente → Año → Mes → WTG, 5 KPI, Control de calidad por reparaciones, documentos y encuestas. HSE: cuadrícula mensual navegable con teclado, 6 pestañas y Control documental | Coincide con el formato de los Excel actuales |
| I6 | RH (colaboradores, capacitaciones y exámenes), Documentación (checklist por proyecto, vencimientos, Drive), TI (tickets y aprobaciones) | — |
| I7 | Planeación en Gantt con exportación a PDF | — |

**Reglas de diseño**
- Se reutiliza el design system VINDGROUP.
- Cumplimiento de WCAG 2.1 AA.
- Cada pantalla contempla 5 estados: cargando, vacío, error, sin permiso y sin conexión.
- Todo texto pasa por i18n (español e inglés).

## 8. Pista BD / Back-end

| Fase | Contenido principal |
|---|---|
| F0 | Seguridad: activar RLS en `legacy.id_map`, revisar las funciones privilegiadas y activar la protección de contraseñas filtradas. Agregar los 31 índices de llaves foráneas que faltan y depurar las políticas duplicadas. Definir la retención de la auditoría. Reconciliar el código con la BD y sincronizar las migraciones locales. Hacer el inventario de las fotos en el proveedor anterior. |
| F1 | Enlazar usuarios con colaboradores (243 tienen correo). Crear el catálogo de roles y permisos y la función `my_permissions()`. Tickets. Flujo de aprobación de cambios para el desarrollador y protección de despliegues (CODEOWNERS, ambiente `production`). |
| F2 | Líneas de servicio por servicio; campos de ciclo de vida en los proyectos; enlace entre inspección y back-office; normalización de clientes, fabricantes, componentes y datos personales; infraestructura de notificaciones; catálogos editables e importación de parques desde Excel. |
| F3 | Código automático de proyecto (formato `PE-NNNN-AA`), transiciones validadas en la BD, checklist documental obligatorio y aprobación comercial. |
| F4 | Esquema `rollout` para la app: validación contra la BD real, todas sus políticas de acceso y bucket privado de fotos de campo. |
| F5 | Vistas de reportes diarios y semanales (horas por concepto × técnicos), comentarios, estados de revisión y PDF. |
| F6 | Revisión de reparaciones: Enviado → En revisión → Aprobado / Rechazado → Publicado al cliente, con notificación al coordinador. Convivencia con Clever. |
| F7 | Planes y actividades del Gantt; línea base de lo planeado para comparar contra lo real. |
| F8 | Documentos con versión y vencimiento; recordatorios automáticos a 30, 15 y 7 días; integración con Drive (cuenta de servicio en unidades compartidas); capacitaciones y exámenes con aviso a la app. |
| F9 | KPI de Calidad, encuesta de satisfacción, sincronización en ambos sentidos con Google Sheets (incluye registro de conflictos) y versiones de documentos. |
| F10 | Modelo HSE: cumplimiento diario RS/PT/JSA/SV, estados del día, % mensual con bandas 94/71/0, generación del mes siguiente e importación del Excel 2026. |
| F11 | Copia de las 46 907 fotos con verificación sha256, contracción de las columnas duplicadas, pruebas E2E, revisión de seguridad y capacitación. |

## 9. Pista App Kotlin

- **Plataforma:** Android 11 o superior, Jetpack Compose, MVVM y Room, con cola de sincronización basada en identificadores generados en el teléfono. WorkManager, supabase-kt y notificaciones push por FCM.
- **Flujo de palas:** eventos con foto de inicio y fin; 12 procesos por daño, con un mínimo de 10 fotos por proceso; envío a revisión de calidad.
- **Flujo de mantenimiento:** una cadena de hitos, cada uno con su foto, cuya hora es la hora oficial.
- **Horas por concepto:** el cálculo debe ser idéntico en la app y en el portal; se comprueba con pruebas contra reportes reales.
- **Notificaciones:** cursos y exámenes asignados, con enlace, ubicación, fecha y nombre de la actividad.

## 10. Preservación y normalización de datos

- **Sin pérdidas.** Los registros legados no se modifican: solo se agregan columnas nuevas, vistas y rellenos aditivos, con un reporte de conciliación por fase.
- **Normalización.** Se eliminan las duplicidades entre los dos modelos de proyecto y de aerogenerador. El cliente del parque, hoy guardado en 3 lugares, queda en uno solo. Los textos que repiten información de catálogos se reemplazan por llaves. Los datos personales sensibles (CURP, NSS, RFC) pasan a una tabla restringida a RH.
- **Pruebas antes de producción.** Toda migración se prueba primero en la BD local de Docker o en una rama de Supabase y se aplica a producción solo con aprobación.

## 11. Definición de terminado (cada iteración o fase)

- Flujo de agentes de CLAUDE.md: UX/UI → implementación → pruebas → revisión de código → auditoría → optimización.
- `npm run lint && npm run test -- --run && npm run build` y `npm audit --audit-level=high` en verde.
- RLS probada por rol en cada tabla nueva.
- Revisión del usuario con "Ver como rol".

## 12. Riesgos

| Riesgo | Mitigación |
|---|---|
| Pérdida de las fotos si el contrato con el proveedor anterior vence | Resolver P2 cuanto antes y, si hace falta, adelantar la copia |
| Diferencias de redondeo de horas entre la app y el portal | Un único algoritmo con pruebas de paridad contra reportes reales |
| Ediciones simultáneas en el portal y en Google Sheets | Gana la edición más reciente y la otra queda registrada en `sync_conflicts`, visible para Calidad |
| Pérdida de captura por corte de luz o de internet | Autoguardado local en el portal y modo sin conexión en la app |
| Permisos mal asignados que exponen información de otra área | Permisos resueltos en la BD con RLS y pruebas por rol |

## 13. Pendientes por confirmar

| # | Pregunta | Qué bloquea |
|---|---|---|
| P1 | ¿De dónde sale el "Cumplimiento del SGI (%)"? | Solo ese KPI de Calidad (F9) |
| P2 | ¿Qué servicio de almacenamiento usa el proveedor anterior, cómo se accede y cuándo vence el contrato? | El inventario de F0 y la copia de fotos de F11 |

## 14. Siguiente paso

Ejecutar **I0 (Fundaciones del front-end)** y **F0 (Saneamiento)** en paralelo. Antes de iniciar I0 hay que hacer commit de los cambios pendientes en la rama `feat/operaciones-proyectos`, porque I0 modifica `SideNav.jsx`, `App.jsx` y `adminRegistries.js`.
