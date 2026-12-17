-- =====================================================================================
-- 80 · VERIFICACIÓN de la Fase A (solo lectura; termina en ROLLBACK).
-- Concilia los conteos esperados (auditoría hoja 1b + Normalización.xlsx + decisiones D1–D7) y lista los valores
-- con dato que no encontraron destino. Estado: OK · REVISAR (pendiente conocido o heurístico) · FALLA (aborta).
-- Uso: psql -v ON_ERROR_STOP=1 -f 80_verificar.sql
-- =====================================================================================
\set ON_ERROR_STOP 1
BEGIN;
SET LOCAL search_path = public;
CREATE TEMP TABLE v (orden serial, area text, chequeo text, esperado bigint, obtenido bigint, tipo text) ON COMMIT DROP;
-- tipo: 'igual' (debe coincidir → FALLA si no) · 'cero' (debe ser 0 → FALLA) · 'info' (REVISAR si > 0)

INSERT INTO v (area, chequeo, esperado, obtenido, tipo) VALUES
-- Paso 0
('paso0', 'repair_damages', 1208, (SELECT count(*) FROM repair_damages), 'igual'),
('paso0', 'repair_process_runs', 4988, (SELECT count(*) FROM repair_process_runs), 'igual'),
('paso0', 'repair_photos', 46907, (SELECT count(*) FROM repair_photos), 'igual'),
('paso0', 'repair_material_usage (19,340 − 604 telas fusionadas)', 18736, (SELECT count(*) FROM repair_material_usage), 'igual'),
('paso0', 'usos de material: activos + archivados en merge_log', 19340,
   (SELECT count(*) FROM repair_material_usage) + (SELECT count(*) FROM material_usage_merge_log), 'igual'),
-- reparaciones
('reparaciones', 'palas físicas (303 con turbina + 333 sin turbina)', 636, (SELECT count(*) FROM wind_turbine_blades), 'igual'),
('reparaciones', 'ids de pala Salvacon ligados', 650, (SELECT count(*) FROM wind_turbine_blade_legacy_refs), 'igual'),
('reparaciones', 'daños sin pala', 0, (SELECT count(*) FROM repair_damages WHERE blade_id IS NULL), 'cero'),
('reparaciones', 'secciones (1,208 × 5)', 6040, (SELECT count(*) FROM repair_damage_sections), 'igual'),
('reparaciones', 'firmas (384 + 383 + 244)', 1011, (SELECT count(*) FROM repair_damage_signoffs), 'igual'),
('reparaciones', 'fotos de reparación', 33638, (SELECT count(*) FROM repair_damage_photos), 'igual'),
('reparaciones', 'fotos de pala', 13269, (SELECT count(*) FROM repair_blade_photos), 'igual'),
('reparaciones', 'fotos sin subtipo', 0, (SELECT count(*) FROM repair_photos p WHERE NOT EXISTS (SELECT 1 FROM repair_damage_photos d WHERE d.photo_id = p.id)
                                                     AND NOT EXISTS (SELECT 1 FROM repair_blade_photos b WHERE b.photo_id = p.id)), 'cero'),
('reparaciones', 'daños aún en el tipo UNON', 0, (SELECT count(*) FROM repair_damages d JOIN repair_damage_types t ON t.id = d.damage_type_id
                                                   WHERE t.name = 'GRIETAS EN LA UNON ADHESIVA DE BS'), 'cero'),
('reparaciones', 'repair_type sin tipo (7 de revisión manual, Hoja 5 B)', 7,
   (SELECT count(*) FROM repair_damages WHERE damage_type_id IS NULL AND NOT legacy_archive.is_nullish(repair_type)), 'igual'),
('reparaciones', 'telas: duplicados fusionados', 604, (SELECT count(*) FROM material_usage_merge_log), 'igual'),
('reparaciones', 'telas: pares pendientes de Ingeniería (68 + 18)', 86,
   (SELECT count(*) FROM repair_material_usage u JOIN materials m ON m.id = u.material_id WHERE m.merged_into_id IS NOT NULL), 'igual'),
('reparaciones', 'materiales consumibles marcados como fusionados', 4, (SELECT count(*) FROM materials WHERE merged_into_id IS NOT NULL), 'igual'),
('reparaciones', 'marcas por material (Sherwin-Williams = 1)', 13, (SELECT count(*) FROM material_brands), 'igual'),
('reparaciones', 'alias de tipo de daño', 71, (SELECT count(*) FROM repair_damage_type_aliases), 'igual'),
-- valores con dato sin destino (o sin convertir): pendientes de revisión
('reparaciones', 'edge con dato sin edge_side', NULL, (SELECT count(*) FROM repair_damages WHERE NOT legacy_archive.is_nullish(edge) AND edge_side IS NULL), 'info'),
('reparaciones', 'surface con dato sin shell_side', NULL, (SELECT count(*) FROM repair_damages WHERE NOT legacy_archive.is_nullish(surface) AND shell_side IS NULL), 'info'),
('reparaciones', 'dimensions A×B sin length/width', NULL, (SELECT count(*) FROM repair_damages WHERE NOT legacy_archive.is_nullish(dimensions)
   AND dimensions !~ '^\s*[0-9]+([.,][0-9]+)?\s*$' AND length_mm IS NULL), 'info'),
('reparaciones', 'depth con dato sin depth_mm', NULL, (SELECT count(*) FROM repair_damages WHERE NOT legacy_archive.is_nullish(depth) AND depth_mm IS NULL), 'info'),
('reparaciones', 'damage_age con dato sin meses', NULL, (SELECT count(*) FROM repair_damages WHERE NOT legacy_archive.is_nullish(damage_age) AND damage_age_months IS NULL), 'info'),
('reparaciones', 'cure_time con dato sin minutos (número sin unidad)', NULL, (SELECT count(*) FROM repair_process_runs
   WHERE NOT legacy_archive.is_nullish(cure_time) AND cure_time_min IS NULL), 'info'),
('reparaciones', 'quantity_used con dato sin asignar a un material', NULL, (SELECT count(*) FROM repair_process_runs r
   WHERE NOT legacy_archive.is_nullish(r.quantity_used) AND NOT EXISTS (SELECT 1 FROM repair_process_run_materials m WHERE m.run_id = r.id AND m.quantity IS NOT NULL)), 'info'),
('reparaciones', 'posición sin lado reconocible', NULL, (SELECT count(*) FROM repair_process_runs r WHERE r.position_raw_text IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM repair_process_run_sides s WHERE s.run_id = r.id)), 'info'),
('reparaciones', 'mediciones guardadas solo como texto', NULL, (SELECT count(*) FROM repair_process_run_measurements m JOIN repair_parameters p USING (parameter_code)
   WHERE p.value_type <> 'text' AND m.value_num IS NULL), 'info'),
('reparaciones', 'mediciones fuera de rango (vacío < −40 inHg o temperatura > 150 °C)', NULL, (SELECT count(*) FROM repair_process_run_measurements
   WHERE (parameter_code = 'vacio' AND value_num < -40) OR (parameter_code LIKE 'temp%' AND value_num > 150)), 'info'),
('reparaciones', 'uso de material: marca de producto sin mapear (D.5)', NULL, (SELECT count(*) FROM repair_material_usage
   WHERE NOT legacy_archive.is_nullish(brand) AND brand_norm IS NULL), 'info'),
('reparaciones', 'tipos de daño sin nature (punto 2, Ingeniería)', NULL, (SELECT count(*) FROM repair_damage_types WHERE nature IS NULL AND is_active), 'info'),
-- activos y RRHH
('rrhh', 'roles de empresa (44 + 3 empresas del grupo)', 47, (SELECT count(*) FROM company_roles), 'igual'),
('rrhh', 'empresas sin rol', 0, (SELECT count(*) FROM companies c WHERE NOT EXISTS (SELECT 1 FROM company_roles r WHERE r.company_id = c.id)), 'cero'),
('rrhh', 'puestos sin empresa (VISUS, D5)', 1, (SELECT count(*) FROM job_positions WHERE company_id IS NULL), 'igual'),
('rrhh', 'correos (398 − 2 repetidos personal = trabajo)', 396, (SELECT count(*) FROM collaborator_emails), 'igual'),
('rrhh', 'restricciones de salud reales', 13, (SELECT count(*) FROM collaborator_health_restrictions), 'igual'),
('rrhh', 'colaboradores con contacto de emergencia', 145, (SELECT count(*) FROM collaborator_emergency_contacts), 'igual'),
('rrhh', 'colaboradores sin first_name (separar a mano)', NULL, (SELECT count(*) FROM collaborators WHERE first_name IS NULL), 'info'),
('rrhh', 'sin staff_category (position_type = nombre de puesto)', NULL, (SELECT count(*) FROM collaborators WHERE staff_category IS NULL
   AND NOT (legacy_archive.is_nullish(position_type) AND legacy_archive.is_nullish(area))), 'info'),
('rrhh', 'risk_premium con dato sin clase ni tasa', NULL, (SELECT count(*) FROM collaborators WHERE NOT legacy_archive.is_nullish(risk_premium)
   AND risk_class IS NULL AND risk_premium_rate IS NULL), 'info'),
('rrhh', 'relación de emergencia sin catálogo', NULL, (SELECT count(*) FROM collaborators c WHERE NOT legacy_archive.is_nullish(c.emergency_contact_relationship)
   AND NOT EXISTS (SELECT 1 FROM legacy_archive.value_map m WHERE m.domain = 'relationship' AND m.raw_key = legacy_archive.norm_key(c.emergency_contact_relationship))), 'info'),
('rrhh', 'domicilios con texto (parser heurístico: revisar todos)', NULL, (SELECT count(*) FROM collaborators WHERE NOT legacy_archive.is_nullish(residence))
   + (SELECT count(*) FROM companies WHERE NOT legacy_archive.is_nullish(address)) + (SELECT count(*) FROM manufacturers WHERE NOT legacy_archive.is_nullish(location)), 'info'),
-- valores de catálogo que la Fase C convertirá en FK (hoy texto libre de la app)
('fase C', 'marital_status sin mapa', NULL, (SELECT count(*) FROM collaborators c WHERE NOT legacy_archive.is_nullish(c.marital_status)
   AND NOT EXISTS (SELECT 1 FROM legacy_archive.value_map m WHERE m.domain = 'marital_status' AND m.raw_key = legacy_archive.norm_key(c.marital_status))), 'info'),
('fase C', 'education_level sin mapa', NULL, (SELECT count(*) FROM collaborators c WHERE NOT legacy_archive.is_nullish(c.education_level)
   AND NOT EXISTS (SELECT 1 FROM legacy_archive.value_map m WHERE m.domain = 'education_level' AND m.raw_key = legacy_archive.norm_key(c.education_level))), 'info'),
('fase C', 'shift_type sin mapa', NULL, (SELECT count(*) FROM collaborators c WHERE NOT legacy_archive.is_nullish(c.shift_type)
   AND NOT EXISTS (SELECT 1 FROM legacy_archive.value_map m WHERE m.domain = 'shift_type' AND m.raw_key = legacy_archive.norm_key(c.shift_type))), 'info'),
('fase C', 'contract_type sin mapa', NULL, (SELECT count(*) FROM collaborators c WHERE NOT legacy_archive.is_nullish(c.contract_type)
   AND NOT EXISTS (SELECT 1 FROM legacy_archive.value_map m WHERE m.domain = 'contract_type' AND m.raw_key = legacy_archive.norm_key(c.contract_type))), 'info'),
('fase C', 'department sin mapa', NULL, (SELECT count(*) FROM collaborators c WHERE NOT legacy_archive.is_nullish(c.department)
   AND NOT EXISTS (SELECT 1 FROM legacy_archive.value_map m WHERE m.domain = 'department' AND m.raw_key = legacy_archive.norm_key(c.department))), 'info'),
('fase C', 'access_method sin mapa (daños + proyectos)', NULL,
   (SELECT count(*) FROM repair_damages d WHERE NOT legacy_archive.is_nullish(d.access_method)
      AND NOT EXISTS (SELECT 1 FROM legacy_archive.value_map m WHERE m.domain = 'access_method' AND m.raw_key = legacy_archive.norm_key(d.access_method)))
 + (SELECT count(*) FROM projects_backoffice p WHERE NOT legacy_archive.is_nullish(p.access_method)
      AND NOT EXISTS (SELECT 1 FROM legacy_archive.value_map m WHERE m.domain = 'access_method' AND m.raw_key = legacy_archive.norm_key(p.access_method))), 'info'),
-- back-office y app
('proyectos', 'contratista VND GROUP', 768, (SELECT count(*) FROM projects_backoffice p JOIN companies c ON c.id = p.contractor_company_id WHERE c.name = 'VND GROUP'), 'igual'),
('proyectos', 'contratista VISUS → NULL (D5)', 25, (SELECT count(*) FROM projects_backoffice WHERE legacy_archive.norm_key(contractor) = 'VISUS' AND contractor_company_id IS NULL), 'igual'),
('proyectos', 'turbines_planned con texto no numérico', 0, (SELECT count(*) FROM projects_backoffice WHERE NOT legacy_archive.is_nullish(turbines_planned)
   AND turbines_planned_norm IS NULL), 'cero'),
('proyectos', 'miembros de eventos de rol', 244, (SELECT count(*) FROM project_role_event_members), 'igual'),
('proyectos', 'proyecto «prueba» borrado (D3)', 0, (SELECT count(*) FROM projects WHERE name = 'prueba'), 'cero'),
('proyectos', 'proyectos de la app sin parque (D3)', 0, (SELECT count(*) FROM projects WHERE wind_farm_id IS NULL), 'cero'),
('proyectos', 'miembros de proyecto (39 − 4 de «prueba»)', 35, (SELECT count(*) FROM project_members), 'igual'),
('proyectos', 'alias de sección de turbina', 16, (SELECT count(*) FROM turbine_section_aliases), 'igual'),
('proyectos', 'imágenes stitched', 4180, (SELECT count(*) FROM turbine_stitched_images), 'igual'),
('proyectos', 'turbinas con lat/lon', 375, (SELECT count(*) FROM turbines WHERE lat IS NOT NULL), 'igual'),
('proyectos', 'módulos de usuario (45 + 45)', 90, (SELECT count(*) FROM user_modules), 'igual'),
('proyectos', 'campos faltantes de wtgm', 9, (SELECT count(*) FROM wtgm_missing_fields), 'igual'),
('proyectos', 'turbinas de la app sin turbina real (vínculo manual)', NULL, (SELECT count(*) FROM turbines WHERE wind_turbine_id IS NULL), 'info');

SELECT area, chequeo, esperado, obtenido,
       CASE WHEN tipo = 'igual' AND obtenido = esperado THEN 'OK'
            WHEN tipo = 'cero' AND obtenido = 0 THEN 'OK'
            WHEN tipo = 'info' AND obtenido = 0 THEN 'OK'
            WHEN tipo = 'info' THEN 'REVISAR'
            ELSE 'FALLA' END AS estado
FROM v ORDER BY orden;

DO $$ DECLARE n int; BEGIN
  SELECT count(*) INTO n FROM v WHERE (tipo = 'igual' AND obtenido IS DISTINCT FROM esperado) OR (tipo = 'cero' AND obtenido <> 0);
  IF n > 0 THEN RAISE EXCEPTION '80_verificar: % chequeo(s) en FALLA', n; END IF;
  RAISE NOTICE '80_verificar: sin FALLAS';
END $$;
ROLLBACK;
