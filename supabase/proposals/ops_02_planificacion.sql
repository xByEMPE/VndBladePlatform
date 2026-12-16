-- ops_02_planificacion.sql  (APLICADO en avances-norm-db el 2026-12-16; pruebas 18 a 40 en verde)
-- Bloque 8 (Operaciones), parte 2: planificación del proyecto con borrador y versiones. docs/MODELO_DATOS_PORTAL.md §6.5;
-- docs/REGLAS_DE_NEGOCIO.md RN-SRV-06. Último borrador del modelo del portal.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • 2 tablas: planning_drafts (un borrador por proyecto) y planning_versions. DDL generado del spec del diagrama V6
--     (spec2sql.mjs ops02). El contenido de la planificación va en snapshot (JSON), como lo arma el front.
--   • confirm_planning: el borrador se vuelve la versión nueva (la vigente es la última versión).
--   • restore_planning_version: restaurar crea una versión nueva que dice de cuál viene.
--   • private.purge_planning_versions: borra las versiones de más de planning_versions_retention_months (3), nunca la
--     vigente. La corre un trabajo programado (pg_cron no está en Docker).
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Planifican planners, coordinador de palas y TI. Un solo borrador por proyecto, de quien lo abrió: nadie más lo cambia
--      mientras exista (sin edición simultánea). Si el dueño lo deja más de 24 horas sin guardar, otro puede descartarlo
--      para abrir el suyo.
--   D2 Confirmar = el borrador del dueño se vuelve la versión siguiente y el borrador desaparece. Las versiones no se
--      editan ni se borran a mano.
--   D3 Restaurar (planners y coordinador de palas, RN-SRV-06) copia una versión anterior como versión nueva, con
--      restored_from. No se restaura mientras haya un borrador abierto: primero se confirma o se descarta.
--   D4 Retención de 3 meses (parámetro): se borran las versiones más viejas que eso, salvo la vigente de cada proyecto.
--   D5 La ven todo el personal; el cliente no.
--
-- Pruebas: docker/local-db/tests/40_ops_02_planificacion.sql

BEGIN;

-- 1) Tablas (generadas de final_spec.mjs con spec2sql.mjs ops02) ---------------------------------------------------------

CREATE TABLE public.planning_drafts (
  project_id uuid PRIMARY KEY REFERENCES public.projects_backoffice (id) ON DELETE CASCADE,
  snapshot jsonb NOT NULL CHECK (jsonb_typeof(snapshot) = 'object'),
  saved_by uuid NOT NULL REFERENCES public.staff_members (user_id),
  saved_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.planning_versions (
  project_id uuid NOT NULL REFERENCES public.projects_backoffice (id) ON DELETE CASCADE,
  version_no integer NOT NULL CHECK (version_no >= 1),
  snapshot jsonb NOT NULL CHECK (jsonb_typeof(snapshot) = 'object'),
  created_by uuid NOT NULL REFERENCES public.staff_members (user_id),
  created_at timestamptz NOT NULL DEFAULT now(),
  restored_from integer CHECK (restored_from >= 1),
  PRIMARY KEY (project_id, version_no),
  CHECK (restored_from IS NULL OR restored_from < version_no)
);


CREATE INDEX planning_drafts_saved_by_idx ON public.planning_drafts (saved_by);
CREATE INDEX planning_versions_created_by_idx ON public.planning_versions (created_by);

-- 2) Funciones (D1 a D4) ------------------------------------------------------------------------------------------------
CREATE FUNCTION private.can_plan() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.has_role('planner_palas') OR private.has_role('planner_mtto') OR private.has_role('coord_palas') OR private.is_dev();
$$;
REVOKE EXECUTE ON FUNCTION private.can_plan() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.can_plan() TO authenticated;

-- Borrador (D1): se sella quién y cuándo; solo el dueño lo cambia
CREATE FUNCTION private.guard_planning_draft() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  IF TG_OP = 'UPDATE' AND (OLD.saved_by IS DISTINCT FROM (SELECT auth.uid()) OR NEW.project_id <> OLD.project_id) THEN
    RAISE EXCEPTION 'El borrador es de otra persona: sin edición simultánea (RN-SRV-06)' USING ERRCODE = '42501';
  END IF;
  NEW.saved_by := (SELECT auth.uid());
  NEW.saved_at := now();
  RETURN NEW;
END $$;
CREATE TRIGGER planning_drafts_guard BEFORE INSERT OR UPDATE ON public.planning_drafts
  FOR EACH ROW EXECUTE FUNCTION private.guard_planning_draft();

-- Confirmar (D2)
CREATE FUNCTION public.confirm_planning(p_project uuid) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  d public.planning_drafts%ROWTYPE;
  v_no integer;
BEGIN
  IF NOT private.can_plan() THEN
    RAISE EXCEPTION 'Solo planners y coordinador de palas planifican' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO d FROM public.planning_drafts WHERE project_id = p_project FOR UPDATE;
  IF d.project_id IS NULL THEN
    RAISE EXCEPTION 'No hay borrador que confirmar' USING ERRCODE = '23514';
  END IF;
  IF d.saved_by IS DISTINCT FROM (SELECT auth.uid()) THEN
    RAISE EXCEPTION 'Solo quien abrió el borrador lo confirma' USING ERRCODE = '42501';
  END IF;
  v_no := coalesce((SELECT max(v.version_no) FROM public.planning_versions v WHERE v.project_id = p_project), 0) + 1;
  INSERT INTO public.planning_versions (project_id, version_no, snapshot, created_by, created_at)
  VALUES (p_project, v_no, d.snapshot, (SELECT auth.uid()), now());
  DELETE FROM public.planning_drafts WHERE project_id = p_project;
  RETURN v_no;
END $$;

-- Restaurar (D3)
CREATE FUNCTION public.restore_planning_version(p_project uuid, p_version integer) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_snapshot jsonb;
  v_no integer;
BEGIN
  IF NOT (private.has_role('planner_palas') OR private.has_role('planner_mtto') OR private.has_role('coord_palas')) THEN
    RAISE EXCEPTION 'Solo planners y coordinador de palas restauran (RN-SRV-06)' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM public.planning_drafts d WHERE d.project_id = p_project) THEN
    RAISE EXCEPTION 'Hay un borrador abierto: primero se confirma o se descarta' USING ERRCODE = '23514';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('planning:' || p_project::text));
  SELECT v.snapshot INTO v_snapshot FROM public.planning_versions v WHERE v.project_id = p_project AND v.version_no = p_version;
  IF v_snapshot IS NULL THEN
    RAISE EXCEPTION 'Esa versión no existe (o ya pasó su retención)' USING ERRCODE = '23514';
  END IF;
  v_no := (SELECT max(v.version_no) FROM public.planning_versions v WHERE v.project_id = p_project) + 1;
  INSERT INTO public.planning_versions (project_id, version_no, snapshot, created_by, created_at, restored_from)
  VALUES (p_project, v_no, v_snapshot, (SELECT auth.uid()), now(), p_version);
  RETURN v_no;
END $$;

-- Retención (D4): la corre un trabajo programado; nunca borra la versión vigente
CREATE FUNCTION private.purge_planning_versions() RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_months integer := coalesce((SELECT b.value::integer FROM public.business_parameters b
                                 WHERE b.code = 'planning_versions_retention_months'), 3);
  v_n integer;
BEGIN
  DELETE FROM public.planning_versions v
   WHERE v.created_at < now() - make_interval(months => v_months)
     AND v.version_no < (SELECT max(x.version_no) FROM public.planning_versions x WHERE x.project_id = v.project_id);
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END $$;

REVOKE EXECUTE ON FUNCTION public.confirm_planning(uuid), public.restore_planning_version(uuid, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.confirm_planning(uuid), public.restore_planning_version(uuid, integer) TO authenticated;
REVOKE EXECUTE ON FUNCTION private.purge_planning_versions() FROM PUBLIC, anon, authenticated;

-- 3) RLS, privilegios y auditoría (D1, D2, D5) ---------------------------------------------------------------------------
ALTER TABLE public.planning_drafts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.planning_versions ENABLE ROW LEVEL SECURITY;

CREATE POLICY planning_drafts_select ON public.planning_drafts FOR SELECT TO authenticated USING ((SELECT private.is_staff()));
CREATE POLICY planning_drafts_insert ON public.planning_drafts FOR INSERT TO authenticated WITH CHECK ((SELECT private.can_plan()));
CREATE POLICY planning_drafts_update ON public.planning_drafts FOR UPDATE TO authenticated
  USING ((SELECT private.can_plan())) WITH CHECK ((SELECT private.can_plan()));
-- Descartar: el dueño, o cualquiera que planifica si el borrador lleva más de 24 horas sin guardarse (D1)
CREATE POLICY planning_drafts_delete ON public.planning_drafts FOR DELETE TO authenticated
  USING ((SELECT private.can_plan()) AND (saved_by = (SELECT auth.uid()) OR saved_at < now() - interval '24 hours'));

CREATE POLICY planning_versions_select ON public.planning_versions FOR SELECT TO authenticated USING ((SELECT private.is_staff()));

REVOKE ALL ON public.planning_drafts, public.planning_versions FROM anon;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.planning_drafts FROM authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.planning_versions FROM authenticated;

CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.planning_drafts
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.planning_versions
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP TABLE public.planning_versions, public.planning_drafts;
--   DROP FUNCTION public.restore_planning_version(uuid, integer), public.confirm_planning(uuid), private.purge_planning_versions(),
--     private.guard_planning_draft(), private.can_plan();
-- COMMIT;
