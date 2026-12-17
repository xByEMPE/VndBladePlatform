-- app_04_avance_diario_de_danos.sql  (APLICADO 2026-12-17 en avances-norm-db; regresión 18–61 en verde)
-- App de campo, parte 4: `damage_day_progress`, tal cual la versión del 17-dic de «Tablas que usa la app de campo». Guarda
-- cómo quedó cada daño de palas al terminar el día: en qué proceso se quedó, el estado y la foto de evidencia. Un renglón
-- por daño y por reporte diario.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace (mismas reglas que las tablas de app_02, con los permisos de hoy, per_06/per_07):
--   • La tabla, generada de final_spec.mjs con `node spec2sql.mjs app04`. El id lo genera el teléfono
--     (UUIDv5(damage_id, report_id)); se reenvía como upsert y, si cambia la foto, el renglón conserva su id y queda la última.
--   • Las columnas que el documento repite no se contradicen: el daño y el reporte son del proyecto (FK compuestas), la torre
--     es la del daño y la fecha es la del reporte (guarda).
--   • Reglas del documento como CHECK: proceso nulo si el daño concluyó; comentario obligatorio si el estado es OTRO; motivo
--     de 10 caracteres o más al salir sin foto; sin foto solo si concluyó o hay motivo.
--   • Daño finalizado: ya no se agrega ni cambia su avance (la misma guarda de fotos, procesos y consumos; reabre quien
--     tiene repair_reviews:reopen).
--   • Escribe el equipo del proyecto (la app). Leen el equipo y quien ve el daño (private.visible_damage_ids: captura,
--     revisión, y lo liberado para HSE y el cliente). Nadie borra desde la API. Auditoría como las demás tablas de la app.
--   • La foto va en field-photos/{project_id}/{damage_id}/avance/{photo_id}.jpg: ya la cubren las reglas del bucket
--     (empiezan con el id del proyecto).
--
-- Pruebas: docker/local-db/tests/61_app_04_avance_diario_de_danos.sql

BEGIN;

DO $$ BEGIN
  IF to_regclass('public.daily_reports') IS NULL OR to_regprocedure('private.visible_damage_ids()') IS NULL THEN
    RAISE EXCEPTION 'Faltan app_02 y per_07';
  END IF;
END $$;

-- 1) Tabla (generada de final_spec.mjs con spec2sql.mjs app04) -----------------------------------------------------------
CREATE TABLE public.damage_day_progress (
  id uuid PRIMARY KEY,
  project_id uuid NOT NULL REFERENCES public.projects_backoffice (id),
  turbine_id uuid NOT NULL REFERENCES public.wind_turbines (id),
  damage_id uuid NOT NULL REFERENCES public.repair_damages (id),
  report_id uuid NOT NULL REFERENCES public.daily_reports (id),
  report_date date NOT NULL,
  process_id_at_close integer REFERENCES public.repair_processes (id),
  done_count_at_close integer NOT NULL CHECK (done_count_at_close BETWEEN 0 AND 12),
  state text NOT NULL CHECK (state IN ('EN_CURSO', 'ESPERANDO_CURADO', 'DETENIDO_CLIMA', 'DETENIDO_MATERIAL', 'OTRO', 'CONCLUIDO')),
  comment text,
  no_photo_reason text CHECK (char_length(btrim(no_photo_reason)) >= 10),
  photo_id uuid,
  photo_sha256 text CHECK (photo_sha256 ~ '^[0-9a-f]{64}$'),
  storage_path text,
  photo_captured_at timestamptz,
  photo_capture_elapsed_ms bigint,
  photo_capture_boot_count integer,
  photo_watermark_text text,
  gps_lat float8,
  gps_lon float8,
  gps_accuracy_m float8,
  recorded_by uuid NOT NULL REFERENCES public.collaborators (id),
  recorded_at timestamptz NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (damage_id, report_id),
  CHECK (state <> 'OTRO' OR char_length(btrim(coalesce(comment, ''))) > 0),
  CHECK (state <> 'CONCLUIDO' OR process_id_at_close IS NULL),
  CHECK (state = 'CONCLUIDO' OR no_photo_reason IS NOT NULL OR (photo_id IS NOT NULL AND photo_sha256 IS NOT NULL AND storage_path IS NOT NULL)),
  FOREIGN KEY (damage_id, project_id) REFERENCES public.repair_damages (id, project_id),
  FOREIGN KEY (report_id, project_id) REFERENCES public.daily_reports (id, project_id)
);
COMMENT ON TABLE public.damage_day_progress IS
  'Avance diario de cada daño de palas (app de campo): proceso en que quedó, estado y foto. Un renglón por daño y reporte.';

CREATE INDEX damage_day_progress_project_id_idx ON public.damage_day_progress (project_id);
CREATE INDEX damage_day_progress_report_id_idx ON public.damage_day_progress (report_id);
CREATE INDEX damage_day_progress_recorded_by_idx ON public.damage_day_progress (recorded_by);

-- 2) Guardas -----------------------------------------------------------------------------------------------------------------
-- La torre es la del daño y la fecha la del reporte (DEFINER para comparar aunque la RLS esconda el renglón)
CREATE FUNCTION private.guard_damage_day_progress() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.repair_damages d WHERE d.id = NEW.damage_id AND d.turbine_id = NEW.turbine_id) THEN
    RAISE EXCEPTION 'La torre no es la del daño' USING ERRCODE = '23514';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.daily_reports r WHERE r.id = NEW.report_id AND r.report_date = NEW.report_date) THEN
    RAISE EXCEPTION 'La fecha no es la del reporte diario' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
REVOKE EXECUTE ON FUNCTION private.guard_damage_day_progress() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER damage_day_progress_guard BEFORE INSERT OR UPDATE ON public.damage_day_progress
  FOR EACH ROW EXECUTE FUNCTION private.guard_damage_day_progress();
CREATE TRIGGER damage_day_progress_guard_finalized_damage BEFORE INSERT OR UPDATE ON public.damage_day_progress
  FOR EACH ROW EXECUTE FUNCTION private.guard_finalized_damage_children();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.damage_day_progress
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

-- 3) RLS: escribe el equipo (la app); lee el equipo y quien ve el daño ------------------------------------------------------
ALTER TABLE public.damage_day_progress ENABLE ROW LEVEL SECURITY;
CREATE POLICY damage_day_progress_select ON public.damage_day_progress FOR SELECT TO authenticated
  USING (private.is_project_team_member(project_id) OR damage_id IN (SELECT private.visible_damage_ids()));
CREATE POLICY damage_day_progress_insert ON public.damage_day_progress FOR INSERT TO authenticated
  WITH CHECK (private.is_project_team_member(project_id));
CREATE POLICY damage_day_progress_update ON public.damage_day_progress FOR UPDATE TO authenticated
  USING (private.is_project_team_member(project_id)) WITH CHECK (private.is_project_team_member(project_id));

REVOKE ALL ON public.damage_day_progress FROM anon;
REVOKE DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.damage_day_progress FROM authenticated;
GRANT SELECT, INSERT, UPDATE ON public.damage_day_progress TO authenticated;

-- 4) Verificación ------------------------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.damage_day_progress'::regclass), 'app_04: sin RLS';
  ASSERT (SELECT count(*) FROM pg_policies WHERE tablename = 'damage_day_progress') = 3, 'app_04: faltan políticas';
END $$;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN; DROP TABLE public.damage_day_progress; DROP FUNCTION private.guard_damage_day_progress(); COMMIT;
