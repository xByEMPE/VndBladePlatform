# Resumen de todo lo trabajado (26-nov a 17-dic de 2026)

Rama: `feat/frontend-por-rol`. Commits sin push. La base nueva se ensayó y aplicó **solo en Docker**; la nube de Supabase
no tiene nada de la normalización ni de los permisos nuevos.

## 1. Portal y front (26-nov al 3-dic)

| Fecha | Qué se hizo |
|---|---|
| 26–27 nov | Proyecto limpio, CI de auditoría y design system (AppShell, menú lateral, panel de proyectos activos) |
| 1 dic | Réplica local del esquema de Supabase en Docker (módulos Salvacon) con API local (PostgREST + gateway) |
| 1 dic | Centro Administrativo: fabricantes con modelos, materiales, servicios, clientes con contactos y «Contactos sin asignar», RH con Colaboradores y Puestos, Componentes, Parques sin perder datos; traducción al inglés |
| 2–3 dic | Mapa del panel con todos los parques, tarjeta del parque, reportes en el idioma activo |
| 3 dic | Personal interno separado de clientes y Gestión de Usuarios; modo claro (sol/luna); borradores de nivelación de producción prod_01 a prod_06 |

## 2. Normalización de la base (8 al 10 de dic)

Guía: `Normalización.xlsx` (1FN → 2FN → 3FN → catálogos). Scripts en `docker/local-db/normalizacion/`.

| Paso | Qué hizo |
|---|---|
| Paso 0 | Paridad con Supabase de pruebas (tablas de reparación, telas, origen legado) y copia de sus datos |
| Fase A | Respaldo íntegro de 22 tablas en `legacy_archive`; catálogos y mapas «valor capturado → canónico»; 27 tablas nuevas; limpieza de números, medidas, lotes, fechas y domicilios; carga de reparaciones, activos, RH, proyectos y app |
| Fase A/B | Triggers que mantienen la estructura nueva mientras se escriben columnas viejas; 7 funciones pasadas a las tablas nuevas |
| Verificación | Conciliación que aborta si algo no cuadra y prueba de que triggers = carga |
| 10 dic | Contenedor nuevo `avances-norm-db` (54350/54351, app en 5175): desde aquí todo se prueba ahí |

Commit a72bfbf5 (8-dic). También se agregaron tickets de soporte en Docker conectados al front (619b3b6d).

## 3. RH, roles y soporte (10 al 15 de dic)

| Borradores | Qué hicieron |
|---|---|
| rh_01 a rh_05 | Colaboradores de 54 a 13 columnas: solo lo que captura el formulario de RH; se borraron 6 tablas hijas y 7 catálogos huérfanos (con respaldo) |
| rh_06 | Roles técnicos (verticales y reparación de palas) solo con puesto de técnico |
| roles_01 a 03, staff_01 a 04 | Rol por puesto, rol fino (`role_key`), alta con acceso por RH y TI, Master Dev, borrar cuentas |
| notifications_01 | Campana de notificaciones |
| soporte_01 a 03, tickets_01 | Portal de soporte, solo el Master Dev asigna, cada quien ve sus tickets |

Commits 71911a73, ce1aff19, b34408d6, a1b5c847.

## 4. Modelo V6 completo en Docker, por bloques (15 y 16 de dic)

| Bloque | Borradores | Contenido | Commit |
|---|---|---|---|
| Base | base_01 a 03 | Roles, permisos (`role_permissions`), archivos, liga cuenta↔colaborador, buckets, roles Dirección, Almacén y Auxiliar de seguridad | fcf19fdc |
| App de campo | app_01, app_02 | Las 9 tablas del PDF de la app tal cual, configuración y permisos por equipo | fcf19fdc |
| RH | rh_07 a rh_11 | Expediente con datos personales solo para RH, requisición, capacitaciones con vencimiento, vacaciones (LFT), equipo y uniforme | fcf19fdc |
| Calidad | cal_01 a 04 | Informes con versiones y firma del cliente, SGI, 21 indicadores (definición, cierre y firma), no conformidades | b0963213 |
| HSE | hse_01 a 03 | Requisitos de acceso, reemplazos, Calendario SST con zonas, equipo de emergencia, incidentes | a61849a5 |
| Almacén | alm_01, alm_02 | Catálogo, entradas, ajustes, movimientos a equipos, saldos | 9576174d |
| Vehículos y Operaciones | veh_01, ops_01, ops_02 | Vehículos con asignación semanal por equipo, semanal firmado por el cliente, tablero, planificación con versiones | 69bb37df |

Resultado: las 90 tablas y 29 columnas nuevas del diagrama V6 existen en Docker.

## 5. Limpieza de columnas viejas (16 dic)

| Borrador | Qué quitó | Commit |
|---|---|---|
| veh_02 | 5 columnas de texto de `vehicles` | d2186588 |
| hse_04 | `wind_farms.state` en texto | d2186588 |
| rol_01 | `staff_members.role_key` y `allowed_modules` (el rol sale de `user_roles`) | 16151564 |

## 6. Permisos por rol (§1.4 de REGLAS_DE_NEGOCIO)

| Paso | Borrador | Qué hizo | Commit |
|---|---|---|---|
| 1 | per_01, per_02 | Permisos del Excel validado; se borraron 144 inactivos con su historia, 24 puestos y VISUS | 16151564 |
| 2 | per_03 | El portal lee sus permisos de la base (`my_permissions()`); `catalog.js` como respaldo | 1a035ea1 |
| 3-A | per_04 | Catálogos, vehículos, RH, procedimientos e indicadores escriben por permiso | 5f354941 |
| 3-D, 3-C | per_05, per_06 | Usuarios solo RH y TI; proyectos y app de campo por permiso | c527c94f |
| 3-E1/E2 | per_07 | Proyectos por alcance; reparaciones solo a roles afines; HSE y cliente solo lo liberado | 6418ef6e |
| 3-E3…F | per_08 | Contactos, vehículos, registros propios de RH, Calendario SST, cuentas | d8e4eb99 |
| 3 (dron) | per_09 | Plataforma de inspección por permiso; ya nada usa `is_admin` | b4689c75 |
| 4-A | rol_02 | Las 20 políticas con «dev» pasan a permisos; permiso nuevo **Sistema · Configurar** (TI y RH); nadie cambia los permisos de su propio rol; cada área edita sus parámetros | Probado, sin aplicar |
| 4-B…D | rol_03 en adelante | Cuentas por rol fino, pantallas por permiso y retirar rol grueso y sub-rol | En curso |

## 7. Catálogos del 17 de dic

| Borrador | Fuente | Resultado | Commit |
|---|---|---|---|
| alm_03 | Excel «PROYECTO ALMACEN 2027» | 71 materiales con código, grupo, unidad, presentación y gramaje; 31 de la app ligados, 17 inactivos, herramientas sin cambio; página Materiales con código y unidad | b4689c75 |
| app_03 | «Catalogo de danos.xlsx» | 6 familias, 48 tipos con interno/externo, 7 inactivos con su historia | b4689c75 |

## 8. Validaciones y decisiones

- Reglas del portal: **151/151** revisadas (150 correctas, 1 no aplica). App: **10/10** (1 no aplica: no migra Clever).
- RN-HRS-07: las planners editan diario y semanal firmados y **la firma se conserva** (falta ajustar la base).
- Hospital IMSS: no se maneja. Jalisco, Querétaro y Guanajuato: zona Norte (falta su borrador).
- Evidencias diarias de HSE: las define el usuario en la app.
- Catálogos: se sigue lo que viene en los Excel.
- Documento [Indicadores de Calidad y HSE](https://claude.ai/artifact/7VZSNJbDs1ATsdFJreGKBd): 10 listos para calcular, 3 manuales, 5 esperan decisión, 3 esperan la app.

## 9. Pruebas

- Base: pruebas 17 a 55 en `docker/local-db/tests/` (18 a 55 en verde; la 17 quedó vieja desde rh_06).
- Front: 1374 pruebas pasan; 2 archivos y 1 error de lint fallaban desde antes.

## 10. Pendiente

1. Terminar el paso 4 de permisos (B, C y D).
2. Zonas Norte y quitar hospitales; ajustar la base para RN-HRS-07.
3. Funciones de cálculo de indicadores y tareas programadas (avisos, correos, purga de versiones).
4. De otras áreas: tablas de la app, catálogo de herramientas, puestos de 11 personas, ligar 5 cuentas de cliente.
5. Diagrama V7, push, PR a `main` y pasar todo a la nube (prod_01 a prod_06 a actualizar).
