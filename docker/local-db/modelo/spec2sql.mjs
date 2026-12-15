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
      'materials.code': { check: "code ~ '^[A-Z]{3}-[A-Z]{3}-[0-9]{4}$'" },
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
