# Rol Almacén: modelo de datos y vista

Fecha: 2026-12-14 · Base de referencia: `avances-norm-db` (Docker) · Estado: **propuesta, nada aplicado**.

Fuente: `CRONOGRAMA_OPERACIONES v2.xlsx`, hoja «Matriz de Requisitos», comentarios de Jesús Enrique García Hernández
en **RF2.5** (celda G15) y **RF2.6** (G16). Cuando Enrique termine de comentar se vuelve a revisar este documento.

> **Actualización 2026-12-15:** con la respuesta P26 («registra entrada, existencias y descuenta en base al consumo de
> cada servicio»), Almacén **sí** registra entradas: se agregan `warehouse_receipts` y sus renglones y las existencias se
> calculan. El consumo diario pasa a las tablas de la app, que se agregan después. El modelo vigente está en
> [`MODELO_DATOS_PORTAL.md`](MODELO_DATOS_PORTAL.md) §6.7. El rol y la vista de este documento siguen vigentes.
>
> **Confirmado por Enrique (15-dic, 8 puntos):** el consumo se registra **por reparación** y sale de la app de campo
> (`repair_material_consumptions`, la tabla de la app que sustituye a `repair_material_usage`); ya no hay hoja de consumo diaria por equipo, así que `team_material_consumptions` (§3) y la
> pregunta 1 de §8 quedan superadas. El saldo se lleva **por equipo**, con el detalle por técnico como consulta. Ver
> [`REGLAS_DE_NEGOCIO.md`](REGLAS_DE_NEGOCIO.md) §5 y §6.2.

## 1. Lo que pide el comentario

| # | Regla (RF2.5, Enrique) |
|---|---|
| R1 | Cuando se crea un proyecto, Almacén asigna todo el material que llevará **cada equipo** del proyecto. |
| R2 | En la app, el reparador registra **cuánto ocupó por día**. |
| R3 | El portal solo refleja el **consumo semanal descontado del total asignado** (corte domingo y número de semana, RF1.7). |
| R4 | Almacén **descarga el control para exportarlo a ODOO**. |
| R5 | Si un equipo termina un proyecto y pasa a otro, su **restante pasa al nuevo**; Almacén solo agrega material nuevo. Son dos conceptos distintos: **sobrante del proyecto anterior** y **material adicional cargado**. |
| R6 | RF2.6 (entrega y devolución de herramientas, EPP y EPC): «se resuelve con lo que se trabaje en RF2.5». |

Criterios de prueba que siguen vigentes: QA2.5b (consumo mayor a lo entregado se **marca**), QA2.5c (el consumo del
informe de reparación y el del diario **no se suman dos veces**), QA2.6c (al cerrar el servicio se listan las
herramientas pendientes de devolver).

## 2. Respuesta corta: ¿se agregan tablas?

**Sí: 5 tablas nuevas**, más 1 columna y 2 categorías en `materials`.

- Se reutilizan `materials`, `project_teams` (110 equipos), `project_technicians` (ya liga técnico ↔ equipo),
  `projects_backoffice`, `collaborators`, `staff_members`, `notifications` y `audit_logs`.
- **No** se crea una tabla de existencias del almacén: el inventario vive en ODOO y Almacén le exporta el control.
- **No** se guardan saldos ni el semanal: se calculan (vistas).

## 3. Tablas nuevas

Notación: **PK** llave primaria · **FK** foránea · **UQ** única · *calculado* = no se guarda.

| Tabla | Columnas | Notas |
|---|---|---|
| `measurement_units` | **PK** code · name **UQ** | Catálogo de unidades: pza, par, juego, kit, caja, rollo, m, g, kg, ml, l, cubeta, cartucho, tubo. Hoy `repair_material_usage` trae ~90 escrituras distintas («lijas», «lainaz», «mts»…). |
| `team_material_movements` | **PK** id · kind · from_team_id **FK** → project_teams · to_team_id **FK** → project_teams · moved_on · recorded_by **FK** → staff_members · notes · created_at | Encabezado de cada entrega de Almacén. `null` en origen o destino = almacén. **UQ** (to_team_id) donde kind = asignación: una sola asignación inicial por equipo; lo que sigue es adicional. |
| `team_material_movement_items` | **PK** (movement_id, material_id) · quantity > 0 | Renglones: qué material y cuánto. |
| `team_material_consumptions` | **PK** id · team_id **FK** → project_teams · consumed_on · recorded_by **FK** → collaborators · client_uuid **UQ** · device_recorded_at · synced_at · created_at · **UQ** (team_id, consumed_on) | Hoja de consumo del día que manda la app (R2). `client_uuid` evita duplicados al reintentar sin red. |
| `team_material_consumption_items` | **PK** (consumption_id, material_id) · quantity > 0 | Cuánto se usó de cada consumible ese día. |

**Tipos de movimiento** (`kind`; un CHECK obliga a que origen y destino concuerden):

| kind | Origen → destino | Concepto de Enrique |
|---|---|---|
| `asignacion` | almacén → equipo | Material asignado al crear el proyecto (R1) |
| `adicional` | almacén → equipo | Material adicional cargado (R5) |
| `sobrante` | equipo → equipo de **otro** proyecto | Sobrante del proyecto anterior (R5) |
| `devolucion` | equipo → almacén | Devolución de herramientas, EPP, EPC o sobrante (R6) |

**Cambios en `materials`:**

- `unit` **FK** → measurement_units (la columna se llama `unit`, como la pide la app de campo): la unidad de control del almacén. Depende del material (3FN), así que no se
  repite en cada movimiento ni en cada consumo, y todo se suma en la misma unidad.
- Categoría: se agregan `ppe` (EPP durable: casco, arnés) y `cpe` (EPC). El EPP desechable (overol desechable, guantes de
  nitrilo) sigue como `consumable`, como hoy.
- «Se devuelve» = categoría `tool`, `ppe` o `cpe`. Es *calculado*: no lleva columna.

**Por qué encabezado + renglones:** el equipo, la fecha y quién registró son del evento, no de cada material. En una
sola tabla se repetirían en cada renglón (2FN/3FN). Es el mismo patrón que el resto del modelo (informe → versiones,
plantilla → ítems).

## 4. Lo que se calcula (vistas, sin tablas)

| Dato | Cómo |
|---|---|
| Saldo por equipo y material | recibido (asignación + adicional + sobrante recibido) − enviado (sobrante enviado + devolución) − consumido. |
| Excedido (QA2.5b) | saldo < 0. **Se marca, no se bloquea:** la captura de campo no se pierde. |
| Control semanal (R3, R4) | Semana ISO, de lunes a domingo (corte domingo, Enrique en RF1.7): consumo de la semana, acumulado y restante. La descarga para ODOO es esta vista. |
| Pendientes de devolver (QA2.6c) | Herramientas, EPP y EPC con saldo > 0 en equipos de proyectos cerrados. |
| Sin doble conteo (QA2.5c) | El saldo descuenta **solo** el consumo diario. `repair_material_usage` (por daño, con lote y caducidad) es trazabilidad de Calidad y no se resta. |

## 5. Reglas en la base

- Un traspaso de sobrante o una devolución no puede superar el saldo del equipo de origen (trigger con mensaje claro).
- El sobrante solo va a un equipo de **otro** proyecto.
- El consumo solo acepta consumibles (`consumable`, `substance`, `fabric`).
- Un material sin unidad no se puede asignar.
- Todas las tablas nuevas con trigger de `audit_logs` (quién, cuándo, valor anterior y nuevo).

**RLS propuesta:**

| Tabla | Leer | Escribir |
|---|---|---|
| `measurement_units` | personal interno | dev |
| Movimientos (+ renglones) | almacén, dev, planners, supervisor, coordinador de palas | almacén, dev |
| Consumos (+ renglones) | lo mismo + el técnico de **su** equipo | técnico de su equipo (app); corrección: almacén y dev |

El técnico se reconoce por `project_technicians` (colaborador ↔ equipo). Hoy cuenta y colaborador se cruzan por correo.
Lo firme es la liga cuenta ↔ persona, que la app de campo fijó en `collaborators.user_id` (ver `MODELO_DATOS_PORTAL.md` §4).

## 6. Rol ALMACEN

| Pieza | Propuesta |
|---|---|
| Rol fino (`role_key`) | `almacen` · etiqueta «Almacén» · categoría «Administrativo» |
| Cómo se maneja | Con el manejo de roles de [`REGLAS_DE_NEGOCIO.md`](REGLAS_DE_NEGOCIO.md) §1.4: rol `almacen` en el catálogo y sus permisos en `role_permissions` (permisos en §5.4 de ese documento). **Sin sub-rol.** |
| Solo si se construye antes de la migración de roles | Puente: `management` con un sub-rol `warehouse` que solo abre **Materiales**. Con `administrative` abriría 7 registros. Se retira en el paso 4 de la migración. |
| Puesto | `ENCARGADO DE ALMACEN` (ZONA EPI) → `almacen` en `job_position_roles`. VND GROUP no tiene puesto de almacén; hoy nadie ocupa estos puestos. |
| Base (solo el puente) | enum `management_sub_role_enum` + `warehouse`; `coarse_role_of_key`, `coarse_sub_role_of_key`, `default_role_key` y `update_user_role` (hoy solo acepta administrative, hr o quality); CHECK de `job_position_roles`. Con la migración nada de esto hace falta: basta dar de alta el rol y sus permisos. |
| Front | `catalog.js` (ROLE_KEYS, ROLE_LABELS, permisos `warehouse:read/write` y `catalogs:materiales`, LEGACY_BY_KEY, ADMIN_CATEGORY_KEYS, MANAGEMENT_BY_SUBROLE), `navigation.js` (hub Almacén), `panelSections.js`, `roleLabel.js`, `literals.en.json`. |
| Lectura para otros | planner palas, planner mantenimiento, supervisor y coordinador de palas: `warehouse:read` (hoy los planners concentran el consumo en Excel). |

**Observación de auditoría (ya existe, no la crea este cambio):** `update_user_role` deja a cualquier `management`
cambiar el rol de otras cuentas (usa `is_admin()`). Almacén lo heredaría, igual que hoy comercial y gestor documental. Si
no debe, se restringe por rol fino en un cambio aparte.

## 7. Vista (especificación UX)

Hub nuevo **Almacén** en el menú, con tres apartados.

### 7.1 Material por equipo (`/almacen/equipos`, apartado inicial)

- **Filtros arriba:** proyecto (selector con búsqueda) · estado (activos / cerrados) · semana (número, lunes a domingo).
- **Por proyecto, una tarjeta por equipo:** nombre, líder y técnicos del equipo y fechas del proyecto.
- **Tabla de la tarjeta:** Material · Unidad · Asignado · Sobrante recibido · Adicional · Consumo semana · Consumo
  acumulado · Restante · Estado. Los números van alineados a la derecha con su unidad.
- **Chips de estado** (`RoleChip`/`Pill` existentes, siempre con texto e ícono, no solo color): «Sin asignar» (equipo nuevo),
  «Excedido» (saldo negativo), «Por devolver» (herramienta, EPP o EPC en proyecto cerrado).
- **Acciones por equipo:**
  - `BTN_PRIMARY` **Asignar material**: solo si el equipo aún no tiene asignación.
  - `BTN_SECONDARY` **Material adicional**.
  - `BTN_SECONDARY` **Pasar sobrante a otro proyecto**.
  - `BTN_SECONDARY` **Registrar devolución**.

**Diálogos:**

| Diálogo | Contenido |
|---|---|
| Asignar material / Material adicional | Renglones: material (buscador del catálogo que muestra su unidad) y cantidad. «Agregar renglón». Valida cantidad > 0 y que el material no se repita. Confirmar muestra el resumen. |
| Pasar sobrante | 1) Proyecto destino y equipo (solo equipos de otros proyectos). 2) Tabla precargada con el restante de cada material; se puede bajar, no subir. 3) Confirmar. Al terminar ofrece «¿Agregar material adicional al equipo nuevo?». |
| Registrar devolución | Tabla precargada con el restante; herramientas, EPP y EPC primero. |

### 7.2 Control semanal (`/almacen/semanal`)

- Selector de semana (número de semana y rango lunes–domingo) y filtros de proyecto y equipo.
- Tabla: Proyecto · Equipo · Material · Unidad · Consumo de la semana · Acumulado · Restante.
- `BTN_PRIMARY` **Descargar para ODOO** (archivo con el formato que defina Almacén; ver pregunta 4).
- Vacío: «Sin consumos registrados en la semana N».

### 7.3 Pendientes de devolver (`/almacen/pendientes`)

- Herramientas, EPP y EPC con restante en proyectos cerrados.
- Columnas: Proyecto (fecha de cierre) · Equipo · Líder · Material · Cantidad · Días desde el cierre.
- Acciones: Registrar devolución · Pasar a otro proyecto.

### 7.4 Mi panel del rol

| Bloque | Contenido |
|---|---|
| «Requiere tu atención» | Equipos sin material asignado (proyectos nuevos) · Consumos que superan lo asignado. |
| «Seguimiento» | Consumo de la semana. |

Planners, supervisor y coordinador de palas ven «Material por equipo» **sin botones de acción** (pestaña «Material» en
el detalle del proyecto).

### 7.5 Estados y accesibilidad

- **Estados:** cargando (filas esqueleto), vacío («Este proyecto aún no tiene equipos»), error (mensaje y «Reintentar»),
  éxito (toast «Material asignado a Equipo 1»).
- **Tablas:** encabezados con `<th scope>`.
- **Diálogos:** foco atrapado y cierre con Esc; todo se opera con teclado.
- **Avisos:** los toasts usan `aria-live`.
- **Contraste:** AA en modo claro y oscuro, con los tokens existentes.

### 7.6 App de campo (Kotlin, fuera del portal; referencia)

La app tiene una pantalla «Consumo del día» del equipo:

- Muestra los consumibles asignados al equipo con su restante.
- El técnico captura cuánto usó hoy.
- La hoja se guarda sin red y se sincroniza con `client_uuid`.

## 8. Preguntas para Enrique (no frenan el borrador)

| # | Pregunta | Propuesta mientras tanto |
|---|---|---|
| 1 | ¿El consumo lo registra una hoja por equipo y día o una por cada reparador? | Una por equipo y día (como las horas, que carga el técnico líder). |
| 2 | ¿Quién corrige un consumo ya enviado? | Almacén; queda en `audit_logs`. |
| 3 | Herramientas: ¿control por cantidad en el equipo o por pieza con número de serie? QA2.6b habla de «dos técnicos a la vez». | Por cantidad en el equipo (lo que dice R6). Si se quiere por pieza, eso va a `equipment` (RH/HSE). |
| 4 | ¿Qué formato pide ODOO para importar? ¿Los materiales tienen referencia interna de ODOO? | Si la tienen: `materials.odoo_ref` **UQ**. |
| 5 | Si un equipo termina y no pasa a otro proyecto, ¿el sobrante regresa al almacén o se queda con el equipo? | Devolución a almacén. |
| 6 | ¿Almacén define la unidad de control de los 73 materiales? | Sí, desde el catálogo de Materiales. |
| 7 | ¿Hay almacenista en VND GROUP? Hoy solo ZONA EPI tiene «ENCARGADO DE ALMACEN». | Crear el puesto cuando exista. |

## 9. Siguiente paso

1. Borrador `supabase/proposals/ops_01_almacen_rol_y_material_por_equipo.sql`: rol, sub-rol, 5 tablas, vistas y RLS.
2. Prueba `docker/local-db/tests/19_ops_01_almacen.sql` con RLS real, revertida.
3. Aprobación, aplicar en `avances-norm-db` y después el front.
