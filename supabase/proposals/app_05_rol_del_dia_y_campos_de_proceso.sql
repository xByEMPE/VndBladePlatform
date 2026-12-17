-- app_05_rol_del_dia_y_campos_de_proceso.sql  (APLICADO 2026-12-17 en avances-norm-db; regresión 18–67 en verde)
-- App de campo, parte 5: las dos tablas que faltaban de «Tablas que usa la app de campo», con las columnas y reglas que
-- pasó el equipo de la app (17-dic).
--   • role_assignments: quién es Principal y quién Ayudante en cada equipo. El id lo genera el teléfono. Solo cuentan los roles
--     vigentes (released_at vacío) en dos reglas: un solo titular por rol y equipo, y un solo rol vigente por persona en cada
--     proyecto. Al liberar un rol se pone el motivo (CAMBIO_ROL, ADMIN o PROYECTO_CERRADO), y la fecha no puede ser anterior a
--     cuando lo asumió. El equipo debe ser del proyecto (FK compuesta, como en app_02).
--   • process_form_fields: campos que el técnico llena en cada proceso de reparación de palas; field_key es la clave que se
--     guarda en process_runs.params. Empieza VACÍA: hoy los campos vienen dentro de la app y el equipo de la app debe pasar la
--     lista. Los parámetros viejos (repair_parameters / repair_process_parameters) no sirven para llenarla: usan otras claves
--     (p. ej. temp_media_curado contra temperatura_media_curado en params).
-- Permisos:
--   • role_assignments: escribe el equipo (la app) y quien tiene projects:write (liberación ADMIN desde el portal); leen el
--     equipo y quien ve el proyecto. Nadie borra.
--   • process_form_fields: la lee todo el personal (la app la descarga); la configura quien tiene repairs:configure
--     (coordinador de palas y TI).
-- DDL generado de final_spec.mjs con `node spec2sql.mjs app05`.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Pruebas: docker/local-db/tests/67_app_05_rol_del_dia_y_campos_de_proceso.sql

BEGIN;

CREATE TABLE public.role_assignments (
  id uuid PRIMARY KEY,
  project_id uuid NOT NULL REFERENCES public.projects_backoffice (id),
  team_id uuid NOT NULL REFERENCES public.project_teams (id),
  role text NOT NULL CHECK (role IN ('PRINCIPAL', 'AYUDANTE')),
  collaborator_id uuid NOT NULL REFERENCES public.collaborators (id),
  assumed_at timestamptz NOT NULL,
  released_at timestamptz,
  release_reason text CHECK (release_reason IN ('CAMBIO_ROL', 'ADMIN', 'PROYECTO_CERRADO')),
  released_by uuid REFERENCES public.collaborators (id),
  device_id text,
  app_version text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (released_at IS NULL OR released_at >= assumed_at),
  CHECK ((release_reason IS NULL) = (released_at IS NULL)),
  FOREIGN KEY (team_id, project_id) REFERENCES public.project_teams (id, project_id)
);
COMMENT ON TABLE public.role_assignments IS 'Rol del día de cada técnico en su equipo (PRINCIPAL / AYUDANTE), de la app de campo. released_at vacío = rol vigente.';
CREATE UNIQUE INDEX role_assignments_one_holder_per_role ON public.role_assignments (project_id, team_id, role) WHERE released_at IS NULL;
CREATE UNIQUE INDEX role_assignments_one_role_per_person ON public.role_assignments (project_id, collaborator_id) WHERE released_at IS NULL;
CREATE INDEX role_assignments_team_id_idx ON public.role_assignments (team_id);
CREATE INDEX role_assignments_collaborator_id_idx ON public.role_assignments (collaborator_id);

CREATE TABLE public.process_form_fields (
  process_id smallint NOT NULL REFERENCES public.repair_processes (id),
  field_key text NOT NULL CHECK (field_key ~ '^[a-z][a-z0-9_]*$'),
  label text NOT NULL,
  data_type text NOT NULL CHECK (data_type IN ('text', 'number', 'date', 'textarea')),
  unit text,
  is_required boolean NOT NULL DEFAULT false,
  sort_order smallint NOT NULL,
  PRIMARY KEY (process_id, field_key),
  CHECK (unit IS NULL OR data_type = 'number')
);
COMMENT ON TABLE public.process_form_fields IS 'Campos que el técnico llena en cada proceso de reparación de palas. field_key es la clave en process_runs.params.';

-- RLS ----------------------------------------------------------------------------------------------------------------------
ALTER TABLE public.role_assignments ENABLE ROW LEVEL SECURITY;
CREATE POLICY role_assignments_select ON public.role_assignments FOR SELECT TO authenticated
  USING (private.is_team_member(team_id) OR project_id IN (SELECT private.visible_project_ids()));
CREATE POLICY role_assignments_insert ON public.role_assignments FOR INSERT TO authenticated
  WITH CHECK (private.is_team_member(team_id) OR (SELECT private.has_permission('projects', 'write')));
CREATE POLICY role_assignments_update ON public.role_assignments FOR UPDATE TO authenticated
  USING (private.is_team_member(team_id) OR (SELECT private.has_permission('projects', 'write')))
  WITH CHECK (private.is_team_member(team_id) OR (SELECT private.has_permission('projects', 'write')));

ALTER TABLE public.process_form_fields ENABLE ROW LEVEL SECURITY;
CREATE POLICY process_form_fields_select ON public.process_form_fields FOR SELECT TO authenticated
  USING ((SELECT private.is_staff()));
CREATE POLICY process_form_fields_write ON public.process_form_fields FOR ALL TO authenticated
  USING ((SELECT private.has_permission('repairs', 'configure')))
  WITH CHECK ((SELECT private.has_permission('repairs', 'configure')));

REVOKE ALL ON public.role_assignments, public.process_form_fields FROM anon;
REVOKE DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.role_assignments FROM authenticated;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.process_form_fields FROM authenticated;
GRANT SELECT, INSERT, UPDATE ON public.role_assignments TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.process_form_fields TO authenticated;

CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.role_assignments
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.process_form_fields
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

DO $$ BEGIN
  ASSERT (SELECT count(*) FROM pg_class WHERE relnamespace = 'public'::regnamespace AND relrowsecurity
            AND relname IN ('role_assignments', 'process_form_fields')) = 2, 'app_05: faltan tablas o RLS';
END $$;

COMMIT;

-- Reversa (solo Docker): BEGIN; DROP TABLE public.role_assignments, public.process_form_fields; COMMIT;
