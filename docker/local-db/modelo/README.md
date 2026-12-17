# Modelo del portal: spec, diagrama y SQL

Fuente única del modelo de [`docs/MODELO_DATOS_PORTAL.md`](../../../docs/MODELO_DATOS_PORTAL.md). El diagrama relacional
y el DDL de cada bloque salen de `final_spec.mjs`, así la base de Docker y el diagrama no se separan.

| Archivo | Para qué |
|---|---|
| `final_spec.mjs` | Tablas nuevas, columnas nuevas y cambios del modelo (columna = `nombre:tipo:FLAGS`, con PK, NN, UQ y `FK>tabla.columna`). |
| `update_unified.mjs` | Genera el diagrama draw.io. Solo el modo `--final`. |
| `verify_final.mjs` | Revisa el diagrama generado: cada FK del spec, lo que debe desaparecer y el acomodo. |
| `spec2sql.mjs` | DDL de un bloque (`base`, …) desde el spec, con los ajustes que el diagrama no dibuja (DEFAULT, ON DELETE, CHECK). |
| `gen_base_seed.mjs` | Roles y permisos del bloque Base (roles y nombres de `src/lib/permissions/catalog.js`; permisos de `permisos_por_rol.mjs`) y lo esperado por la prueba. |
| `permisos_por_rol.mjs` | Permisos de cada rol validados por Operaciones (la misma lista que `role_permissions`). La app ya no la usa: la pide a la base con `my_permissions()`. |
| `spec_vs_db.mjs` | Compara lo que quedó en la base (JSON que imprime la prueba) contra el spec: columnas, tipos, NOT NULL, PK y FK. |
| `copy_geo.mjs` | Copia a la versión nueva lo que alguien acomodó a mano en Drive (título y notas), por id de celda. |
| `entrada/` | Diagrama base de las tablas existentes y su lista de columnas (entrada de `update_unified.mjs`). |

## Comandos (desde esta carpeta)

```bash
# Diagrama: genera y verifica
node update_unified.mjs entrada/diagrama_v2_drive.drawio entrada/db_tables.json salida.drawio --final
node verify_final.mjs entrada/diagrama_v2_drive.drawio salida.drawio

# DDL de un bloque
node spec2sql.mjs base

# Comparar la base contra el diagrama (salida de la prueba del bloque)
node spec_vs_db.mjs salida_prueba.txt stored_files,role_keys,user_roles,app_modules,module_actions,role_permissions,client_platforms,business_parameters staff_members.collaborator_id,companies.client_platform_code
```

La versión en Drive («diagrama relacional V7.drawio», carpeta Normalizado, 17-dic: 189 tablas y 345 relaciones, con las 15 tablas de Control HSE en la zona HSE y todo lo aplicado en Docker hasta hse_07; la V6 queda como anterior) lleva además el título y dos notas acomodados a
mano en la V2 (celdas `v1`, `v2` y `v4`); se pasan con `copy_geo.mjs` desde la versión anterior. Lo demás es idéntico a lo que genera
`update_unified.mjs`. Ojo: `TITLE_NOTE` en `final_spec.mjs` dice qué bloques están aplicados; se actualiza en cada versión.

## Bloques aplicados en `avances-norm-db`

| Bloque | Borrador | Prueba | Estado |
|---|---|---|---|
| 1 Base | `supabase/proposals/base_01_roles_permisos_archivos.sql` | `docker/local-db/tests/19_base_01_roles_permisos_archivos.sql` | Aplicado 2026-12-15 |
| 1 Base (ajuste por la app) | `supabase/proposals/base_02_liga_colaborador_y_buckets.sql` | `docker/local-db/tests/20_base_02_liga_colaborador_y_buckets.sql` | Aplicado 2026-12-15 |
| 1 Base (roles nuevos) | `supabase/proposals/base_03_roles_nuevos.sql` | `docker/local-db/tests/25_base_03_roles_nuevos.sql` | Aplicado 2026-12-15 |
| 2 App de campo, parte 1 | `supabase/proposals/app_01_tablas_existentes_y_configuracion.sql` | `docker/local-db/tests/21_app_01_tablas_existentes_y_configuracion.sql` | Aplicado 2026-12-15 |
| 2 App de campo, parte 2 | `supabase/proposals/app_02_tablas_que_escribe_la_app.sql` | `docker/local-db/tests/22_app_02_tablas_que_escribe_la_app.sql` | Aplicado 2026-12-15 |
| 3 RH, parte 1 (expediente) | `supabase/proposals/rh_07_expediente.sql` | `docker/local-db/tests/23_rh_07_expediente.sql` | Aplicado 2026-12-15 |
| 3 RH, parte 2 (alta) | `supabase/proposals/rh_08_alta_requisicion.sql` | `docker/local-db/tests/24_rh_08_alta_requisicion.sql` | Aplicado 2026-12-15 |
| 3 RH, parte 3 (capacitaciones) | `supabase/proposals/rh_09_capacitaciones.sql` | `docker/local-db/tests/26_rh_09_capacitaciones.sql` | Aplicado 2026-12-15 |
| 3 RH, parte 4 (vacaciones) | `supabase/proposals/rh_10_vacaciones.sql` | `docker/local-db/tests/27_rh_10_vacaciones.sql` | Aplicado 2026-12-15 |
| 3 RH, parte 5 (equipo y uniforme) | `supabase/proposals/rh_11_equipo_y_uniforme.sql` | `docker/local-db/tests/28_rh_11_equipo_y_uniforme.sql` | Aplicado 2026-12-15 |
| 4 Calidad, parte 1 (informes) | `supabase/proposals/cal_01_informes.sql` | `docker/local-db/tests/29_cal_01_informes.sql` | Aplicado 2026-12-16 |
| 4 Calidad, parte 2 (SGI y documentos HSE) | `supabase/proposals/cal_02_sgi.sql` | `docker/local-db/tests/30_cal_02_sgi.sql` | Aplicado 2026-12-16 |
| 4 Calidad, parte 3 (indicadores) | `supabase/proposals/cal_03_indicadores.sql` | `docker/local-db/tests/31_cal_03_indicadores.sql` | Aplicado 2026-12-16 |
| 4 Calidad, parte 4 (no conformidades) | `supabase/proposals/cal_04_no_conformidades.sql` | `docker/local-db/tests/32_cal_04_no_conformidades.sql` | Aplicado 2026-12-16 |
| 5 HSE, parte 1 (accesos) | `supabase/proposals/hse_01_accesos.sql` | `docker/local-db/tests/33_hse_01_accesos.sql` | Aplicado 2026-12-16 |
| 5 HSE, parte 2 (Calendario SST) | `supabase/proposals/hse_02_calendario_sst.sql` | `docker/local-db/tests/34_hse_02_calendario_sst.sql` | Aplicado 2026-12-16 |
| 5 HSE, parte 3 (equipo e incidentes) | `supabase/proposals/hse_03_equipo_e_incidentes.sql` | `docker/local-db/tests/35_hse_03_equipo_e_incidentes.sql` | Aplicado 2026-12-16 |
| 6 Almacén, parte 1 (catálogo, entradas y ajustes) | `supabase/proposals/alm_01_catalogo_entradas_y_ajustes.sql` | `docker/local-db/tests/36_alm_01_catalogo_entradas_y_ajustes.sql` | Aplicado 2026-12-16 |
| 6 Almacén, parte 2 (movimientos a equipos) | `supabase/proposals/alm_02_movimientos_a_equipos.sql` | `docker/local-db/tests/37_alm_02_movimientos_a_equipos.sql` | Aplicado 2026-12-16 |
| 7 Vehículos | `supabase/proposals/veh_01_vehiculos.sql` | `docker/local-db/tests/38_veh_01_vehiculos.sql` | Aplicado 2026-12-16 |
| 8 Operaciones, parte 1 (semanal, tablero y activación) | `supabase/proposals/ops_01_semanal_tablero_y_activacion.sql` | `docker/local-db/tests/39_ops_01_semanal_tablero_y_activacion.sql` | Aplicado 2026-12-16 |
| 8 Operaciones, parte 2 (planificación) | `supabase/proposals/ops_02_planificacion.sql` | `docker/local-db/tests/40_ops_02_planificacion.sql` | Aplicado 2026-12-16 |

Con ops_02 están en Docker las 90 tablas nuevas y las 29 columnas nuevas del spec (verificado contra `final_spec.mjs`).

**Limpieza de las 8 columnas que se reemplazan** (`DROP_COLUMNS` del spec), en 3 pasos:

| Paso | Borrador | Prueba | Estado |
|---|---|---|---|
| 1 Vehículos: 5 columnas de texto | `supabase/proposals/veh_02_quitar_columnas_de_texto.sql` | `docker/local-db/tests/41_veh_02_quitar_columnas_de_texto.sql` | Aplicado 2026-12-16 |
| 2 `wind_farms.state` (con el front de parques) | `supabase/proposals/hse_04_quitar_estado_texto_de_parques.sql` | `docker/local-db/tests/42_hse_04_quitar_estado_texto_de_parques.sql` | Aplicado 2026-12-16 (las pruebas 21 y 34 ya usan `state_code`). Front: guarda `state_code` (lista de los 32 estados) y lee `...mx_states(state:name)` |
| 3 `staff_members.role_key` y `allowed_modules` | `supabase/proposals/rol_01_quitar_role_key_y_modulos.sql` | `docker/local-db/tests/43_rol_01_quitar_role_key_y_modulos.sql` | Aplicado 2026-12-16. El rol sale solo de `user_roles` (un rol por cuenta, RN-PER-02); una guarda en `user_roles` mantiene RN-CTA-04 y RN-CTA-06. El rol grueso y el sub-rol siguen (paso 4 de §1.4) |

Las 8 columnas que se reemplazan ya no están en Docker.

**Permisos y catálogos validados por Operaciones y Enrique** (Excel `docs/validacion/permisos_por_rol_2026-12-16.xlsx`):

| Borrador | Prueba | Estado |
|---|---|---|
| `supabase/proposals/per_01_permisos_validados.sql` (permisos, `vehicles:write`, puestos y su rol, comentario obligatorio cuando RH registra lo que autoriza Dirección; `training_plans.approval_comment`) | `docker/local-db/tests/44_per_01_permisos_validados.sql` | Aplicado 2026-12-16. `catalog.js` tiene la misma lista (la prueba 19 lo compara) |
| `supabase/proposals/per_07_lecturas_proyectos_y_reparaciones.sql` (paso 3 de §1.4, parte E1 y E2: lectura de proyectos por alcance —`private.role_project_scopes`— y de reparaciones por afinidad; HSE y cliente solo lo liberado; avance por `project_repair_progress`; reabrir solo coordinador de palas y TI) | `docker/local-db/tests/50_per_07_lecturas_proyectos_y_reparaciones.sql` | Aplicado 2026-12-16. Cierra B3 en proyectos y reparaciones |
| `supabase/proposals/per_08_lecturas_resto_y_cuentas.sql` (paso 3 de §1.4, partes E3–E6 y F: contactos de clientes, vehículos —el técnico solo la camioneta de su equipo—, registros propios de RH, Calendario SST, fotos y firmas de la app y cuentas —`private.can_read_people`—; 7 funciones sin `is_admin`) | `docker/local-db/tests/51_per_08_lecturas_resto_y_cuentas.sql` | Aplicado 2026-12-16. Cierra B3 fuera de la plataforma de dron (per_09) |
| `supabase/proposals/alm_03_catalogo_de_almacen.sql` (catálogo de Almacén del Excel «PROYECTO ALMACEN 2027», hoja CATALOGO: 71 materiales con código tal como viene, grupo, unidad, presentación y gramajes; 31 materiales de la app ligados con `merged_into_id`; 17 sin pareja inactivos; herramientas sin cambio; regla del código ampliada también en `spec2sql.mjs`) | `docker/local-db/tests/52_alm_03_catalogo_de_almacen.sql` | Aplicado 2026-12-17. La página Materiales lista solo los activos (`source.match`) |
| `supabase/proposals/app_03_catalogo_de_danos.sql` (catálogo de daños del Excel «Catalogo de danos.xlsx»: tabla `repair_damage_families` con 6 familias; `repair_damage_types` gana `family_code` y `location` (interno, externo o ambos) y pierde `nature`; 48 tipos activos, 7 inactivos con su historia, 2 renombres y 1 duplicado como alias) | `docker/local-db/tests/53_app_03_catalogo_de_danos.sql` | Aplicado 2026-12-17. Ningún daño cambió de tipo |
| `supabase/proposals/per_09_plataforma_de_dron.sql` (paso 3 de §1.4, última parte: 5 funciones y 10 políticas de la plataforma de dron por permiso `inspections:*`; el cliente solo lo asignado; escribe el personal asignado; versiones de la app con `repairs:configure`) | `docker/local-db/tests/54_per_09_plataforma_de_dron.sql` | Aplicado 2026-12-17. Ninguna política ni función usa `is_admin` |
| `supabase/proposals/rol_02_is_dev_a_permisos.sql` (paso 4 de §1.4, parte A: 20 políticas y 5 funciones de `is_dev` a permisos; permiso nuevo `system:configure` para TI y RH; parámetros de negocio por área (`can_write_parameter_area`); guarda `guard_role_catalog`: nadie cambia los permisos de su propio rol y los de TI solo el Master Dev) | `docker/local-db/tests/55_rol_02_is_dev_a_permisos.sql` | Aplicado 2026-12-17. Solo `update_user_role` sigue con `is_dev` (parte B) |
| `supabase/proposals/rol_03_cuentas_por_rol_fino.sql` (paso 4 de §1.4, parte B: el rol fino manda en asignar rol, dar de alta, invitar (`staff_invitations.role_key`) y eliminar; el rol grueso y el sub-rol solo se derivan hasta la parte D; se quita el disparador que reescribía el rol fino; `update_user_role` y `register_staff_member` quedan como API vieja que traduce) | `docker/local-db/tests/56_rol_03_cuentas_por_rol_fino.sql` | Aplicado 2026-12-17. Ninguna función usa `is_dev`. Retira RN-CTA-04 |
| `supabase/proposals/rol_04_contraer_rol_grueso.sql` (paso 4 de §1.4, parte D: borra `role` y `sub_role` de `staff_members`, `user_profiles` y `staff_invitations`, `project_access.role`, la matriz de sub-roles, las funciones del rol grueso y las API viejas, y los tipos `access_role_enum` y `management_sub_role_enum`; el Generador WTG pasa a `inspections:write`; la auditoría guarda el rol fino) | `docker/local-db/tests/57_rol_04_contraer_rol_grueso.sql` | Aplicado 2026-12-17 (respaldo previo con `pg_dump`). Gateway local sin `role`; reiniciar `avances-norm-gateway` |
| `supabase/proposals/hse_05_zonas_norte_y_sin_hospital.sql` (Jalisco, Querétaro y Guanajuato a zona Norte; sin hospital IMSS: se borran `hospitals`, `wind_farms.nearest_hospital_id` y la guarda que dejaba a HSE ligarlo) | `docker/local-db/tests/58_hse_05_zonas_norte_y_sin_hospital.sql` | Aplicado 2026-12-17. `final_spec.mjs` y `spec2sql.mjs` ya sin hospitales |
| `supabase/proposals/ops_03_metodo_de_acceso_catalogo.sql` (`projects_backoffice.access_method` → FK a `access_methods`; 49 proyectos ligados, «Mantenimiento» y «Segun se indique» a vacío; respaldo `legacy_archive.projects_access_method_pre_ops03`) | `docker/local-db/tests/75_ops_03_metodo_de_acceso_catalogo.sql` | Aplicado 2026-12-17 |
| `supabase/proposals/alm_05_materiales_solo_catalogo.sql` (solo los 71 materiales del Excel; la historia de los 33 con pareja pasa a su material del Excel (86 renglones del mismo daño y material se juntan sumando cantidad); los 40 sin pareja se borran con 10,217 consumos; `materials.code` obligatorio; respaldo `legacy_archive.*_pre_alm05`) | `docker/local-db/tests/74_alm_05_materiales_solo_catalogo.sql` (52 y 60 leen el respaldo; 37 da de alta herramientas con código) | Aplicado 2026-12-17 |
| `supabase/proposals/rh_13_borrar_colaboradores_sin_puesto.sql` (decisión 17-dic: se borran los 40 activos sin puesto con todo lo suyo; 144 proyectos pierden supervisor/planner/coordinador y 130 asignaciones; respaldo `legacy_archive.*_pre_rh13`) | `docker/local-db/tests/73_rh_13_borrar_colaboradores_sin_puesto.sql` (20, 23 y 45 cuentan lo que queda más lo respaldado; 20, 24, 27, 30, 33, 37 y 39 restauran del respaldo las fichas de las 2 cuentas de prueba) | Aplicado 2026-12-17 |
| `supabase/proposals/hse_07_articulos_hse_en_el_inventario.sql` (P-13: tipo de equipo `cuerda`; `hse_assets.equipment_id`; liga automática por código normalizado en ambos sentidos (vehículo por placas, extintor y botiquín por código interno, cuerda por serie); vista `hse_asset_inventory`. Aún no está en `final_spec.mjs`, como las demás tablas HSE) | `docker/local-db/tests/72_hse_07_articulos_hse_en_el_inventario.sql` | Aplicado 2026-12-17 |
| `supabase/proposals/avi_02_aviso_constancias_7_dias.sql` (P-19: `training_expiry_notice_days` de 30 a 7 días) | `docker/local-db/tests/71_avi_02_aviso_constancias_7_dias.sql` (26 y 59 con constancias que vencen en 5 días) | Aplicado 2026-12-17 |
| `supabase/proposals/kpi_05_cierre_mensual.sql` (P-18: `public.kpi_close_month(mes, área, motivo)`: Calidad o HSE cierran lo suyo desde el día 7 del mes siguiente; foto con desglose y meta congelada; recálculo con motivo; NC en borrador por indicador fuera de meta, una por indicador y mes) | `docker/local-db/tests/70_kpi_05_cierre_mensual.sql` (enero de 2001) | Aplicado 2026-12-17 |
| `supabase/proposals/kpi_04_checklists_y_evidencias.sql` (P-17 parte C: SEG-01 checklists mensuales esperados por equipo activo (artículos asignados, o uno de cada tipo, y un EPP por técnico) y SEG-06 evidencias por día trabajado (PT semanal cubre; «no aplica» fuera; cabecera si el proyecto es de cuerdas). Con esto calculan 17 de 21) | `docker/local-db/tests/69_kpi_04_checklists_y_evidencias.sql` (datos de prueba en mayo de 2031; la 68 ya revisa SEG-08) | Aplicado 2026-12-17 |
| `supabase/proposals/kpi_03_funciones_hse.sql` (P-17 parte B: SEG-02, 03 (TRIR con horas-hombre ajustadas), 04 (con el parámetro P-02), 05 (días hábiles sin no laborables del proyecto), 07, 09 (extintores, botiquín y kit de salud) y 10; se agregan a `private.kpi_facts`) | `docker/local-db/tests/68_kpi_03_funciones_hse.sql` (datos de prueba en abril de 2031) | Aplicado 2026-12-17. Falta la parte C (SEG-01, SEG-06) |
| `supabase/proposals/kpi_02_funciones_calidad.sql` (P-17 parte A: `public.kpi_value(código, mes)` con total y desglose por cliente, parque y servicio; `public.kpi_month_results(mes)` con los 21 indicadores (foto si el mes está cerrado, captura en los manuales, cálculo en los demás); funciones de CAL-01, 03, 04, 05, 06, 07, 08 y 09; solo para quien lee indicadores. Supuesto: definición de servicio activo) | `docker/local-db/tests/66_kpi_02_funciones_calidad.sql` (datos de prueba en marzo de 2031) | Aplicado 2026-12-17. Faltan las partes B (HSE sencillos) y C (SEG-01, SEG-06) |
| `supabase/proposals/app_05_rol_del_dia_y_campos_de_proceso.sql` (`role_assignments` y `process_form_fields` con las columnas que pasó la app; DDL con `node spec2sql.mjs app05`; `process_form_fields` vacía hasta que la app pase sus campos) | `docker/local-db/tests/67_app_05_rol_del_dia_y_campos_de_proceso.sql` (con `spec_vs_db.mjs`: 19 columnas iguales al diagrama) | Aplicado 2026-12-17 |
| `supabase/proposals/rh_12_constancias_sin_matriz.sql` (decisión 17-dic: sin matriz de capacitaciones por ahora; constancias con fecha de emisión opcional y N/A explícito `no_expiry`; vencimiento vacío ⇔ N/A; no se carga dos veces aunque no tenga fecha) | `docker/local-db/tests/65_rh_12_constancias_sin_matriz.sql` | Aplicado 2026-12-17 |
| `supabase/proposals/hse_06_registros_hse_de_la_app.sql` (Control HSE de la app: las 15 tablas de las migraciones 20261217100000/101000/102000 de la rama feat/hse-base, con 12 formatos y 150 preguntas e ids UUIDv5 de la app; adaptadas: personal HSE = hse:write, el técnico escribe por equipo, lee quien tiene hse:read, permiso nuevo `hse:read_health` para signos vitales (TI no, RN-PER-05), HSE lee `/hse/` de los buckets. Aún no están en `final_spec.mjs`) | `docker/local-db/tests/64_hse_06_registros_hse_de_la_app.sql` (la 19 ya cuenta `hse:read_health`) | Aplicado 2026-12-17. Pendiente P-13 (unir artículos HSE con el inventario) |
| `supabase/proposals/hrs_01_ajustes_de_horas.sql` (ajuste de horas RN-HRS-05/P-16: `hour_adjustment_reasons` (vacío, lo llena Operaciones) y `daily_report_adjustments` (solo se agregan; minutos, retrabajo o tipo por renglón; solo planners y TI); vistas `daily_report_segments_effective` y `daily_report_time_totals_effective` que reclasifican con las reglas de horas de la app y recalculan el total; el portal ya no edita renglones, totales, integrantes ni firma de la app) | `docker/local-db/tests/63_hrs_01_ajustes_de_horas.sql` (con `spec_vs_db.mjs`) | Aplicado 2026-12-17 |
| `supabase/proposals/kpi_01_columnas_para_indicadores.sql` (columnas que piden los indicadores: `daily_report_segments.is_rework` (CAL-08), `project_technicians.is_assigned_driver` (SEG-08) y `client_docs_due_on` (SEG-04, solo Gestor documental), condiciones del proyecto `requires_lockout`, `involves_loads`, `has_branded_elevator` (SEG-08) y parámetro `access_docs_same_day_on_time` = 0 (P-02). Supuesto: la fecha de subida de SEG-04 es `access_requested_at`) | `docker/local-db/tests/62_kpi_01_columnas_para_indicadores.sql` (la 19 ya no cuenta el parámetro nuevo) | Aplicado 2026-12-17. Pendiente de las decisiones del usuario |
| `supabase/proposals/app_04_avance_diario_de_danos.sql` (`damage_day_progress` de la versión del 17-dic de «Tablas que usa la app de campo»: avance de cada daño al cerrar el día, un renglón por daño y reporte; DDL con `node spec2sql.mjs app04`; escribe el equipo, leen el equipo y quien ve el daño; sin cambios con el daño finalizado) | `docker/local-db/tests/61_app_04_avance_diario_de_danos.sql` (con `spec_vs_db.mjs`: 24 columnas iguales al diagrama) | Aplicado 2026-12-17 |
| `supabase/proposals/alm_04_parejas_y_grupo_herramientas.sql` (respuestas de Almacén: TUBO DE VACIO → Sonda de vacío MAT-CON-0057 y DISCOS DE BELCRO → Disco de goma con Velcro MAT-CON-0044; FILLER (7800 U 800) y GUANTES NITRILO sin pareja; grupo `herramientas`) | `docker/local-db/tests/60_alm_04_parejas_y_grupo_herramientas.sql` (la 36 ya no cuenta el grupo nuevo) | Aplicado 2026-12-17 |
| `supabase/proposals/avi_01_avisos_de_vencimiento_y_purga.sql` (revisión diaria `private.run_daily_alerts()`: constancias, pólizas (se repite cada 7 días), documentos de vehículo y caducidad o recarga de equipo HSE a la campana; purga de versiones de planeación de más de 3 meses; bitácora `private.alert_log`; parámetros nuevos `insurance_notice_repeat_days` y `document_expiry_notice_days`) | `docker/local-db/tests/59_avi_01_avisos_de_vencimiento_y_purga.sql` | Aplicado 2026-12-17. En Docker se corre a mano; en la nube con `pg_cron` (`docs/PLAN_PRODUCCION.md` §8) |
| `supabase/proposals/per_06_proyectos_por_permiso.sql` (paso 3 de §1.4, parte C: las 54 políticas de «proyectos» y la guarda de daños por permiso; acciones nuevas `repairs:configure`, `field_reports:write`, `warehouse:correct_consumption`) | `docker/local-db/tests/49_per_06_proyectos_por_permiso.sql` | Aplicado 2026-12-16. Ninguna política usa ya la matriz de sub-roles (se retira en el paso 4) |
| `supabase/proposals/per_05_usuarios_por_permiso.sql` (paso 3 de §1.4, parte D: módulo `users`; alta, asignar rol, cambio de correo de cliente y baja solo para RH y TI) | `docker/local-db/tests/48_per_05_usuarios_por_permiso.sql` | Aplicado 2026-12-16. Gestión de usuarios (`/settings`) se abre con el permiso; cierra la brecha B2 |
| `supabase/proposals/per_04_registros_por_permiso.sql` (paso 3 de §1.4, parte A: catálogos, vehículos, RH, procedimientos e indicadores escriben por permiso; `private.registry_write_permissions`) | `docker/local-db/tests/47_per_04_registros_por_permiso.sql` | Aplicado 2026-12-16. «proyectos» sigue con la matriz de sub-roles (parte C). El Gestor documental registra vehículos y RH solo consulta |
| `supabase/proposals/per_03_mis_permisos.sql` (paso 2 de §1.4: `my_permissions()`; el portal lee sus permisos de la base) | `docker/local-db/tests/46_per_03_mis_permisos.sql` | Aplicado 2026-12-16. `catalog.js` queda solo como respaldo para bases sin la función; la prueba 19 lo compara con `role_permissions` en los 17 roles |
| `supabase/proposals/per_02_borrar_puestos_e_inactivos.sql` (144 colaboradores inactivos con su historia, 24 puestos que ya no existen, VISUS) | `docker/local-db/tests/45_per_02_borrar_puestos_e_inactivos.sql` | Aplicado 2026-12-16. **Sin vuelta atrás**: 11 activos quedaron sin puesto (RH les asigna uno), 715 proyectos sin supervisor; los 25 proyectos de VISUS quedan sin contratista |

La prueba 19 compara los permisos con `permisos_por_rol.mjs` (antes en `catalog.js`) e ignora los módulos y roles que agregan los bloques posteriores
(módulos `personal_data`, `staffing`, `leave`, `equipment`, `warehouse`; roles `direccion`, `almacen`, `hse_aux`; parámetro `inventory_overdraw_blocked`): al agregar otro, se suma a esa lista.

Después de aplicar un bloque: `NOTIFY pgrst, 'reload schema';` para que la API vea las tablas nuevas.
