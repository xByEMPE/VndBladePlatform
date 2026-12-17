-- hse_01_accesos.sql  (APLICADO en avances-norm-db el 2026-12-16; pruebas 18 a 33 en verde)
-- Bloque 5 (HSE), parte 1: accesos. docs/MODELO_DATOS_PORTAL.md §6.4; docs/REGLAS_DE_NEGOCIO.md RN-HSE-02, RN-HSE-03,
-- RN-SRV-04 y RN-SRV-05.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • 2 tablas: client_access_requirements (lo que exige cada cliente) y personnel_replacements (reemplazos), y las 5
--     columnas de acceso en project_technicians. DDL generado del spec del diagrama V6 (spec2sql.mjs hse01).
--   • technician_access_fitness(proyecto): apto o no apto de cada técnico por requisito del cliente (RN-HSE-02).
--   • Estatus de acceso con quién lo mueve, y reemplazo autorizado que cambia al técnico en el proyecto.
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Requisitos por cliente y, si se quiere, por servicio (sin servicio = todos los del cliente): un curso o un tipo de
--      documento del colaborador. Los capturan el Gestor documental (documents:write) y HSE (hse:write).
--   D2 Apto = tiene cada requisito vigente: constancia del curso sin vencer y documento sin vencer (sin fecha de
--      vencimiento = vigente). Se calcula, no se guarda. La función solo dice cumple o no y la fecha de vencimiento: no
--      expone el expediente (que sigue siendo solo de RH).
--   D3 Estatus de acceso por técnico (RN-SRV-04): pendiente de documentos → enviado al cliente → liberado o rechazado (con
--      nota); un rechazado se puede volver a enviar. Solo lo mueve el Gestor documental; HSE y coordinadores consultan.
--      Al enviarlo se sellan la fecha y si los documentos estaban completos (no se recalcula después, SEG-05); al
--      liberarlo, la fecha de liberación (SEG-04).
--   D4 Reemplazos (RN-HSE-03): los piden planners, supervisor o el registro «proyectos»; los autoriza el supervisor del
--      proyecto (si el proyecto no tiene, cualquier supervisor). Al pedirlo se sella si el reemplazo tenía sus documentos
--      completos. Con documentos incompletos no se autoriza. Autorizado = el sistema da de baja al técnico reemplazado y
--      da de alta al reemplazo en el mismo equipo, con acceso pendiente de documentos (RN-SRV-05). Quién decidió y cuándo
--      quedan en authorized_by/at, autorice o rechace.
--   D5 Avisos en la campana: al supervisor cuando le piden un reemplazo y a quien lo pidió cuando se decide.
--   D6 Ven requisitos, apto y reemplazos: gerencia y administrativos, el Gestor documental, HSE, Dirección y TI. Los
--      técnicos y el cliente, no.
--
-- Pruebas: docker/local-db/tests/33_hse_01_accesos.sql

BEGIN;

-- 1) Tablas y columnas (generadas de final_spec.mjs con spec2sql.mjs hse01) -----------------------------------------------

CREATE TABLE public.client_access_requirements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL REFERENCES public.companies (id) ON DELETE CASCADE,
  service_id uuid REFERENCES public.services (id),
  course_code text REFERENCES public.courses (code) ON UPDATE CASCADE,
  document_type_code text REFERENCES public.document_types (code) ON UPDATE CASCADE,
  CHECK ((course_code IS NULL) <> (document_type_code IS NULL)),
  UNIQUE NULLS NOT DISTINCT (company_id, service_id, course_code, document_type_code)
);

CREATE TABLE public.personnel_replacements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects_backoffice (id),
  replaced_collaborator_id uuid NOT NULL REFERENCES public.collaborators (id),
  replacement_collaborator_id uuid NOT NULL REFERENCES public.collaborators (id),
  requested_by uuid NOT NULL REFERENCES public.staff_members (user_id),
  requested_at timestamptz NOT NULL DEFAULT now(),
  docs_complete_at_request boolean,
  status text NOT NULL DEFAULT 'SOLICITADO' CHECK (status IN ('SOLICITADO', 'AUTORIZADO', 'RECHAZADO')),
  authorized_by uuid REFERENCES public.staff_members (user_id) ON DELETE SET NULL,
  authorized_at timestamptz,
  CHECK (replacement_collaborator_id <> replaced_collaborator_id),
  CHECK ((status = 'SOLICITADO') = (authorized_at IS NULL))
);

ALTER TABLE public.project_technicians ADD COLUMN access_status text CHECK (access_status IN ('PENDIENTE_DOCUMENTOS', 'ENVIADO_CLIENTE', 'LIBERADO', 'RECHAZADO'));

ALTER TABLE public.project_technicians ADD COLUMN access_status_note text;

ALTER TABLE public.project_technicians ADD COLUMN access_requested_at timestamptz;

ALTER TABLE public.project_technicians ADD COLUMN access_released_at timestamptz;

ALTER TABLE public.project_technicians ADD COLUMN access_docs_complete_at_request boolean;


CREATE INDEX client_access_requirements_service_idx ON public.client_access_requirements (service_id);
CREATE INDEX client_access_requirements_course_idx ON public.client_access_requirements (course_code);
CREATE INDEX client_access_requirements_document_type_idx ON public.client_access_requirements (document_type_code);
CREATE INDEX personnel_replacements_project_idx ON public.personnel_replacements (project_id);
CREATE INDEX personnel_replacements_replaced_idx ON public.personnel_replacements (replaced_collaborator_id);
CREATE INDEX personnel_replacements_replacement_idx ON public.personnel_replacements (replacement_collaborator_id);
CREATE INDEX personnel_replacements_requested_by_idx ON public.personnel_replacements (requested_by);
CREATE INDEX personnel_replacements_authorized_by_idx ON public.personnel_replacements (authorized_by);
-- Un solo reemplazo pendiente por técnico y proyecto
CREATE UNIQUE INDEX personnel_replacements_one_open ON public.personnel_replacements (project_id, replaced_collaborator_id)
  WHERE status = 'SOLICITADO';

-- 2) Funciones (D2, D4, D6) ---------------------------------------------------------------------------------------------
CREATE FUNCTION private.can_read_access() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.is_admin() OR private.has_permission('documents', 'read') OR private.has_permission('hse', 'read');
$$;

CREATE FUNCTION private.can_manage_access() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.has_permission('documents', 'write');
$$;

CREATE FUNCTION private.can_write_access_requirements() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.has_permission('documents', 'write') OR private.has_permission('hse', 'write');
$$;

CREATE FUNCTION private.can_request_replacement() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.has_role('planner_palas') OR private.has_role('planner_mtto') OR private.has_role('supervisor')
      OR private.can_access_registry('proyectos');
$$;

CREATE FUNCTION private.can_authorize_replacement(p_project uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.projects_backoffice p
                   LEFT JOIN public.collaborators c ON c.id = p.supervisor_id
                  WHERE p.id = p_project
                    AND (c.user_id = (SELECT auth.uid()) OR (p.supervisor_id IS NULL AND private.has_role('supervisor'))));
$$;

-- Requisitos que el cliente del proyecto exige y si el colaborador los cumple hoy (D2)
CREATE FUNCTION private.access_requirement_check(p_collaborator uuid, p_project uuid)
RETURNS TABLE (requirement_id uuid, requirement_kind text, requirement_code text, requirement_name text, met boolean,
               expires_on date)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT r.id, CASE WHEN r.course_code IS NOT NULL THEN 'curso' ELSE 'documento' END,
         coalesce(r.course_code, r.document_type_code), coalesce(co.name, dt.name),
         coalesce(t.valid, d.valid, false), coalesce(t.expires_on, d.expires_on)
    FROM public.projects_backoffice p
    JOIN public.client_access_requirements r ON r.company_id = p.client_id AND (r.service_id IS NULL OR r.service_id = p.service_id)
    LEFT JOIN public.courses co ON co.code = r.course_code
    LEFT JOIN public.document_types dt ON dt.code = r.document_type_code
    LEFT JOIN LATERAL (SELECT true AS valid, max(x.expires_on) AS expires_on FROM public.collaborator_trainings x
                        WHERE r.course_code IS NOT NULL AND x.collaborator_id = p_collaborator AND x.course_code = r.course_code
                          AND (x.expires_on IS NULL OR x.expires_on >= current_date)
                       HAVING count(*) > 0) t ON true
    LEFT JOIN LATERAL (SELECT true AS valid, max(x.expires_on) AS expires_on FROM public.collaborator_documents x
                        WHERE r.document_type_code IS NOT NULL AND x.collaborator_id = p_collaborator
                          AND x.document_type_code = r.document_type_code
                          AND (x.expires_on IS NULL OR x.expires_on >= current_date)
                       HAVING count(*) > 0) d ON true
   WHERE p.id = p_project;
$$;

CREATE FUNCTION private.is_fit_for_project(p_collaborator uuid, p_project uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT NOT EXISTS (SELECT 1 FROM private.access_requirement_check(p_collaborator, p_project) x WHERE NOT x.met);
$$;

-- Apto o no apto de cada técnico activo del proyecto, por requisito (RN-HSE-02). Solo para quien consulta accesos.
CREATE FUNCTION public.technician_access_fitness(p_project uuid)
RETURNS TABLE (collaborator_id uuid, full_name text, requirement_id uuid, requirement_kind text, requirement_code text,
               requirement_name text, met boolean, expires_on date)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT pt.collaborator_id, c.full_name, x.requirement_id, x.requirement_kind, x.requirement_code, x.requirement_name,
         x.met, x.expires_on
    FROM public.project_technicians pt
    JOIN public.collaborators c ON c.id = pt.collaborator_id
    CROSS JOIN LATERAL private.access_requirement_check(pt.collaborator_id, pt.project_id) x
   WHERE pt.project_id = p_project AND pt.is_active AND private.can_read_access();
$$;

REVOKE EXECUTE ON FUNCTION private.can_read_access(), private.can_manage_access(), private.can_write_access_requirements(),
  private.can_request_replacement(), private.can_authorize_replacement(uuid), private.access_requirement_check(uuid, uuid),
  private.is_fit_for_project(uuid, uuid), public.technician_access_fitness(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.can_read_access(), private.can_manage_access(), private.can_write_access_requirements(),
  private.can_request_replacement(), private.can_authorize_replacement(uuid), private.access_requirement_check(uuid, uuid),
  private.is_fit_for_project(uuid, uuid), public.technician_access_fitness(uuid) TO authenticated;

-- 3) Guardas. INVOKER a propósito: current_user es «authenticated» cuando llega por la API. -------------------------------
-- Estatus de acceso (D3): solo el Gestor documental lo mueve; quien edita el proyecto no lo toca.
CREATE FUNCTION private.guard_technician_access() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  v_access text[] := ARRAY['access_status', 'access_status_note', 'access_requested_at', 'access_released_at',
                           'access_docs_complete_at_request'];
  v_from text;
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;

  IF TG_OP = 'INSERT' THEN
    IF coalesce(NEW.access_status, 'PENDIENTE_DOCUMENTOS') <> 'PENDIENTE_DOCUMENTOS'
       OR num_nonnulls(NEW.access_requested_at, NEW.access_released_at, NEW.access_docs_complete_at_request) > 0 THEN
      RAISE EXCEPTION 'Un técnico entra al proyecto con su acceso pendiente' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
  END IF;

  IF (to_jsonb(NEW) - v_access) IS DISTINCT FROM (to_jsonb(OLD) - v_access)
     AND NOT (SELECT private.can_access_registry('proyectos')) THEN
    RAISE EXCEPTION 'El Gestor documental solo cambia el acceso del técnico' USING ERRCODE = '42501';
  END IF;
  IF (NEW.access_status, NEW.access_status_note, NEW.access_requested_at, NEW.access_released_at, NEW.access_docs_complete_at_request)
     IS NOT DISTINCT FROM
     (OLD.access_status, OLD.access_status_note, OLD.access_requested_at, OLD.access_released_at, OLD.access_docs_complete_at_request) THEN
    RETURN NEW;  -- el acceso no cambió
  END IF;
  IF NOT (SELECT private.can_manage_access()) THEN
    RAISE EXCEPTION 'El acceso del técnico solo lo mueve el Gestor documental (RN-SRV-04)' USING ERRCODE = '42501';
  END IF;

  -- Fechas y documentos completos los sella el sistema
  NEW.access_requested_at := OLD.access_requested_at;
  NEW.access_released_at := OLD.access_released_at;
  NEW.access_docs_complete_at_request := OLD.access_docs_complete_at_request;
  v_from := coalesce(OLD.access_status, 'PENDIENTE_DOCUMENTOS');
  IF NEW.access_status IS DISTINCT FROM OLD.access_status THEN
    IF NOT (CASE
         WHEN NEW.access_status = 'PENDIENTE_DOCUMENTOS' THEN v_from IN ('PENDIENTE_DOCUMENTOS', 'RECHAZADO')
         WHEN NEW.access_status = 'ENVIADO_CLIENTE' THEN v_from IN ('PENDIENTE_DOCUMENTOS', 'RECHAZADO')
         WHEN NEW.access_status IN ('LIBERADO', 'RECHAZADO') THEN v_from = 'ENVIADO_CLIENTE'
         ELSE false END) THEN
      RAISE EXCEPTION 'El acceso no pasa de % a %', v_from, NEW.access_status USING ERRCODE = '23514';
    END IF;
    IF NEW.access_status = 'ENVIADO_CLIENTE' THEN
      NEW.access_requested_at := now();
      NEW.access_released_at := NULL;
      NEW.access_docs_complete_at_request := (SELECT private.is_fit_for_project(NEW.collaborator_id, NEW.project_id));
    ELSIF NEW.access_status = 'LIBERADO' THEN
      NEW.access_released_at := now();
    END IF;
  END IF;
  IF NEW.access_status = 'RECHAZADO' AND nullif(btrim(NEW.access_status_note), '') IS NULL THEN
    RAISE EXCEPTION 'Un acceso rechazado lleva la nota del cliente' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER project_technicians_guard_access BEFORE INSERT OR UPDATE ON public.project_technicians
  FOR EACH ROW EXECUTE FUNCTION private.guard_technician_access();

-- Reemplazos (D4)
CREATE FUNCTION private.guard_personnel_replacement() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;

  IF TG_OP = 'INSERT' THEN
    IF NOT EXISTS (SELECT 1 FROM public.project_technicians pt WHERE pt.project_id = NEW.project_id
                      AND pt.collaborator_id = NEW.replaced_collaborator_id AND pt.is_active) THEN
      RAISE EXCEPTION 'Solo se reemplaza a un técnico activo del proyecto' USING ERRCODE = '23514';
    END IF;
    IF EXISTS (SELECT 1 FROM public.project_technicians pt WHERE pt.project_id = NEW.project_id
                  AND pt.collaborator_id = NEW.replacement_collaborator_id AND pt.is_active) THEN
      RAISE EXCEPTION 'El reemplazo ya está activo en el proyecto' USING ERRCODE = '23514';
    END IF;
    IF NEW.status <> 'SOLICITADO' OR num_nonnulls(NEW.authorized_by, NEW.authorized_at) > 0 THEN
      RAISE EXCEPTION 'Un reemplazo nace solicitado' USING ERRCODE = '23514';
    END IF;
    NEW.requested_by := (SELECT auth.uid());
    NEW.requested_at := now();
    NEW.docs_complete_at_request := (SELECT private.is_fit_for_project(NEW.replacement_collaborator_id, NEW.project_id));
    RETURN NEW;
  END IF;

  IF OLD.status <> 'SOLICITADO' THEN
    RAISE EXCEPTION 'Un reemplazo ya decidido no cambia' USING ERRCODE = '42501';
  END IF;
  IF NEW.status NOT IN ('AUTORIZADO', 'RECHAZADO')
     OR (to_jsonb(NEW) - ARRAY['status', 'authorized_by', 'authorized_at'])
        IS DISTINCT FROM (to_jsonb(OLD) - ARRAY['status', 'authorized_by', 'authorized_at']) THEN
    RAISE EXCEPTION 'De un reemplazo solo se decide si se autoriza o se rechaza' USING ERRCODE = '42501';
  END IF;
  IF NEW.status = 'AUTORIZADO' AND NOT (SELECT private.is_fit_for_project(NEW.replacement_collaborator_id, NEW.project_id)) THEN
    RAISE EXCEPTION 'Con documentos incompletos el reemplazo no se autoriza (RN-HSE-03)' USING ERRCODE = '23514';
  END IF;
  NEW.authorized_by := (SELECT auth.uid());
  NEW.authorized_at := now();
  RETURN NEW;
END $$;
CREATE TRIGGER personnel_replacements_guard BEFORE INSERT OR UPDATE ON public.personnel_replacements
  FOR EACH ROW EXECUTE FUNCTION private.guard_personnel_replacement();

-- Autorizado: el sistema cambia al técnico en el proyecto (D4, RN-SRV-05). DEFINER: es el sistema quien lo hace.
CREATE FUNCTION private.apply_personnel_replacement() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_team uuid;
BEGIN
  SELECT pt.team_id INTO v_team FROM public.project_technicians pt
   WHERE pt.project_id = NEW.project_id AND pt.collaborator_id = NEW.replaced_collaborator_id;
  UPDATE public.project_technicians SET is_active = false, end_date = current_date
   WHERE project_id = NEW.project_id AND collaborator_id = NEW.replaced_collaborator_id;
  INSERT INTO public.project_technicians (project_id, collaborator_id, team_id, start_date, is_active, access_status)
  VALUES (NEW.project_id, NEW.replacement_collaborator_id, v_team, current_date, true, 'PENDIENTE_DOCUMENTOS')
  ON CONFLICT (project_id, collaborator_id) DO UPDATE
    SET is_active = true, team_id = EXCLUDED.team_id, start_date = EXCLUDED.start_date, end_date = NULL;
  RETURN NULL;
END $$;
CREATE TRIGGER personnel_replacements_apply AFTER UPDATE OF status ON public.personnel_replacements
  FOR EACH ROW WHEN (NEW.status = 'AUTORIZADO' AND OLD.status = 'SOLICITADO')
  EXECUTE FUNCTION private.apply_personnel_replacement();

-- Avisos en la campana (D5)
CREATE FUNCTION private.notify_personnel_replacement() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    PERFORM private.notify_user(c.user_id, 'sistema', 'Reemplazo por autorizar (' || coalesce(p.code, p.name, 'proyecto') || ')',
                                r1.full_name || ' → ' || r2.full_name, NULL)
       FROM public.projects_backoffice p
       JOIN public.collaborators c ON c.id = p.supervisor_id
       JOIN public.collaborators r1 ON r1.id = NEW.replaced_collaborator_id
       JOIN public.collaborators r2 ON r2.id = NEW.replacement_collaborator_id
      WHERE p.id = NEW.project_id;
  ELSE
    PERFORM private.notify_user(NEW.requested_by, 'sistema',
                                'Reemplazo ' || CASE NEW.status WHEN 'AUTORIZADO' THEN 'autorizado' ELSE 'rechazado' END,
                                r1.full_name || ' → ' || r2.full_name, NULL)
       FROM public.collaborators r1, public.collaborators r2
      WHERE r1.id = NEW.replaced_collaborator_id AND r2.id = NEW.replacement_collaborator_id;
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER personnel_replacements_notify AFTER INSERT OR UPDATE OF status ON public.personnel_replacements
  FOR EACH ROW EXECUTE FUNCTION private.notify_personnel_replacement();

REVOKE EXECUTE ON FUNCTION private.apply_personnel_replacement(), private.notify_personnel_replacement()
  FROM PUBLIC, anon, authenticated;

-- 4) RLS, privilegios y auditoría (D1, D3, D6) ---------------------------------------------------------------------------
ALTER TABLE public.client_access_requirements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.personnel_replacements ENABLE ROW LEVEL SECURITY;

CREATE POLICY client_access_requirements_select ON public.client_access_requirements FOR SELECT TO authenticated
  USING ((SELECT private.can_read_access()));
CREATE POLICY client_access_requirements_write ON public.client_access_requirements FOR ALL TO authenticated
  USING ((SELECT private.can_write_access_requirements())) WITH CHECK ((SELECT private.can_write_access_requirements()));

CREATE POLICY personnel_replacements_select ON public.personnel_replacements FOR SELECT TO authenticated
  USING ((SELECT private.can_read_access()) OR requested_by = (SELECT auth.uid()));
CREATE POLICY personnel_replacements_insert ON public.personnel_replacements FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.can_request_replacement()));
CREATE POLICY personnel_replacements_update ON public.personnel_replacements FOR UPDATE TO authenticated
  USING (private.can_authorize_replacement(project_id)) WITH CHECK (private.can_authorize_replacement(project_id));

-- El Gestor documental edita el acceso del técnico (la guarda no le deja tocar lo demás)
CREATE POLICY project_technicians_access_update ON public.project_technicians FOR UPDATE TO authenticated
  USING ((SELECT private.can_manage_access())) WITH CHECK ((SELECT private.can_manage_access()));

REVOKE ALL ON public.client_access_requirements, public.personnel_replacements FROM anon;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.client_access_requirements FROM authenticated;
REVOKE DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.personnel_replacements FROM authenticated;

CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.client_access_requirements
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.personnel_replacements
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP POLICY project_technicians_access_update ON public.project_technicians;
--   DROP TRIGGER project_technicians_guard_access ON public.project_technicians;
--   DROP TABLE public.personnel_replacements, public.client_access_requirements;
--   ALTER TABLE public.project_technicians DROP COLUMN access_status, DROP COLUMN access_status_note,
--     DROP COLUMN access_requested_at, DROP COLUMN access_released_at, DROP COLUMN access_docs_complete_at_request;
--   DROP FUNCTION private.notify_personnel_replacement(), private.apply_personnel_replacement(),
--     private.guard_personnel_replacement(), private.guard_technician_access(), public.technician_access_fitness(uuid),
--     private.is_fit_for_project(uuid, uuid), private.access_requirement_check(uuid, uuid),
--     private.can_authorize_replacement(uuid), private.can_request_replacement(), private.can_write_access_requirements(),
--     private.can_manage_access(), private.can_read_access();
-- COMMIT;
