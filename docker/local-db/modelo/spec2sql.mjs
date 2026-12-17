// DDL de un bloque a partir del mismo spec que dibuja el diagrama (final_spec.mjs).
// Uso: node spec2sql.mjs <bloque>   (bloques definidos en BLOCKS, con sus ajustes que el diagrama no expresa)
// Lo que el spec dice (columnas, tipos, NN, PK, UQ, FK) sale tal cual; los ajustes solo agregan DEFAULT, ON DELETE,
// CHECK, únicos compuestos y FK compuestas. Si un ajuste nombra una columna que no está en el spec, falla.
import { TABLES, NEW_COLUMNS } from './final_spec.mjs';

const BLOCKS = {
  base: {
    tables: ['stored_files', 'role_keys', 'user_roles', 'app_modules', 'module_actions', 'role_permissions',
      'client_platforms', 'business_parameters'],
    newColumns: { staff_members: ['collaborator_id'], companies: ['client_platform_code'] },
    adjust: {
      stored_files: {
        cols: {
          id: { default: 'gen_random_uuid()' },
          path: { unique: false }, sha256: { unique: false, check: "sha256 ~ '^[0-9a-f]{64}$'" },
          bucket: { fk: 'storage.buckets(id) ON UPDATE CASCADE' },
          size_bytes: { check: 'size_bytes >= 0' },
          uploaded_by: { onDelete: 'SET NULL' }, uploaded_at: { default: 'now()' },
        },
        extra: ['UNIQUE (bucket, path)', 'UNIQUE (bucket, sha256)'],
      },
      role_keys: { cols: { key: { check: "key ~ '^[a-z][a-z0-9_]*$'" } } },
      user_roles: {
        cols: {
          user_id: { onDelete: 'CASCADE' }, role_key: { onUpdate: 'CASCADE' },
          assigned_by: { onDelete: 'SET NULL' }, assigned_at: { default: 'now()' },
        },
      },
      app_modules: { cols: { code: { check: "code ~ '^[a-z][a-z0-9_:-]*$'" } } },
      module_actions: { cols: { module_code: { onDelete: 'CASCADE', onUpdate: 'CASCADE' }, action: { check: "action ~ '^[a-z][a-z0-9_]*$'" } } },
      role_permissions: {
        cols: { role_key: { onDelete: 'CASCADE', onUpdate: 'CASCADE' }, module_code: { fk: false } },
        extra: ['FOREIGN KEY (module_code, action) REFERENCES public.module_actions (module_code, action) ON DELETE CASCADE ON UPDATE CASCADE'],
      },
      client_platforms: { cols: { code: { check: "code ~ '^[a-z][a-z0-9_]*$'" } } },
      business_parameters: { cols: { code: { check: "code ~ '^[a-z][a-z0-9_]*$'" } } },
    },
    newColumnAdjust: {
      'staff_members.collaborator_id': { onDelete: 'SET NULL' },
      'companies.client_platform_code': { onDelete: 'SET NULL', onUpdate: 'CASCADE' },
    },
  },
  // App de campo, parte 1: lo que la app necesita en tablas que ya existen y su configuración (tablas del PDF)
  app01: {
    tables: ['measurement_units', 'service_profiles', 'project_non_working_days'],
    newColumns: {
      materials: ['unit', 'code', 'blade_category'],
      projects_backoffice: ['service_line', 'daily_work_minutes', 'work_weekdays', 'time_zone', 'field_app'],
      repair_damages: ['finalized_by', 'finalized_at'],
    },
    adjust: {
      measurement_units: { cols: { code: { check: "code ~ '^[a-z]+$'" } } },
      service_profiles: {
        cols: { service_id: { onDelete: 'CASCADE' }, flow: { check: "flow IN ('MANTENIMIENTO', 'REPARACION_PALAS')" } },
      },
      project_non_working_days: { cols: { project_id: { onDelete: 'CASCADE' } } },
    },
    newColumnAdjust: {
      'materials.unit': { onUpdate: 'CASCADE' },
      // alm_03: los códigos de Almacén van como vienen (MAT-QUÍ-0009, MAT-CON-01232, MAT-001, HER-MAN-0183)
      'materials.code': { check: "code ~ '^[A-Z]{3}-([A-ZÁÉÍÓÚ]{3}-)?[0-9]{3,5}$'" },
      'projects_backoffice.service_line': { check: "service_line IN ('MANTENIMIENTO', 'PALAS')" },
      'projects_backoffice.daily_work_minutes': { check: 'daily_work_minutes BETWEEN 1 AND 1440' },
      'projects_backoffice.work_weekdays': { check: "work_weekdays <@ ARRAY[1, 2, 3, 4, 5, 6, 7]::smallint[]" },
      'projects_backoffice.time_zone': { default: "'America/Mexico_City'", check: "time_zone ~ '^[A-Za-z]+(/[A-Za-z_]+)+$'" },
      'projects_backoffice.field_app': { check: "field_app = 'NUEVA'" },
      'repair_damages.finalized_by': {},
    },
  },
  // RH, parte 1: expediente (RU1). Datos personales y de salud: solo RH (RN-PER-05).
  rh07: {
    tables: ['document_types', 'collaborator_identity', 'collaborator_health', 'collaborator_consents', 'collaborator_documents'],
    adjust: {
      document_types: {
        cols: {
          code: { check: "code ~ '^[a-z][a-z0-9_]*$'" },
          applies_to: { check: "applies_to IN ('collaborator', 'vehicle')" },
          is_mandatory_for_hire: { default: 'false' }, requires_expiry: { default: 'false' }, is_health: { default: 'false' },
        },
      },
      collaborator_identity: {
        cols: {
          collaborator_id: { onDelete: 'CASCADE' },
          curp: { check: "curp ~ '^[A-Z]{4}[0-9]{6}[HM][A-Z]{5}[A-Z0-9][0-9]$'" },
          rfc: { check: "rfc ~ '^[A-ZÑ&]{4}[0-9]{6}[A-Z0-9]{3}$'" },
          nss: { check: "nss ~ '^[0-9]{11}$'" },
        },
      },
      collaborator_health: {
        cols: {
          collaborator_id: { onDelete: 'CASCADE' },
          blood_type: { check: "blood_type IN ('A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-')" },
        },
      },
      collaborator_consents: {
        cols: {
          collaborator_id: { onDelete: 'CASCADE' },
          consent_type: { check: "consent_type IN ('datos_personales', 'datos_salud')" },
        },
      },
      collaborator_documents: {
        cols: {
          id: { default: 'gen_random_uuid()' }, collaborator_id: { onDelete: 'CASCADE' },
          document_type_code: { onUpdate: 'CASCADE' }, file_id: { unique: true }, created_at: { default: 'now()' },
        },
        extra: ['CHECK (expires_on IS NULL OR issued_on IS NULL OR expires_on >= issued_on)'],
      },
    },
  },
  // RH, parte 2: alta (RU6). Requisición de personal (la autoriza Dirección) y contratados (candidatos en SIGLAD).
  rh08: {
    tables: ['staffing_requests', 'staffing_request_hires'],
    adjust: {
      staffing_requests: {
        cols: {
          id: { default: 'gen_random_uuid()' }, department_code: { onUpdate: 'CASCADE' },
          headcount: { default: '1', check: 'headcount > 0' },
          status: { default: "'PENDIENTE'", check: "status IN ('PENDIENTE', 'AUTORIZADA', 'RECHAZADA', 'CANCELADA')" },
          decided_by: { onDelete: 'SET NULL' },
        },
        extra: ["CHECK ((status IN ('AUTORIZADA', 'RECHAZADA')) = (decided_at IS NOT NULL))"],
      },
      staffing_request_hires: { cols: { collaborator_id: { onDelete: 'CASCADE' } } },
    },
  },
  // RH, parte 3: capacitaciones (RU2). Cursos, constancias DC-3 y plan anual (lo autoriza Dirección).
  rh09: {
    tables: ['courses', 'collaborator_trainings', 'training_plans', 'training_plan_items'],
    adjust: {
      courses: {
        cols: {
          code: { check: "code ~ '^[a-z][a-z0-9_]*$'" }, is_height_work: { default: 'false' },
          default_validity_months: { check: 'default_validity_months > 0' },
        },
      },
      collaborator_trainings: {
        cols: {
          id: { default: 'gen_random_uuid()' }, collaborator_id: { onDelete: 'CASCADE' }, course_code: { onUpdate: 'CASCADE' },
          file_id: { unique: true },
        },
        extra: ['UNIQUE (collaborator_id, course_code, completed_on)', 'CHECK (expires_on IS NULL OR expires_on >= completed_on)'],
      },
      training_plans: {
        cols: { plan_year: { check: 'plan_year BETWEEN 2020 AND 2100' }, approved_by: { onDelete: 'SET NULL' } },
        extra: ['CHECK (approved_by IS NULL OR approved_at IS NOT NULL)'],
      },
      training_plan_items: {
        cols: {
          id: { default: 'gen_random_uuid()' }, plan_year: { onDelete: 'CASCADE' }, course_code: { onUpdate: 'CASCADE' },
          collaborator_id: { onDelete: 'CASCADE' }, planned_month: { check: 'planned_month BETWEEN 1 AND 12' },
        },
        extra: ['UNIQUE (plan_year, course_code, collaborator_id)'],
      },
    },
  },
  // RH, parte 4: vacaciones y permisos (RU4). Sin fechas traslapadas (btree_gist en el esquema extensions).
  rh10: {
    tables: ['leave_types', 'vacation_entitlements', 'leave_requests', 'leave_request_approvals'],
    adjust: {
      leave_types: { cols: { code: { check: "code ~ '^[a-z][a-z0-9_]*$'" }, counts_against_vacation: { default: 'false' } } },
      vacation_entitlements: {
        cols: { from_year: { check: 'from_year >= 1' }, days: { check: 'days > 0' } },
        extra: ['CHECK (to_year >= from_year)', "EXCLUDE USING gist (int4range(from_year, to_year, '[]') WITH &&)"],
      },
      leave_requests: {
        cols: {
          id: { default: 'gen_random_uuid()' }, collaborator_id: { onDelete: 'CASCADE' }, leave_type_code: { onUpdate: 'CASCADE' },
          status: { default: "'PENDIENTE'", check: "status IN ('PENDIENTE', 'APROBADA', 'RECHAZADA', 'CANCELADA')" },
          is_urgent: { default: 'false' }, requested_at: { default: 'now()' },
        },
        extra: ['CHECK (end_date >= start_date)',
          "EXCLUDE USING gist (collaborator_id extensions.gist_uuid_ops WITH =, daterange(start_date, end_date, '[]') WITH &&) WHERE (status IN ('PENDIENTE', 'APROBADA'))"],
      },
      leave_request_approvals: {
        cols: {
          request_id: { onDelete: 'CASCADE' },
          approver_role: { check: "approver_role IN ('jefe_directo', 'rh', 'planner', 'supervisor')" },
          decision: { check: "decision IN ('APROBADA', 'RECHAZADA')" }, decided_at: { default: 'now()' },
        },
      },
    },
  },
  // RH, parte 5: equipo y uniforme (RF1.3). Compartido con HSE (emergencia, izaje) y Almacén (EPP con certificado).
  rh11: {
    tables: ['equipment_types', 'facilities', 'equipment', 'equipment_assignments', 'uniform_items', 'uniform_deliveries'],
    adjust: {
      equipment_types: {
        cols: {
          code: { check: "code ~ '^[a-z][a-z0-9_]*$'" }, area: { check: "area IN ('rh', 'hse', 'almacen')" },
          tracks_expiry: { default: 'false' }, inspection_interval_months: { check: 'inspection_interval_months > 0' },
          service_interval_months: { check: 'service_interval_months > 0' },
        },
      },
      facilities: { cols: { id: { default: 'gen_random_uuid()' } } },
      equipment: {
        cols: {
          id: { default: 'gen_random_uuid()' }, equipment_type_code: { onUpdate: 'CASCADE' },
          parent_equipment_id: { onDelete: 'SET NULL' }, capacity: { check: 'capacity > 0' }, capacity_unit_code: { onUpdate: 'CASCADE' },
          vehicle_id: { onDelete: 'SET NULL' }, facility_id: { onDelete: 'SET NULL' },
        },
        extra: ['CHECK (parent_equipment_id IS DISTINCT FROM id)', 'CHECK ((capacity IS NULL) = (capacity_unit_code IS NULL))'],
      },
      equipment_assignments: {
        cols: {
          id: { default: 'gen_random_uuid()' }, equipment_id: { onDelete: 'CASCADE' },
          return_condition: { check: "return_condition IN ('BUENO', 'DANADO', 'EXTRAVIADO')" },
        },
        extra: ['CHECK (collaborator_id IS NOT NULL OR project_id IS NOT NULL)',
          'CHECK (returned_on IS NULL OR returned_on >= assigned_on)',
          'CHECK ((returned_on IS NULL) = (return_condition IS NULL))'],
      },
      uniform_items: { cols: { code: { check: "code ~ '^[a-z][a-z0-9_]*$'" } } },
      uniform_deliveries: {
        cols: {
          id: { default: 'gen_random_uuid()' }, collaborator_id: { onDelete: 'CASCADE' }, item_code: { onUpdate: 'CASCADE' },
          quantity: { default: '1', check: 'quantity > 0' },
        },
      },
    },
  },
  // Calidad, parte 1: informes (RU1). Versiones, observaciones, liberación de Calidad, firma del cliente y calificación.
  cal01: {
    tables: ['service_reports', 'service_report_versions', 'service_report_observations', 'service_ratings'],
    adjust: {
      service_reports: {
        cols: {
          id: { default: 'gen_random_uuid()' }, report_type: { check: "report_type IN ('reparacion', 'inspeccion', 'mantenimiento')" },
          created_at: { default: 'now()' },
        },
        extra: ['CHECK ((project_id IS NULL) <> (repair_damage_id IS NULL))',
          "CHECK ((report_type = 'reparacion') = (repair_damage_id IS NOT NULL))"],
      },
      service_report_versions: {
        cols: {
          report_id: { onDelete: 'CASCADE' }, version_no: { check: 'version_no >= 1' },
          status: { default: "'ENVIADO_A_REVISION'", check: "status IN ('ENVIADO_A_REVISION', 'REVISION_COORDINADOR', 'ENVIADO_A_CALIDAD', 'REVISION_CALIDAD', 'ACEPTADO', 'RECHAZADO')" },
          created_at: { default: 'now()' }, released_by: { onDelete: 'SET NULL' }, client_signed_by: { onDelete: 'SET NULL' },
        },
        extra: ["CHECK ((status = 'ACEPTADO') = (released_at IS NOT NULL))",
          'CHECK (client_signed_at IS NULL OR released_at IS NOT NULL)',
          'CHECK ((client_signed_at IS NULL) = (client_signature_file_id IS NULL))'],
      },
      service_report_observations: {
        cols: { id: { default: 'gen_random_uuid()' }, report_id: { fk: false }, raised_at: { default: 'now()' } },
        extra: ['FOREIGN KEY (report_id, version_no) REFERENCES public.service_report_versions (report_id, version_no) ON DELETE CASCADE'],
      },
      service_ratings: {
        cols: {
          id: { default: 'gen_random_uuid()' }, rated_by: { onDelete: 'SET NULL' }, score: { check: 'score BETWEEN 1 AND 5' },
          rated_on: { default: 'current_date' },
        },
      },
    },
  },
  // Calidad, parte 2: control documental del SGI (RU2) y documentos HSE (área separada). Vigente y obsoleta se calculan.
  cal02: {
    tables: ['sgi_processes', 'controlled_documents', 'controlled_document_versions'],
    adjust: {
      sgi_processes: {
        cols: {
          code: { check: "code ~ '^\\S+$'" }, area: { check: "area IN ('calidad', 'hse')" },
          code_prefix: { check: "code_prefix ~ '^\\S+$'" }, approver_job_position_id: { onDelete: 'SET NULL' },
        },
        extra: ['UNIQUE (code, area)'],
      },
      controlled_documents: {
        cols: {
          id: { default: 'gen_random_uuid()' }, area: { check: "area IN ('calidad', 'hse')" }, process_code: { fk: false },
          code: { check: "code ~ '^\\S+$'" },
          kind: { check: "kind IN ('manual', 'politica', 'procedimiento', 'instructivo', 'formato', 'plan', 'programa', 'registro', 'otro')" },
        },
        extra: ['FOREIGN KEY (process_code, area) REFERENCES public.sgi_processes (code, area) ON UPDATE CASCADE'],
      },
      controlled_document_versions: {
        cols: {
          revision_no: { check: 'revision_no >= 0' }, file_id: { unique: true },
          status: { default: "'BORRADOR'", check: "status IN ('BORRADOR', 'EN_REVISION', 'APROBADO', 'RECHAZADO')" },
          approved_by: { onDelete: 'SET NULL' },
        },
        extra: ["CHECK ((status = 'BORRADOR') = (submitted_at IS NULL))",
          "CHECK ((status = 'APROBADO') = (approved_at IS NOT NULL))",
          "CHECK ((status = 'RECHAZADO') = (nullif(btrim(rejection_comment), '') IS NOT NULL))"],
      },
    },
  },
  // Calidad, parte 3: indicadores (libro de KPI), foto del mes, reporte mensual a Dirección y sus firmas.
  cal03: {
    tables: ['kpi_definitions', 'kpi_monthly_snapshots', 'kpi_monthly_reports', 'kpi_report_signoffs'],
    adjust: {
      kpi_definitions: {
        cols: {
          code: { check: "code ~ '^(CAL|SEG)-[0-9]{2}$'" }, area: { check: "area IN ('calidad', 'hse')" },
          direction: { check: "direction IN ('mayor_mejor', 'menor_mejor')" }, multiplier: { check: 'multiplier > 0' },
          capture_mode: { check: "capture_mode IN ('calculado', 'manual')" },
        },
        extra: ["CHECK (target IS NULL OR warning_threshold IS NULL OR CASE direction WHEN 'mayor_mejor' THEN warning_threshold <= target ELSE warning_threshold >= target END)"],
      },
      kpi_monthly_snapshots: {
        cols: {
          id: { default: 'gen_random_uuid()' }, kpi_code: { onUpdate: 'CASCADE' },
          period_month: { check: "period_month = date_trunc('month', period_month)::date" },
          numerator: { check: 'numerator >= 0' }, denominator: { check: 'denominator >= 0' }, multiplier: { check: 'multiplier > 0' },
          captured_by: { onDelete: 'SET NULL' }, computed_at: { default: 'now()' },
        },
        extra: ['UNIQUE NULLS NOT DISTINCT (kpi_code, period_month, company_id, wind_farm_id, service_id)'],
      },
      kpi_monthly_reports: {
        cols: { period_month: { check: "period_month = date_trunc('month', period_month)::date" }, created_at: { default: 'now()' } },
      },
      kpi_report_signoffs: {
        cols: {
          period_month: { onDelete: 'CASCADE' }, role: { check: "role IN ('elaboro_calidad', 'elaboro_hse', 'aprobo_direccion')" },
          signed_at: { default: 'now()' },
        },
      },
    },
  },
  // Calidad, parte 4: no conformidades de Calidad y HSE, causa raíz, acciones, evidencias, reprogramaciones y quejas.
  cal04: {
    tables: ['nonconformity_origins', 'nonconformities', 'nonconformity_causes', 'corrective_actions', 'corrective_action_files',
      'corrective_action_reschedules', 'customer_complaints'],
    adjust: {
      nonconformity_origins: {
        cols: { code: { check: "code ~ '^[a-z][a-z0-9_]*$'" }, area: { check: "area IN ('calidad', 'hse', 'ambas')" } },
      },
      nonconformities: {
        cols: {
          id: { default: 'gen_random_uuid()' }, area: { check: "area IN ('calidad', 'hse')" }, origin_code: { onUpdate: 'CASCADE' },
          root_cause_method: { check: "root_cause_method IN ('cinco_porques', 'ishikawa')" },
          verified_by: { onDelete: 'SET NULL' }, client_validated_by: { onDelete: 'SET NULL' }, kpi_code: { onUpdate: 'CASCADE' },
        },
        extra: ['UNIQUE (area, folio)', 'CHECK (closed_at IS NULL OR verified_on IS NOT NULL)',
          'CHECK (verified_on IS NULL OR verified_on >= detected_on)',
          'CHECK (client_validated_on IS NULL OR evidence_sent_at IS NOT NULL)',
          'CHECK (client_validated_by IS NULL OR client_validated_on IS NOT NULL)'],
      },
      nonconformity_causes: {
        cols: {
          nonconformity_id: { onDelete: 'CASCADE' }, seq: { check: 'seq >= 1' },
          category: { check: "category IN ('mano_de_obra', 'metodo', 'material', 'maquinaria', 'medicion', 'medio_ambiente')" },
        },
      },
      corrective_actions: {
        cols: { id: { default: 'gen_random_uuid()' } },
      },
      corrective_action_files: {
        cols: { action_id: { onDelete: 'CASCADE' }, file_id: { unique: true } },
      },
      corrective_action_reschedules: {
        cols: { id: { default: 'gen_random_uuid()' }, action_id: { onDelete: 'CASCADE' }, created_at: { default: 'now()' } },
        extra: ['CHECK (new_due_on <> previous_due_on)', "CHECK (btrim(justification) <> '')"],
      },
      customer_complaints: {
        cols: { id: { default: 'gen_random_uuid()' } },
      },
    },
  },
  // HSE, parte 1: accesos (RU1). Requisitos del cliente, estatus de acceso por técnico y reemplazos.
  hse01: {
    tables: ['client_access_requirements', 'personnel_replacements'],
    newColumns: {
      project_technicians: ['access_status', 'access_status_note', 'access_requested_at', 'access_released_at',
        'access_docs_complete_at_request'],
    },
    adjust: {
      client_access_requirements: {
        cols: { id: { default: 'gen_random_uuid()' }, company_id: { onDelete: 'CASCADE' }, course_code: { onUpdate: 'CASCADE' },
          document_type_code: { onUpdate: 'CASCADE' } },
        extra: ['CHECK ((course_code IS NULL) <> (document_type_code IS NULL))',
          'UNIQUE NULLS NOT DISTINCT (company_id, service_id, course_code, document_type_code)'],
      },
      personnel_replacements: {
        cols: {
          id: { default: 'gen_random_uuid()' }, requested_at: { default: 'now()' },
          status: { default: "'SOLICITADO'", check: "status IN ('SOLICITADO', 'AUTORIZADO', 'RECHAZADO')" },
          authorized_by: { onDelete: 'SET NULL' },
        },
        extra: ['CHECK (replacement_collaborator_id <> replaced_collaborator_id)',
          "CHECK ((status = 'SOLICITADO') = (authorized_at IS NULL))"],
      },
    },
    newColumnAdjust: {
      'project_technicians.access_status': { check: "access_status IN ('PENDIENTE_DOCUMENTOS', 'ENVIADO_CLIENTE', 'LIBERADO', 'RECHAZADO')" },
      'project_technicians.access_status_note': {},
      'project_technicians.access_requested_at': {},
      'project_technicians.access_released_at': {},
      'project_technicians.access_docs_complete_at_request': {},
    },
  },
  // HSE, parte 2: Calendario SST (RN-HSE-14), zonas y estados (también los usa Vehículos). Los hospitales (RN-HSE-15) se
  // quitaron en hse_05: quedaron fuera de alcance.
  hse02: {
    tables: ['operating_zones', 'mx_states', 'sst_activity_types', 'sst_calendar_events'],
    newColumns: { wind_farms: ['state_code'] },
    adjust: {
      operating_zones: { cols: { code: { check: "code ~ '^[a-z]+$'" } } },
      mx_states: { cols: { code: { check: "code ~ '^[A-Z]{3}$'" }, zone_code: { onUpdate: 'CASCADE' } } },
      sst_activity_types: { cols: { code: { check: "code ~ '^[a-z][a-z0-9_]*$'" } } },
      sst_calendar_events: {
        cols: {
          id: { default: 'gen_random_uuid()' }, activity_type_code: { onUpdate: 'CASCADE' }, zone_code: { onUpdate: 'CASCADE' },
          responsible_id: { onDelete: 'SET NULL' },
        },
      },
    },
    newColumnAdjust: {
      'wind_farms.state_code': { onUpdate: 'CASCADE' },
    },
  },
  // HSE, parte 3: revisiones del equipo (RN-HSE-06, 07, 12), incidentes (RN-HSE-17) y llamadas de atención (RN-HSE-11).
  hse03: {
    tables: ['equipment_checks', 'safety_incidents', 'safety_incident_people', 'safety_incident_injuries', 'disciplinary_notices'],
    adjust: {
      equipment_checks: {
        cols: {
          id: { default: 'gen_random_uuid()' }, kind: { check: "kind IN ('revision', 'servicio', 'verificacion')" },
          result: { check: "result IN ('operable', 'descargado', 'sobrecargado', 'en_mantenimiento', 'no_operable', 'completo', 'incompleto')" },
          performed_by: { onDelete: 'SET NULL' }, file_id: { unique: true },
        },
      },
      safety_incidents: {
        cols: { id: { default: 'gen_random_uuid()' }, kind: { check: "kind IN ('accidente', 'incidente', 'near_miss')" } },
      },
      safety_incident_people: {
        cols: { incident_id: { onDelete: 'CASCADE' }, involvement: { check: "involvement IN ('lesionado', 'involucrado', 'testigo')" } },
      },
      safety_incident_injuries: {
        cols: { incident_id: { onDelete: 'CASCADE' }, days_lost: { check: 'days_lost >= 0' } },
        extra: ['FOREIGN KEY (incident_id, collaborator_id) REFERENCES public.safety_incident_people (incident_id, collaborator_id) ON DELETE CASCADE'],
      },
      disciplinary_notices: {
        cols: {
          id: { default: 'gen_random_uuid()' }, kind: { check: "kind IN ('llamada_verbal', 'acta_administrativa')" },
          area: { check: "area IN ('hse', 'rh')" },
        },
      },
    },
  },
  // Almacén, parte 1: catálogo, requisiciones de ODOO (las usa Almacén antes que Operaciones), entradas y conteo físico.
  alm01: {
    tables: ['material_groups', 'odoo_requisitions', 'warehouse_receipts', 'warehouse_receipt_items', 'inventory_adjustment_reasons',
      'inventory_adjustments', 'inventory_adjustment_items'],
    newColumns: { materials: ['group_code', 'commercial_presentation'] },
    adjust: {
      material_groups: { cols: { code: { check: "code ~ '^[a-z][a-z0-9_]*$'" } } },
      odoo_requisitions: {
        cols: { id: { default: 'gen_random_uuid()' }, folio: { check: "folio ~ '^\\S+$'" }, screenshot_file_id: { unique: true },
          registered_at: { default: 'now()' } },
      },
      warehouse_receipts: { cols: { id: { default: 'gen_random_uuid()' }, created_at: { default: 'now()' } } },
      warehouse_receipt_items: { cols: { receipt_id: { onDelete: 'CASCADE' }, quantity: { check: 'quantity > 0' } } },
      inventory_adjustment_reasons: { cols: { code: { check: "code ~ '^[a-z][a-z0-9_]*$'" } } },
      inventory_adjustments: {
        cols: { id: { default: 'gen_random_uuid()' }, reason_code: { onUpdate: 'CASCADE' }, created_at: { default: 'now()' } },
      },
      inventory_adjustment_items: { cols: { adjustment_id: { onDelete: 'CASCADE' }, quantity_delta: { check: 'quantity_delta <> 0' } } },
    },
    newColumnAdjust: {
      'materials.group_code': { onUpdate: 'CASCADE' },
      'materials.commercial_presentation': {},
    },
  },
  // Almacén, parte 2: movimientos a equipos (asignación, adicional, sobrante, devolución) y EPP por pieza.
  alm02: {
    tables: ['team_material_movements', 'team_material_movement_items', 'team_material_movement_pieces'],
    adjust: {
      team_material_movements: {
        cols: {
          id: { default: 'gen_random_uuid()' }, kind: { check: "kind IN ('asignacion', 'adicional', 'sobrante', 'devolucion')" },
          created_at: { default: 'now()' },
        },
        extra: ["CHECK ((kind IN ('asignacion', 'adicional') AND from_team_id IS NULL AND to_team_id IS NOT NULL)"
          + " OR (kind = 'sobrante' AND from_team_id IS NOT NULL AND to_team_id IS NOT NULL AND from_team_id <> to_team_id)"
          + " OR (kind = 'devolucion' AND from_team_id IS NOT NULL AND to_team_id IS NULL))",
          'CHECK (received_by_collaborator_id IS NOT NULL)'],
      },
      team_material_movement_items: {
        cols: { movement_id: { onDelete: 'CASCADE' }, line_no: { check: 'line_no >= 1' }, quantity: { check: 'quantity > 0' } },
        extra: ['UNIQUE NULLS NOT DISTINCT (movement_id, material_id, lot_number)'],
      },
      team_material_movement_pieces: { cols: { movement_id: { onDelete: 'CASCADE' } } },
    },
  },
  // Vehículos: modelos, pólizas, servicios, documentos y asignación semanal a equipos (RN-VEH-01 a 08).
  veh01: {
    tables: ['vehicle_models', 'vehicle_insurance_policies', 'vehicle_services', 'vehicle_documents', 'vehicle_assignments'],
    newColumns: { vehicles: ['vehicle_model_id', 'rental_company_id', 'operational_status'] },
    adjust: {
      vehicle_models: {
        cols: { id: { default: 'gen_random_uuid()' }, service_interval_km: { check: 'service_interval_km > 0' },
          service_interval_months: { check: 'service_interval_months > 0' } },
        extra: ['UNIQUE (brand, model)'],
      },
      vehicle_insurance_policies: {
        cols: { id: { default: 'gen_random_uuid()' }, vehicle_id: { onDelete: 'CASCADE' }, file_id: { unique: true } },
        extra: ['CHECK (expires_on > starts_on)'],
      },
      vehicle_services: {
        cols: { id: { default: 'gen_random_uuid()' }, vehicle_id: { onDelete: 'CASCADE' }, odometer_km: { check: 'odometer_km >= 0' },
          file_id: { unique: true } },
      },
      vehicle_documents: {
        cols: { id: { default: 'gen_random_uuid()' }, vehicle_id: { onDelete: 'CASCADE' }, document_type_code: { onUpdate: 'CASCADE' },
          file_id: { unique: true } },
        extra: ['CHECK (expires_on IS NULL OR issued_on IS NULL OR expires_on >= issued_on)'],
      },
      vehicle_assignments: {
        cols: { id: { default: 'gen_random_uuid()' }, week_start: { check: 'extract(isodow FROM week_start) = 1' },
          created_at: { default: 'now()' } },
        extra: ['UNIQUE (vehicle_id, week_start)'],
      },
    },
    newColumnAdjust: {
      'vehicles.vehicle_model_id': {},
      'vehicles.rental_company_id': {},
      'vehicles.operational_status': { default: "'activo'", check: "operational_status IN ('activo', 'en_taller', 'fuera_de_servicio')" },
    },
  },
  // Operaciones, parte 1: semanal firmado por el cliente, nota semanal por equipo, movilización, OV y aviso por correo.
  ops01: {
    tables: ['weekly_report_signoffs', 'team_weekly_notes'],
    newColumns: {
      projects_backoffice: ['sales_order_folio'],
      project_teams: ['mobilized_on', 'demobilized_on'],
      notifications: ['emailed_at'],
    },
    adjust: {
      weekly_report_signoffs: {
        cols: {
          project_id: { onDelete: 'CASCADE' }, week_start: { check: 'extract(isodow FROM week_start) = 1' },
          signer_name: { check: "btrim(signer_name) <> ''" }, signed_by: { onDelete: 'SET NULL' }, signature_file_id: { unique: true },
          signed_at: { default: 'now()' },
        },
      },
      team_weekly_notes: {
        cols: {
          team_id: { onDelete: 'CASCADE' }, week_start: { check: 'extract(isodow FROM week_start) = 1' },
          note: { check: "btrim(note) <> ''" }, stops_work: { default: 'false' }, written_at: { default: 'now()' },
        },
      },
    },
    newColumnAdjust: {
      'projects_backoffice.sales_order_folio': { check: "sales_order_folio ~ '^\\S+$'" },
      'project_teams.mobilized_on': {},
      'project_teams.demobilized_on': {},
      'notifications.emailed_at': {},
    },
  },
  // Operaciones, parte 2: planificación con un borrador por proyecto y versiones que se restauran (RN-SRV-06).
  ops02: {
    tables: ['planning_drafts', 'planning_versions'],
    adjust: {
      planning_drafts: {
        cols: { project_id: { onDelete: 'CASCADE' }, snapshot: { check: "jsonb_typeof(snapshot) = 'object'" }, saved_at: { default: 'now()' } },
      },
      planning_versions: {
        cols: {
          project_id: { onDelete: 'CASCADE' }, version_no: { check: 'version_no >= 1' },
          snapshot: { check: "jsonb_typeof(snapshot) = 'object'" }, created_at: { default: 'now()' },
          restored_from: { check: 'restored_from >= 1' },
        },
        extra: ['CHECK (restored_from IS NULL OR restored_from < version_no)'],
      },
    },
  },
  // App de campo, parte 2: las 9 tablas que escribe la app, tal cual el PDF. Los ids los genera el teléfono (sin DEFAULT).
  // Las columnas que el PDF repite (proyecto) se amarran con FK compuestas para que no se contradigan.
  app02: {
    tables: ['daily_reports', 'daily_report_crew', 'photos', 'daily_report_milestones', 'daily_report_segments',
      'daily_report_time_totals', 'report_signatures', 'process_runs', 'repair_material_consumptions'],
    adjust: {
      daily_reports: {
        cols: {
          flow: { check: "flow IN ('MANTENIMIENTO', 'REPARACION_PALAS')" },
          status: { check: "status IN ('OPEN', 'CLOSED', 'INCOMPLETE')" },
          planned_minutes: { check: 'planned_minutes >= 0' },
          technician_count: { check: 'technician_count >= 0' },
          closed_offline: { default: 'false' },
        },
        extra: ['UNIQUE (project_id, team_id, report_date)', 'UNIQUE (id, project_id)',
          'FOREIGN KEY (team_id, project_id) REFERENCES public.project_teams (id, project_id)'],
      },
      daily_report_crew: { cols: { day_role: { check: "day_role IN ('PRINCIPAL', 'AYUDANTE', 'INTEGRANTE')" } } },
      photos: {
        cols: {
          context: { check: "context IN ('DAILY_REPORT', 'REPAIR', 'HELPER_ASSIST')" },
          photo_kind: { check: "photo_kind = 'HITO'" },
          blade_position: { check: "blade_position IN ('A', 'B', 'C')" },
          taken_by_role: { check: "taken_by_role IN ('PRINCIPAL', 'AYUDANTE')" },
          sha256: { check: "sha256 ~ '^[0-9a-f]{64}$'" },
          size_bytes: { check: 'size_bytes >= 0' },
          width_px: { check: 'width_px > 0' },
          height_px: { check: 'height_px > 0' },
          is_active: { default: 'true' },
          review_status: { check: "review_status IN ('PENDING', 'APPROVED', 'REJECTED')" },
          storage_path: { unique: true },
        },
        extra: ["CHECK (context <> 'DAILY_REPORT' OR report_id IS NOT NULL)",
          "CHECK (context <> 'REPAIR' OR (damage_id IS NOT NULL AND process_id IS NOT NULL AND photo_type_id IS NOT NULL))",
          'FOREIGN KEY (report_id, project_id) REFERENCES public.daily_reports (id, project_id)',
          'FOREIGN KEY (damage_id, project_id) REFERENCES public.repair_damages (id, project_id)'],
      },
      daily_report_milestones: {
        cols: {
          milestone: { check: "milestone IN ('LLEGADA_PARQUE', 'LLEGADA_SUBESTACION', 'LLEGADA_TORRE', 'FIN_TRABAJO_WTG', 'REGRESO_SUBESTACION', 'SALIDA_PARQUE', 'INICIO_STANDBY', 'FIN_STANDBY', 'INICIO_COMIDA', 'FIN_COMIDA')" },
          standby_reason: { check: "standby_reason IN ('CLIMA', 'CLIENTE', 'MATERIAL', 'OTRO')" },
        },
        extra: ['UNIQUE (report_id, seq)'],
      },
      daily_report_segments: {
        cols: {
          kind: { check: "kind IN ('TRASLADO', 'TRABAJO', 'STANDBY', 'COMIDA')" },
          standby_reason: { check: "standby_reason IN ('CLIMA', 'CLIENTE', 'MATERIAL', 'OTRO')" },
          minutes: { check: 'minutes >= 0' },
          bucket: { check: "bucket IN ('ORDINARIA', 'HORAS_EXTRAS', 'STANDBY_FUERA_JORNADA', 'NO_COMPUTABLE')" },
          is_rework: { default: 'false' },  // kpi_01 (CAL-08)
        },
        extra: ['CHECK (ended_at >= started_at)'],
      },
      daily_report_time_totals: {
        extra: ['CHECK (least(base_minutes, travel_minutes, work_minutes, standby_minutes, overtime_minutes, offworkday_standby_minutes, non_computable_minutes, total_minutes) >= 0)'],
      },
      report_signatures: {
        cols: {
          signer_role: { check: "signer_role IN ('TECNICO_LIDER', 'ENCARGADO_PARQUE')" },
          signature_sha256: { check: "signature_sha256 ~ '^[0-9a-f]{64}$'" },
          unsynced_items_count: { check: 'unsynced_items_count >= 0' },
        },
      },
      process_runs: {
        cols: {
          status: { check: "status IN ('BORRADOR', 'NO_REALIZADO', 'ENVIADO_A_CALIDAD', 'APROBADO', 'RECHAZADO')" },
          params: { check: "jsonb_typeof(params) = 'object'" },
          attempt: { default: '1', check: 'attempt >= 1' },
          quality_reviewed_by: { onDelete: 'SET NULL' },
          updated_at: { default: 'now()' },
        },
        extra: ['UNIQUE (damage_id, process_id)'],
      },
      repair_material_consumptions: {
        cols: {
          quantity: { check: 'quantity > 0' },
          unit: { check: "unit IN ('pza', 'm', 'kg', 'lts', 'galones', 'rollos', 'caja')" },
          voided: { default: 'false' },
          source: { default: "'app'", check: "source IN ('app', 'excel_almacen')" },
          updated_at: { default: 'now()' },
        },
        extra: ['CHECK (NOT voided OR voided_at IS NOT NULL)',
          'FOREIGN KEY (damage_id, project_id) REFERENCES public.repair_damages (id, project_id)'],
      },
    },
  },
  // Ajuste de horas (RN-HRS-05, P-16): catálogo de motivos y bitácora de ajustes que solo agrega renglones. Se ajustan
  // renglones de daily_report_segments; los totales del día se recalculan solos en la vista.
  hrs01: {
    tables: ['hour_adjustment_reasons', 'daily_report_adjustments'],
    adjust: {
      hour_adjustment_reasons: {
        cols: {
          code: { check: "code ~ '^[a-z][a-z0-9_]*$'" },
          name: { check: 'char_length(btrim(name)) >= 3' },
          is_active: { default: 'true' },
          sort_order: { default: '0' },
        },
      },
      daily_report_adjustments: {
        cols: {
          id: { default: 'gen_random_uuid()' },
          field: { check: "field IN ('minutes', 'is_rework', 'kind')" },  // la clasificación sale de las reglas de la app
          justification: { check: 'char_length(btrim(justification)) >= 10' },
          adjusted_at: { default: 'clock_timestamp()' },
        },
        extra: ['FOREIGN KEY (report_id, seq) REFERENCES public.daily_report_segments (report_id, seq)'],
      },
    },
  },
  // App de campo, parte 5: rol del día (PRINCIPAL / AYUDANTE) y campos de cada proceso de reparación.
  app05: {
    tables: ['role_assignments', 'process_form_fields'],
    adjust: {
      role_assignments: {
        cols: {
          role: { check: "role IN ('PRINCIPAL', 'AYUDANTE')" },
          release_reason: { check: "release_reason IN ('CAMBIO_ROL', 'ADMIN', 'PROYECTO_CERRADO')" },
          created_at: { default: 'now()' },
        },
        extra: ['CHECK (released_at IS NULL OR released_at >= assumed_at)',
          'CHECK ((release_reason IS NULL) = (released_at IS NULL))',
          'FOREIGN KEY (team_id, project_id) REFERENCES public.project_teams (id, project_id)'],
      },
      process_form_fields: {
        cols: {
          field_key: { check: "field_key ~ '^[a-z][a-z0-9_]*$'" },
          data_type: { check: "data_type IN ('text', 'number', 'date', 'textarea')" },
          is_required: { default: 'false' },
        },
        extra: ["CHECK (unit IS NULL OR data_type = 'number')"],
      },
    },
  },
  // App de campo, parte 4: avance diario de cada daño. Un renglón por daño y reporte; el id es UUIDv5(damage_id, report_id)
  // y lo genera el teléfono. Si cambia la foto, el renglón conserva su id y queda la última.
  app04: {
    tables: ['damage_day_progress'],
    adjust: {
      damage_day_progress: {
        cols: {
          done_count_at_close: { check: 'done_count_at_close BETWEEN 0 AND 12' },
          state: { check: "state IN ('EN_CURSO', 'ESPERANDO_CURADO', 'DETENIDO_CLIMA', 'DETENIDO_MATERIAL', 'OTRO', 'CONCLUIDO')" },
          no_photo_reason: { check: 'char_length(btrim(no_photo_reason)) >= 10' },
          photo_sha256: { check: "photo_sha256 ~ '^[0-9a-f]{64}$'" },
          updated_at: { default: 'now()' },
        },
        extra: ['UNIQUE (damage_id, report_id)',
          "CHECK (state <> 'OTRO' OR char_length(btrim(coalesce(comment, ''))) > 0)",
          "CHECK (state <> 'CONCLUIDO' OR process_id_at_close IS NULL)",
          "CHECK (state = 'CONCLUIDO' OR no_photo_reason IS NOT NULL OR (photo_id IS NOT NULL AND photo_sha256 IS NOT NULL AND storage_path IS NOT NULL))",
          'FOREIGN KEY (damage_id, project_id) REFERENCES public.repair_damages (id, project_id)',
          'FOREIGN KEY (report_id, project_id) REFERENCES public.daily_reports (id, project_id)'],
      },
    },
  },
};

const parse = (s) => {
  const [name, type, flags = ''] = s.split(':');
  const fk = (flags.match(/FK>(\S+)/) || [])[1];
  return { name, type, pk: /\bPK\b/.test(flags), nn: /\bNN\b/.test(flags), uq: /\bUQ\b/.test(flags), fk };
};
const ref = (fk) => {
  const i = fk.lastIndexOf('.');
  const table = fk.slice(0, i), col = fk.slice(i + 1);
  return `${table.includes('.') ? table : `public.${table}`} (${col})`;
};
const colSql = (c, a = {}, { inlinePk }) => {
  const parts = [`${c.name} ${c.type}`];
  if (inlinePk) parts.push('PRIMARY KEY');
  else if (c.nn) parts.push('NOT NULL');
  if (a.default) parts.push(`DEFAULT ${a.default}`);
  if ((c.uq || a.unique === true) && a.unique !== false) parts.push('UNIQUE');
  if (a.check) parts.push(`CHECK (${a.check})`);
  const fk = a.fk === false ? null : a.fk || (c.fk && ref(c.fk));
  if (fk) parts.push(`REFERENCES ${fk}`
    + (a.onDelete ? ` ON DELETE ${a.onDelete}` : '') + (a.onUpdate ? ` ON UPDATE ${a.onUpdate}` : ''));
  return parts.join(' ');
};

const block = BLOCKS[process.argv[2]];
if (!block) throw new Error(`Bloque desconocido: ${process.argv[2]} (hay: ${Object.keys(BLOCKS).join(', ')})`);
const out = [];
for (const name of block.tables) {
  const t = TABLES.find((x) => x.name === name);
  if (!t) throw new Error(`${name} no está en el spec`);
  const cols = t.cols.map(parse);
  const adj = block.adjust[name] || {};
  for (const k of Object.keys(adj.cols || {})) if (!cols.some((c) => c.name === k)) throw new Error(`${name}.${k} no está en el spec`);
  const pks = cols.filter((c) => c.pk);
  const lines = cols.map((c) => colSql(c, adj.cols?.[c.name], { inlinePk: pks.length === 1 && c.pk }));
  if (pks.length > 1) lines.push(`PRIMARY KEY (${pks.map((c) => c.name).join(', ')})`);
  lines.push(...(adj.extra || []));
  out.push(`CREATE TABLE public.${name} (\n  ${lines.join(',\n  ')}\n);`);
}
for (const [table, names] of Object.entries(block.newColumns || {})) {
  for (const n of names) {
    const spec = (NEW_COLUMNS[table] || []).map(parse).find((c) => c.name === n);
    if (!spec) throw new Error(`${table}.${n} no está en NEW_COLUMNS`);
    const a = block.newColumnAdjust?.[`${table}.${n}`] || {};
    // En una tabla con filas, NOT NULL solo si trae DEFAULT (si no, se agrega nula y se llena aparte)
    out.push(`ALTER TABLE public.${table} ADD COLUMN ${colSql({ ...spec, nn: spec.nn && !!a.default }, a, { inlinePk: false })};`);
  }
}
console.log(out.join('\n\n'));
