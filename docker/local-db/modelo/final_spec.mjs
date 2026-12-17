// Modelo del portal con los requisitos finales (2026-12-15): docs/MODELO_DATOS_PORTAL.md.
// Incluye las tablas de la app de campo («Tablas que usa la app de campo», Enrique, 15-dic), normalizadas. Columna: "nombre:tipo:FLAGS" (PK, NN, UQ, FK>tabla.columna).
const Z = (id, title, fill, stroke, head, cols, sub) => ({ id, title, fill, stroke, head, cols, sub });
export const ZONES = [
  Z('base', 'Base compartida', '#ECEFF1', '#607D8B', '#CFD8DC', 1, ''),
  Z('rh', 'Recursos Humanos', '#EEF4FC', '#6C8EBF', '#DAE8FC', 5, ''),
  Z('ops', 'Operaciones', '#E8F5F3', '#00897B', '#B2DFDB', 2, ''),
  Z('veh', 'Vehículos', '#EEEFF9', '#5C6BC0', '#C5CAE9', 2, ''),
  Z('alm', 'Almacén', '#F5F0EB', '#8D6E63', '#D7CCC8', 3, ''),
  Z('calidad', 'Calidad', '#F7EEF9', '#9C27B0', '#E1BEE7', 4, ''),
  Z('hse', 'HSE', '#FFF6EC', '#FB8C00', '#FFE0B2', 5, ''),
  Z('app', 'App de campo', '#EDF7EE', '#43A047', '#C8E6C9', 3, ''),
];
export const BAND = ['ops', 'app', 'veh', 'alm', 'calidad', 'hse'];
export const UNIFIED_SUB = {
  ops: 'Requisiciones: solo folio de ODOO y captura de pantalla. Firma del semanal por proyecto y semana. Nota semanal por equipo (planner); si detiene el trabajo avisa al supervisor. Planificación: borrador único y versiones (3 meses). Calendario del proyecto: días de trabajo (ISO) y días no laborables; los lee la app. Calculado: semanal, avance, tablero.',
  veh: 'Asignación semanal por equipo: cada equipo lleva su camioneta, sin compartir (zona = estado del parque), pólizas, servicios y documentos. Aseguradoras y arrendadoras = companies. Calculado: próximo servicio (km o meses, lo que ocurra primero), póliza vencida, disponibilidad.',
  alm: 'Un solo almacén. Entradas, asignación por equipo, adicional, sobrante a otro proyecto, devoluciones y ajustes por conteo físico. Herramientas y consumibles por cantidad; EPP con certificado por pieza. Calculado: existencias, saldo por equipo, semanal (corte domingo), excedidos, pendientes de devolver. El consumo lo manda la app por reparación (repair_material_consumptions).',
  app: 'Tablas del PDF «Tablas que usa la app de campo», tal cual (decisión 15-dic). Lo que captura el teléfono sin señal y envía como upsert (ids UUID del teléfono): reporte diario por equipo y fecha, integrantes del día, hitos con foto, renglones y totales de horas, firma (bucket signatures), procesos de reparación, fotos (bucket field-photos) y consumo de material; perfil de flujo por servicio; avance diario de cada daño; rol del día (Principal / Ayudante) y campos de cada proceso. Las horas se ajustan aparte (daily_report_adjustments), sin tocar lo de la app. Los registros HSE de la app están en la zona HSE.',
  calidad: 'Informes con versiones y firma del cliente, control documental (Calidad y HSE), no conformidades e indicadores. Calculado: versión vigente, mes del informe (fecha del servicio), fecha original de una acción.',
  hse: 'Requisitos de acceso por cliente, reemplazos, llamadas de atención (verbal o acta), incidentes, revisiones de equipo, Calendario SST (el hospital por parque quedó fuera de alcance, hse_05). Reutiliza NC, documentos e indicadores de Calidad y el equipo de RH. Control HSE (tablas hse_*): los registros que manda la app (signos vitales, plática RS, PT, JSA/AST, cabecera, LOTO, checklists mensuales y reemplazo de EPP); la base calcula retardo, duplicados y reloj sospechoso; los artículos se ligan al inventario (equipment, vehicles). Calculado: apto / no apto, próxima revisión, cumplimiento y bandas.',
};

const T = (zone, name, ...cols) => ({ zone, name, cols });
export const TABLES = [
  // ---------------- Base (va a Sistema)
  T('base', 'stored_files', 'id:uuid:PK NN', 'bucket:text:NN', 'path:text:NN UQ', 'original_name:text:NN', 'mime_type:text:NN',
    'size_bytes:bigint:NN', 'sha256:text:NN UQ', 'uploaded_by:uuid:FK>staff_members.user_id', 'uploaded_at:timestamptz:NN'),
  T('base', 'role_keys', 'key:text:PK NN', 'name:text:NN UQ', 'area:text'),
  T('base', 'user_roles', 'user_id:uuid:PK NN FK>auth.users.id', 'role_key:text:PK NN FK>role_keys.key',
    'assigned_by:uuid:FK>staff_members.user_id', 'assigned_at:timestamptz:NN'),
  T('base', 'business_parameters', 'code:text:PK NN', 'name:text:NN', 'value:numeric:NN', 'unit:text', 'area:text', 'note:text'),
  T('base', 'app_modules', 'code:text:PK NN', 'name:text:NN', 'hub:text:NN'),
  T('base', 'module_actions', 'module_code:text:PK NN FK>app_modules.code', 'action:text:PK NN', 'description:text'),
  T('base', 'role_permissions', 'role_key:text:PK NN FK>role_keys.key', 'module_code:text:PK NN FK>module_actions.module_code', 'action:text:PK NN'),
  T('base', 'client_platforms', 'code:text:PK NN', 'name:text:NN UQ', 'url:text'),

  // ---------------- RH
  T('rh', 'collaborator_identity', 'collaborator_id:uuid:PK NN FK>collaborators.id', 'curp:text:NN UQ', 'rfc:text:UQ', 'nss:text:UQ'),
  T('rh', 'collaborator_health', 'collaborator_id:uuid:PK NN FK>collaborators.id', 'blood_type:text'),
  T('rh', 'collaborator_consents', 'collaborator_id:uuid:PK NN FK>collaborators.id', 'consent_type:text:PK NN', 'granted_on:date:NN',
    'file_id:uuid:FK>stored_files.id'),
  T('rh', 'document_types', 'code:text:PK NN', 'name:text:NN', 'applies_to:text:NN', 'is_mandatory_for_hire:boolean:NN', 'requires_expiry:boolean:NN',
    'is_health:boolean:NN'),
  T('rh', 'collaborator_documents', 'id:uuid:PK NN', 'collaborator_id:uuid:NN FK>collaborators.id', 'document_type_code:text:NN FK>document_types.code',
    'file_id:uuid:NN FK>stored_files.id', 'issued_on:date', 'expires_on:date', 'created_at:timestamptz:NN'),
  T('rh', 'equipment_types', 'code:text:PK NN', 'name:text:NN', 'area:text:NN', 'tracks_expiry:boolean:NN',
    'inspection_interval_months:smallint', 'service_interval_months:smallint'),
  T('rh', 'facilities', 'id:uuid:PK NN', 'name:text:NN UQ', 'address:text'),
  T('rh', 'equipment', 'id:uuid:PK NN', 'equipment_type_code:text:NN FK>equipment_types.code', 'internal_code:text:UQ',
    'material_id:uuid:FK>materials.id', 'parent_equipment_id:uuid:FK>equipment.id', 'serial_number:text:UQ', 'brand:text', 'model:text',
    'capacity:numeric', 'capacity_unit_code:text:FK>measurement_units.code', 'expires_on:date', 'certificate_file_id:uuid:FK>stored_files.id',
    'vehicle_id:uuid:FK>vehicles.id', 'facility_id:uuid:FK>facilities.id'),
  T('rh', 'equipment_assignments', 'id:uuid:PK NN', 'equipment_id:uuid:NN FK>equipment.id', 'collaborator_id:uuid:FK>collaborators.id',
    'project_id:uuid:FK>projects_backoffice.id', 'assigned_on:date:NN', 'returned_on:date', 'return_condition:text'),
  T('rh', 'uniform_items', 'code:text:PK NN', 'name:text:NN'),
  T('rh', 'uniform_deliveries', 'id:uuid:PK NN', 'collaborator_id:uuid:NN FK>collaborators.id', 'item_code:text:NN FK>uniform_items.code', 'size:text',
    'quantity:smallint:NN', 'delivered_on:date:NN'),
  T('rh', 'courses', 'code:text:PK NN', 'name:text:NN', 'is_height_work:boolean:NN', 'default_validity_months:smallint'),
  T('rh', 'collaborator_trainings', 'id:uuid:PK NN', 'collaborator_id:uuid:NN FK>collaborators.id', 'course_code:text:NN FK>courses.code',
    'completed_on:date', 'expires_on:date', 'dc3_folio:text', 'file_id:uuid:FK>stored_files.id',
    'no_expiry:boolean:NN'),  // rh_12 (17-dic): fecha de emisión opcional y vigencia N/A explícita
  T('rh', 'training_plans', 'plan_year:smallint:PK NN', 'approved_by:uuid:FK>staff_members.user_id', 'approved_at:timestamptz',
    'approval_comment:text'),
  T('rh', 'training_plan_items', 'id:uuid:PK NN', 'plan_year:smallint:NN FK>training_plans.plan_year', 'course_code:text:NN FK>courses.code',
    'collaborator_id:uuid:FK>collaborators.id', 'planned_month:smallint:NN'),
  T('rh', 'leave_types', 'code:text:PK NN', 'name:text:NN', 'counts_against_vacation:boolean:NN'),
  T('rh', 'vacation_entitlements', 'from_year:smallint:PK NN', 'to_year:smallint:PK NN', 'days:smallint:NN'),
  T('rh', 'leave_requests', 'id:uuid:PK NN', 'collaborator_id:uuid:NN FK>collaborators.id', 'leave_type_code:text:NN FK>leave_types.code',
    'start_date:date:NN', 'end_date:date:NN', 'reason:text', 'status:text:NN', 'is_urgent:boolean:NN', 'requested_at:timestamptz:NN'),
  T('rh', 'leave_request_approvals', 'request_id:uuid:PK NN FK>leave_requests.id', 'approver_id:uuid:PK NN FK>staff_members.user_id',
    'approver_role:text:NN', 'decision:text:NN', 'decided_at:timestamptz:NN', 'comment:text'),
  T('rh', 'staffing_requests', 'id:uuid:PK NN', 'requested_by:uuid:NN FK>collaborators.id', 'job_position_id:uuid:NN FK>job_positions.id',
    'department_code:text:NN FK>departments.code', 'headcount:smallint:NN', 'justification:text', 'status:text:NN',
    'decided_by:uuid:FK>staff_members.user_id', 'decided_at:timestamptz', 'decision_comment:text'),
  T('rh', 'staffing_request_hires', 'collaborator_id:uuid:PK NN FK>collaborators.id', 'staffing_request_id:uuid:NN FK>staffing_requests.id'),

  // ---------------- Operaciones
  T('ops', 'odoo_requisitions', 'id:uuid:PK NN', 'folio:text:NN UQ', 'project_id:uuid:FK>projects_backoffice.id',
    'screenshot_file_id:uuid:NN FK>stored_files.id', 'registered_by:uuid:NN FK>staff_members.user_id', 'registered_at:timestamptz:NN'),
  T('ops', 'weekly_report_signoffs', 'project_id:uuid:PK NN FK>projects_backoffice.id', 'week_start:date:PK NN', 'signer_name:text:NN',
    'signed_by:uuid:FK>auth.users.id', 'signature_file_id:uuid:FK>stored_files.id', 'signed_at:timestamptz:NN'),
  // hrs_01: ajuste de horas con control de cambios (RN-HRS-05, P-16). No sobrescribe el dato de la app.
  T('ops', 'hour_adjustment_reasons', 'code:text:PK NN', 'name:text:NN UQ', 'is_active:boolean:NN', 'sort_order:integer:NN'),
  T('ops', 'daily_report_adjustments', 'id:uuid:PK NN', 'report_id:uuid:NN FK>daily_reports.id', 'seq:smallint:NN', 'field:text:NN',
    'old_value:text', 'new_value:text:NN', 'reason_code:text:NN FK>hour_adjustment_reasons.code', 'justification:text:NN',
    'adjusted_by:uuid:NN FK>staff_members.user_id', 'adjusted_at:timestamptz:NN'),
  T('ops', 'planning_drafts', 'project_id:uuid:PK NN FK>projects_backoffice.id', 'snapshot:jsonb:NN', 'saved_by:uuid:NN FK>staff_members.user_id',
    'saved_at:timestamptz:NN'),
  T('ops', 'planning_versions', 'project_id:uuid:PK NN FK>projects_backoffice.id', 'version_no:integer:PK NN', 'snapshot:jsonb:NN',
    'created_by:uuid:NN FK>staff_members.user_id', 'created_at:timestamptz:NN', 'restored_from:integer'),
  T('ops', 'project_non_working_days', 'project_id:uuid:PK NN FK>projects_backoffice.id', 'non_working_on:date:PK NN', 'reason:text:NN'),
  T('ops', 'team_weekly_notes', 'team_id:uuid:PK NN FK>project_teams.id', 'week_start:date:PK NN', 'note:text:NN', 'stops_work:boolean:NN',
    'written_by:uuid:NN FK>staff_members.user_id', 'written_at:timestamptz:NN'),

  // ---------------- App de campo
  T('app', 'daily_reports', 'id:uuid:PK NN', 'project_id:uuid:NN FK>projects_backoffice.id', 'team_id:uuid:NN FK>project_teams.id',
    'report_date:date:NN', 'flow:text:NN', 'status:text:NN', 'planned_minutes:integer:NN', 'technician_count:smallint:NN',
    'is_non_working_day:boolean:NN', 'opened_by:uuid:NN FK>collaborators.id', 'opened_at:timestamptz:NN', 'closed_at:timestamptz',
    'closed_offline:boolean:NN', 'device_id:text', 'app_version:text'),
  T('app', 'daily_report_crew', 'report_id:uuid:PK NN FK>daily_reports.id', 'collaborator_id:uuid:PK NN FK>collaborators.id',
    'day_role:text:NN', 'is_leader:boolean:NN', 'name_snapshot:text:NN', 'position_snapshot:text:NN'),
  T('app', 'photos', 'id:uuid:PK NN', 'context:text:NN', 'project_id:uuid:NN FK>projects_backoffice.id', 'report_id:uuid:FK>daily_reports.id',
    'turbine_id:uuid:FK>wind_turbines.id', 'photo_kind:text', 'blade_position:text', 'damage_id:uuid:FK>repair_damages.id',
    'process_id:smallint:FK>repair_processes.id', 'photo_type_id:smallint:FK>repair_photo_types.id', 'taken_by:uuid:NN FK>collaborators.id',
    'taken_by_role:text', 'captured_at:timestamptz:NN', 'capture_elapsed_ms:bigint:NN', 'capture_boot_count:integer', 'gps_lat:float8',
    'gps_lon:float8', 'gps_accuracy_m:float8', 'storage_path:text:NN', 'sha256:text:NN', 'width_px:integer:NN', 'height_px:integer:NN',
    'size_bytes:bigint:NN', 'watermark_applied:boolean:NN', 'watermark_text:text:NN', 'turbine_name_snapshot:text',
    'replaces_photo_id:uuid:FK>photos.id', 'is_active:boolean:NN', 'review_status:text', 'reviewed_by:uuid:FK>collaborators.id',
    'reviewed_at:timestamptz', 'rejection_comment:text', 'comment:text'),
  T('app', 'daily_report_milestones', 'id:uuid:PK NN', 'report_id:uuid:NN FK>daily_reports.id', 'seq:integer:NN', 'milestone:text:NN',
    'turbine_id:uuid:FK>wind_turbines.id', 'photo_id:uuid:NN UQ FK>photos.id', 'occurred_at:timestamptz:NN', 'standby_reason:text',
    'recorded_by:uuid:NN FK>collaborators.id', 'counts_for_hours:boolean:NN', 'wtg_concluded:boolean'),
  T('app', 'daily_report_segments', 'report_id:uuid:PK NN FK>daily_reports.id', 'seq:smallint:PK NN', 'pdf_row:integer:NN', 'kind:text:NN',
    'detail:text', 'activity_label:text', 'turbine_id:uuid:FK>wind_turbines.id', 'standby_reason:text', 'started_at:timestamptz:NN',
    'ended_at:timestamptz:NN', 'minutes:integer:NN', 'bucket:text:NN', 'is_rework:boolean:NN'),  // is_rework: kpi_01 (CAL-08)
  T('app', 'daily_report_time_totals', 'report_id:uuid:PK NN FK>daily_reports.id', 'base_minutes:integer:NN', 'travel_minutes:integer:NN',
    'work_minutes:integer:NN', 'standby_minutes:integer:NN', 'overtime_minutes:integer:NN', 'offworkday_standby_minutes:integer:NN',
    'non_computable_minutes:integer:NN', 'total_minutes:integer:NN', 'start_at:timestamptz:NN', 'ordinary_end_at:timestamptz:NN',
    'end_at:timestamptz:NN'),
  T('app', 'report_signatures', 'report_id:uuid:PK NN FK>daily_reports.id', 'signer_role:text:NN', 'signer_name:text:NN',
    'signature_sha256:text:NN', 'signature_path:text:NN', 'signed_at:timestamptz:NN', 'unsynced_items_count:integer:NN'),
  T('app', 'process_runs', 'id:uuid:PK NN', 'damage_id:uuid:NN FK>repair_damages.id', 'process_id:smallint:NN FK>repair_processes.id',
    'collaborator_id:uuid:FK>collaborators.id', 'status:text:NN', 'params:jsonb:NN', 'submitted_at:timestamptz', 'attempt:smallint:NN',
    'quality_reviewed_by:uuid:FK>staff_members.user_id', 'quality_reviewed_at:timestamptz', 'quality_comment:text', 'updated_at:timestamptz:NN'),
  T('app', 'repair_material_consumptions', 'id:uuid:PK NN', 'project_id:uuid:NN FK>projects_backoffice.id',
    'turbine_id:uuid:NN FK>wind_turbines.id', 'damage_id:uuid:NN FK>repair_damages.id', 'material_id:uuid:NN FK>materials.id',
    'quantity:numeric:NN', 'unit:text:NN', 'lot_serial:text', 'comment:text', 'photo_id:uuid', 'photo_storage_path:text',
    'photo_captured_at:timestamptz', 'recorded_by:uuid:NN FK>collaborators.id', 'recorded_at:timestamptz:NN', 'voided:boolean:NN',
    'voided_at:timestamptz', 'voided_by:uuid:FK>collaborators.id', 'source:text:NN', 'updated_at:timestamptz:NN'),
  // app_05: rol del día y campos de cada proceso (columnas que pasó el equipo de la app, 17-dic)
  T('app', 'role_assignments', 'id:uuid:PK NN', 'project_id:uuid:NN FK>projects_backoffice.id', 'team_id:uuid:NN FK>project_teams.id',
    'role:text:NN', 'collaborator_id:uuid:NN FK>collaborators.id', 'assumed_at:timestamptz:NN', 'released_at:timestamptz',
    'release_reason:text', 'released_by:uuid:FK>collaborators.id', 'device_id:text', 'app_version:text', 'created_at:timestamptz:NN'),
  T('app', 'process_form_fields', 'process_id:smallint:PK NN FK>repair_processes.id', 'field_key:text:PK NN', 'label:text:NN',
    'data_type:text:NN', 'unit:text', 'is_required:boolean:NN', 'sort_order:smallint:NN'),
  // app_04: avance diario de cada daño de palas («Tablas que usa la app de campo», versión del 17-dic)
  T('app', 'damage_day_progress', 'id:uuid:PK NN', 'project_id:uuid:NN FK>projects_backoffice.id',
    'turbine_id:uuid:NN FK>wind_turbines.id', 'damage_id:uuid:NN FK>repair_damages.id', 'report_id:uuid:NN FK>daily_reports.id',
    'report_date:date:NN', 'process_id_at_close:integer:FK>repair_processes.id', 'done_count_at_close:integer:NN', 'state:text:NN',
    'comment:text', 'no_photo_reason:text', 'photo_id:uuid', 'photo_sha256:text', 'storage_path:text', 'photo_captured_at:timestamptz',
    'photo_capture_elapsed_ms:bigint', 'photo_capture_boot_count:integer', 'photo_watermark_text:text', 'gps_lat:float8',
    'gps_lon:float8', 'gps_accuracy_m:float8', 'recorded_by:uuid:NN FK>collaborators.id', 'recorded_at:timestamptz:NN',
    'updated_at:timestamptz:NN'),
  T('app', 'service_profiles', 'service_id:uuid:PK NN FK>services.id', 'flow:text:NN'),
  // app_03: familias del catálogo de daños («Catalogo de danos.xlsx», 17-dic)
  T('app', 'repair_damage_families', 'code:text:PK NN', 'name:text:NN UQ', 'sort_order:integer:NN'),

  // ---------------- Vehículos
  T('veh', 'operating_zones', 'code:text:PK NN', 'name:text:NN UQ'),
  T('veh', 'mx_states', 'code:text:PK NN', 'name:text:NN UQ', 'zone_code:text:NN FK>operating_zones.code'),
  T('veh', 'vehicle_models', 'id:uuid:PK NN', 'brand:text:NN', 'model:text:NN', 'service_interval_km:integer', 'service_interval_months:smallint'),
  T('veh', 'vehicle_assignments', 'id:uuid:PK NN', 'vehicle_id:uuid:NN FK>vehicles.id', 'team_id:uuid:FK>project_teams.id',
    'week_start:date:NN', 'assigned_by:uuid:NN FK>staff_members.user_id', 'created_at:timestamptz:NN'),
  T('veh', 'vehicle_insurance_policies', 'id:uuid:PK NN', 'vehicle_id:uuid:NN FK>vehicles.id', 'insurer_company_id:uuid:NN FK>companies.id',
    'policy_number:text:NN', 'starts_on:date:NN', 'expires_on:date:NN', 'file_id:uuid:FK>stored_files.id'),
  T('veh', 'vehicle_services', 'id:uuid:PK NN', 'vehicle_id:uuid:NN FK>vehicles.id', 'serviced_on:date:NN', 'odometer_km:integer:NN', 'notes:text',
    'file_id:uuid:FK>stored_files.id'),
  T('veh', 'vehicle_documents', 'id:uuid:PK NN', 'vehicle_id:uuid:NN FK>vehicles.id', 'document_type_code:text:NN FK>document_types.code',
    'file_id:uuid:NN FK>stored_files.id', 'issued_on:date', 'expires_on:date'),

  // ---------------- Almacén
  T('alm', 'measurement_units', 'code:text:PK NN', 'name:text:NN UQ'),
  T('alm', 'material_groups', 'code:text:PK NN', 'name:text:NN UQ'),
  T('alm', 'warehouse_receipts', 'id:uuid:PK NN', 'received_on:date:NN', 'requisition_id:uuid:FK>odoo_requisitions.id',
    'recorded_by:uuid:NN FK>staff_members.user_id', 'notes:text', 'created_at:timestamptz:NN'),
  T('alm', 'warehouse_receipt_items', 'receipt_id:uuid:PK NN FK>warehouse_receipts.id', 'material_id:uuid:PK NN FK>materials.id', 'quantity:numeric:NN'),
  T('alm', 'team_material_movements', 'id:uuid:PK NN', 'kind:text:NN', 'from_team_id:uuid:FK>project_teams.id',
    'to_team_id:uuid:FK>project_teams.id', 'received_by_collaborator_id:uuid:FK>collaborators.id', 'moved_on:date:NN', 'recorded_by:uuid:NN FK>staff_members.user_id', 'notes:text',
    'created_at:timestamptz:NN'),
  T('alm', 'team_material_movement_items', 'movement_id:uuid:PK NN FK>team_material_movements.id', 'line_no:smallint:PK NN',
    'material_id:uuid:NN FK>materials.id', 'lot_number:text', 'quantity:numeric:NN'),
  T('alm', 'team_material_movement_pieces', 'movement_id:uuid:PK NN FK>team_material_movements.id', 'equipment_id:uuid:PK NN FK>equipment.id'),
  T('alm', 'inventory_adjustment_reasons', 'code:text:PK NN', 'name:text:NN UQ'),
  T('alm', 'inventory_adjustments', 'id:uuid:PK NN', 'adjusted_on:date:NN', 'reason_code:text:NN FK>inventory_adjustment_reasons.code',
    'recorded_by:uuid:NN FK>staff_members.user_id', 'notes:text', 'created_at:timestamptz:NN'),
  T('alm', 'inventory_adjustment_items', 'adjustment_id:uuid:PK NN FK>inventory_adjustments.id', 'material_id:uuid:PK NN FK>materials.id',
    'quantity_delta:numeric:NN'),

  // ---------------- Calidad
  T('calidad', 'service_reports', 'id:uuid:PK NN', 'project_id:uuid:FK>projects_backoffice.id', 'repair_damage_id:uuid:UQ FK>repair_damages.id',
    'report_type:text:NN', 'folio:text:NN UQ',
    'due_on:date', 'created_at:timestamptz:NN'),
  T('calidad', 'service_report_versions', 'report_id:uuid:PK NN FK>service_reports.id', 'version_no:smallint:PK NN', 'status:text:NN',
    'file_id:uuid:FK>stored_files.id', 'created_by:uuid:NN FK>staff_members.user_id', 'created_at:timestamptz:NN',
    'released_by:uuid:FK>staff_members.user_id', 'released_at:timestamptz', 'client_signed_by:uuid:FK>auth.users.id',
    'client_signed_at:timestamptz', 'client_signature_file_id:uuid:FK>stored_files.id'),
  T('calidad', 'service_report_observations', 'id:uuid:PK NN', 'report_id:uuid:NN FK>service_report_versions.report_id', 'version_no:smallint:NN',
    'comment:text:NN', 'raised_by:uuid:NN FK>staff_members.user_id', 'raised_at:timestamptz:NN', 'resolved_at:timestamptz'),
  T('calidad', 'service_ratings', 'id:uuid:PK NN', 'project_id:uuid:NN FK>projects_backoffice.id', 'rated_by:uuid:FK>company_contacts.id',
    'score:smallint:NN', 'rated_on:date:NN', 'comment:text'),
  T('calidad', 'sgi_processes', 'code:text:PK NN', 'name:text:NN', 'area:text:NN', 'code_prefix:text:NN UQ', 'approver_job_position_id:uuid:FK>job_positions.id'),
  T('calidad', 'controlled_documents', 'id:uuid:PK NN', 'area:text:NN', 'process_code:text:NN FK>sgi_processes.code', 'code:text:NN UQ',
    'title:text:NN', 'kind:text:NN'),
  T('calidad', 'controlled_document_versions', 'document_id:uuid:PK NN FK>controlled_documents.id', 'revision_no:smallint:PK NN',
    'file_id:uuid:NN FK>stored_files.id', 'status:text:NN', 'submitted_at:timestamptz', 'approved_by:uuid:FK>staff_members.user_id',
    'approved_at:timestamptz', 'rejection_comment:text'),
  T('calidad', 'nonconformity_origins', 'code:text:PK NN', 'name:text:NN', 'area:text:NN'),
  T('calidad', 'nonconformities', 'id:uuid:PK NN', 'area:text:NN', 'folio:text:NN', 'origin_code:text:NN FK>nonconformity_origins.code',
    'project_id:uuid:FK>projects_backoffice.id', 'company_id:uuid:FK>companies.id', 'description:text:NN', 'detected_on:date:NN',
    'reported_by:uuid:NN FK>staff_members.user_id', 'containment:text', 'root_cause_method:text', 'response_due_on:date',
    'evidence_sent_at:timestamptz', 'verified_by:uuid:FK>staff_members.user_id', 'verified_on:date',
    'client_validated_by:uuid:FK>company_contacts.id', 'client_validated_on:date', 'kpi_code:text:FK>kpi_definitions.code',
    'closed_at:timestamptz'),
  T('calidad', 'nonconformity_causes', 'nonconformity_id:uuid:PK NN FK>nonconformities.id', 'seq:smallint:PK NN', 'category:text', 'cause_text:text:NN'),
  T('calidad', 'corrective_actions', 'id:uuid:PK NN', 'nonconformity_id:uuid:NN FK>nonconformities.id', 'description:text:NN',
    'responsible_id:uuid:NN FK>collaborators.id', 'due_on:date:NN', 'completed_on:date'),
  T('calidad', 'corrective_action_files', 'action_id:uuid:PK NN FK>corrective_actions.id', 'file_id:uuid:PK NN FK>stored_files.id'),
  T('calidad', 'corrective_action_reschedules', 'id:uuid:PK NN', 'action_id:uuid:NN FK>corrective_actions.id', 'previous_due_on:date:NN',
    'new_due_on:date:NN', 'justification:text:NN', 'authorized_by:uuid:NN FK>staff_members.user_id', 'created_at:timestamptz:NN'),
  T('calidad', 'customer_complaints', 'id:uuid:PK NN', 'company_id:uuid:NN FK>companies.id', 'project_id:uuid:FK>projects_backoffice.id',
    'received_on:date:NN', 'description:text:NN', 'nonconformity_id:uuid:FK>nonconformities.id'),
  T('calidad', 'kpi_definitions', 'code:text:PK NN', 'area:text:NN', 'name:text:NN', 'unit:text:NN', 'direction:text:NN',
    'multiplier:numeric:NN', 'capture_mode:text:NN', 'target:numeric', 'warning_threshold:numeric', 'standard_ref:text'),
  T('calidad', 'kpi_monthly_snapshots', 'id:uuid:PK NN', 'kpi_code:text:NN FK>kpi_definitions.code', 'period_month:date:NN',
    'company_id:uuid:FK>companies.id', 'wind_farm_id:uuid:FK>wind_farms.id', 'service_id:uuid:FK>services.id', 'numerator:numeric:NN',
    'denominator:numeric:NN', 'multiplier:numeric:NN', 'target:numeric', 'warning_threshold:numeric', 'comment:text',
    'captured_by:uuid:FK>staff_members.user_id', 'computed_at:timestamptz:NN'),
  T('calidad', 'kpi_monthly_reports', 'period_month:date:PK NN', 'key_message:text', 'relevant_facts:text',
    'file_id:uuid:FK>stored_files.id', 'created_at:timestamptz:NN'),
  T('calidad', 'kpi_report_signoffs', 'period_month:date:PK NN FK>kpi_monthly_reports.period_month', 'role:text:PK NN',
    'signed_by:uuid:NN FK>staff_members.user_id', 'signed_at:timestamptz:NN'),

  // ---------------- HSE
  T('hse', 'client_access_requirements', 'id:uuid:PK NN', 'company_id:uuid:NN FK>companies.id', 'service_id:uuid:FK>services.id',
    'course_code:text:FK>courses.code', 'document_type_code:text:FK>document_types.code'),
  T('hse', 'personnel_replacements', 'id:uuid:PK NN', 'project_id:uuid:NN FK>projects_backoffice.id', 'replaced_collaborator_id:uuid:NN FK>collaborators.id',
    'replacement_collaborator_id:uuid:NN FK>collaborators.id', 'requested_by:uuid:NN FK>staff_members.user_id', 'requested_at:timestamptz:NN',
    'docs_complete_at_request:boolean', 'status:text:NN', 'authorized_by:uuid:FK>staff_members.user_id', 'authorized_at:timestamptz'),
  T('hse', 'disciplinary_notices', 'id:uuid:PK NN', 'collaborator_id:uuid:NN FK>collaborators.id', 'kind:text:NN', 'issued_on:date:NN',
    'issued_by:uuid:NN FK>staff_members.user_id', 'area:text:NN', 'reason:text:NN'),
  T('hse', 'equipment_checks', 'id:uuid:PK NN', 'equipment_id:uuid:NN FK>equipment.id', 'kind:text:NN', 'performed_on:date:NN',
    'result:text:NN', 'performed_by:uuid:FK>collaborators.id', 'notes:text', 'file_id:uuid:FK>stored_files.id'),
  T('hse', 'sst_activity_types', 'code:text:PK NN', 'name:text:NN UQ'),
  T('hse', 'sst_calendar_events', 'id:uuid:PK NN', 'activity_type_code:text:NN FK>sst_activity_types.code', 'planned_on:date:NN',
    'zone_code:text:FK>operating_zones.code', 'project_id:uuid:FK>projects_backoffice.id', 'responsible_id:uuid:FK>collaborators.id',
    'completed_on:date', 'notes:text'),
  T('hse', 'safety_incidents', 'id:uuid:PK NN', 'folio:text:NN UQ', 'kind:text:NN', 'occurred_at:timestamptz:NN', 'project_id:uuid:FK>projects_backoffice.id',
    'facility_id:uuid:FK>facilities.id', 'description:text:NN', 'nonconformity_id:uuid:FK>nonconformities.id'),
  T('hse', 'safety_incident_people', 'incident_id:uuid:PK NN FK>safety_incidents.id', 'collaborator_id:uuid:PK NN FK>collaborators.id', 'involvement:text:NN'),
  T('hse', 'safety_incident_injuries', 'incident_id:uuid:PK NN FK>safety_incidents.id', 'collaborator_id:uuid:PK NN FK>collaborators.id',
    'injury_description:text:NN', 'medical_attention:text', 'days_lost:smallint'),
  // hse_06 y hse_07 (17-dic): Control HSE de la app de campo (rama feat/hse-base), generado de avances-norm-db
T('hse', 'hse_form_templates', 'id:uuid:PK NN', 'code:text:NN', 'version:text:NN', 'official_code:text', 'title:text:NN', 'frequency:text:NN', 'scope:text:NN', 'due_day:smallint', 'due_time:time', 'active:boolean:NN', 'created_at:timestamptz:NN', 'updated_at:timestamptz:NN'),
  T('hse', 'hse_checklist_items', 'id:uuid:PK NN', 'template_id:uuid:NN FK>hse_form_templates.id', 'section:text', 'position:integer:NN', 'item_code:text:NN', 'label:text:NN', 'answer_kind:text:NN', 'options:jsonb', 'asks_quantity:boolean:NN', 'asks_expiry:boolean:NN', 'asks_serial:boolean:NN', 'asks_dates:boolean:NN', 'asks_validity:boolean:NN', 'non_negotiable:boolean:NN', 'created_at:timestamptz:NN', 'updated_at:timestamptz:NN'),
  T('hse', 'hse_assets', 'id:uuid:PK NN', 'kind:text:NN', 'vehicle_id:uuid:FK>vehicles.id', 'code:text:NN', 'code_normalized:text', 'description:text', 'active:boolean:NN', 'voided:boolean:NN', 'voided_at:timestamptz', 'voided_by:uuid', 'created_at:timestamptz:NN', 'updated_at:timestamptz:NN', 'equipment_id:uuid:FK>equipment.id'),
  T('hse', 'hse_team_assets', 'id:uuid:PK NN', 'team_id:uuid:NN FK>project_teams.id', 'asset_id:uuid:NN FK>hse_assets.id', 'valid_from:date', 'valid_to:date', 'voided:boolean:NN', 'voided_at:timestamptz', 'voided_by:uuid', 'created_at:timestamptz:NN', 'updated_at:timestamptz:NN'),
  T('hse', 'hse_submissions', 'id:uuid:PK NN', 'template_id:uuid:NN FK>hse_form_templates.id', 'project_id:uuid:NN FK>projects_backoffice.id', 'team_id:uuid:FK>project_teams.id', 'collaborator_id:uuid:FK>collaborators.id', 'report_id:uuid', 'report_date:date', 'turbine_id:uuid', 'period:date', 'asset_id:uuid:FK>hse_assets.id', 'reason:text', 'comments:text', 'verdict:text', 'not_applicable:boolean:NN', 'coverage:text', 'valid_until:date', 'submitted_by:uuid:NN', 'signer_name:text:NN', 'signature_path:text', 'captured_at:timestamptz:NN', 'capture_elapsed_ms:bigint:NN', 'capture_boot_count:integer:NN', 'is_late:boolean:NN', 'clock_suspect:boolean:NN', 'status:text:NN', 'verified_by:uuid', 'verified_at:timestamptz', 'dedupe_key:text', 'created_by:uuid', 'voided:boolean:NN', 'voided_at:timestamptz', 'voided_by:uuid', 'created_at:timestamptz:NN', 'updated_at:timestamptz:NN'),
  T('hse', 'hse_checklist_answers', 'id:uuid:PK NN', 'submission_id:uuid:NN FK>hse_submissions.id', 'item_id:uuid:NN FK>hse_checklist_items.id', 'state:text', 'choice:text[]', 'text_value:text', 'quantity:numeric', 'expiry_date:date', 'validity_date:date', 'serial_number:text', 'delivery_date:date', 'manufacture_date:date', 'created_at:timestamptz:NN', 'updated_at:timestamptz:NN', 'voided:boolean:NN', 'voided_at:timestamptz', 'voided_by:uuid'),
  T('hse', 'hse_vital_signs', 'id:uuid:PK NN', 'submission_id:uuid:NN FK>hse_submissions.id', 'collaborator_id:uuid:FK>collaborators.id', 'person_name:text:NN', 'company:text', 'age:smallint', 'systolic:smallint', 'diastolic:smallint', 'heart_rate:smallint', 'temperature_c:numeric', 'spo2:smallint', 'out_of_range:boolean:NN', 'signature_path:text', 'created_at:timestamptz:NN', 'updated_at:timestamptz:NN', 'voided:boolean:NN', 'voided_at:timestamptz', 'voided_by:uuid'),
  T('hse', 'hse_safety_talks', 'submission_id:uuid:PK NN FK>hse_submissions.id', 'instructor_name:text:NN', 'topic:text:NN', 'event_type:text:NN', 'work_center:text', 'duration_min:integer', 'created_at:timestamptz:NN', 'updated_at:timestamptz:NN'),
  T('hse', 'hse_safety_talk_attendees', 'id:uuid:PK NN', 'submission_id:uuid:NN FK>hse_submissions.id', 'collaborator_id:uuid:FK>collaborators.id', 'full_name:text:NN', 'position:text', 'company:text', 'signature_path:text', 'created_at:timestamptz:NN', 'updated_at:timestamptz:NN', 'voided:boolean:NN', 'voided_at:timestamptz', 'voided_by:uuid'),
  T('hse', 'hse_anchor_installations', 'submission_id:uuid:PK NN FK>hse_submissions.id', 'client:text', 'project_activity:text', 'turbine_height_m:numeric', 'vertical_technician_id:uuid:FK>collaborators.id', 'rope_model:text', 'rope_serial:text', 'rope_year:smallint', 'carabiner_model:text', 'carabiner_serial:text', 'carabiner_year:smallint', 'created_at:timestamptz:NN', 'updated_at:timestamptz:NN'),
  T('hse', 'hse_vehicle_inspections', 'submission_id:uuid:PK NN FK>hse_submissions.id', 'vehicle_id:uuid:FK>vehicles.id', 'brand_model_year:text', 'plates:text', 'odometer_km:integer', 'fuel_level:text', 'created_at:timestamptz:NN', 'updated_at:timestamptz:NN'),
  T('hse', 'hse_extinguisher_inspections', 'submission_id:uuid:PK NN FK>hse_submissions.id', 'extinguisher_code:text', 'area:text', 'capacity:text', 'agent:text', 'current_service:date', 'next_service:date', 'hydro_last:date', 'hydro_next:date', 'anomalies:text', 'corrective_actions:text', 'created_at:timestamptz:NN', 'updated_at:timestamptz:NN'),
  T('hse', 'hse_rope_inspections', 'submission_id:uuid:PK NN FK>hse_submissions.id', 'model:text', 'serial_number:text', 'manufacture_year:smallint', 'purchase_date:date', 'first_use_date:date', 'manufacturer:text', 'next_review_date:date', 'created_at:timestamptz:NN', 'updated_at:timestamptz:NN'),
  T('hse', 'hse_ppe_replacement_items', 'id:uuid:PK NN', 'submission_id:uuid:NN FK>hse_submissions.id', 'equipment:text:NN', 'size:text', 'reason:text:NN', 'reason_other:text', 'created_at:timestamptz:NN', 'updated_at:timestamptz:NN', 'voided:boolean:NN', 'voided_at:timestamptz', 'voided_by:uuid'),
  T('hse', 'hse_submission_photos', 'id:uuid:PK NN', 'submission_id:uuid:NN FK>hse_submissions.id', 'photo_id:uuid:NN', 'position:integer:NN', 'created_at:timestamptz:NN', 'updated_at:timestamptz:NN', 'voided:boolean:NN', 'voided_at:timestamptz', 'voided_by:uuid'),
];

// Columnas nuevas en tablas que ya existen
export const NEW_COLUMNS = {
  collaborators: ['user_id:uuid:UQ FK>auth.users.id'],
  company_contacts: ['user_id:uuid:UQ FK>auth.users.id'],  // cuenta del cliente (cal_01, D8)
  project_technicians: ['access_status:text', 'access_status_note:text', 'access_requested_at:timestamptz', 'access_released_at:timestamptz',
    'access_docs_complete_at_request:boolean',
    'client_docs_due_on:date', 'is_assigned_driver:boolean:NN'],  // kpi_01: fecha límite del cliente (SEG-04) y conductor (SEG-08)
  projects_backoffice: ['sales_order_folio:text:UQ', 'service_line:text', 'daily_work_minutes:integer', 'work_weekdays:smallint[]',
    'time_zone:text:NN', 'field_app:text',
    'requires_lockout:boolean:NN', 'involves_loads:boolean:NN', 'has_branded_elevator:boolean:NN'],  // kpi_01: condiciones (SEG-08)
  repair_damages: ['finalized_by:uuid:FK>collaborators.id', 'finalized_at:timestamptz'],
  project_teams: ['mobilized_on:date', 'demobilized_on:date'],
  materials: ['unit:text:FK>measurement_units.code', 'code:text:NN UQ',  // alm_05: código obligatorio 'blade_category:text', 'group_code:text:FK>material_groups.code', 'commercial_presentation:text'],
  companies: ['client_platform_code:text:FK>client_platforms.code'],
  wind_farms: ['state_code:text:FK>mx_states.code'],  // hse_05: sin hospital (RN-HSE-15 fuera de alcance)
  vehicles: ['vehicle_model_id:uuid:FK>vehicle_models.id', 'rental_company_id:uuid:FK>companies.id', 'operational_status:text'],
  notifications: ['emailed_at:timestamptz'],
  repair_damage_types: ['family_code:text:FK>repair_damage_families.code', 'location:text'],  // app_03: familia e interno/externo
  staff_invitations: ['role_key:text:NN FK>role_keys.key'],  // rol_03: la invitación lleva el rol fino
};
// Columnas existentes que pasan a ser FK a un catálogo (flags completos)
export const ALTER_COLUMNS = {
  job_position_roles: { role_key: 'NN FK>role_keys.key' },
  user_modules: { module_code: 'PK NN FK>app_modules.code' },
  projects_backoffice: { access_method: 'FK>access_methods.code' },  // ops_03: método de acceso del catálogo
};
// Columnas existentes que se reemplazan por la estructura nueva
export const DROP_COLUMNS = {
  vehicles: ['brand', 'model', 'insurance', 'maintenance', 'circulation_card'],
  staff_members: ['allowed_modules', 'role_key', 'role', 'sub_role'],  // rol_04: sin rol grueso ni sub-rol
  user_profiles: ['role', 'sub_role'],  // rol_04
  staff_invitations: ['role', 'sub_role'],  // rol_04
  project_access: ['role'],  // rol_04: era una copia del rol grueso
  wind_farms: ['state'],
  repair_damage_types: ['nature'],  // app_03: vacía; la reemplazan familia e interno/externo
};
// Tablas del modelo anterior que ya no van (para la verificación)
export const DROPPED_TABLES = ['holidays', 'client_hour_rules', 'weekly_timesheets', 'purchase_requisitions', 'purchase_requisition_items',
  'purchase_requisition_approvals', 'project_documents', 'project_document_versions', 'role_module_access', 'candidates', 'payroll_periods'];
export const APP_TABLES = ['downtime_reasons', 'daily_report_downtimes', 'safety_evidence_types', 'daily_report_evidences',
  'checklist_templates', 'checklist_template_items', 'checklist_submissions', 'checklist_answers', 'team_material_consumptions',
  'team_material_consumption_items'];
export const TITLE_SCOPE = 'RH, Calidad, HSE, Operaciones, App de campo, Vehículos y Almacén';
export const TITLE_NOTE = 'Requisitos finales de las 4 áreas, respuestas de Enrique, libro de KPI y tablas de la app de campo (versión del 17-dic con Control HSE). ' +
  'Todo lo dibujado está aplicado en Docker (avances-norm-db) al 2026-12-17: modelo completo, permisos por rol, catálogos, ajuste de horas, indicadores y Control HSE';
