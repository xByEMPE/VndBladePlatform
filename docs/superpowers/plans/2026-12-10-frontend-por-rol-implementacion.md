# Front-end por rol (I0–I3) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Que cada rol vea su menú por hubs, sus rutas protegidas por permiso, "Mi panel", la lista, el asistente y el detalle de Proyectos, todo corriendo contra la BD Docker y con "En desarrollo" donde aún no hay datos.

**Architecture:** Permisos `modulo:accion` (catálogo temporal) → `PermissionsProvider` (rol real + "Ver como") → menú, guards y secciones del panel leen solo permisos. Cada módulo con datos tiene un repositorio (`VITE_DATA_SOURCE_<MODULO>=supabase|mock`; Docker usa `supabase` = gateway local `:54341`). Pantallas sin datos reales usan el componente `InDevelopment`. Plantillas de página delgadas componen los componentes UI existentes.

**Tech Stack:** React 18 + Vite, Tailwind con tokens VINDGROUP, Radix (`dialog`, `tabs`, `popover`), react-router, react-i18next (`tx()` + `literals.en.json`), supabase-js apuntando a PostgREST local, Vitest + Testing Library.

**Spec:** `docs/mockups/2026-12-10/spec-frontend-por-rol.md` (fuente de verdad) · `docs/mockups/2026-12-10/plan-de-trabajo.md` §4 y §7 · mockups `docs/mockups/2026-12-10/*.dc.html` (solo lectura; la matriz de menú está en la constante `A` de `SideNav.dc.html`).

## Global Constraints

- **No tocar** `src/components/Header.jsx` ni `src/components/layout/UserProfile.jsx`. No BD/RLS/migraciones, no Kotlin, no `supabase/`.
- **Todo en Docker:** `npm run dev:docker` → http://localhost:5174 (`.env.docker`). Nunca pedir ni pegar llaves por chat. Filas de prueba insertadas en Docker se borran al terminar la prueba.
- **Colores:** solo tokens/clases existentes (`src/index.css`, `tailwind.config.js`, `src/lib/classes.js`). Cero hex/rgb en componentes (lo vigila `src/test/no-raw-colors.test.js`). Chips y botones: reutilizar `RoleChip`, `StatusPill`, `BTN_*` por color (sin `bg-info` sólido). Si se agrega una clase de color translúcido: `npm run light:tints`.
- **i18n:** todo texto visible por `tx("…")` con su entrada en `src/i18n/literals.en.json`; los componentes con `tx()` llaman `useTranslation()` para re-renderizar; el test guardia `src/i18n/new-modules-i18n.test.js` debe seguir verde.
- **A11y WCAG 2.1 AA:** foco con `FOCUS_RING`, estado nunca solo por color, tablas con `<th scope>`, mensajes de autosave/errores en `aria-live="polite"`, diálogos Radix con foco atrapado.
- **5 estados por pantalla:** cargando (skeleton con la forma final), vacío (`EmptyState`), error (banner `error-*` + reintentar, conserva datos previos), sin permiso (`ForbiddenPage`), sin conexión (banner; formularios siguen guardando local).
- **Reutilizar antes de crear:** `PageHeader`, `BentoCard`, `StatusPill`, `RoleChip`, `EmptyState`, `Pagination`, `SearchField`, `ProgressBar`, `KpiMetric`, `Overline`, `src/components/ui/{dialog,tabs,popover}.jsx`, `useSelectableStaff`, `getVisibleRegistries`, `FOCUS_RING`.
- **Datos personales:** al leer `collaborators` seleccionar columnas explícitas (nunca `*`; nunca CURP/NSS/RFC).
- **Cierre de cada iteración:** `npm run lint && npm run test -- --run && npm run build` y `npm audit --audit-level=high`. Hoy fallan por entorno (error "Invalid supabaseUrl", no del código) `src/pages/wtg-generator.test.jsx` y `src/components/ui/portal-kit.test.jsx`: se reportan, no se ocultan.
- **Git:** rama nueva `feat/frontend-por-rol` desde la rama base que se confirme; commits como `git -c user.name=dannymxm-24 -c user.email=programacion@bo.vindgroup.com.mx commit`; nada de `git add -A` (hay archivos de otros trabajos); sin push ni PR. Espera la revisión del usuario entre iteraciones.

## Estado del entorno Docker (verificado 2026-12-10)

- `avances-local-db` estaba caído (código 255); ya se levantó y quedó `healthy` (85 tablas en `public`). Gateway `127.0.0.1:54341` y PostgREST arriba. Login local de dev: `dev.local@vindgroup.test` (rol dev ⇒ `ti_lead`).
- Esta BD **no** es la normalizada (`avances-norm-clone` está detenido y no se usa).
- **Datos reales que ya alimentan pantallas:** `projects_backoffice` (823; estados `finalizado` 668, `en_ejecucion` 81, `programado` 59, `planificacion` 7, `cancelado` 6, `rechazado` 1, `pausado` 1; 250+ vienen de Salvacon por `legacy_system='salvacon'`), `services` (con `category`), `wind_farms`, `companies`, `project_technicians` (2 388, ~3 por proyecto), `project_teams`, `collaborators`, `staff_members`, `repair_damages` (1 208: `finalizado`/`en_proceso`, con `project_id`).
- **No existen** tablas de reportes diarios/semanales, horas, ciclo de vida con transiciones, checklist documental, HSE, cursos, tickets, notificaciones, KPI de calidad ni `role_permissions`. Esas pantallas muestran `InDevelopment`. La lista de tablas nuevas se entrega al final (Task F).
- Las cuentas (`staff_members`) **no están enlazadas** con `collaborators`: "mis proyectos" del reparador/auxiliar se resuelve por coincidencia de correo (`collaborator_emails`) y, si no hay coincidencia (o en "Ver como"), muestra vacío con explicación.

## Decisiones propias de este plan

Confirmadas por el usuario (2026-12-10): **1** (solo "En desarrollo") y **7** (panel de TI con tickets/incidencias). Storage (`storage_prefixes`, funciones de storage, `legacy.id_map`) no se replica en Docker. Las decisiones 2–6 y 8–9 siguen vigentes salvo que el usuario indique lo contrario.

1. **Sin fixtures de pantalla (confirmada):** donde no hay datos se muestra `InDevelopment`; no se construyen `HoursTable`, `PhotoGallery`, `FileDropzone`, `MonthGrid`, `NotificationBell` ni `GridTemplate` (quedan para I4+). Lo que convenga agregar a la BD para que se refleje se lista en la Task F y se revisa al final.
2. **Mapeo estado real → ciclo de vida** (`projectLifecycle.js`): `planificacion`→Planeación, `programado`→Programado (grupo Planeados), `en_ejecucion`→En ejecución, `pausado`→Pausado, `finalizado`→Concluido (Cerrado si es Salvacon), `cancelado`/`rechazado`→aparte, en el grupo Concluidos.
3. **Línea de servicio** desde `services.category`: `Servicios de palas`→Palas; el resto (`Mantenimiento`, `Servicios de verticales`, `Supervisión`)→Mantenimiento. Es suposición; se ajusta en un solo lugar (`serviceLine()`).
4. **Avance** (medida del spec: unidades concluidas ÷ unidades asignadas; por reparación para servicios de reparación de palas, por máquina para el resto, a confirmar en I3): hoy solo hay datos reales para proyectos de reparación (`repair_damages` `finalizado` ÷ total por `project_id`); el resto muestra "En desarrollo" y el avance por máquina queda en la Task F.
5. **"Horas ayer · semana"** no tiene datos: columna con "—".
6. **Aprobar/Rechazar** (comercial) abre sus diálogos y valida el motivo, pero no escribe en BD: avisa "En desarrollo" (no se alteran aprobaciones reales).
7. **Panel de TI (confirmada):** `ti_lead`/`ti_dev` ven en `/` dos pestañas: **Mi panel** con "Tickets urgentes" (cola de atención) y el conteo de incidencias de la aplicación (abiertas, urgentes, resueltas del mes), hoy en "En desarrollo" porque no existe tabla de tickets; y **Mapa de proyectos** con el `DashboardPage` actual, para no perder lo que usan hoy. Los demás roles ven su panel nuevo. Las rutas existentes (`/progress`, `/projects`, `/reports-portal`, `/capture`, `/wtg-generator`, `/avances`, `/settings`) se conservan con su guard actual.
8. **Sin insignias numéricas** en el menú (no hay fuente de datos).
9. **Sin "Exportar a Excel"** en la lista de Proyectos (no está en la decisión 6 y no hay librería Excel).

## Review Focus

1. **"Ver como" hacia un rol sin permiso para la URL actual** → `ForbiddenPage` con el rol de la vista previa y `Salir` funcional; no crash ni redirección en bucle. (T0.2, T0.3)
2. **Personal sin sub-rol o rol desconocido** (p. ej. `management` con `sub_role=null`) → sin permisos más allá de `/`; nunca el de un rol superior. (T0.1)
3. **Proyectos con campos nulos** (sin cliente, parque, servicio, supervisor, técnicos; 676 sin `service_category`) → "—", sin excepciones. (T2.2, T2.4)
4. **Búsqueda con caracteres de PostgREST** (`,` `(` `)` `%` `*`) → escapados; no rompe el `or(...)`. (T2.1)
5. **Borrador del asistente corrupto, de otra versión o `localStorage` que lanza** → se ignora y el asistente arranca limpio; el indicador dice "Sin guardar en este equipo". (T1.4, T2.3)
6. **Detalle con `:id` inexistente o no-UUID, o `:tab` inválida** → estado "no encontrado" (no skeleton infinito). (T2.4)

---

## Archivos (mapa)

**Crear**
- `src/lib/permissions/catalog.js`, `.test.js` · `src/contexts/PermissionsContext.jsx`, `.test.jsx`
- `src/components/auth/PermissionGuard.jsx`, `ForbiddenPage.jsx` · `src/components/ReportProblemButton.jsx`
- `src/config/navigation.js` (hubs) · `src/config/appRoutes.jsx` (rutas del spec)
- `src/components/layout/ViewAsBar.jsx`, `RolePreviewSwitcher.jsx`
- `src/components/templates/{ListTemplate,DetailTemplate,WizardTemplate,DashboardTemplate,ReviewQueueTemplate,TreeBrowserTemplate}.jsx`
- `src/components/feedback/{PageState,Skeleton,OfflineBanner,InDevelopment}.jsx` · `src/hooks/useOnlineStatus.js`
- I1: `src/components/ui/{FilterBar,ServiceLineBadge,LifecycleStepper,AutosaveIndicator,AttentionQueue,ApprovalBar,RejectReasonDialog,AvatarStack}.jsx` · `src/hooks/useAutosaveDraft.js` · `src/pages/dev/ComponentGalleryPage.jsx`
- I2: `src/data/repositories/projectsRepository.js` (+ `projectLifecycle.js`, `projectCode.js`) · `src/pages/operations/projects/{ProjectsListPage,ProjectWizardPage,ProjectDetailPage}.jsx` + subcomponentes
- I3: `src/pages/panel/MyPanelPage.jsx`, `panelSections.js`, `sections/*.jsx`
- Docs: sección nueva en `docs/PENDIENTES_BACKEND.md`

**Modificar**
- `src/components/layout/SideNav.jsx` (hubs + selector "Ver como" + botón Reportar problema), `AppShell.jsx` (franja ViewAsBar), `src/App.jsx` (provider + rutas), `src/i18n/literals.en.json`.

Cada tarea cierra con un commit. Nombres de tests entre comillas son el criterio de aceptación.

---

# I0 — Fundaciones

### Task 0.1: Catálogo de permisos y matriz rol → secciones

**Files:**
- Create: `src/lib/permissions/catalog.js`
- Test: `src/lib/permissions/catalog.test.js`

**Interfaces:**
- Produces:
  - `ROLE_KEYS: readonly string[]` = `ti_lead, ti_dev, planner_palas, planner_mtto, supervisor, coord_palas, comercial, gestor_doc, quality, hse, hr_admin, repairer, auxiliar, client` (los nombres `ti_lead`, `hr_admin`, `quality`, `repairer`, `client` son los del spec; los ids del mockup `ti_lider`, `rh`, `calidad`, `reparador`, `cliente` se traducen a estos en el test de la matriz)
  - `ROLE_LABELS: Record<roleKey, string>` (textos en español, pasan por `tx()` al mostrarse)
  - `roleKeyFor(role: string|null, subRole: string|null): roleKey|null` — mapeo del spec: `dev`→`ti_lead`; `management/administrative`→`supervisor`; `management/hr`→`hr_admin`; `management/quality`→`quality`; `technician`→`repairer`; `client`→`client`; cualquier otro, incluido `management` sin sub-rol → `null`.
  - `permissionsFor(roleKey|null): string[]` (`null` → `[]`)
  - `can(perms: string[], perm: string): boolean`
  - `SECTION_PERMISSIONS`: el permiso exigido por cada sección (ids de `SideNav.dc.html`: `proyectos`→`projects:read`, `gantt`→`planning:read`, `reportes`→`field_reports:read`, `revision`→`repair_reviews:approve` (cliente: `repair_reviews:read_published`), `insp`→`inspections:read`, `campo`→`repairs:capture`, `aprob`→`projects:approve_commercial`, `docpend|docveh|doccol|drive`→`documents:read`, `cal*`→`quality:read`, `hse*`→`hse:read` (`docveh` también `vehicles:read` para hse), `rhcol|rhcap|rhveh`→`hr:read`, catálogos→`catalogs:<id>:read`, `tickets`→`tickets:manage`, `aprobaciones`→`changes:approve`, `auditoria`→`audit:read`).

- [ ] **Step 1: Write the failing tests** en `catalog.test.js`:
  - `"matriz: para cada uno de los 14 roles, las secciones visibles son exactamente las de la constante A de SideNav.dc.html"` — copiar `A` del mockup como fixture dentro del test y comparar con `Object.keys(SECTION_PERMISSIONS).filter(id => can(permissionsFor(role), SECTION_PERMISSIONS[id]))`.
  - `"roleKeyFor: mapeo del spec"` (6 casos) y `"roleKeyFor: management sin sub-rol, rol vacío o desconocido → null"`.
  - `"permissionsFor(null) → []"`; `"ti_dev tiene los mismos permisos de lectura/escritura que ti_lead salvo changes:approve"`; `"los formatos son modulo:accion"` (regex `^[a-z_]+(:[a-z_]+)+$`).
- [ ] **Step 2: Run** `npx vitest run src/lib/permissions/catalog.test.js` → FAIL (módulo no existe).
- [ ] **Step 3: Implement** el catálogo con `Object.freeze`; `permissionsFor` se construye desde una tabla rol → lista (espejo de `plan-de-trabajo.md` §4: planners con `projects:write` y `scope:line` no aplica aquí; el filtro por línea vive en la pantalla).
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `feat(permisos): catálogo temporal de permisos y matriz rol→secciones`.

### Task 0.2: PermissionsProvider y "Ver como rol"

**Files:**
- Create: `src/contexts/PermissionsContext.jsx`
- Test: `src/contexts/PermissionsContext.test.jsx`

**Interfaces:**
- Consumes: `roleKeyFor`, `permissionsFor`, `can` (T0.1); `getCurrentUserRole`, `getCurrentSubRole` de `@/utils/userManagement` (mockeados en el test).
- Produces: `<PermissionsProvider>`; `usePermissions(): { loading, realRoleKey, effectiveRoleKey, permissions: string[], can(perm): boolean, canPreview: boolean, previewRoleKey: string|null, startPreview(roleKey), stopPreview() }`. `canPreview` solo si `realRoleKey` ∈ {`ti_lead`,`ti_dev`}. La vista previa se guarda en `sessionStorage` (`vnd-view-as`) dentro de `try/catch`. Solo afecta la UI.

- [ ] **Step 1: Write the failing tests:** `"sin sesión de TI no hay vista previa: startPreview no cambia el rol efectivo"`; `"ti_lead: startPreview('planner_palas') cambia effectiveRoleKey y permissions, no realRoleKey"`; `"stopPreview restaura el rol real"`; `"el valor de sessionStorage inválido o ajeno a ROLE_KEYS se ignora"`; `"sessionStorage que lanza no rompe el provider"`.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** `PermissionsProvider` (carga rol y sub-rol una vez; reacciona a `onRoleChange` como `useRolePermissions`) y `usePermissions`.
- [ ] **Step 4: Run** → PASS. **Step 5: Commit** `feat(permisos): PermissionsProvider con "Ver como rol" solo para TI`.

### Task 0.3: PermissionGuard, ForbiddenPage y ReportProblemButton

**Files:**
- Create: `src/components/auth/PermissionGuard.jsx`, `src/components/auth/ForbiddenPage.jsx`, `src/components/ReportProblemButton.jsx`
- Test: `src/components/auth/permission-guard.test.jsx`

**Interfaces:**
- Consumes: `usePermissions` (T0.2), `ROLE_LABELS`, `Dialog` de `@/components/ui/dialog`.
- Produces: `<PermissionGuard permission: string|string[] (cualquiera) children>`: `loading` → skeleton; sin permiso → `<ForbiddenPage/>`; con permiso → `children`. `<ForbiddenPage/>` muestra el título, el **rol actual** (`RoleChip`) y `<ReportProblemButton/>`. `<ReportProblemButton variant?: 'button'|'menu'>` abre un diálogo con textarea (obligatoria) y captura ruta (`useLocation`) y rol efectivo; al enviar guarda en `localStorage` (`vnd-problem-reports`, `try/catch`) y muestra toast "Guardado en este equipo". (Tickets reales: Task F.)

- [ ] **Step 1: Write the failing tests:** `"con permiso renderiza children"`; `"sin permiso muestra 403 con el rol actual y el botón Reportar problema"`; `"en vista previa el 403 muestra el rol de la vista previa"`; `"Reportar problema: sin texto no envía y muestra error aria-live; con texto guarda ruta y rol"`; `"acepta lista de permisos (any)"`.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `feat(permisos): PermissionGuard, ForbiddenPage y Reportar problema`.

### Task 0.4: Menú por hubs

**Files:**
- Create: `src/config/navigation.js`
- Modify: `src/components/layout/SideNav.jsx`
- Test: `src/config/navigation.test.js`; actualizar `src/components/layout/sidenav-registries.test.jsx`

**Interfaces:**
- Consumes: `SECTION_PERMISSIONS`, `can`; `ADMIN_REGISTRIES`/`getVisibleRegistries` (ids reales: `fabricantes`, `componentes`, `cliente`, `materiales`, `rh`, `servicios`).
- Produces: `HUBS` (orden: Operaciones, Comercial, Documentación, Calidad, HSE, Recursos Humanos, Catálogos, TI; cada ítem `{ id, to, label, icon, permission }` con las rutas de la tabla "Rutas" del spec; Operaciones conserva además los ítems existentes `/`, `/progress`, `/reports-portal`, `/projects`, `/capture`, `/wtg-generator` con sus permisos de inspecciones); `getVisibleHubs(permissions: string[], registryIds: string[]): Hub[]` — oculta ítems sin permiso y hubs vacíos; Catálogos sale de `ADMIN_REGISTRIES` ∩ `registryIds` ∩ permiso `catalogs:<id>:read`.
- Reglas de la decisión 1: **un solo hub ⇒ menú plano** (sin encabezado); el hub de la ruta activa abre solo; con ≤3 hubs visibles todos abiertos, con más solo el activo; "Mi panel" siempre primero.

- [ ] **Step 1: Write the failing tests:** `"getVisibleHubs: sin permisos no devuelve hubs"`; `"cliente ve solo Operaciones"`; `"hse ve solo Operaciones (lectura) y HSE, no Comercial ni TI"`; `"ti_lead ve los 8 hubs"`; `"un hub sin ítems permitidos no aparece"`; en SideNav (Testing Library con `PermissionsProvider` mockeado): `"con un solo hub el menú es plano (sin botón de hub)"`, `"el hub de la ruta activa abre solo y marca aria-current"`, `"el hub se colapsa con su botón (aria-expanded)"`.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement** y refactorizar `SideNav` para consumir `getVisibleHubs`; conservar `aria-label`, `collapsed`, animación y `FOCUS_RING`. **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `feat(menu): menú lateral por hubs según permisos`.

### Task 0.5: Estados de página y "En desarrollo"

**Files:**
- Create: `src/components/feedback/{Skeleton,PageState,OfflineBanner,InDevelopment}.jsx`, `src/hooks/useOnlineStatus.js`
- Test: `src/components/feedback/feedback.test.jsx`

**Interfaces:**
- Produces: `<Skeleton className lines? />`; `<PageState status: 'loading'|'empty'|'error'|'forbidden'|'ready' skeleton: ReactNode empty: ReactNode onRetry? error?: string>` (render del estado o de `children`; error con `role="alert"` y botón Reintentar); `useOnlineStatus(): boolean`; `<OfflineBanner/>` (`role="status"`, solo sin conexión); `<InDevelopment title? description? compact?/>` con texto "Esta sección se está desarrollando" (`BentoCard` + ícono, `role="status"`).

- [ ] **Step 1: Write the failing tests:** un test por estado de `PageState`; `"error conserva children previos cuando se pasa keepPrevious"`; `"OfflineBanner aparece al disparar el evento offline"`; `"InDevelopment es accesible y traducido"`.
- [ ] **Step 2–4:** red → implementar → green. **Step 5: Commit** `feat(ui): estados de página y componente En desarrollo`.

### Task 0.6: Plantillas de página

**Files:**
- Create: `src/components/templates/{ListTemplate,DetailTemplate,WizardTemplate,DashboardTemplate,ReviewQueueTemplate,TreeBrowserTemplate}.jsx`
- Test: `src/components/templates/templates.test.jsx`

**Interfaces:** cada plantilla es composición de slots sobre `PageHeader`/`BentoCard`:
- `ListTemplate({ header: PageHeaderProps, filters, banner, children })`
- `DetailTemplate({ header: ReactNode, stepper, tabs: {id,label,badge?}[], activeTab, onTab, aside, children })` (usa Radix `tabs`, `aria-selected`, flechas)
- `WizardTemplate({ steps: {id,label}[], current, onStep, summary, autosave, onBack, onNext, nextLabel, children })` (lista numerada con `aria-current="step"`)
- `DashboardTemplate({ header, attention, children })` — "Requiere tu atención" primero
- `ReviewQueueTemplate({ queue, selectedId, onSelect, preview, actions })`
- `TreeBrowserTemplate({ tree, breadcrumbs, children })`
`GridTemplate` queda para I5 (decisión 1).

- [ ] **Step 1: Write the failing tests:** por plantilla, `"renderiza todos sus slots"` + A11y clave (`DetailTemplate`: pestañas navegables por flechas; `WizardTemplate`: paso actual con `aria-current`, Atrás deshabilitado en el paso 1).
- [ ] **Step 2–4:** red → implementar → green. **Step 5: Commit** `feat(ui): plantillas de página (List, Detail, Wizard, Dashboard, ReviewQueue, TreeBrowser)`.

### Task 0.7: "Ver como": selector, franja y rutas

**Files:**
- Create: `src/components/layout/RolePreviewSwitcher.jsx`, `src/components/layout/ViewAsBar.jsx`, `src/config/appRoutes.jsx`
- Modify: `src/components/layout/SideNav.jsx` (selector arriba + `ReportProblemButton variant="menu"` al pie), `src/components/layout/AppShell.jsx` (franja debajo del header), `src/App.jsx` (envolver con `PermissionsProvider`; registrar `appRoutes`)
- Test: `src/components/layout/view-as.test.jsx`, `src/config/appRoutes.test.jsx`

**Interfaces:**
- `<RolePreviewSwitcher/>`: `<select>` accesible con los 14 roles; solo se renderiza si `canPreview`.
- `<ViewAsBar/>`: `role="status"`, "Viendo como: <rol> · Salir" (botón `stopPreview`); solo con vista previa activa; vive en `AppShell` (no en `Header`).
- `appRoutes`: arreglo `{ path, permission, element }` con todas las rutas del spec (§Rutas) excepto las existentes. `element` por defecto `<InDevelopment/>` dentro de `ListTemplate` con el título de la sección; `/operaciones/proyectos*` se sustituye en I2 y `/` en I3. `App.jsx` los mapea con `<Route>` + sesión + `PermissionGuard` (no `RoleGuard`: su tabla `canAccessPath` redirigiría las rutas nuevas). `/operaciones/proyectos/:id/:tab?` y `/campo/reparaciones/:damageId` incluidos.

- [ ] **Step 1: Write the failing tests:** `"selector visible solo para ti_lead/ti_dev"`; `"elegir un rol muestra la franja con su nombre y Salir la quita"`; `"el menú cambia al cambiar el rol de la vista previa (planner_palas no ve TI ni Comercial)"`; `"Header.jsx no se importa ni modifica"` (assert por lectura de `git diff --name-only` no aplica: se verifica en la revisión); `"cada ruta del spec existe en appRoutes con permiso"` (compara contra la tabla del spec copiada al test); `"ruta sin permiso renderiza ForbiddenPage"`; `"rutas existentes siguen con su guard"` (`/projects`, `/reports-portal`).
- [ ] **Step 2–4:** red → implementar → green. **Step 5: Commit** `feat(rutas): rutas del spec con PermissionGuard, selector Ver como y franja`.

### Task 0.8: Cierre de I0

- [ ] **Step 1:** `npm run lint && npm run test -- --run && npm run build && npm audit --audit-level=high` (reportar los 2 archivos con fallo de entorno conocido).
- [ ] **Step 2:** `npm run dev:docker`, iniciar sesión con la cuenta local de dev y recorrer los 14 roles con "Ver como" comprobando el menú contra la matriz `A`; revisar a 1280 px y móvil; teclado.
- [ ] **Step 3:** resumen de archivos + checklist manual para el usuario. **Detenerse** a esperar revisión.

---

# I1 — Componentes nuevos (solo los que I2/I3 consumen)

### Task 1.1: ServiceLineBadge, AvatarStack, FilterBar

**Files:** Create `src/components/ui/{ServiceLineBadge,AvatarStack,FilterBar}.jsx`; Test `src/components/ui/line-kit.test.jsx`

**Interfaces:**
- `ServiceLineBadge({ line: 'Palas'|'Mantenimiento', short?: boolean })` — color por tipo con tokens (palas `info`, mantenimiento `brand`), texto siempre visible ("Palas"/"Mtto").
- `AvatarStack({ people: {id,name}[], max?: number })` — iniciales, `aria-label="N técnicos asignados"`, "+N" al exceder; vacío → "Sin asignar".
- `FilterBar({ search: {value,onChange,label}, segments?: {label, options:{value,label,disabled?}[], value, onChange}, children })` — reutiliza `SearchField`; segmentos con `aria-pressed`; opciones deshabilitadas con tooltip.

- [ ] **Steps:** tests `"ServiceLineBadge muestra texto, no solo color"`, `"AvatarStack: 0, 1 y max+1 personas"`, `"FilterBar: segmento deshabilitado no dispara onChange"` → red → implementar → green → commit `feat(ui): ServiceLineBadge, AvatarStack y FilterBar`.

### Task 1.2: LifecycleStepper

**Files:** Create `src/components/ui/LifecycleStepper.jsx`; Test `src/components/ui/lifecycle-stepper.test.jsx`

**Interfaces:** `LifecycleStepper({ current: LifecycleId, dates?: Partial<Record<LifecycleId,string>>, aside?: 'pausado'|'rechazado'|'cancelado' })` con `LIFECYCLE_STEPS = ['planeacion','aprobado','documental','movilizacion','ejecucion','concluido']` (etiquetas: Planeación, Aprobado comercial, Carga documental, "Movilización ≤15 días", En ejecución, Concluido). Pasos previos ✓, actual `aria-current="step"`, futuros ○; `aside` se muestra como `StatusPill` lateral sin romper el avance.

- [ ] **Steps:** tests `"marca hechos, actual y pendientes con texto además de color"`, `"aside pausado se muestra aparte y conserva el paso actual"`, `"current desconocido no lanza"` → red → green → commit `feat(ui): LifecycleStepper`.

### Task 1.3: AttentionQueue, ApprovalBar y RejectReasonDialog

**Files:** Create `src/components/ui/{AttentionQueue,ApprovalBar,RejectReasonDialog}.jsx`; Test `src/components/ui/review-kit.test.jsx`

**Interfaces:**
- `AttentionQueue({ title, items: {id,title,subtitle?,age?,priority?:'high'|'normal',action?:{label,onClick|to}}[], empty?: ReactNode })` — lista con prioridad (icono + texto), antigüedad y acción; encabezado con conteo.
- `ApprovalBar({ onApprove, onReject, disabled?, approveLabel?, rejectLabel? })`.
- `RejectReasonDialog({ open, onOpenChange, onConfirm(reason) })` — motivo obligatorio (mín. 5 caracteres, error `aria-live`), `Esc` cierra, foco atrapado.

- [ ] **Steps:** tests `"AttentionQueue vacío muestra empty"`, `"prioridad alta incluye texto accesible"`, `"RejectReasonDialog: motivo vacío o de 4 caracteres no confirma"`, `"confirma con el motivo recortado"` → red → green → commit `feat(ui): AttentionQueue, ApprovalBar y RejectReasonDialog`.

### Task 1.4: AutosaveIndicator y useAutosaveDraft

**Files:** Create `src/components/ui/AutosaveIndicator.jsx`, `src/hooks/useAutosaveDraft.js`; Test `src/hooks/useAutosaveDraft.test.jsx`

**Interfaces:**
- `useAutosaveDraft<T>(key: string, initial: T, { version?: number, debounceMs?: number }): { value: T, setValue(next|updater), savedAt: Date|null, status: 'idle'|'saved'|'unavailable', clear() }` — guarda `{version, value, savedAt}` en `localStorage` (`vnd-draft:<key>`) con debounce; `try/catch` en lectura/escritura; versión distinta, JSON inválido o forma inesperada → usa `initial` y no lanza.
- `<AutosaveIndicator savedAt status now?/>` — "Guardado en este equipo · hace N s" (`aria-live="polite"`); `unavailable` → "Sin guardar en este equipo".

- [ ] **Steps:** tests `"guarda tras el debounce y recupera al montar de nuevo"`, `"versión distinta descarta el borrador"`, `"JSON corrupto → initial"`, `"localStorage que lanza → status unavailable sin excepción"`, `"clear() borra el borrador"`, `"el indicador anuncia por aria-live y formatea hace N s / min"` → red → green → commit `feat(ui): autoguardado local y AutosaveIndicator`.

### Task 1.5: Galería de componentes (revisión del usuario)

**Files:** Create `src/pages/dev/ComponentGalleryPage.jsx`; ruta `/dev/componentes` en `appRoutes.jsx` con `audit:read`; Test `src/pages/dev/gallery.test.jsx`

- [ ] **Steps:** test `"la galería renderiza cada componente de I1 sin errores"` → red → green → commit `feat(dev): galería de componentes I1`. **Cierre de I1** = mismas verificaciones que T0.8; detenerse para que el usuario apruebe la apariencia.

---

# I2 — Proyectos

### Task 2.1: Repositorio de proyectos (datos reales de Docker)

**Files:**
- Create: `src/data/repositories/projectsRepository.js`, `src/data/repositories/projectLifecycle.js`
- Test: `src/data/repositories/projects.test.js`

**Interfaces:**
- `projectLifecycle.js`: `lifecycleOf(row): { id: LifecycleId|'legado', label: string, aside?: 'pausado'|'rechazado'|'cancelado', group: 'activos'|'planeados'|'concluidos' }` (decisión 2); `serviceLine(category: string|null): 'Palas'|'Mantenimiento'` (decisión 3); `escapeSearch(term: string): string` — elimina/escapa `, ( ) % * \` para el filtro `or(...)`.
- `projectsRepository.js`: `getProjectsRepository(): ProjectsRepository` según `VITE_DATA_SOURCE_PROJECTS` (por defecto `supabase` porque el módulo ya tiene BD, como indica el spec; `mock` devuelve datos mínimos para pruebas). Los módulos **sin** BD usan por defecto `mock`, que por ahora se resuelve con `InDevelopment` en vez de fixtures; si luego se quieren datos de ejemplo, se agregan en `src/data/fixtures/` tras el mismo repositorio, sin tocar las pantallas. Métodos:
  - `listProjects({ group: 'activos'|'planeados'|'concluidos', line?: 'Palas'|'Mantenimiento', search?: string, page?: number, pageSize?: number, ownerEmail?: string }): Promise<{ rows: ProjectRow[], total: number }>` — una consulta a `projects_backoffice` con joins explícitos a `companies(name)`, `wind_farms(name, turbine_count)`, `services(name, category)` y `project_technicians(collaborators(id, <columnas de nombre explícitas>))`; `ProjectRow = { id, code, name, parkName, wtg, clientName, line, lifecycle, note, technicians: {id,name}[], isLegacy }`; `note` = motivo/fecha corta si existe; filtro por línea vía `services.category`.
  - `getProject(id): Promise<ProjectDetail|null>` — no-UUID → `null` sin consultar; incluye fechas (`start_date`, `end_date`, `actual_*`, `planning_approved_at`, `commercial_approved_at`), parque (ubicación `city/state`, `wtg_model`, `manufacturer`), cliente, servicio, supervisor/planner/coordinador (`collaborators`) y técnicos.
  - `getProjectProgress(id|ids): Promise<Record<id,{done,total,unit:'reparación'}|null>>` — solo con `repair_damages` (decisión 4); sin daños → `null`.
  - `countProjects(): Promise<{ total, fromYear, toYear }>`.
  - `listParks()`, `listServices()`, `listStaff()` (reutiliza `useSelectableStaff`/RPC existente) para el asistente.
  - `createProject(draft)` — ver T2.3.
- [ ] **Step 1: Write the failing tests** (cliente supabase mockeado con builder): `"lifecycleOf mapea los 7 estados reales"`, `"Salvacon concluido → legado/Cerrado"`, `"serviceLine: palas→Palas; null, Mantenimiento, Servicios de verticales y Supervisión→Mantenimiento"`, `"escapeSearch neutraliza , ( ) % *"` (casos `a,b`, `x)or(y`), `"listProjects aplica rango y devuelve total"`, `"un proyecto con todos los campos nulos produce un ProjectRow completo con '—' como valores de texto"`, `"getProject('no-uuid') → null sin llamar a la red"`, `"getProjectProgress: 3 de 4 → {done:3,total:4}; sin daños → null"`.
- [ ] **Step 2: Run** `npx vitest run src/data/repositories` → FAIL. **Step 3: Implement** (verificar columnas de `collaborators` con `docker exec -i avances-local-db psql -U postgres -c "\d public.collaborators"` y seleccionar solo las de nombre). **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `feat(proyectos): repositorio sobre projects_backoffice y mapeo de ciclo de vida`.

### Task 2.2: Lista de Proyectos

**Files:**
- Create: `src/pages/operations/projects/ProjectsListPage.jsx`, `ProjectGroup.jsx`
- Modify: `src/config/appRoutes.jsx` (sustituye el placeholder de `/operaciones/proyectos`)
- Test: `src/pages/operations/projects/projects-list.test.jsx`

**Interfaces:** consume `getProjectsRepository`, `ListTemplate`, `FilterBar`, `ServiceLineBadge`, `AvatarStack`, `StatusPill`, `Pagination`, `PageState`, `usePermissions`. Reglas de la decisión 6: grupos Activos → Planeados → Concluidos colapsables (`aria-expanded`); columnas Código (+ etiqueta LEGADO), Proyecto + `parque · N WTG`, Cliente, Línea, Estado (+ nota), Técnicos, Horas ayer · semana (`—`); búsqueda con debounce; filtro de línea fijo (deshabilitado) para `planner_*` y `supervisor`; Concluidos paginado (25); distintivo "Solo lectura" si no tiene `projects:write`; botón "Nuevo proyecto" solo con `projects:write`; `comercial` solo ve Planeados; `reparador/auxiliar` ven solo asignados (por `ownerEmail`, vacío con explicación si no hay coincidencia); sin tarjetas KPI; título con `countProjects()` ("823 proyectos de 2021 a 2026").

- [ ] **Step 1: Write the failing tests** (repo mockeado): `"agrupa en Activos, Planeados y Concluidos y colapsa un grupo"`, `"planner_palas: filtro de línea fijo en Palas y deshabilitado"`, `"sin projects:write: badge Solo lectura y sin botón Nuevo proyecto"`, `"comercial: solo grupo Planeados"`, `"Concluidos pagina y la página fuera de rango se ajusta"`, `"búsqueda llama al repo con el término"`, `"estados: cargando muestra skeleton; vacío EmptyState; error con Reintentar conserva filas; sin conexión muestra banner"`, `"fila con campos nulos muestra — sin romper"`, `"Salvacon muestra etiqueta LEGADO"`.
- [ ] **Step 2–4:** red → implementar → green. **Step 5: Commit** `feat(proyectos): lista de proyectos con datos de Docker`.

### Task 2.3: Asistente "Nuevo proyecto"

**Files:**
- Create: `src/pages/operations/projects/ProjectWizardPage.jsx`, `wizardSteps/{ServiceStep,LocationStep,DatesStep,TeamStep}.jsx`, `src/data/repositories/projectCode.js`
- Modify: `projectsRepository.js` (`createProject`), `appRoutes.jsx` (`/operaciones/proyectos/nuevo`, permiso `projects:write`)
- Test: `src/pages/operations/projects/project-wizard.test.jsx`, `src/data/repositories/projectCode.test.js`

**Interfaces:**
- `nextProjectCode(existingCodes: string[], year: number): string` — formato `PE-NNNN-AA` (siguiente número tras el máximo `PE-<n>-<aa>` existente; códigos legados con otros formatos se ignoran). Es solo vista previa ("se asigna al enviar").
- Pasos y reglas (decisión 7): 1) servicio → líneas permitidas (derivadas de `services.category` con `serviceLine()`; un servicio de una línea deshabilita la otra) 2) parque autollena ubicación, cliente, modelo y encargado (los que no existan en la BD se muestran "—") 3) inicio, fin (fin ≥ inicio), # WTG asignados (1…`turbine_count`), muestra la unidad de avance (reparación vs. máquina por categoría del servicio) 4) supervisor, planner de la línea, coordinador, técnicos (de `useSelectableStaff`/lista de `collaborators`). Resumen lateral con código. Autosave con `useAutosaveDraft('project-wizard', …, { version: 1 })` + `AutosaveIndicator`; navegación Atrás/Siguiente valida el paso; "Enviar" crea el proyecto en Planeación.
- `createProject(draft)` inserta en `projects_backoffice` (`status:'planificacion'`, `workflow_state:'EN_PLANEACION'`, `code`, `name`, ids, fechas, `turbines_planned_norm`) y en `project_technicians`. Si Docker rechaza por permisos, la pantalla muestra el error con Reintentar y se anota en `docs/PENDIENTES_BACKEND.md` (no se cambian políticas). **Prueba manual:** borrar de Docker el proyecto de prueba creado.

- [ ] **Step 1: Write the failing tests:** `"nextProjectCode: PE-0833-26 tras PE-0832-26; ignora PE-162-26 y códigos libres"`, `"servicio de una línea fuerza esa línea"`, `"elegir parque autollena ubicación, cliente, modelo y encargado"`, `"fin anterior al inicio bloquea Siguiente con error"`, `"# WTG mayor que los del parque se rechaza"`, `"recargar a mitad conserva los datos (autosave)"`, `"borrador corrupto arranca limpio"`, `"Enviar llama createProject con status planificacion y limpia el borrador"`, `"error de createProject muestra banner con Reintentar y conserva el borrador"`, `"anuncia el guardado por aria-live"`.
- [ ] **Step 2–4:** red → implementar → green. **Step 5: Commit** `feat(proyectos): asistente de nuevo proyecto con autoguardado`.

### Task 2.4: Detalle de proyecto

**Files:**
- Create: `src/pages/operations/projects/ProjectDetailPage.jsx`, `ProjectInfoTab.jsx`, `ProjectTeamPanel.jsx`
- Modify: `appRoutes.jsx` (`/operaciones/proyectos/:id/:tab?`, `projects:read`)
- Test: `src/pages/operations/projects/project-detail.test.jsx`

**Interfaces:** consume `getProject`, `getProjectProgress`, `DetailTemplate`, `LifecycleStepper`, `ServiceLineBadge`, `StatusPill`, `InDevelopment`, `PageState`. Pestañas (decisión 8): Información · Reportes diarios · Reporte semanal · Documentación · Planeación · Inspecciones (solo línea Palas); **Información** y el panel lateral (datos + equipo supervisor/planner/coordinador/técnicos) con datos reales; **Diarios, Semanal, Documentación, Planeación** → `InDevelopment` con el texto de lo que mostrará; **Inspecciones** enlaza a la pantalla existente `/projects`. Avance en el panel lateral: real solo si `getProjectProgress` ≠ `null`, si no "En desarrollo". `LifecycleStepper` se arma con las fechas reales (`planning_approved_at`, `commercial_approved_at`, `actual_start_date`, `actual_end_date`) sin inventar pasos.

- [ ] **Step 1: Write the failing tests:** `"muestra código, línea, estado y stepper del proyecto"`, `"pestaña por URL; :tab inválida cae a Información"`, `"Inspecciones solo aparece en línea Palas"`, `"Diarios/Semanal/Documentación/Planeación muestran En desarrollo"`, `"id inexistente o no-UUID → estado no encontrado, sin skeleton infinito"`, `"proyecto con campos nulos muestra — y no lanza"`, `"proyecto sin daños no muestra avance numérico"`, `"estados cargando/error/sin permiso"`.
- [ ] **Step 2–4:** red → implementar → green. **Step 5: Commit** `feat(proyectos): detalle con ciclo de vida, pestañas y panel lateral`.

### Task 2.5: Cierre de I2

- [ ] Verificaciones de T0.8 + recorrido en Docker: lista (823 reales, búsqueda, paginación de Concluidos), abrir un proyecto real, crear un proyecto de prueba con el asistente, recargar a mitad, **borrar la fila de prueba**. Resumen y checklist con "Ver como" (planner_palas, planner_mtto, supervisor, comercial, rh, cliente). Detenerse.

---

# I3 — Mi panel por rol

### Task 3.1: MyPanelPage y registro de secciones

**Files:**
- Create: `src/pages/panel/MyPanelPage.jsx`, `src/pages/panel/panelSections.js`, `src/pages/panel/useToday.js`
- Modify: `src/App.jsx` (ruta `/` → `MyPanelPage`; los roles de TI siguen viendo `DashboardPage`, decisión 7)
- Test: `src/pages/panel/my-panel.test.jsx`, `src/pages/panel/panelSections.test.js`

**Interfaces:**
- `panelSections.js`: `PANEL_BY_ROLE: Record<roleKey, { line?: 'Palas'|'Mantenimiento', attention: SectionId[], follow: SectionId[] }>` (decisión 10, solo lo definido por el usuario; los "propuestas" del spec NO existen); `SECTION_IDS`: `planner_daily`, `planner_weekly_monday`, `projects_progress`, `team_performance`, `repair_reviews`, `commercial_queue`, `doc_evidence`, `doc_reminders`, `hse_month`, `rh_expiring`, `rh_week`, `quality_tree`, `repairer_wtg`, `client_published`, `ti_tickets` (urgentes + incidencias).
- `useToday(): Date` (inyectable en pruebas) e `isMonday(date): boolean`.
- `MyPanelPage`: `DashboardTemplate` con "Requiere tu atención" primero y luego el seguimiento; encabezado con `RoleChip` + línea de servicio; con varios roles (más de un `roleKey` real) muestra pestañas, una por rol (el usuario real tiene uno; con "Ver como" una sola vista, sin pestañas).

- [ ] **Step 1: Write the failing tests:** `"cada uno de los 14 roles renderiza solo sus secciones definidas (tabla de la decisión 10)"`, `"planners: el bloque de semanales aparece solo los lunes"`, `"supervisor: sin diarios ni semanales"`, `"no existe ninguna tarjeta KPI de 'propuestas'"` (busca los textos 'Avance promedio', 'Proyectos a tiempo', 'Aprobados del mes', 'Cumplimiento del mes'), `"'Requiere tu atención' precede al seguimiento en el DOM"`, `"TI ve las pestañas Mi panel (tickets) y Mapa de proyectos (DashboardPage actual)"`, `"estados cargando/error/sin conexión"`.
- [ ] **Step 2–4:** red → implementar → green. **Step 5: Commit** `feat(panel): Mi panel por rol con registro de secciones`.

### Task 3.2: Secciones con datos reales

**Files:** Create `src/pages/panel/sections/{ProjectsProgressSection,CommercialQueueSection,ClientPublishedSection}.jsx`; Test `src/pages/panel/sections/sections-data.test.jsx`

**Interfaces:**
- `ProjectsProgressSection({ line, title })` — proyectos **activos** de su línea (`listProjects({group:'activos', line})`) con `ProgressBar` y "N de M reparaciones" solo si `getProjectProgress` devuelve datos; el resto "En desarrollo". Títulos exactos del spec/mockup: "Avance de proyectos" (planners), "Proyectos activos · % de avance" (supervisor), "Avance de proyectos de reparación e inspección" (coordinador).
- `CommercialQueueSection` — `ReviewQueueTemplate` sobre proyectos reales en Planeación (`status='planificacion'`): lista con antigüedad (`created_at`), vista previa (cliente, parque, servicio, línea, fechas, WTG, equipo) y `ApprovalBar`; **Aprobar** y **Rechazar** (tras motivo válido) muestran el aviso "En desarrollo" sin escribir (decisión 6).
- `ClientPublishedSection` — tarjeta con enlace a la pantalla existente `/reports-portal`.

- [ ] **Step 1: Write the failing tests:** `"progreso: reparación con 3 de 4 muestra 75%; sin datos muestra En desarrollo"`, `"supervisor y planner_mtto reciben su línea"`, `"cola comercial: seleccionar un proyecto actualiza la vista previa"`, `"Rechazar exige motivo y no llama a ninguna escritura"`, `"Aprobar muestra aviso En desarrollo y no escribe"`, `"cola vacía muestra EmptyState"`, `"cliente: enlace a /reports-portal"`.
- [ ] **Step 2–4:** red → implementar → green. **Step 5: Commit** `feat(panel): secciones con datos reales (avance, cola comercial, cliente)`.

### Task 3.3: Secciones "En desarrollo" con su estructura

**Files:** Create `src/pages/panel/sections/PlaceholderSections.jsx` (una factoría: `placeholderSection({ id, title, description })` que devuelve el componente con `InDevelopment` + título y qué mostrará); Test `src/pages/panel/sections/placeholders.test.jsx`

- Secciones: diarios pendientes por proyecto y equipo; semanales por revisar y compartir (lunes); rendimiento por equipo en cada proyecto (a tiempo/retraso + motivo); reparaciones por revisar; evidencia documental por confirmar y documentos por actualizar; HSE del mes (RS, PT, JSA, SV con ✓, I, NA, Stand by); RH (cursos por vencer y "Esta semana"); Calidad (árbol Cliente → Año → Mes → WTG con `TreeBrowserTemplate` vacío); Reparador (proyecto → WTG asignadas); TI: `ti_tickets` con `AttentionQueue` "Tickets urgentes" y tres contadores de incidencias (abiertas, urgentes, resueltas del mes), cada bloque con su aviso "En desarrollo" y la estructura final visible; el resto de TI conserva la pestaña "Mapa de proyectos" (`DashboardPage` actual). Prueba: `"TI ve pestañas Mi panel y Mapa de proyectos; Mi panel muestra los bloques de tickets en desarrollo"`.
- [ ] **Steps:** tests `"cada placeholder muestra su título, la leyenda de desarrollo y es accesible"`, `"la leyenda y los títulos están traducidos (es/en)"` → red → green → commit `feat(panel): secciones pendientes con aviso En desarrollo`.

### Task 3.4: Cierre de I3

- [ ] Verificaciones de T0.8; recorrido de los 14 roles en "Ver como" (un panel por rol), lunes vs. otro día (`useToday` con fecha inyectada en la prueba manual vía `?today=` **solo en `import.meta.env.DEV`**), `npm run light:tints:check` y modo claro. Resumen y checklist. Detenerse.

---

# Task F: Cierre del front-end — tablas nuevas necesarias

**Files:** Modify `docs/PENDIENTES_BACKEND.md` (sección nueva "§7 Tablas para el front-end por rol")

- [ ] **Step 1:** Redactar, por módulo, lo que falta en Docker/BD para pasar cada `InDevelopment` a datos reales: reportes diarios y semanales (cabecera, horas por concepto × técnico, comentarios, estado Pendiente/Revisado/Compartido, fuente App/Clever); transiciones del ciclo de vida y aprobación comercial (con motivo de rechazo); checklist documental por requisito y evidencia/vencimientos; planes y actividades del Gantt; avance por máquina (WTG concluida por proyecto) para proyectos que no son de reparación; rendimiento por equipo (planeado vs. real, motivo de retraso); revisión de reparaciones (estados Enviado → En revisión → Aprobado/Rechazado → Publicado); HSE (cumplimiento RS/PT/JSA/SV, estados de día, extintores, kits, canastillas); RH (cursos, exámenes, asistentes); Calidad (KPI, control de reparaciones, documentos controlados, encuestas); tickets (id, título, módulo, severidad, estado Abierto/En proceso/Resuelto/Cerrado, reportante, ruta y rol capturados, `created_at`/`resolved_at`; alimenta "Tickets urgentes" y el conteo de incidencias del panel de TI, y recibe lo que hoy guarda localmente "Reportar problema"); notificaciones; `role_permissions` + `my_permissions()`; enlace `staff_members` ↔ `collaborators`; asignación de proyectos al reparador; códigos `PE-NNNN-AA` generados en BD; grants/RLS para escribir `projects_backoffice` desde el asistente si Docker lo rechazó.
- [ ] **Step 2:** Avisar al usuario con esa lista (al terminar el front-end, como pidió) y esperar su decisión antes de tocar la BD.

---

## Self-review

- **Cobertura del spec/decisiones:** 1 (T0.4), 2 (T0.1–0.3), 3 (T0.2, 0.7), 4 (T0.3, 0.7), 5 (repositorio T2.1 + `VITE_DATA_SOURCE_PROJECTS`; fixtures sustituidos por `InDevelopment` según decisión propia 1), 6 (T2.2), 7 (T2.3), 8 (T2.4), 9 (T2.1/T3.2), 10 (T3.1–3.3), 11 (Global Constraints + tests por pantalla). Spec §Componentes: los no construidos (`HoursTable`, `PhotoGallery`, `FileDropzone`, `NotificationBell`, `MonthGrid`, `GridTemplate`) están declarados diferidos, no omitidos por olvido.
- **Consistencia de tipos:** `roleKey`, `LifecycleId`, `ProjectRow`, `getProjectsRepository`, `usePermissions` y `useAutosaveDraft` se definen una vez y se consumen con la misma firma.
- **Proporción:** ningún paso trae cuerpos de código; cada uno fija firma, archivo, valores del spec y nombres de test.
