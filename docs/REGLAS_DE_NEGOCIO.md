# Reglas de negocio del portal VND

Fecha: 2026-12-15 · Base de referencia: `avances-norm-db` (Docker) · Estado: **documento vivo**.

**Fuentes:**

- Las reglas que ya aplican la base (funciones, triggers, RLS, CHECK) y el front (`catalog.js`, `navigation.js`,
  `panelSections.js`, repositorios).
- Las matrices finales de RH, Calidad, HSE y Operaciones v2, con sus respuestas y los comentarios de Enrique.
- El mapa de actividades de Lucid («Mapa de Actividades VIND Group»).
- [`MODELO_DATOS_PORTAL.md`](MODELO_DATOS_PORTAL.md) (tablas) y [`ROL_ALMACEN.md`](ROL_ALMACEN.md) (rol y vista de Almacén).

**Cómo leerlo:**

- Cada regla tiene un identificador `RN-<área>-<n>`.
- **Estado:**
  - ✅ **Vigente**: ya funciona en Docker o en el front.
  - 🆕 **Nueva**: se va a construir.
  - ⚠ **Ajuste**: cambia algo que ya existe.
  - ⛔ **Fuera de alcance**: se descartó por decisión del negocio; se deja para que no se vuelva a pedir.
- **Dónde se hace cumplir:**
  - **BD**: RLS, trigger, CHECK o función. Es la única que protege de verdad.
  - **Front**: solo muestra u oculta.
  - **App**: la app de campo en Kotlin.

## 1. Cómo se manejan hoy los roles (Docker)

### 1.1 Cómo están hoy: tres capas de rol

| Capa | Dónde vive | Valores | Para qué sirve hoy |
|---|---|---|---|
| **Rol grueso** | `staff_members.role` (personal) · `user_profiles.role` (clientes) | `dev`, `management`, `technician` · `client` | Es el que usa la **RLS**: `is_staff()`, `is_admin()` (management o dev), `is_dev()`. |
| **Sub-rol** | `staff_members.sub_role` (solo `management`) | `administrative`, `hr`, `quality` | Decide qué **registros del Centro Administrativo** escribe (`can_access_registry`). |
| **Rol fino** | `user_roles` (desde rol_01; antes `staff_members.role_key`) | 17 roles (§1.2) | Decide qué **ve** en el front (menú, Mi panel, permisos `módulo:acción` de `catalog.js`, igual a `role_permissions`). Una guarda en `user_roles` lo mantiene coherente con el rol grueso y el sub-rol. |

**Mecánicas alrededor de las capas:**

- **Rol por puesto:** `job_position_roles` sugiere el rol fino al dar de alta un acceso desde el puesto del colaborador. Solo
  dev lo edita.
- **Master Dev:** no es un rol, es un **correo** fijo. Siempre tiene `ti_lead` y nadie más puede tenerlo.
- **Acceso por proyecto de inspección:** `project_access` (cliente o dev) y `project_members` (encargado de parque, líder
  técnico, piloto RPAS, revisor).

### 1.2 Roles finos actuales

Puestos y nombres validados por Operaciones y Enrique (per_01, 16-dic-2026); los puestos que ya no existen y VISUS se
borraron en per_02. El rol de cada cuenta vive en `user_roles` (un rol por cuenta, RN-PER-02).

| role_key | Se muestra como | Rol grueso / sub-rol | Puestos que lo dan (`job_position_roles`) | Cuentas hoy |
|---|---|---|---|---:|
| `ti_lead` | Master Dev | dev | — (por correo) | 1 |
| `ti_dev` | Desarrollador | dev | — (a mano) | 1 |
| `direccion` | Dirección | management / administrative | Director operativo | 0 |
| `planner_palas` | Planner palas | management / administrative | Planner de palas y verticales | 1 |
| `planner_mtto` | Planner mantenimiento | management / administrative | Planner de certificación y mantenimiento | 1 |
| `supervisor` | Supervisor | management / administrative | Supervisor de operaciones | 2 |
| `coord_palas` | Coordinador palas | management / administrative | Coordinador de palas, Auxiliar de coordinador de palas | 1 |
| `comercial` | Gestor comercial | management / administrative | Gestor comercial, Dirección | 0 |
| `gestor_doc` | Gestor documental | management / administrative | Gestor documental | 0 |
| `quality` | Calidad | management / quality | Director QHSE (el departamento es Calidad; QHSE es jefe de HSE) | 1 |
| `hse` | HSE | management / administrative | Responsable de HSE | 0 |
| `hse_aux` | Auxiliar de seguridad | management / administrative | Auxiliar QHS | 0 |
| `almacen` | Almacén | management / administrative | Encargado de almacén | 0 |
| `hr_admin` | Recursos Humanos | management / hr | Administradora de RH, Reclutamiento y selección de personal | 0 |
| `repairer` | Técnico | technician | Técnico de mantenimiento | 3 |
| `auxiliar` | Auxiliar de reparación de palas | technician | Auxiliar de reparación de palas | 0 |
| `client` | Cliente | client (`user_profiles`) | — (no son colaboradores) | 9 |

**Registros del Centro Administrativo que escribe cada sub-rol** (`private.sub_role_registry_access`):

| Sub-rol | Registros |
|---|---|
| `administrative` | pe, fabricantes, componentes, materiales, proyectos, servicios, procedimientos |
| `hr` | cliente, rh, vehiculos |
| `quality` | indicadores, materiales, procedimientos |
| dev | los 11 registros |

### 1.3 Brechas del esquema actual

Se corrigen con el manejo de roles de §1.4:

| # | Brecha | Efecto |
|---|---|---|
| B1 | La RLS no conoce el rol fino; solo el sub-rol. | HSE, comercial y gestor documental tienen sub-rol `administrative`. Por API pueden **escribir en los 7 registros** de ese sub-rol aunque el front no se los muestre. |
| B2 | `update_user_role` deja a cualquier `management` cambiar el rol de otras cuentas. | Un planner, HSE o Almacén podría reasignar roles. |
| B3 | La lectura de catálogos y proyectos es `is_staff()`. | Todo el personal, incluidos los técnicos, lee todos los proyectos y colaboradores (solo id y nombre en el front). |
| B4 | Cuenta y colaborador se cruzan por correo. | «Mis proyectos» del técnico depende de que `work_email` coincida. Se cierra con `collaborators.user_id`, la liga que exige la app de campo (RN-APP-03). |
| B5 | `staff_members.allowed_modules` es JSON. | 11 cuentas lo usan; duplica `user_modules`. |
| B6 | Las listas de roles están fijas en CHECK y funciones. | Agregar un rol (Almacén) exige tocar 5 funciones y 2 CHECK. |

### 1.4 Cómo se van a manejar los roles

**Habrá una sola fuente de verdad: la base y el portal leen los mismos permisos.** Se separan cuatro ideas que hoy están
mezcladas, y el puesto queda solo como sugerencia:

| Concepto | Qué responde | Dónde vive | Ejemplo |
|---|---|---|---|
| **Tipo de cuenta** | ¿Es personal o cliente? | `staff_members` / `user_profiles`; ya son excluyentes (RN-CTA-02) | — |
| **Rol** | ¿Qué hace esta persona? | Catálogo `role_keys` + `user_roles`; por ahora **un rol por cuenta** (la tabla admite varios, RN-PER-02) | Almacén, Planner palas, HSE |
| **Permiso** | ¿Qué puede hacer cada rol? | `role_permissions` (módulo + acción) | materiales: escribir · informes: liberar · semanal: firmar |
| **Alcance** | ¿Sobre qué datos? | Reglas fijas en la base; **no es un rol** | El planner, su línea de servicio; el técnico, sus proyectos asignados; el cliente, su empresa y sus proyectos |
| **Puesto** | ¿Qué rol se sugiere al dar de alta el acceso? | `job_position_roles` | Encargado de almacén → Almacén |

**Al terminar la migración se retiran:**

- El rol grueso (`dev`, `management`, `technician`) como mecanismo de seguridad.
- El sub-rol y la matriz de registros por sub-rol (`sub_role_registry_access`).
- La lista fija de permisos de `catalog.js`.
- `allowed_modules` y `staff_members.role_key`, que se reemplaza por `user_roles`.

**Agregar un rol** es darlo de alta en el catálogo y marcar sus permisos. No hay que tocar funciones ni CHECK.

**Roles nuevos:**

| role_key | Nombre | Área | Puesto | Por qué |
|---|---|---|---|---|
| `almacen` | Almacén | Finanzas (según el mapa) | Encargado de almacén | Registra entradas y mueve material por equipo (§5). Permisos en §5.4. |
| `direccion` | Dirección | Dirección | Director operativo y jefes de área | Consulta datos sensibles de RH, Calidad y HSE que nadie más ve (RH RF1.2, Cal RF5.2). Autoriza requisiciones de personal y cursos. |
| `hse_aux` | Auxiliar de seguridad | QHSE | Auxiliar QHS, Soporte técnico de QHSE | Su permiso difiere del de HSE: captura, pero **no aprueba** documentos (los aprueba la jefa de QHSE, HSE RF5.1). |
| `client` (ampliado) | Cliente | — | — | Firma el **semanal** y los **informes** desde el portal y califica el servicio. **No** consulta HSE (todo por correo). |

**Compras no se crea por ahora.** En el mapa solo recibe avisos y consigue vehículos, hospedaje y renta de unidades. Mientras
no use el portal, basta con avisarle por correo de área. Se crea cuando tenga algo que hacer dentro.

**Migración** (expandir → rellenar → contraer):

1. **Expandir y rellenar.** Crear `role_keys`, `user_roles`, `app_modules`, `module_actions` y `role_permissions` con
   **exactamente** los permisos que hoy tiene `catalog.js`. Cada cuenta conserva su rol actual: nadie gana ni pierde
   acceso.
2. **Una sola función.** La base pregunta `tiene_permiso(módulo, acción)` y el portal lee los mismos permisos de ahí, en
   lugar de `catalog.js`. **Hecho en Docker (per_03, 16-dic-2026):** `my_permissions()` y `has_permission` usan el mismo
   cruce `user_roles` × `role_permissions`; el portal usa `catalog.js` solo como respaldo para bases que aún no tienen la
   función (nube, Docker viejo). Un cambio en `role_permissions` se ve en el menú al recargar, sin tocar código.
3. **Cambiar la RLS tabla por tabla**, de sub-rol (`can_access_registry`, `is_admin`) a permiso, con pruebas con RLS real
   en `avances-norm-db`. Aquí se cierran las brechas B1 a B6. **Parte A hecha (per_04, 16-dic-2026):** catálogos, vehículos,
   RH, procedimientos e indicadores escriben por permiso (`private.registry_write_permissions`). **Parte D hecha (per_05):**
   módulo `users` (dar de alta, asignar rol, cambiar correo de cliente, eliminar) solo para RH y TI; cierra B2. **Parte C
   hecha (per_06):** proyectos y app de campo por permiso: administración de proyectos `projects:write`; catálogos de la app
   `repairs:configure` (coordinador de palas y TI); datos de reparación `repair_reviews:approve` (quien revisa); reportes
   diarios `field_reports:write` (planners y TI); consumos `warehouse:correct_consumption` (almacén, coordinador de palas y
   TI). Cierra B1: ninguna política usa ya la matriz de sub-roles. **Parte E1 y E2 hecha (per_07):** proyectos por
   alcance (RN-PER-06: técnico y auxiliar su equipo; planner de palas y supervisor Palas; planner de mantenimiento
   Mantenimiento; los demás con permiso, todos; más los que tienen asignados) y reparaciones por afinidad (RN-PER-03: quien
   captura o revisa; HSE y cliente solo lo liberado por Calidad). El avance sale por conteos sin exponer los daños. **Partes
   E3–E6 y F hechas (per_08):** los catálogos de referencia, el directorio de colaboradores y los documentos del SGI siguen
   para todo el personal; los contactos de clientes los leen quien consulta Clientes, Calidad y HSE (validación del cliente
   en NC) y el propio contacto; vehículos, quien consulta o asigna, y el técnico solo la camioneta de su equipo; registros de
   RH, los propios, el jefe (vacaciones) y quien tiene el permiso del módulo; Calendario SST, HSE y el responsable; cuentas,
   cada quien la suya y las listas RH, TI, quien administra accesos a inspecciones o audita. **Plataforma de dron hecha
   (per_09, 17-dic):** ve todo el personal con «Inspecciones · Consultar»; el cliente, solo lo asignado; escribe quien tiene
   «Crear y editar» y el personal asignado. **Paso 3 terminado:** ninguna política ni función usa `is_admin`. Quedan 20
   políticas con `is_dev` (configuración de TI y tickets), que entran al paso 4.
4. **Contraer.** Cuando todo use permisos, se retiran el sub-rol, el rol grueso de las políticas y la matriz de registros.
   `allowed_modules` y `staff_members.role_key` se adelantan (rol_01, 16-dic-2026): el rol ya sale solo de `user_roles`.
   Va en cuatro partes: A políticas de «dev» → B cuentas → C pantallas → D contraer. **Parte A hecha (rol_02, 17-dic):**
   ninguna política usa `is_dev`; permiso nuevo «Sistema · Configurar» (TI y RH, decisión del usuario) para el catálogo de
   roles y permisos, módulos, puesto→rol, zonas, estados, archivos y ligas de cuentas; nadie cambia los permisos de su propio
   rol y los de TI solo el Master Dev; cada área edita sus parámetros de negocio (RN-KPI-08). **Parte B hecha (rol_03,
   17-dic):** asignar rol, dar de alta, invitar y eliminar van por rol fino; el rol grueso y el sub-rol solo se derivan de
   él hasta la parte D (RN-CTA-04 se retira). **Parte C hecha (front, 17-dic):** rutas, menú y pantallas deciden con el
   rol fino y los permisos de la base; sin respaldo de `catalog.js` (sin `my_permissions`, la cuenta queda sin permisos);
   «solo personal» = rol conocido que no es cliente. La lista validada de permisos por rol vive ahora en
   `docker/local-db/modelo/permisos_por_rol.mjs` (semillas y pruebas de base). **Parte D hecha (rol_04, 17-dic):** ya no
   existen el rol grueso, el sub-rol, la matriz de sub-roles ni sus funciones; el Generador WTG va por «Inspecciones · Crear y
   editar». **§1.4 terminado en Docker:** la base y el portal leen solo `user_roles` y `role_permissions`. Al llevarlo a la
   nube, la Edge Function `admin-create-staff-user` debe mandar `role_key`.

Para el usuario no cambia nada visible hasta el paso 3; lo único que se nota es que se cierran los huecos.

## 2. Reglas vigentes

### 2.1 Cuentas, roles y accesos

| ID | Regla | Dónde |
|---|---|---|
| RN-CTA-01 ✅ | Toda cuenta nueva sin invitación es **cliente**. El rol nunca se toma de lo que manda el usuario al registrarse. | BD (`handle_new_user`) |
| RN-CTA-02 ✅ | Un usuario es cliente (`user_profiles`) **o** personal (`staff_members`), nunca ambos. | BD (`guard_single_identity`) |
| RN-CTA-03 ✅ | Solo **RH y TI** dan de alta accesos de personal con rol fino. Contraseña inicial: 8 o más caracteres, mayúscula, minúscula y un carácter especial. | BD (`register_staff_with_key`, `register_staff_member`) · permiso `users:*` desde per_05 |
| RN-CTA-04 ⛔ | ~~`management` exige sub-rol y ningún otro rol lo lleva. El rol fino debe coincidir con el rol grueso y el sub-rol.~~ **Retirada en el paso 4 (rol_03, 17-dic):** manda el rol fino; el rol grueso y el sub-rol se derivan de él hasta que se borren (parte D). Sigue: una cuenta de personal no lleva el rol «client» y «Master Dev» es solo del Master. | BD (guarda en `user_roles`) |
| RN-CTA-05 ✅ | Solo el Master Dev asigna el rol `dev`. Solo un dev cambia una cuenta dev. Nadie cambia su propio rol. | BD (`update_user_role`) |
| RN-CTA-06 ✅ | El Master Dev (por correo) siempre es `ti_lead` y nadie más lo es. Su perfil, su correo y su cuenta están protegidos. | BD |
| RN-CTA-07 ✅ | **No existe activar o desactivar cuentas** para ningún rol. | BD + front |
| RN-CTA-08 ✅ | Eliminar usuarios: solo Master Dev o RH; nunca la propia cuenta ni la del Master Dev; las cuentas dev solo las elimina el Master Dev. | BD (`admin_delete_user_precheck`) · permiso `users:*` desde per_05 |
| RN-CTA-09 ✅ | Cambiar el correo de un cliente:<br>• motivo obligatorio (5 o más caracteres);<br>• límite de cambios por hora;<br>• queda auditado;<br>• el correo propio se cambia desde el perfil. | BD · permiso `users:*` desde per_05 |
| RN-CTA-10 ✅ | Escribir en un registro del Centro Administrativo exige que el sub-rol lo tenga en su matriz (§1.2). Leer exige ser personal. **Se reemplaza por permisos (RN-PER-01) en el paso 3 de §1.4:** desde per_06 ningún registro usa la matriz; todos van por permiso (`private.registry_write_permissions`). | BD (RLS) |
| RN-CTA-11 ✅ | El front falla cerrado: sin permiso definido no muestra el módulo. `management` sin sub-rol conocido no recibe rol. Con §1.4 se mantiene el principio: sin rol o sin permiso, no se ve nada. | Front |
| RN-CTA-12 ✅ | Todo el personal (no clientes) puede **reportar un problema** (ticket). | BD + front |

### 2.2 Colaboradores (RH)

| ID | Regla | Dónde |
|---|---|---|
| RN-RH-01 ✅ | `collaborators` guarda solo lo del formulario de RH: nombre y apellidos, puesto, jefe, departamento (catálogo), fecha de ingreso, correo de trabajo y activo. | BD (rh_05) |
| RN-RH-02 ✅ | El nombre completo **se genera** de nombre y apellidos; no se captura. | BD (columna generada) |
| RN-RH-03 ✅ | Los roles técnicos solo aplican si el puesto tiene rol `repairer` (Técnico de mantenimiento). | BD (`technician_roles_before_write`) |
| RN-RH-04 ✅ | Una persona puede tener varios roles técnicos, pero **un solo nivel de verticales**. Sin roles = N/A. | BD (UNIQUE) |
| RN-RH-05 ✅ | Si cambia el puesto a uno no técnico, o el puesto deja de ser técnico, sus roles técnicos se borran. | BD (triggers) |
| RN-RH-06 ✅ | El front nunca pide datos personales de `collaborators`; solo id y nombre. | Front |

### 2.3 Proyectos (servicios)

| ID | Regla | Dónde |
|---|---|---|
| RN-PRY-01 ✅ | Código `PE-<n>-<AA>`; el asistente sugiere el siguiente del año. Los que no siguen el formato son **legados** (Salvacon/Clever) y conservan sus estados. | Front |
| RN-PRY-02 ✅ | Estados: planificación, programado, en ejecución, pausado, finalizado, cancelado, rechazado.<br>Se agrupan en **Planeados** (planificación, programado), **Activos** (en ejecución, pausado) y **Concluidos** (finalizado, cancelado, rechazado). | BD (CHECK) + front |
| RN-PRY-03 ✅ | Un proyecto nuevo nace en **planificación / EN_PLANEACION** con sus técnicos. Si fallan los técnicos, el proyecto no se queda a medias. | Front |
| RN-PRY-04 ✅ | La cola de **aprobación comercial** son los proyectos en EN_PLANEACION o POR_APROBAR_COMERCIAL sin `commercial_approved_at`. | Front |
| RN-PRY-05 ✅ | **Línea de servicio:** solo la categoría «Servicios de palas» es Palas; todo lo demás es Mantenimiento. Planners y supervisor ven su línea. | Front |
| RN-PRY-06 ✅ | Solo es técnico de un proyecto quien tiene puesto con rol `repairer`. | Front |
| RN-PRY-07 ✅ | **Avance (provisional):** reparaciones finalizadas ÷ reparaciones del proyecto. Sin datos = «En desarrollo». | Front |
| RN-PRY-08 ✅ | «Mis proyectos» del técnico: proyectos donde está activo, ubicados por su correo de trabajo. | Front |
| RN-PRY-09 ✅ | Escribir proyectos, equipos y técnicos exige el registro `proyectos` (sub-rol administrative o dev). | BD (RLS) |

### 2.4 Inspecciones de palas (módulo de dron)

| ID | Regla | Dónde |
|---|---|---|
| RN-INS-01 ✅ | **Clientes:** solo leen los proyectos de inspección que tienen asignados (`project_access`), y ven la información de reparación liberada (per_07).<br>**Personal asignado:** escribe en los que tiene asignados.<br>**Con «Inspecciones · Consultar»** (coordinador y planner de palas, supervisor, Dirección y TI): ven todo; con «Crear y editar», escriben en todo, crean, borran y administran el equipo (per_09, 17-dic; antes, management y dev). | BD (RLS) |
| RN-INS-02 ✅ | El equipo del proyecto de inspección se elige entre usuarios registrados, sin repetir. Salir del equipo quita el acceso, salvo al creador y a los roles del proyecto. | BD (`normalize_project_staff`, `sync_staff_project_access`) |
| RN-INS-03 ✅ | Las imágenes solo se leen si se puede leer su proyecto. | BD (`can_read_image`) |

### 2.5 Tickets, notificaciones y auditoría

| ID | Regla | Dónde |
|---|---|---|
| RN-TIC-01 ✅ | Estados del ticket: abierto, en proceso, esperando usuario, resuelto, cerrado.<br>Severidad: baja, media, alta, urgente.<br>Título de 3 a 200 caracteres y hasta 5 archivos por envío. | BD |
| RN-TIC-02 ✅ | **Solo el Master Dev asigna tickets.**<br>Un dev ve y atiende los suyos; quien reporta ve los suyos.<br>Nadie reescribe quién reportó ni cuándo. | BD |
| RN-TIC-03 ✅ | La fecha de resolución se fija al resolver o cerrar y se borra al reabrir. | BD |
| RN-NOT-01 ✅ | Cada quien ve y marca como leídas solo sus notificaciones. Los tickets notifican al crearse, asignarse y cambiar de estado. | BD |
| RN-AUD-01 ✅ | `audit_logs` es de solo inserción. Los cambios en 72 tablas y los eventos de autenticación quedan registrados con actor. | BD |

## 3. Flujo de un servicio (mapa de actividades)

El mapa de Lucid tiene 11 carriles, 136 actividades y 172 conexiones. Describe **cómo se trabaja hoy**, con Clever, Excel y
correo. La tabla lo lleva al sistema: qué se queda fuera, qué hace VND y con qué reglas.

| # | Etapa | Quién (carril) | Qué pasa hoy | En VND | Reglas |
|---|---|---|---|---|---|
| 1 | **Oportunidad** | Cliente, Comercial, Coordinador de palas | Comercial registra la necesidad y pide información a las áreas. El coordinador revisa la inspección previa o inspecciona en campo y estima material (resina, fibra, consumibles) y tiempo. Sigue la propuesta: autorización, envío y decisión del cliente. Si no se acepta, se cierra la oportunidad. | **Fuera de VND.** La oportunidad, la orden de compra (OC) del cliente y la orden de venta (OV) viven en ODOO. | — |
| 2 | **Transferencia a Operaciones** | Comercial → Supervisor, Coordinador, Planners | Con la OC validada y la OV en ODOO, Comercial transfiere y asigna supervisor, coordinador y planner. | El proyecto nace en **planificación** con su equipo (§2.3). Ver discrepancia M3 (§6.1). | RN-PRY-03, RN-SRV-06 |
| 3 | **Preparación** | Supervisor, Planners, Almacén, Compras, Capital Humano, Gestor documental | El supervisor asigna el equipo y avisa por correo a las áreas. Planners arman la solicitud operativa.<br>• **Almacén** revisa materiales y equipos; si faltan, se genera requisición.<br>• **Compras** consigue vehículo y hospedaje.<br>• **Capital Humano** entrega uniformes y, si falta personal, recluta.<br>• **Gestor documental** valida formaciones contra el cliente, consigue unidad, pide a Almacén el EPP con certificados, sube todo a la plataforma del cliente y espera los accesos. | Notificación a las áreas al confirmar (RN-SRV-02). Material por equipo (§5). Accesos por técnico, vehículo por semana, entrega de uniforme, requisición de personal. La solicitud operativa y la requisición se hacen en **ODOO**; en VND solo el folio. | RN-SRV-01 a 04, RN-ALM, RN-VEH-01, 02 y 06, RN-HSE-02 |
| 4 | **Movilización** | Supervisor | Confirma requerimientos (accesos, vehículo, uniformes), fecha de movilización, charla de inducción y **activación del proyecto**. | Programado → **en ejecución**. La activación avisa a los técnicos (app), a HSE y al Gestor documental. | RN-SRV-05, RN-SRV-10, RN-SRV-11 |
| 5 | **Ejecución** | Técnicos, Coordinador, QHSE, Gestor documental | El técnico entra con acceso liberado y registra cada día signos vitales y permiso de trabajo. Cada mes registra EPP, vehículo y extintor. Ejecuta y genera informe de reparación o checklist de mantenimiento, y sincroniza y firma en la app. El coordinador supervisa y ordena retrabajo si no cumple. QHSE lleva la matriz. El Gestor documental vigila vencimientos. | App de campo (horas, evidencias, checklists, consumo). Portal: seguimiento, avance, vencimientos. | RN-HRS, RN-HSE-04 a 07, RN-DOC-01 |
| 6 | **Revisión del informe** | Coordinador de palas | Revisa estructura, coherencia, evidencias y valores. Si hay observaciones, pide corrección; luego valida y pasa al planner los daños finalizados. | Coordinador → **Calidad** → liberación → firma del cliente. El mapa no tiene el paso de Calidad (discrepancia M2). | RN-CAL-01 a 03, RN-SRV-08 |
| 7 | **Horas y facturación** | Planners, Cliente, Finanzas | Revisan horas en Clever, arman el semanal, concilian en Excel y lo envían al cliente para su Vo.Bo. Después avisan a Facturación y suben a Drive. | Semanal calculado del diario; **el cliente lo firma en el portal**; Facturación solo procesa semanas firmadas; descarga para Drive. | RN-HRS-07, RN-HRS-08 |
| 8 | **Cierre** | Planners, Cliente, Comercial, Gestor documental | Si aplica, integran informes, certificados y spare parts y esperan la conformidad del cliente. Si no, desmovilizan. Cierre de unidad arrendada con reporte de estado. Comercial actualiza expediente y estatus y **cierra el proyecto**. | Finalizado, con condiciones de cierre (RN-SRV-12). | RN-SRV-12, RN-ALM-09, RN-VEH-07 |
| 9 | **Capital Humano** (por vacante y anual) | Capital Humano, Jefes de área, Dirección, Compras | **Reclutamiento:**<br>• Perfil y vacante en SIGLAD.<br>• Filtro contra el perfil.<br>• Entrevista y referencias.<br>• Propuesta y psicométrico.<br>• Contrato.<br>**Capacitación:**<br>• El jefe de área detecta la necesidad (VND-F11) y RH la evalúa (F13).<br>• **Dirección autoriza** y se registra en el programa anual (F12).<br>• La requisición va a Compras (OC).<br>• Se evalúa el desempeño (F14). | Requisición de personal y liga al contratado (los candidatos, en SIGLAD); programa anual aprobado por Dirección; constancias DC-3. | RN-RH-10, RN-RH-14, RN-RH-15 |

**Reglas nuevas que salen del mapa:**

| ID | Regla | Dónde |
|---|---|---|
| RN-SRV-10 🆕 | **Secuencia del proyecto nuevo:** Planeación → Aprobado comercial → Carga documental → Movilización → En ejecución → Concluido. La movilización es **a más tardar 15 días** después de la aprobación (plan de trabajo, §3). Salidas: Pausado (con motivo), Rechazado, Cancelado. Los legados conservan sus estados. | BD + calculado |
| RN-SRV-11 🆕 | **Para activar el proyecto se necesita:**<br>• Accesos liberados de los técnicos que entran.<br>• Vehículo asignado para la semana.<br>• Material asignado a cada equipo.<br>Si falta algo, el sistema **advierte** y lo lista; no bloquea, igual que con la DC-3 vencida. Los uniformes no cuentan: se entregan en el alta (RN-RH-16). | Calculado |
| RN-SRV-12 🆕 | **Para cerrar (finalizado) se necesita:**<br>• Todas las semanas firmadas por el cliente.<br>• Documentación final con conformidad del cliente, si aplica.<br>• Herramientas, EPP y EPC devueltos o traspasados (RN-ALM-09).<br>• Unidad arrendada con reporte de estado (RN-VEH-07).<br>Lo pendiente se lista. | Calculado |
| RN-DOC-01 🆕 | Durante el servicio, el Gestor documental vigila la **vigencia de lo cargado** en la plataforma del cliente (personal y vehículo) y lo actualiza antes de que venza. También vigila los **cursos de cada técnico** (validación 17-dic). Avisos de constancias y documentos de vehículo por vencer: revisión diaria (avi_01). | Calculado + notificaciones |
| RN-VEH-06 🆕 | Si no hay unidad libre, antes de rentar se busca **reasignar una unidad de un proyecto por terminar**. Si no hay, se pide renta a Compras y se envía la documentación que el cliente exige para la unidad rentada. | Calculado |
| RN-VEH-07 🆕 | Al terminar el servicio, una unidad **arrendada** lleva reporte de estado vehicular. | App + BD |
| RN-RH-15 🆕 | Los cursos del programa anual los **autoriza Dirección**. Si no se autoriza, regresa al jefe de área. Las formaciones externas se compran con requisición a Compras (ODOO). Dirección autoriza **de palabra** (en reuniones con RH y supervisores) y **RH lo registra**: si quien registra no es Dirección, el comentario de cómo y cuándo autorizó es obligatorio (decisión del 16-dic-2026, per_01). | BD |
| RN-RH-16 🆕 | El uniforme se registra **en el alta**. Al iniciar un servicio no siempre hay entrega; si la hay, también se registra (Enrique). | BD |
| RN-DOC-02 🆕 | Si a un técnico le falta una formación que exige el cliente, el **Gestor documental la coordina con RH** (Enrique). | BD + notificaciones |
| RN-SRV-13 🆕 | **Aprobado comercial** = OC del cliente validada y **OV generada en ODOO**. El proyecto guarda el folio de la OV, que no se repite (Enrique). | BD |
| RN-PRY-10 🆕 | Los técnicos del proyecto los asigna el **supervisor junto con las planners**; RH valida documentos y formaciones (Enrique). | BD |

## 4. Reglas nuevas por área

### 4.1 Permisos (Ops RF4.3, RF4.4)

| ID | Regla | Dónde |
|---|---|---|
| RN-PER-01 🆕 | El permiso es **módulo + acción** por rol (`role_permissions`). **La base y el portal leen la misma lista**: el portal ya no tiene permisos propios. Un acceso por API sin permiso devuelve 403 (QA4.3b). | BD |
| RN-PER-02 🆕 | **Por ahora, un rol por cuenta** (decisión del 16-dic-2026). El rol vive en `user_roles`; asignar un rol reemplaza el anterior. La tabla ya admite varios: cuando se abran, la cuenta verá la unión de sus permisos (falta en el portal unir los permisos y la selección múltiple en Usuarios; la base no cambia). Sin rol no ve nada. Un cambio de rol aplica en la siguiente solicitud. | BD |
| RN-PER-03 ✅ | Cotizaciones, costos y reparaciones se ocultan a roles no afines.<br>HSE no ve reparaciones hasta que el coordinador de palas las aprueba y Calidad las libera.<br>Un dato oculto no aparece en otra pantalla. **En Docker (per_07):** leen reparaciones quien captura o revisa (repairs:capture, repair_reviews:approve) dentro de su alcance; HSE, auxiliar de seguridad y cliente («Consultar lo publicado») solo lo liberado (informe ACEPTADO; en lo histórico, finalizado con firma de Calidad). El avance de un proyecto se ve por conteos sin los daños. Reabrir un daño finalizado: solo el coordinador de palas (app, pregunta 8). | BD + front |
| RN-PER-04 ✅ | **Asignar roles es un permiso** (`usuarios: asignar rol`) que tienen solo **RH y TI**; ya no basta con ser `management`. Los roles de TI los asigna solo el Master Dev. Nadie cambia su propio rol. | BD (permisos `users:*`, per_05) |
| RN-PER-05 🆕 | Datos personales y médicos: solo RH y Dirección. Lesiones de incidentes: solo HSE y Dirección. Cada consulta de un expediente queda registrada. | BD |
| RN-PER-06 ✅ | **El alcance no es un rol**, es una regla fija sobre los datos (en Docker desde per_07, `private.role_project_scopes`; supervisor = Palas por los mockups):<br>• Planners y supervisor ven su línea de servicio.<br>• El técnico ve sus proyectos asignados.<br>• El cliente ve su empresa y sus proyectos.<br>• El resto del personal ve lo que su permiso abre. | BD |
| RN-PER-07 🆕 | El **puesto sugiere** el rol al dar de alta el acceso, pero no da permisos por sí mismo. | BD |
| RN-PER-08 🆕 | Agregar o quitar un rol, o cambiar sus permisos, es un cambio de **datos** (catálogo), no de código. | BD |
| RN-PER-09 🆕 | **La migración no cambia accesos.** En el primer paso cada rol recibe exactamente los permisos que hoy tiene en el portal; las brechas se cierran después, tabla por tabla y con pruebas. | BD |

### 4.2 Servicio: de la venta al cierre

| ID | Regla | Dónde |
|---|---|---|
| RN-SRV-01 🆕 | La solicitud operativa y las requisiciones de compra **viven en ODOO**. En VND solo se registra el **folio de la requisición y su captura de pantalla**, ligados al proyecto. El folio no se repite. | BD |
| RN-SRV-02 🆕 | Al confirmar un servicio se notifica a Gestor documental, Compras, Almacén, RH y HSE, **en la plataforma y por correo**. Compras, mientras no use el portal, recibe solo el correo de área. Cada área ve solo sus tareas del servicio. Cada paso del flujo notifica al siguiente. | BD (`notifications`) |
| RN-SRV-03 🆕 | **Anticipación de accesos y reemplazos:**<br>• Se piden con **7 días hábiles**, de lunes a viernes y sin festivos (política de HSE, confirmada el 15-dic). Con menos, la solicitud queda **fuera de política** y cuenta en el indicador SEG-05.<br>• Con menos de **48 h** el cliente puede no alcanzar a liberar (RD10): se marca **urgente**.<br>Ambos valores son parámetros editables (RN-KPI-08). | Calculado |
| RN-SRV-04 🆕 | **Accesos:**<br>• Solo el **Gestor documental** gestiona los accesos con el cliente, con apoyo de las áreas.<br>• Estatus por técnico: pendiente de documentos, enviado al cliente, liberado, rechazado.<br>• HSE y coordinadores consultan sin editar.<br>• El flujo continúa cuando el Gestor documental confirma el OK del cliente. | BD |
| RN-SRV-05 🆕 | Al crear el proyecto los técnicos reciben aviso en la app y en su correo empresarial. Un cambio de asignación reemplaza al anterior y queda registro. | BD + app |
| RN-SRV-06 🆕 | **Planificación:** un solo borrador por proyecto que sobrescribe al original solo al confirmar, sin edición simultánea. Las versiones se guardan 3 meses y solo restauran planners y coordinador de palas; restaurar crea una versión nueva. La purga de las versiones vencidas la hace la revisión diaria (avi_01). | BD |
| RN-SRV-14 🆕 | **Efectividad del servicio** (RF5.2) = máquinas o reparaciones terminadas por día ÷ planeadas por día. Los días en stand by por clima o por el cliente no cuentan (Enrique, 15-dic). | Calculado |
| RN-MIG-01 🆕 | **Migración de Clever:** se traen fotos, proyectos, reparaciones e inspecciones de palas (si existen con datos), abiertos o cerrados. Lo demás queda como histórico de solo consulta (Enrique, 15-dic). | BD (migración) |
| RN-SRV-07 🆕 | **Avance:**<br>• Reparación: por máquina y reparación contra la planeación.<br>• Servicios por hora: horas por semana de cada técnico.<br>• Vuelo de inspección: máquinas inspeccionadas contra el total.<br>• El avance fotográfico no cuenta.<br>• Si se trabajan más máquinas de las planeadas, el avance no pasa de 100% y se muestra el excedente. | Calculado |
| RN-SRV-08 🆕 | El entregable al cliente son los informes validados por Calidad y **firmados por el cliente en la plataforma**. Firmado = aprobado y en posesión del cliente. | BD |
| RN-SRV-09 🆕 | Todas las áreas ven el estado de cada servicio en un solo tablero, cada una con los datos que su rol permite. Un servicio sin reporte diario del día se marca. | Calculado |
| RN-SRV-15 🆕 | **Tablero semanal** (base: tablero de Operaciones «Control operativo»):<br>• Un renglón por **equipo**. Un proyecto puede tener varios equipos, llamados «Equipo 1» o «Equipo + líder».<br>• La columna «Coordinador / Planner» muestra a las responsables del proyecto: puede ir cualquiera de las coordinadoras o planners, no el técnico líder.<br>• Cada renglón muestra además la camioneta de la semana, la movilización y desmovilización, el avance con los folios de sus informes y la nota semanal (Operaciones, 15-dic). | Calculado |
| RN-SRV-16 🆕 | Cada equipo guarda su fecha de **movilización** (sale a sitio) y de **desmovilización** (regresa), aparte del inicio y término del servicio. Los equipos de un mismo proyecto pueden movilizarse en fechas distintas (Operaciones, 15-dic). | BD |
| RN-SRV-17 🆕 | **Nota semanal por equipo** (columna «Incidencias»):<br>• La escribe la **planner**, una por equipo y semana, y se conservan las anteriores.<br>• Si algo **detiene el trabajo**, se avisa al supervisor.<br>• Lo que el portal ya sabe (firma del semanal pendiente, fecha de término) aparece solo, sin escribirlo (Operaciones, 15-dic). | BD + calculado |

### 4.3 Horas y reportes

Capturan la app y el portal; las tablas de la app se agregan después.

| ID | Regla | Dónde |
|---|---|---|
| RN-HRS-01 🆕 | **Jornada de 9.36 h.** Las horas se clasifican en efectivas, stand by y extra; la comida no cuenta como efectiva. Las reglas están en la app. | App |
| RN-HRS-02 🆕 | Las extras se calculan **por día** y se suman en la semana. Un festivo (librería, país MX) solo da extras ese día; si la actividad cruza la medianoche, el día siguiente corre la jornada normal. | App |
| RN-HRS-03 🆕 | Los tiempos muertos se capturan en tiempo real con motivo de catálogo y se ligan después al diario. Stand by por cliente y por clima son tramos distintos. Los tramos no se traslapan ni superan la jornada. | App |
| RN-HRS-04 🆕 | El **técnico líder o cualquier integrante del equipo** carga el diario, y una vez cargado se refleja a los demás integrantes (validación 17-dic); las **planners** copian y corrigen en el portal. | App + portal |
| RN-HRS-05 🆕 | **Ajuste de horas:**<br>• Lo hacen **solo las planners** (documento de indicadores, 17-dic; antes decía supervisor y planners), desde el portal.<br>• **No sobrescribe** el dato de la app.<br>• Exige valor nuevo, motivo de catálogo y justificación.<br>• Queda en la bitácora.<br>**En Docker (hrs_01, 17-dic):** se ajustan renglones (minutos, retrabajo o tipo de tramo) en `daily_report_adjustments`; cada ajuste se agrega, no se edita ni se borra. **El total del día se recalcula solo** con las reglas de horas de la app (respuestas del equipo de la app, 17-dic): fin de jornada = primera marca + jornada del día; un tramo que cruza se parte; comida siempre no computable; después de la jornada, stand by → fuera de jornada y traslado o trabajo → extra; total = traslado + trabajo + stand by + extra + stand by fuera de jornada; horas-hombre = × técnicos del reporte. Al ajustar minutos se conserva la hora de inicio del tramo. El catálogo de motivos empieza vacío: lo llena Operaciones. | BD |
| RN-HRS-06 🆕 | El reporte diario lo firma en la app el encargado del parque o un responsable del cliente (canvas). | App |
| RN-HRS-07 🆕 | **El semanal lo firma el cliente desde el portal, con su cuenta** (decisión 2026-12-15).<br>• Semana de lunes a domingo, control por número de semana.<br>• No se arma si falta un diario firmado; se lista cuál falta.<br>• ⚠ **Ajuste (decisión 17-dic):** las planners pueden editar el diario y el semanal ya firmados y **la firma se conserva**; el cambio queda en la auditoría. Antes: firmado = no editable y un cambio pedía firma nueva. Revisado el 17-dic: la base ya lo permite (las planners editan con «Reportes diarios · Crear y editar» y la firma del semanal no se invalida). Cómo se registra la corrección es RN-HRS-05 (pendiente).<br>• Si el cliente **no da Vo.Bo.**, las planners corrigen y el semanal **vuelve a firma del cliente** (Enrique).<br>• Facturación solo procesa semanas firmadas. Con la semana firmada se avisa al **gestor comercial**, que junta lo necesario para facturar; facturar y cobrar es de Finanzas, **fuera de VND** (Enrique). | BD |
| RN-HRS-08 🆕 | El concentrado semanal no sustituye al Drive: el portal lo genera para descargarlo y subirlo. Nóminas, RH, Finanzas y Ventas lo consultan sin editarlo. | Calculado |
| RN-HRS-09 🆕 | Las reglas de cálculo se aplican al capturar; cambiar una regla no toca el histórico. La carga en plataformas de clientes (Vestas) sigue fuera de VND. | App |

### 4.4 Recursos Humanos

| ID | Regla | Dónde |
|---|---|---|
| RN-RH-07 🆕 | El expediente exige acta de nacimiento, CURP, RFC, INE, comprobante de domicilio, contrato firmado y estudios médicos antes de iniciar labores. Faltante o vencido se marca. Un empleado con pendientes no aparece como asignable. | BD + calculado |
| RN-RH-08 🆕 | Sin consentimiento registrado no se sube un estudio médico. | BD |
| RN-RH-09 🆕 | **Equipo de trabajo:** un equipo no está con dos personas a la vez. El equipo se devuelve y en la baja se listan los pendientes. | BD |
| RN-RH-10 🆕 | **DC-3:** se avisa **7 días** antes del vencimiento (P-19 del documento de indicadores; avi_02, 17-dic; antes 30; RH lo cambia en parámetros) (revisión diaria, avi_01: a RH, al Gestor documental y a la persona). Al asignar un técnico vencido el sistema **advierte**, no bloquea. La misma constancia no se carga dos veces.<br>**Decisión del usuario (17-dic):** la **matriz de capacitaciones por zona y puesto (P-04, P-05, P-14) no se trabaja por ahora**. En su lugar, un apartado donde se sube el documento de la constancia con el **nombre de la capacitación** y su **vigencia (N/A si no tiene)**. Mientras no haya matriz, SEG-08 queda sin calcular. | BD + calculado |
| RN-RH-11 🆕 | **Vacaciones:**<br>• Las autoriza el jefe directo.<br>• Si no está, RH en conjunto con planners.<br>• Las urgentes, supervisor y RH.<br>• Sin fechas traslapadas ni más días que el saldo.<br>• Convive con el formato por correo. | BD |
| RN-RH-12 🆕 | Asistencia: los técnicos se acreditan con el diario firmado; la oficina con BioCheck o bitácora de RH. | App + BioCheck |
| RN-RH-13 ⛔ | **Fuera de alcance:** las incidencias de nómina se manejan en ODOO (Enrique, 15-dic). El portal no cierra quincenas ni arma ese reporte. | — |
| RN-RH-14 🆕 | La requisición de personal exige puesto y área y la autoriza Dirección. **Los candidatos se llevan en SIGLAD**; el portal solo liga a cada contratado con la requisición que cubrió (Enrique). Dirección decide **de palabra** (reuniones con RH y supervisores); si da el OK, **RH registra** la decisión y sigue el proceso. Si quien registra no es Dirección, el comentario es obligatorio («Autorizó Dirección en reunión del 16-dic») (decisión del 16-dic-2026, per_01). | BD |

### 4.5 Calidad

| ID | Regla | Dónde |
|---|---|---|
| RN-CAL-01 🆕 | Estados del informe: enviado a revisión → revisión del coordinador de palas → enviado a Calidad → revisión de Calidad → **aceptado** o **rechazado**. Si se rechaza, regresa al coordinador. **Libera Calidad.** En reparación de palas: coordinador → Calidad → liberación → firma del cliente (Enrique). | BD |
| RN-CAL-02 🆕 | Las observaciones son a nivel de informe. Con observaciones abiertas no se valida. Corregir crea una versión nueva y archiva la anterior. Un informe liberado no se edita. | BD |
| RN-CAL-03 🆕 | Los informes se organizan por cliente, año y mes **de la fecha del servicio**, y dentro por parque y tipo de servicio. | Calculado |
| RN-CAL-04 🆕 | Documentos del SGI: la **codificación la define Calidad** (Cristalina) en el portal, y el código no se repite ni cambia en los documentos existentes (Enrique, 15-dic). Nunca hay dos versiones vigentes. Las obsoletas se conservan. El listado maestro se exporta a Excel, PDF y Word. | BD |
| RN-CAL-05 🆕 | **No conformidades:**<br>• Folio automático por área.<br>• Una queja abre NC solo si no se cumplió lo pactado o hay faltas graves de seguridad o de proceso.<br>• Ciclo: contención → causa raíz guiada → acción → verificación.<br>• No se cierra sin verificación. | BD |
| RN-CAL-06 🆕 | La NC se notifica **el mismo día**. Reprogramar una fecha la autoriza la cabeza del área, con justificación, y conserva la fecha original: Calidad en las NC de Calidad y la jefa de HSE en las de HSE. QHSE se divide en el portal en Calidad y HSE (16-dic). | BD |
| RN-CAL-07 🆕 | La calificación del cliente se levanta en una sección del portal; un **retrabajo** cuenta negativo. Un mes cerrado de indicadores no cambia. | BD |
| RN-CAL-08 🆕 | Solo Calidad modifica su información; Dirección la consulta. | BD |
| RN-CAL-09 🆕 | En reparación de palas hay **un informe por reparación**: un WTG puede tener n daños, cada uno con su informe. En los demás servicios, uno por proyecto. Un informe pertenece a una reparación o a un proyecto, nunca a los dos (Operaciones, 15-dic). | BD |

### 4.6 HSE

| ID | Regla | Dónde |
|---|---|---|
| RN-HSE-01 🆕 | La activación de un servicio se notifica a HSE en la plataforma, **sin sustituir el correo**. La anticipación mínima es de 7 días (RN-SRV-03). | BD |
| RN-HSE-02 🆕 | Cada cliente exige sus documentos y cursos, y varía por servicio. El técnico es apto o no apto **por cliente** según el expediente y sus DC-3. | Calculado |
| RN-HSE-03 🆕 | Los reemplazos los analizan planners y supervisor (a veces gerencia) y los **autoriza el supervisor**. Un reemplazo con documentos incompletos no se libera. | BD |
| RN-HSE-04 🆕 | **Evidencias diarias** por proyecto y día, con corte a las **5 pm**:<br>• RS (reunión de inicio de jornada).<br>• PT (permiso de trabajo).<br>• JSA o AST (análisis de seguridad).<br>• SV (signos vitales).<br>Cada una vale 1, 0 o NA. Recordatorio al técnico y un solo aviso al coordinador con todos sus pendientes.<br>Las cuatro aplican a todo servicio. **LOTO** y el **listado de maniobras y control de energía** solo se piden en trabajos con energía o izaje (elevadores, motores, canastilla) (Enrique, 15-dic). En trabajo de **verticales colgado en cuerdas** también se pide el documento **Cabecera**, que se agregó hace poco (validación 17-dic).<br>La columna «DV» del control mensual se **excluye**: no cuenta para el cumplimiento (15-dic).<br>**Actualizado por el documento de indicadores (17-dic):** el corte es a las **20:00** hora local del parque (cuenta la hora de captura) y el PT puede ser diario o semanal. **En Docker (hse_06, 17-dic):** las 15 tablas de Control HSE de la app (signos vitales, plática RS, PT, JSA/AST, cabecera, LOTO, revisiones mensuales y reemplazo de EPP) con retardo, duplicados y reloj sospechoso calculados por la base; los signos vitales solo los ven HSE y RH. | App + calculado |
| RN-HSE-05 🆕 | **Checklists:**<br>• Los de EPP, botiquín y extintor se entregan **del 1 al 6** de cada mes y al activarse un servicio; el día 7 ya es tarde. El del vehículo va en la misma ventana mensual (RN-HSE-16).<br>• La entrega tardía genera llamada de atención, que se comparte con RH. | App + BD |
| RN-HSE-06 🆕 | **Equipo no conforme:** se reemplaza o se pausa según la severidad, tratando de no detener la actividad. Caducidad o recarga vencida = no conforme aunque el técnico lo marque bien. | App + calculado |
| RN-HSE-07 🆕 | La caducidad y la recarga se avisan **7 días** antes (revisión diaria, avi_01: a HSE y su auxiliar). | Calculado |
| RN-HSE-08 🆕 | NC de HSE: mismo módulo que Calidad. La validación del cliente **la registra HSE** (el cliente no entra al portal). | BD |
| RN-HSE-09 🆕 | Documentos HSE en un módulo separado del SGI; los aprueba la jefa de QHSE. | BD |
| RN-HSE-10 🆕 | El cliente no consulta HSE en el portal; los reportes van por correo. | BD |
| RN-HSE-11 🆕 | **Bandas del cumplimiento mensual** por proyecto (Calendario SST):<br>• **94–100%:** reconocimiento.<br>• **71–93%:** llamada de atención verbal; a la **tercera** reincidencia, acta administrativa.<br>• **0–70%:** llamada de atención verbal; a la **segunda** reincidencia, acta administrativa.<br>Los días en stand by (viento, clima) o con el proyecto en pausa no cuentan.<br>Siguen vigentes (Enrique, 15-dic). El portal calcula la banda de cada proyecto y **propone** la llamada de atención o el acta que corresponde; HSE la emite. | Calculado + BD |
| RN-HSE-12 🆕 | **Equipo con código interno** (VND-001, BOT-VND-001, T-VND-001, C-001…). Un kit de salud o una canastilla tienen componentes, cada uno con su código. Cada revisión, servicio o verificación queda registrada con su resultado. La próxima fecha sale del intervalo de su tipo, y el estado actual es el de su última revisión. | BD + calculado |
| RN-HSE-13 🆕 | Extintores, botiquines y kits se asignan a un **proyecto con su responsable** (o a un vehículo). Una pieza no está asignada dos veces a la vez. Sin asignar = disponible. | BD |
| RN-HSE-14 🆕 | **Calendario SST anual** (GS-F05-PLN-SST-02): simulacros, visitas a proyectos por zona (**Norte** o **Sur**; las visitas que el calendario actual marca en «Istmo» quedan en Sur; **Jalisco, Querétaro y Guanajuato son Norte**, usuario 16-dic), recorridos de comisión mixta, inspección y mantenimiento de extintores, cursos, reuniones y reporte trimestral, cada uno con su fecha. Cumplimiento = realizadas ÷ programadas. | BD + calculado |
| RN-HSE-15 ⛔ | ~~Cada parque tiene su hospital IMSS más cercano~~. **No se maneja** (usuario, 16-dic; validación 17-dic «no aplica»). Quitado de Docker en hse_05 (17-dic): tabla `hospitals` y `wind_farms.nearest_hospital_id`. | — |
| RN-HSE-16 🆕 | La **inspección vehicular es mensual**, del 1 al 6 de cada mes junto con los demás checklists, con formato y evidencia. El Calendario SST la marcaba semanal, pero HSE la captura cada mes (Enrique, 15-dic). | App |
| RN-HSE-17 🆕 | Los **near miss** se registran como incidente de tipo «near miss». **No cuentan en el TRIR** (SEG-03) (Enrique, 15-dic). | BD + calculado |

### 4.7 Vehículos

| ID | Regla | Dónde |
|---|---|---|
| RN-VEH-01 🆕 | Un vehículo se asigna por semana a un **equipo** del servicio: cada equipo lleva su camioneta y **no se comparte** (Operaciones, 15-dic). Nunca está en dos equipos la misma semana. La zona (Norte o Sur) sale del **estado del parque**. | BD |
| RN-VEH-02 🆕 | Los vehículos **rentados** también se registran. Compras los gestiona y entrega la documentación al Gestor documental, que la carga. **Vehículos · Crear y editar** (vehículo, modelo, póliza y servicio) es de TI y del Gestor documental; RH solo consulta (Excel validado, per_01 y per_04). | BD |
| RN-VEH-03 🆕 | El próximo servicio se calcula con el último servicio y el intervalo del **modelo**: km o meses, lo que ocurra primero. Al registrar un servicio se reinicia el contador. | Calculado |
| RN-VEH-04 🆕 | Póliza: aviso **un mes antes**, que se repite hasta atenderse (revisión diaria, avi_01: al Gestor documental, cada 7 días hasta registrar la nueva). Con póliza vencida el vehículo no está disponible. | Calculado |
| RN-VEH-05 🆕 | Combustible y check del vehículo se capturan en la app con foto del odómetro y factura. Un kilometraje menor al anterior **se marca, no se rechaza**. | App |
| RN-VEH-08 🆕 | **Estado operativo** del vehículo: activo, en taller o fuera de servicio. Uno en taller o fuera de servicio no se asigna. Una asignación sin proyecto es uso de oficina (Calendario SST). | BD |

### 4.8 Indicadores de Calidad y HSE

Fuente: libro `KPI_Calidad_y_Seguridad_Eolico.xlsx` (15-dic-2026), con 21 indicadores:

- **Calidad (11):** 5 definidos por Cristalina y 6 propuestos.
- **HSE (10):** 4 definidos por Joveline y 6 propuestos.

| ID | Regla | Dónde |
|---|---|---|
| RN-KPI-01 🆕 | Cada indicador es un **cociente de dos datos contables** (numerador ÷ denominador). Algunos llevan multiplicador: ×100 en quejas por cada 100 servicios y ×200,000 h en TRIR. Se mide **mensual** para el tablero a Dirección. | Calculado |
| RN-KPI-02 🆕 | **Semáforo:** meta = verde; entre meta y umbral = amarillo; fuera del umbral = rojo. Cada indicador dice si mayor o menor es mejor. El color siempre va con ícono o texto. | Calculado + front |
| RN-KPI-03 🆕 | Sin denominador, el indicador dice **«sin datos»**, nunca 0% (QA5.1d Calidad, QA5.2d HSE). | Calculado |
| RN-KPI-04 🆕 | El **acumulado** suma numeradores y denominadores y divide al final. No se promedian porcentajes. | Calculado |
| RN-KPI-05 🆕 | Desglose por cliente, parque y tipo de servicio, según aplique a cada indicador. | Calculado |
| RN-KPI-06 🆕 | Al cerrar el mes se guarda una **foto** con numerador, denominador, multiplicador, meta y umbral. Un mes cerrado no cambia salvo recálculo explícito (QA5.1c, QA5.2b). | BD |
| RN-KPI-07 🆕 | Un indicador en **rojo exige acción correctiva** con responsable y fecha, que se registra como no conformidad. | BD |
| RN-KPI-08 🆕 | Metas, umbrales y parámetros (base del TRIR, 7 días hábiles de anticipación, escala de calificación) son **datos editables** por Calidad y HSE, no código.<br>**Confirmado el 15-dic:**<br>• Meta **100%** en todo indicador donde más es mejor.<br>• Meta **0** donde menos es mejor: retrabajos, quejas por cada 100 servicios, horas de retrabajo y TRIR.<br>• Meta **5** en la calificación del cliente.<br>• Base del TRIR: **200,000 h** (OSHA).<br>Los umbrales amarillos del libro quedan **como arranque** y se revisan a los **3 meses** con datos reales (Enrique, 15-dic). | BD |
| RN-KPI-09 🆕 | Los indicadores **sin fuente en el portal** (CAL-02 SGI, CAL-10 auditorías, CAL-11 calibración) los captura Calidad a mano cada mes. El resto se calcula. | BD |
| RN-KPI-10 🆕 | **NC del cliente en dos tramos:** el plazo propio (plan y evidencias enviados antes de la fecha compromiso: SEG-02, SEG-07, CAL-06) y los días que tarda el cliente en validar (SEG-10, informativo). HSE responde solo por lo que controla. Una reprogramación autorizada mueve la fecha compromiso: se mide contra la fecha nueva y la original queda registrada (Enrique, 15-dic). | Calculado |
| RN-KPI-11 🆕 | **Horas de retrabajo** (CAL-08) sustituye al costo de no calidad, que Finanzas no puede dar. Exige marcar las horas de retrabajo en el reporte de horas de la app. | App |
| RN-KPI-12 🆕 | Un **retrabajo** se registra como NC con origen «retrabajo»; la registra el **coordinador de palas** al ordenarlo, o la **planner de palas** (Enrique, 15-dic). Cuenta en CAL-03 y resta en la calificación (RN-CAL-07). | BD |
| RN-KPI-14 🆕 | **Reporte mensual a Dirección** con el formato acordado (15-dic):<br>• Lo elaboran Calidad (Cristalina) y HSE (Joveline); lo revisa y aprueba Dirección. Queda registrada cada firma.<br>• Resumen ejecutivo: cuántos indicadores cumplen, están en atención, fuera de meta o sin dato.<br>• Tabla por indicador: meta, umbral, resultado del mes, acumulado del año, estado y comentario o acción.<br>• Hechos relevantes del mes y acciones correctivas abiertas, cada una ligada a su indicador.<br>Lo numérico se calcula de las fotos del mes; solo se escriben el mensaje clave, los hechos relevantes y los comentarios. | BD + calculado |
| RN-KPI-13 🆕 | La calificación del cliente sale de una encuesta numérica en **escala 1 a 5**: 1 = deficiente o incompetente, 5 = excelente. La meta es 5 (confirmado el 15-dic). | BD |

**Catálogo** (metas y umbrales de arranque confirmados el 15-dic; los umbrales se revisan a los 3 meses):

| ID | Indicador | Fórmula | Meta / umbral | De dónde sale en VND |
|---|---|---|---|---|
| CAL-01 | Cumplimiento de plazos | terminados en fecha ÷ con fecha comprometida | 100% / 90% | Fechas comprometida y real del proyecto |
| CAL-02 | Cumplimiento del SGI | cumplidos ÷ programados | 100% / 85% | Captura manual (Drive) |
| CAL-03 | Tasa de retrabajos | servicios con retrabajo ÷ ejecutados | 0 / 5% | NC con origen retrabajo ÷ proyectos ejecutados |
| CAL-04 | Calificación del cliente | suma de calificaciones ÷ evaluaciones | 5 / 4.0 | Calificaciones del servicio |
| CAL-05 | Entrega de informes | entregados en tiempo ÷ comprometidos | 100% / 90% | Fecha comprometida del informe vs. liberación |
| CAL-06 | NC cerradas en plazo | cerradas en fecha ÷ con vencimiento | 100% / 80% | Acciones correctivas |
| CAL-07 | Quejas por cada 100 servicios | quejas × 100 ÷ servicios ejecutados | 0 / 4 | Quejas ÷ proyectos ejecutados |
| CAL-08 | Horas de retrabajo | horas de retrabajo ÷ horas trabajadas | 0 / 5% | Horas de la app con marca de retrabajo |
| CAL-09 | Informes aprobados a la primera | sin correcciones ÷ revisados | 100% / 75% | Versiones y observaciones del informe |
| CAL-10 | Programa de auditorías internas | realizadas ÷ programadas (acumulado) | 100% / 90% | Captura manual (Drive) |
| CAL-11 | Calibración vigente | con certificado vigente ÷ en inventario | 100% / 95% | Captura manual (certificados de Operaciones) |
| SEG-01 | Checklists del 1 al 6 | entregados completos ÷ esperados | 100% / 90% | Checklists de la app |
| SEG-02 | NC HSE atendidas en plazo | plan y evidencias en fecha ÷ con fecha compromiso | 100% / 80% | Fechas de la NC (compromiso, envío) |
| SEG-03 | TRIR | incidentes y accidentes (sin near miss) × 200,000 ÷ horas-hombre | 0 / 1 | Incidentes + horas de la app |
| SEG-04 | Accesos en tiempo y forma | liberados en tiempo ÷ solicitados | 100% / 90% | Fechas de solicitud y liberación del acceso |
| SEG-05 | Solicitudes con anticipación | con 7 días hábiles o más y documentos completos ÷ recibidas | 100% / 80% | Solicitudes de acceso y de reemplazo |
| SEG-06 | Evidencias diarias en tiempo | en tiempo ÷ esperadas (técnico-día) | 100% / 90% | Evidencias de la app |
| SEG-07 | Acciones HSE cerradas en plazo | cerradas en fecha ÷ con vencimiento | 100% / 80% | Acciones de NC HSE |
| SEG-08 | Capacitación vigente en campo | con DC-3 vigente ÷ personal activo en campo | 100% / 95% | Constancias + técnicos asignados |
| SEG-09 | Equipos de emergencia conformes | conformes y vigentes ÷ inspeccionados | 100% / 95% | Equipo + checklists de instalación |
| SEG-10 | Días de validación del cliente | días entre envío y validación ÷ validadas | ≤ 10 / 15 días | Fechas de la NC (envío, validación) |

### 4.9 App de campo

Fuente: «Tablas que usa la app de campo» (Enrique, 15-dic) y sus respuestas del 15-dic. Tablas en
[`MODELO_DATOS_PORTAL.md`](MODELO_DATOS_PORTAL.md) §6.8 y §8 (las tablas del PDF, tal cual).

| ID | Regla | Dónde |
|---|---|---|
| RN-APP-01 🆕 | La app trabaja **sin señal**. El teléfono genera los ids (UUID) y todo envío es un **upsert** por la llave de su tabla: reenviar no duplica. Por eso esas llaves y sus índices únicos deben existir. | BD |
| RN-APP-02 ⛔ | **No aplica** (validación 17-dic): la app ya no migra nada de Clever. Texto original: **Los ids no cambian.** La normalización y la migración de Clever conservan los ids de proyectos, equipos, colaboradores, torres, palas, daños y materiales, y los de los catálogos fijos (procesos 1 a 12 y tipos de foto). Si se reasignan, lo capturado sin señal deja de encajar. | BD (migración) |
| RN-APP-03 🆕 | La cuenta se liga a la persona por **una sola vía**: `collaborators.user_id`. La app toma de ahí al colaborador que inició sesión. | BD |
| RN-APP-04 🆕 | **Daño finalizado:** lo marca el **técnico reparador desde la app**; queda quién y cuándo. Un daño finalizado **no admite cambios**: lo decide el servidor y la app descarga el estado. El mismo técnico define cuándo termina el daño que inició desde la app (validación 17-dic). Si Calidad rechaza un proceso de un daño finalizado, lo reabre el **coordinador de palas** (per_07). | App + BD (trigger) |
| RN-APP-05 🆕 | La app baja solo lo del técnico que entró: proyectos marcados para la app nueva donde está en un equipo activo; palas, daños y procesos solo si tiene un proyecto de palas; materiales con código y unidad. | BD (RLS) |
| RN-APP-06 🆕 | **Reporte diario:** uno por equipo y fecha. La jornada se **congela** al abrirlo. El reporte se envía antes que sus integrantes, hitos, horas y fotos. Lo firma el técnico líder o el encargado del parque; lo que faltaba enviar al firmar queda contado. | App + BD |
| RN-APP-07 🆕 | **Horas:** los hitos que registra el **Ayudante** no cuentan para las horas. Los renglones y totales se guardan como **foto del reporte firmado**: no cambian si después cambian el proyecto, la persona o las reglas de horas. | App + calculado |
| RN-APP-08 🆕 | **Fotos:** van al bucket privado `field-photos`; **las firmas, al bucket `signatures`, aparte** (decisión 15-dic). Cada foto guarda la hora del teléfono, su reloj interno y cuántas veces se había encendido, para detectar si alguien cambió la fecha u hora. Las del Ayudante quedan pendientes hasta que se aprueban o rechazan con comentario. Una foto se reemplaza, no se borra. | App + BD |
| RN-APP-09 🆕 | **Procesos de reparación:** uno por daño y proceso. Pasan de borrador (o «no realizado») a enviado a Calidad, y Calidad los aprueba o rechaza con comentario. Cada reenvío tras un rechazo suma un intento. | App + BD |
| RN-APP-10 🆕 | **Consumo de material:** nunca se borra; **se anula**, con quién y cuándo. La cantidad es mayor que 0 y va en la unidad del material (pza, m, kg, lts, galones, rollos o caja). La foto de evidencia es opcional y guarda la hora en que se tomó. Lo migrado de Clever y del Excel de Almacén queda con origen «histórico». | App + BD |

## 5. Almacén: cómo se trabaja

### 5.1 Qué dice cada fuente

| Fuente | Qué dice |
|---|---|
| **Mapa de actividades (hoy)** | Almacén está en el carril **Finanzas (Compras, Almacén, Facturación)**. Planners arman la solicitud operativa → **Almacén revisa materiales y equipos** → ¿completos? → **No**: Planners generan requisición y vuelve a revisión, hasta completar; **Sí**: el Gestor documental **pide a Almacén el listado y los certificados del EPP** para los accesos del cliente. No hay pasos de consumo, devolución ni traspaso. |
| Enrique, RF2.5 | Al crear el proyecto, Almacén asigna el material de **cada equipo**. El reparador registra en la app lo que usa **por día**. El portal muestra el **consumo semanal descontado del total**. Almacén **descarga el control para ODOO**. Si el equipo pasa a otro proyecto, su **sobrante** pasa con él y Almacén agrega **material adicional**: dos conceptos distintos. |
| Enrique, RF2.6 | Herramientas, EPP y EPC «se resuelven con lo que se trabaje en RF2.5». |
| Respuesta P26 | Almacén **registra entradas, existencias** y descuenta el consumo de cada servicio para exportar a Excel. |
| P11, RF2.1 · P27, RF4.5 | La requisición y la solicitud operativa **viven en ODOO**; VND solo guarda el folio de la requisición y su captura. |
| RF4.6 · RF4.8 | Al confirmar un servicio se avisa a Almacén. Al reasignar técnicos se muestra lo que requiere el cambio, consumibles incluidos. |
| Matriz (hoy) | El material se controla en Excel y por escrito con el almacenista; Almacén «apenas trabaja en un formato». |
| **Excel de Almacén 2027** (15-dic) | **Catálogo** de 73 materiales con código interno, grupo, unidad, presentación y aplicación. **Entregas** con fecha, material, lote, cantidad, quién entrega y técnico que recibe. **Consumo por reparación** con fecha, semana, reparador, parque, turbina, tipo de daño, número de informe, material y cantidad. **Inventario por técnico** = entregado − consumido. No maneja equipos ni proyectos. |

### 5.2 Ciclo del material

| # | Paso | Quién | En VND |
|---|---|---|---|
| 1 | **Entrada al almacén.** Llega lo comprado (requisición y OC en ODOO) o se carga el inventario inicial. | Almacén | Entrada con sus renglones y, si aplica, el folio de la requisición. Suben las **existencias** (calculadas). |
| 2 | **Aviso del servicio.** Al confirmarse el servicio, Almacén recibe aviso con los equipos y fechas. | Sistema | Notificación (RN-SRV-02). En Mi panel: «Equipos sin material asignado». |
| 3 | **Revisión y asignación por equipo**, según la solicitud operativa (ODOO) y la estimación del coordinador. | Almacén | Movimiento `asignacion` (almacén → equipo). Puede entregarse en partes antes de movilizar. En un equipo de 1 o 2 técnicos, las herramientas se entregan a nombre de cada técnico (RN-ALM-17). |
| 4 | **Faltante.** Si la existencia no alcanza, se marca el faltante. | Almacén → Planners | Planners generan la requisición en ODOO y registran folio y captura en VND. Al llegar: paso 1 y se completa el paso 3. |
| 5 | **EPP para accesos.** El Gestor documental pide el listado y los certificados del EPP del equipo. | Almacén → Gestor documental | Listado de las **piezas** de EPP del equipo con su certificado y vigencia (RN-ALM-15). |
| 6 | **Consumo en cada reparación** en campo. | Reparador (app) | Material registrado en el daño del informe (fecha, turbina, tipo de daño, número de informe); baja el **saldo del equipo**. Si el consumo pasa de lo disponible, se **marca**. |
| 7 | **Material adicional** si hace falta. | Almacén | Movimiento `adicional` (almacén → equipo); baja la existencia. |
| 8 | **Cambio de técnicos** en el equipo. | Supervisor, planners | El material es **del equipo**, no de la persona: reasignar a un técnico no mueve material. |
| 9 | **Fin del trabajo del equipo.** | Almacén | Si el equipo pasa a otro proyecto: `sobrante` al nuevo equipo, más `adicional` si hace falta. Si no: `devolucion` al almacén. Herramientas, EPP y EPC **siempre** se devuelven o se traspasan. |
| 10 | **Control semanal** (lunes a domingo). | Almacén | Vista por semana, proyecto, equipo y material: consumo de la semana, acumulado y restante. Se **descarga en Excel** con el formato del control actual. |
| 11 | **Conteo físico.** | Almacén | Ajuste de inventario con motivo (RN-ALM-16). |

### 5.3 Reglas

| ID | Regla | Dónde |
|---|---|---|
| RN-ALM-01 🆕 | **Permisos:**<br>• Solo **Almacén** (y dev) registra entradas y movimientos.<br>• Planners, supervisor y coordinador de palas consultan.<br>• El Gestor documental consulta el EPP de los equipos.<br>• Los técnicos solo capturan el consumo de **su** equipo en la app. | BD (RLS) |
| RN-ALM-02 🆕 | El **catálogo de Almacén es el maestro**: cada material tiene código interno (MAT-CON-0013, HER-MAN-0183…), grupo, unidad y presentación comercial. Toda cantidad va en su **unidad de control**. Un material sin unidad no se recibe ni se asigna.<br>**Fuente:** hoja CATALOGO de «PROYECTO ALMACEN 2027»: 71 materiales, todos con unidad (pza, kg, m, caja, rollos, lts) y presentación; las telas traen gramaje (UD 1200, Biaxial 600 y Triaxial 900 g/m²). **Se usa lo que trae el Excel** (usuario, 17-dic): materiales, unidades, presentaciones y gramajes; lo que no está ahí (p. ej. Biaxial 450, Triaxial 1200, la tela «Mat») deja de ofrecerse. **En Docker (alm_03, 17-dic):** los 71 materiales del catálogo con su código tal como viene; los 73 de la app conservan su historia: 31 apuntan a su material del catálogo (`merged_into_id`), 17 sin pareja dejan de ofrecerse y las 25 herramientas siguen igual. **Respuestas de Almacén (17-dic, alm_04 aplicado):** tubo y sonda de vacío son lo mismo (TUBO DE VACIO → MAT-CON-0057; la T de vacío es un conector distinto); el disco de velcro para radial es el disco de goma con velcro (→ MAT-CON-0044); Sika 800 Red (Filler) y Sika 7800 filler son productos distintos, así que FILLER (7800 U 800) de la app queda sin pareja; los guantes de nitrilo se manejan por talla **M, G o XL**, así que GUANTES NITRILO (sin talla) queda sin pareja. Quedan 33 materiales de la app ligados. **Las herramientas las registra Almacén** con código, grupo «Herramientas» y unidad desde Materiales. **Decisión del usuario (17-dic, alm_05 aplicado):** la lista de materiales es la del Excel; lo demás se eliminó. Quedan los 71 del catálogo y el **código es obligatorio**. La historia de consumos de los materiales viejos que tenían pareja pasó a su material del Excel; los que no tenían pareja (25 herramientas y 15 inactivos) se borraron con su historia (respaldo en `legacy_archive.*_pre_alm05`). Almacén da de alta las herramientas a mano, con código, grupo y unidad. | BD |
| RN-ALM-03 🆕 | **Existencias** = entradas − entregado a equipos + devoluciones ± ajustes (calculado), en **un solo almacén**. El inventario inicial se carga como una entrada. Mientras se carga, entregar más de lo que hay **se advierte**; al cerrar la carga inicial, **se bloquea** (Enrique; parámetro de negocio). | BD (trigger) |
| RN-ALM-04 🆕 | El material se asigna al **equipo del proyecto** (`project_teams`), no a una persona. La asignación puede completarse en varias entregas. | BD |
| RN-ALM-05 🆕 | Si falta material o equipo, **las planners gestionan la requisición en ODOO** y en VND solo registran su folio (único) con captura (Enrique). La entrada puede ligarse a esa requisición. | BD |
| RN-ALM-06 🆕 | El consumo se registra **por reparación**, como en el Excel de Almacén: fecha, reparador, parque, turbina, tipo de daño, número de informe, material y cantidad. Es el material que la app registra en cada daño (`repair_material_consumptions`, RN-APP-10); **no hay hoja de consumo aparte**. Confirmado por Enrique el 15-dic: se extrae de la app de campo. Solo acepta **consumibles** (consumible, sustancia, tela) y solo lo captura un integrante del equipo. Reenviar sin red **no duplica**. | App + BD |
| RN-ALM-07 🆕 | Un consumo mayor a lo disponible del equipo **se marca, no se bloquea** (QA2.5b), y avisa a Almacén y al planner. | Calculado + notificaciones |
| RN-ALM-08 🆕 | **Sin doble conteo** (QA2.5c): el material registrado en cada reparación (`repair_material_consumptions`, sin las anuladas) es la **única fuente de consumo**, para Almacén (saldo) y para Calidad (lote y caducidad). La semana es la suma de sus días. | Calculado |
| RN-ALM-09 🆕 | **Herramientas, EPP y EPC** se devuelven o se traspasan al terminar el equipo. Al cerrar el servicio se listan los pendientes (QA2.6c); un proyecto con pendientes los muestra antes de cerrarse (RN-SRV-12). | Calculado |
| RN-ALM-10 🆕 | El **sobrante** solo pasa a un equipo de **otro** proyecto, sin superar el saldo. Queda como «sobrante del proyecto anterior», distinto de «material adicional». | BD (trigger) |
| RN-ALM-11 🆕 | Una **devolución** no supera el saldo del equipo y regresa a existencias. | BD (trigger) |
| RN-ALM-12 🆕 | El control semanal usa semanas de **lunes a domingo** con número de semana y se exporta a Excel con el **formato del control que ya lleva Almacén**. Cómo se carga en ODOO queda fuera de VND (Enrique). | Calculado |
| RN-ALM-13 🆕 | Corregir un consumo ya enviado lo hace **Almacén** y queda en la bitácora (Enrique, 15-dic). | BD |
| RN-ALM-14 🆕 | Al reasignar técnicos entre servicios se muestra el material del equipo destino (RF4.8). | Calculado |
| RN-ALM-15 🆕 | El **EPP con certificado se controla por pieza**: número de serie, certificado y vigencia, y cada entrega dice qué piezas van al equipo. Al Gestor documental se le da el listado de piezas del equipo con sus certificados (Enrique). | BD |
| RN-ALM-16 🆕 | Hay **conteo físico**: la diferencia se registra como ajuste de inventario con motivo de catálogo, solo por Almacén (Enrique). | BD |
| RN-ALM-17 🆕 | **Herramientas y consumibles van por cantidad**, no por pieza.<br>• Las herramientas se ligan **al equipo** cuando tiene **más de 2 técnicos**.<br>• Con 1 o 2 técnicos quedan a cargo del **técnico que las recibe** (Enrique, 15-dic).<br>• La devolución o el traspaso sale de quien las tiene. | BD (trigger) |
| RN-ALM-18 🆕 | Cada entrega registra **quién entrega** (Almacén), **quién recibe** (técnico) y el **lote** de cada material, como el Excel de Almacén. El número de serie del EPP va por pieza (RN-ALM-15). | BD |
| RN-ALM-19 🆕 | El saldo se lleva **por equipo** (Enrique) y se puede ver **por técnico**, como hoy lo da el Excel: lo que recibió menos lo consumido en sus reparaciones. Confirmado el 15-dic. | Calculado |

**Estado de cada equipo** (calculado):

- **Sin asignar** → **Asignado** → **En consumo**.
- La marca **Excedido** aparece si el consumo supera lo disponible.
- Al terminar, el equipo queda **Cerrado**: devuelto, traspasado o con **pendientes de devolver**.

### 5.4 Rol Almacén

- **Rol:** `almacen`, en el área **Finanzas** según el mapa (junto con Compras y Facturación). No lleva sub-rol: lo que puede
  hacer lo dicen sus permisos (§1.4).
- **Permisos:**

| Módulo | Acción |
|---|---|
| Almacén: entradas y movimientos | escribir |
| Materiales (catálogo, con la unidad de control) | escribir |
| Consumo de los equipos | leer y corregir (RN-ALM-13) |
| Proyectos y equipos de proyecto | leer |
| Reportar un problema | crear (como todo el personal) |

- **Alcance:** todos los proyectos, porque el almacén es uno solo (A3).
- **Vista:** está especificada en [`ROL_ALMACEN.md`](ROL_ALMACEN.md) §7. Se agregan **Entradas** (paso 1) y **Existencias**
  (calculadas).

### 5.5 Decisiones de Enrique (15-dic-2026)

| # | Punto | Decisión | Regla |
|---|---|---|---|
| A1 | Certificados del EPP | **Por pieza**, con número de serie y certificado. | RN-ALM-15 |
| A2 | Conteo físico | Sí, con ajuste y motivo, registrado por Almacén. | RN-ALM-16 |
| A3 | Número de almacenes | **Uno solo.** | RN-ALM-03 |
| A4 | Requisición | Si falta material o equipo, **las planners** la gestionan en ODOO; en VND solo el folio. | RN-ALM-05 |
| A5 | Hoja de consumo | Se registra **por reparación**, como en el Excel que ya usan, y se extrae de la app de campo; no hay hoja diaria aparte (confirmado el 15-dic). | RN-ALM-06 |
| A6 | Herramientas | **Por cantidad**: al equipo si tiene más de 2 técnicos; si no, a cada técnico. | RN-ALM-17 |
| A7 | Exportación | Sigue el **Excel de control** que ya lleva Almacén; cómo se carga en ODOO queda fuera de VND. | RN-ALM-12 |
| A8 | Entrega sin existencia | Advertir mientras se carga el inventario inicial; después, **bloquear**. | RN-ALM-03 |

**Ajuste al diseño de `ROL_ALMACEN.md` §3:** se quita la llave única «una sola asignación inicial por equipo», porque la
asignación puede llegar en partes (paso 4).

## 6. Pendientes que cambian reglas

| Pendiente | Fuente |
|---|---|
| Control de revisión de informes que lleva hoy Calidad | Cal P5 |
| Documentación de Joveline (evidencias por cliente, formatos de checklist) | HSE RF2.1 |
| ~~App: columnas del rol del día (`role_assignments`) y de los campos de cada proceso (`process_form_fields`; ¿son los de `repair_parameters`?)~~ Respondida 17-dic: columnas y reglas en el borrador app_05. `process_form_fields` empieza vacía: la app pasa sus campos (los de `repair_parameters` usan otras claves). Títulos de Vehículo y Reemplazo de EPP: quedan como están, sin código oficial | Validación de la app, pregunta 2 (respondida) |
| ~~App: si los totales de horas son por reporte o por técnico, y si son la suma de los renglones (RN-APP-07)~~ Respondida 17-dic: totales por reporte; total = traslado + trabajo + stand by + extra + stand by fuera de jornada, sin doble conteo; horas-hombre = × technician_count | Validación de la app, pregunta 4 (respondida) |
| App: qué es `materials.blade_category` | Validación de la app, pregunta 6 (sin respuesta) |
| Ajuste de horas (RN-HRS-05): hecho en Docker (hrs_01, 17-dic). Falta que Operaciones cargue la lista de motivos en el catálogo | Revisión del 17-dic (RN-HRS-07 ya funciona) |
| Evidencias diarias de HSE (RS, PT, JSA, SV, LOTO, Cabecera; RN-HSE-04): las define el equipo de la app y entrega las tablas | Usuario, 17-dic |

### 6.1 Diferencias entre el mapa y lo decidido: resueltas con Enrique (15-dic-2026)

| # | Tema | Decisión | Regla |
|---|---|---|---|
| M1 | Semanal sin Vo.Bo. | Las planners corrigen y el semanal **vuelve a firma del cliente** antes de facturar. | RN-HRS-07 |
| M2 | Calidad en el informe de reparación | Coordinador → **Calidad** → liberación → firma del cliente, en reparación de palas. | RN-CAL-01 |
| M3 | Aprobado comercial | **OC validada y OV generada en ODOO**; el proyecto guarda el folio de la OV. | RN-SRV-13 |
| M4 | Solicitud operativa y Almacén | Aviso automático a Almacén al confirmarse el servicio; la solicitud operativa se consulta en ODOO. | RN-SRV-02 |
| M5 | Requisición | La gestionan las **planners** en ODOO; en VND solo el folio. | RN-ALM-05 |
| M6 | Candidatos | Se quedan en **SIGLAD**; el portal liga al contratado con su requisición. | RN-RH-14 |
| M7 | Quién asigna técnicos | **Supervisor junto con planners**; RH valida documentos y formaciones. | RN-PRY-10 |
| M8 | Pasos deducidos del organigrama | Asignar personal: supervisor con planners.<br>Facturar y cobrar: el gestor comercial junta lo necesario; Finanzas factura, **fuera de VND**.<br>Formación faltante: el Gestor documental coordina con RH. | RN-PRY-10, RN-HRS-07, RN-DOC-02 |
| M9 | Uniformes | Se registran **en el alta**; al iniciar un servicio no siempre hay entrega. | RN-RH-16 |

### 6.2 Puntos del Excel de Almacén y del Calendario SST: respondidos por Enrique (15-dic-2026)

Los ocho puntos quedaron respondidos; el 5 («DV») llegó después.

| # | Tema | Decisión | Regla |
|---|---|---|---|
| P1 | Registro del consumo | **Por reparación**, extraído de la app de campo; sin hoja diaria aparte. | RN-ALM-06 |
| P2 | Saldo de material | **Por equipo**, con el detalle por técnico como consulta. | RN-ALM-19 |
| P3 | Inspección vehicular | **Mensual**: HSE la captura del 1 al 6 de cada mes, no semanal. | RN-HSE-05, RN-HSE-16 |
| P4 | Zonas | **Norte y Sur**. Las visitas que el Calendario SST marca en «Istmo» quedan en Sur. Jalisco, Querétaro y Guanajuato son Norte (usuario, 16-dic; en Docker desde hse_05, 17-dic). | RN-VEH-01, RN-HSE-14 |
| P5 | Columna «DV» | Se excluye: no cuenta para el cumplimiento. | RN-HSE-04 |
| P6 | Bandas de cumplimiento | Siguen vigentes; el portal calcula la banda y propone la llamada de atención. | RN-HSE-11 |
| P7 | Evidencias diarias | RS, PT, JSA y SV en todo servicio; LOTO y maniobras solo en trabajos con energía o izaje. | RN-HSE-04 |
| P8 | Near miss | Se registran como incidente de tipo «near miss», sin contar en el TRIR. | RN-HSE-17 |

### 6.3 Tablero semanal: respondido por Operaciones (15-dic-2026)

| # | Tema | Decisión | Regla |
|---|---|---|---|
| O1 | Qué es cada renglón | Un equipo. Un proyecto puede tener más de uno: «Equipo 1» o «Equipo + líder». | RN-SRV-15 |
| O2 | «Coordinador / Planner» | No es el técnico líder: puede ir cualquiera de las coordinadoras o planners, Anny incluida. | RN-SRV-15 |
| O3 | Vehículo | Cada equipo lleva su camioneta; no se comparte. | RN-VEH-01 |
| O4 | Movilización y desmovilización | Dos fechas por equipo, aparte del inicio y término del servicio. | RN-SRV-16 |
| O5 | Informe técnico | Uno por reparación; un WTG puede tener n daños. | RN-CAL-09 |
| O6 | Incidencias | Nota semanal por equipo de la planner, con historial; si detiene el trabajo, aviso al supervisor. | RN-SRV-17 |

### 6.4 Pendientes del documento de la app: respondidos (15-dic-2026)

| # | Pendiente | Decisión | Regla |
|---|---|---|---|
| D1 | Quién marca un daño como finalizado, y cuándo | El técnico reparador, desde la app | RN-APP-04 |
| D2 | Tres columnas para datos que la app ya registra | Se agregan: comentario y encendidos del teléfono en la foto, hora de la foto del consumo | RN-APP-08, RN-APP-10 |
| D3 | Si las firmas van en un bucket propio | Sí, `signatures`, aparte de `field-photos`; falta crearlo en Supabase | RN-APP-08 |

### 6.5 Validaciones en Drive: completas (17-dic-2026)

**Reglas del portal:** las 151 están revisadas; 150 son correctas y 1 no aplica (RN-HSE-15, hospital IMSS). **App de campo:** las 10
reglas están revisadas; 9 son correctas y 1 no aplica (RN-APP-02); hay 5 de 8 preguntas respondidas.

| Fuente | Comentario o respuesta | Regla |
|---|---|---|
| Reglas | El cliente también ve la información de reparación | RN-INS-01, RN-PER-03 (per_07) |
| Reglas | El Gestor documental también vigila los cursos de cada técnico | RN-DOC-01 |
| Reglas | Cualquier integrante del equipo carga el diario y se refleja a los demás | RN-HRS-04 |
| Reglas | Las planners piden editar el diario y el semanal ya firmados. Decisión del usuario: se puede y la firma se conserva | RN-HRS-07 ⚠ |
| Reglas | En verticales con cuerdas se pide también el documento Cabecera | RN-HSE-04 |
| Reglas | Hospital IMSS: no aplica, la información falta o cambia con el tiempo | RN-HSE-15 ⛔ |
| App | La app ya no migra nada de Clever | RN-APP-02 ⛔ |
| App | El mismo técnico define cuándo termina el daño | RN-APP-04 |
| App, P1 | La app apunta a sus propias torres (`blades`) | Modelo §8 |
| App, P3 | La foto HELPER_ASSIST puede ligarse a todo (daño, hito u otro), según el caso | RN-APP-08 |
| App, P5 | Firma solo uno; los campos de técnico líder y encargado del parque le dicen al técnico quién le puede firmar | RN-APP-06 |
| App, P7 | Son 11 tipos de foto, como en Docker | RN-APP-08 |
| App, P8 | Reabre el daño el coordinador de palas | RN-APP-04 (per_07) |
