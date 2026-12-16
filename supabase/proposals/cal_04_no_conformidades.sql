-- cal_04_no_conformidades.sql  (APLICADO en avances-norm-db el 2026-12-16; pruebas 18 a 32 en verde)
-- Bloque 4 (Calidad), parte 4: no conformidades de Calidad y de HSE, acciones correctivas y quejas del cliente.
-- docs/MODELO_DATOS_PORTAL.md §6.3; docs/REGLAS_DE_NEGOCIO.md RN-CAL-05, RN-CAL-06, RN-HSE-08, RN-KPI-07, 10 y 12.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • 7 tablas: orígenes (5 de arranque), no conformidades, causas, acciones correctivas, sus evidencias, sus
--     reprogramaciones y quejas del cliente. DDL generado del spec del diagrama V6 (spec2sql.mjs cal04).
--   • Folio automático, ciclo con quién mueve cada paso y aviso el mismo día en la campana del portal.
--   • Vistas nonconformity_status (etapa de cada NC) y corrective_action_status (en plazo, vencida, fecha original).
--   • Bucket privado nc-evidence ({NC}/{acción}/…).
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Orígenes: cliente, interna y auditoría (Calidad y HSE), inspección HSE (solo HSE) y retrabajo (solo Calidad). El
--      origen tiene que corresponder al área de la NC. Un indicador en rojo se registra con su origen y su kpi_code, que
--      debe ser de la misma área (CAL → Calidad, SEG → HSE; RN-KPI-07).
--   D2 Folio automático por área y año de registro: NC-CAL-2026-001, NC-HSE-2026-001 (RN-CAL-05). No cambia.
--   D3 Registran la NC quienes escriben en el área (quality:write; hse:write, también hse_aux). El retrabajo lo registran
--      además el coordinador y la planner de palas (RN-KPI-12). Queda sellado quién la reportó. Aviso el mismo día
--      (RN-CAL-06) en la campana: a la cabeza del área (rol quality o hse) al registrarla y al responsable al asignarle
--      una acción.
--   D4 Ciclo (RN-CAL-05): contención → causa raíz guiada (5 porqués, hasta 5 en orden; o Ishikawa, cada causa con su 6M)
--      → acciones con responsable (colaborador) y fecha → verificación → cierre. Verifica y cierra la cabeza del área,
--      y solo con contención, causa raíz y todas las acciones terminadas. Una NC del cliente se cierra con su validación
--      registrada (la registra el personal del área; el cliente no entra, RN-HSE-08). Verificada = sus causas y acciones
--      ya no cambian; cerrada = nada cambia. La etapa se calcula.
--   D5 Fechas compromiso (RN-CAL-06, RN-KPI-10): la de una acción solo se mueve con una reprogramación que autoriza la
--      cabeza del área (Calidad en las de Calidad, la jefa de QHSE en las de HSE) con justificación; queda la fecha
--      anterior y se mide contra la nueva. La fecha compromiso de respuesta de la NC, una vez puesta, solo la mueve la
--      cabeza del área (la auditoría guarda la anterior).
--   D6 Ven la NC quien lee el área (Calidad, HSE, Dirección, TI), quien la reportó y los responsables de sus acciones. El
--      responsable solo marca su acción como terminada y sube evidencias. Las evidencias no se borran.
--   D7 Quejas del cliente: las registra Calidad. «No toda queja abre NC»: si la abre, se liga a una NC de origen cliente
--      del mismo cliente. Si la queja trae proyecto, la empresa es el cliente del proyecto (igual en la NC).
--
-- Pruebas: docker/local-db/tests/32_cal_04_no_conformidades.sql

BEGIN;

-- 1) Tablas (generadas de final_spec.mjs con spec2sql.mjs cal04) ---------------------------------------------------------

CREATE TABLE public.nonconformity_origins (
  code text PRIMARY KEY CHECK (code ~ '^[a-z][a-z0-9_]*$'),
  name text NOT NULL,
  area text NOT NULL CHECK (area IN ('calidad', 'hse', 'ambas'))
);

CREATE TABLE public.nonconformities (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  area text NOT NULL CHECK (area IN ('calidad', 'hse')),
  folio text NOT NULL,
  origin_code text NOT NULL REFERENCES public.nonconformity_origins (code) ON UPDATE CASCADE,
  project_id uuid REFERENCES public.projects_backoffice (id),
  company_id uuid REFERENCES public.companies (id),
  description text NOT NULL,
  detected_on date NOT NULL,
  reported_by uuid NOT NULL REFERENCES public.staff_members (user_id),
  containment text,
  root_cause_method text CHECK (root_cause_method IN ('cinco_porques', 'ishikawa')),
  response_due_on date,
  evidence_sent_at timestamptz,
  verified_by uuid REFERENCES public.staff_members (user_id) ON DELETE SET NULL,
  verified_on date,
  client_validated_by uuid REFERENCES public.company_contacts (id) ON DELETE SET NULL,
  client_validated_on date,
  kpi_code text REFERENCES public.kpi_definitions (code) ON UPDATE CASCADE,
  closed_at timestamptz,
  UNIQUE (area, folio),
  CHECK (closed_at IS NULL OR verified_on IS NOT NULL),
  CHECK (verified_on IS NULL OR verified_on >= detected_on),
  CHECK (client_validated_on IS NULL OR evidence_sent_at IS NOT NULL),
  CHECK (client_validated_by IS NULL OR client_validated_on IS NOT NULL)
);

CREATE TABLE public.nonconformity_causes (
  nonconformity_id uuid NOT NULL REFERENCES public.nonconformities (id) ON DELETE CASCADE,
  seq smallint NOT NULL CHECK (seq >= 1),
  category text CHECK (category IN ('mano_de_obra', 'metodo', 'material', 'maquinaria', 'medicion', 'medio_ambiente')),
  cause_text text NOT NULL,
  PRIMARY KEY (nonconformity_id, seq)
);

CREATE TABLE public.corrective_actions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  nonconformity_id uuid NOT NULL REFERENCES public.nonconformities (id),
  description text NOT NULL,
  responsible_id uuid NOT NULL REFERENCES public.collaborators (id),
  due_on date NOT NULL,
  completed_on date
);

CREATE TABLE public.corrective_action_files (
  action_id uuid NOT NULL REFERENCES public.corrective_actions (id) ON DELETE CASCADE,
  file_id uuid NOT NULL UNIQUE REFERENCES public.stored_files (id),
  PRIMARY KEY (action_id, file_id)
);

CREATE TABLE public.corrective_action_reschedules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  action_id uuid NOT NULL REFERENCES public.corrective_actions (id) ON DELETE CASCADE,
  previous_due_on date NOT NULL,
  new_due_on date NOT NULL,
  justification text NOT NULL,
  authorized_by uuid NOT NULL REFERENCES public.staff_members (user_id),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (new_due_on <> previous_due_on),
  CHECK (btrim(justification) <> '')
);

CREATE TABLE public.customer_complaints (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL REFERENCES public.companies (id),
  project_id uuid REFERENCES public.projects_backoffice (id),
  received_on date NOT NULL,
  description text NOT NULL,
  nonconformity_id uuid REFERENCES public.nonconformities (id)
);


CREATE INDEX nonconformities_origin_idx ON public.nonconformities (origin_code);
CREATE INDEX nonconformities_project_idx ON public.nonconformities (project_id);
CREATE INDEX nonconformities_company_idx ON public.nonconformities (company_id);
CREATE INDEX nonconformities_reported_by_idx ON public.nonconformities (reported_by);
CREATE INDEX nonconformities_verified_by_idx ON public.nonconformities (verified_by);
CREATE INDEX nonconformities_client_validated_by_idx ON public.nonconformities (client_validated_by);
CREATE INDEX nonconformities_kpi_idx ON public.nonconformities (kpi_code);
CREATE INDEX corrective_actions_nc_idx ON public.corrective_actions (nonconformity_id);
CREATE INDEX corrective_actions_responsible_idx ON public.corrective_actions (responsible_id);
CREATE INDEX corrective_action_reschedules_action_idx ON public.corrective_action_reschedules (action_id);
CREATE INDEX corrective_action_reschedules_authorized_by_idx ON public.corrective_action_reschedules (authorized_by);
CREATE INDEX customer_complaints_company_idx ON public.customer_complaints (company_id);
CREATE INDEX customer_complaints_project_idx ON public.customer_complaints (project_id);
CREATE INDEX customer_complaints_nc_idx ON public.customer_complaints (nonconformity_id);

-- 2) Orígenes de arranque (D1) ------------------------------------------------------------------------------------------
INSERT INTO public.nonconformity_origins (code, name, area) VALUES
  ('cliente', 'Cliente (queja o reclamo)', 'ambas'),
  ('interna', 'Detección interna', 'ambas'),
  ('auditoria', 'Auditoría', 'ambas'),
  ('inspeccion_hse', 'Inspección HSE', 'hse'),
  ('retrabajo', 'Retrabajo ordenado en campo', 'calidad');

-- 3) Funciones (D2, D3, D6). Las reglas por área son las de cal_02: calidad → quality, hse → hse. ----------------------------
-- Folio por área y año. DEFINER: cuenta todas las NC del área aunque quien registra no las vea.
CREATE FUNCTION private.next_nc_folio(p_area text) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_prefix text := 'NC-' || CASE p_area WHEN 'calidad' THEN 'CAL' ELSE 'HSE' END || '-' || to_char(current_date, 'YYYY') || '-';
  v_next integer;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('nc_folio:' || v_prefix));
  SELECT coalesce(max(substring(n.folio FROM length(v_prefix) + 1)::integer), 0) + 1 INTO v_next
    FROM public.nonconformities n
   WHERE n.area = p_area AND n.folio LIKE v_prefix || '%' AND substring(n.folio FROM length(v_prefix) + 1) ~ '^[0-9]+$';
  RETURN v_prefix || lpad(v_next::text, 3, '0');
END $$;

CREATE FUNCTION private.nc_area(p_nc uuid) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT n.area FROM public.nonconformities n WHERE n.id = p_nc;
$$;

CREATE FUNCTION private.action_nc(p_action uuid) RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT a.nonconformity_id FROM public.corrective_actions a WHERE a.id = p_action;
$$;

CREATE FUNCTION private.is_action_responsible(p_action uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.corrective_actions a JOIN public.collaborators c ON c.id = a.responsible_id
                  WHERE a.id = p_action AND c.user_id = (SELECT auth.uid()));
$$;

CREATE FUNCTION private.is_nc_responsible(p_nc uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.corrective_actions a JOIN public.collaborators c ON c.id = a.responsible_id
                  WHERE a.nonconformity_id = p_nc AND c.user_id = (SELECT auth.uid()));
$$;

-- Ve la NC: quien lee el área, quien la reportó y los responsables de sus acciones (D6)
CREATE FUNCTION private.can_read_nc(p_nc uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.nonconformities n
                  WHERE n.id = p_nc AND (private.can_read_documents(n.area) OR n.reported_by = (SELECT auth.uid())
                                         OR private.is_nc_responsible(n.id)));
$$;

CREATE FUNCTION private.can_register_rework() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.has_role('coord_palas') OR private.has_role('planner_palas');
$$;

-- Una queja se liga solo a una NC de origen cliente del mismo cliente (D7). DEFINER: Calidad no lee las NC de HSE.
CREATE FUNCTION private.nc_fits_complaint(p_nc uuid, p_company uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.nonconformities n WHERE n.id = p_nc AND n.origin_code = 'cliente' AND n.company_id = p_company);
$$;

REVOKE EXECUTE ON FUNCTION private.next_nc_folio(text), private.nc_area(uuid), private.action_nc(uuid),
  private.is_action_responsible(uuid), private.is_nc_responsible(uuid), private.can_read_nc(uuid), private.can_register_rework(),
  private.nc_fits_complaint(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.next_nc_folio(text), private.nc_area(uuid), private.action_nc(uuid),
  private.is_action_responsible(uuid), private.is_nc_responsible(uuid), private.can_read_nc(uuid), private.can_register_rework(),
  private.nc_fits_complaint(uuid, uuid) TO authenticated;

-- 4) Guardas. INVOKER a propósito: current_user es «authenticated» cuando llega por la API. -------------------------------
CREATE FUNCTION private.guard_nonconformity() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  v_origin_area text;
  v_client uuid;
  v_head boolean;
BEGIN
  IF TG_OP = 'INSERT' AND (current_user = 'authenticated' OR NEW.folio IS NULL) THEN
    NEW.folio := private.next_nc_folio(NEW.area);
  END IF;
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;

  IF TG_OP = 'UPDATE' THEN
    IF OLD.closed_at IS NOT NULL THEN
      RAISE EXCEPTION 'Una NC cerrada ya no cambia' USING ERRCODE = '42501';
    END IF;
    IF (NEW.area, NEW.folio, NEW.reported_by, NEW.detected_on) IS DISTINCT FROM (OLD.area, OLD.folio, OLD.reported_by, OLD.detected_on) THEN
      RAISE EXCEPTION 'El área, el folio, quién la reportó y la fecha de detección no cambian' USING ERRCODE = '42501';
    END IF;
  END IF;

  v_origin_area := (SELECT o.area FROM public.nonconformity_origins o WHERE o.code = NEW.origin_code);
  IF v_origin_area NOT IN (NEW.area, 'ambas') THEN
    RAISE EXCEPTION 'El origen % no corresponde al área %', NEW.origin_code, NEW.area USING ERRCODE = '23514';
  END IF;
  IF NEW.kpi_code IS NOT NULL AND (SELECT private.kpi_area(NEW.kpi_code)) IS DISTINCT FROM NEW.area THEN
    RAISE EXCEPTION 'El indicador % es de otra área (RN-KPI-07)', NEW.kpi_code USING ERRCODE = '23514';
  END IF;
  IF NEW.project_id IS NOT NULL THEN
    v_client := (SELECT p.client_id FROM public.projects_backoffice p WHERE p.id = NEW.project_id);
    NEW.company_id := coalesce(NEW.company_id, v_client);
    IF NEW.company_id IS DISTINCT FROM v_client THEN
      RAISE EXCEPTION 'La empresa no es el cliente del proyecto' USING ERRCODE = '23514';
    END IF;
  END IF;
  IF NEW.client_validated_by IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.company_contacts cc WHERE cc.id = NEW.client_validated_by AND cc.company_id = NEW.company_id) THEN
    RAISE EXCEPTION 'Quien valida no es contacto del cliente de la NC' USING ERRCODE = '23514';
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF NEW.detected_on > current_date THEN
      RAISE EXCEPTION 'La fecha de detección no puede ser futura' USING ERRCODE = '23514';
    END IF;
    IF num_nonnulls(NEW.evidence_sent_at, NEW.verified_by, NEW.verified_on, NEW.client_validated_by, NEW.client_validated_on,
                    NEW.closed_at) > 0 THEN
      RAISE EXCEPTION 'Una NC nace abierta: sin evidencias enviadas, verificación ni cierre' USING ERRCODE = '23514';
    END IF;
    NEW.reported_by := (SELECT auth.uid());
    RETURN NEW;
  END IF;

  v_head := (SELECT private.is_document_area_head(NEW.area));
  IF OLD.response_due_on IS NOT NULL AND NEW.response_due_on IS DISTINCT FROM OLD.response_due_on AND NOT v_head THEN
    RAISE EXCEPTION 'La fecha compromiso de la NC solo la mueve la cabeza del área (RN-KPI-10)' USING ERRCODE = '42501';
  END IF;
  IF NEW.root_cause_method IS DISTINCT FROM OLD.root_cause_method
     AND EXISTS (SELECT 1 FROM public.nonconformity_causes c WHERE c.nonconformity_id = NEW.id) THEN
    RAISE EXCEPTION 'Con causas capturadas el método de causa raíz ya no cambia' USING ERRCODE = '23514';
  END IF;
  IF (NEW.verified_on, NEW.verified_by) IS DISTINCT FROM (OLD.verified_on, OLD.verified_by) THEN
    IF NOT v_head OR OLD.verified_on IS NOT NULL THEN
      RAISE EXCEPTION 'La verificación la registra una sola vez la cabeza del área' USING ERRCODE = '42501';
    END IF;
    IF NEW.containment IS NULL
       OR NOT EXISTS (SELECT 1 FROM public.nonconformity_causes c WHERE c.nonconformity_id = NEW.id)
       OR NOT EXISTS (SELECT 1 FROM public.corrective_actions a WHERE a.nonconformity_id = NEW.id)
       OR EXISTS (SELECT 1 FROM public.corrective_actions a WHERE a.nonconformity_id = NEW.id AND a.completed_on IS NULL) THEN
      RAISE EXCEPTION 'Para verificar se necesitan contención, causa raíz y todas las acciones terminadas (RN-CAL-05)'
        USING ERRCODE = '23514';
    END IF;
    NEW.verified_by := (SELECT auth.uid());
  END IF;
  IF NEW.closed_at IS DISTINCT FROM OLD.closed_at THEN
    IF NOT v_head THEN
      RAISE EXCEPTION 'La NC la cierra la cabeza del área' USING ERRCODE = '42501';
    END IF;
    IF NEW.origin_code = 'cliente' AND NEW.client_validated_on IS NULL THEN
      RAISE EXCEPTION 'Una NC del cliente se cierra con su validación registrada' USING ERRCODE = '23514';
    END IF;
    NEW.closed_at := now();
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER nonconformities_guard BEFORE INSERT OR UPDATE ON public.nonconformities
  FOR EACH ROW EXECUTE FUNCTION private.guard_nonconformity();

-- Causa raíz guiada (D4)
CREATE FUNCTION private.guard_nonconformity_cause() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  n public.nonconformities%ROWTYPE;
BEGIN
  IF current_user <> 'authenticated' THEN
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
  END IF;
  IF TG_OP = 'DELETE' THEN
    SELECT * INTO n FROM public.nonconformities WHERE id = OLD.nonconformity_id;
  ELSE
    IF TG_OP = 'UPDATE' AND NEW.nonconformity_id <> OLD.nonconformity_id THEN
      RAISE EXCEPTION 'Una causa no se pasa a otra NC' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO n FROM public.nonconformities WHERE id = NEW.nonconformity_id;
  END IF;
  IF n.verified_on IS NOT NULL OR n.closed_at IS NOT NULL THEN
    RAISE EXCEPTION 'La NC ya se verificó: su causa raíz no cambia' USING ERRCODE = '42501';
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  IF n.root_cause_method IS NULL THEN
    RAISE EXCEPTION 'Primero se elige el método: 5 porqués o Ishikawa' USING ERRCODE = '23514';
  END IF;
  IF n.root_cause_method = 'ishikawa' AND NEW.category IS NULL THEN
    RAISE EXCEPTION 'En Ishikawa cada causa lleva su categoría (6M)' USING ERRCODE = '23514';
  END IF;
  IF n.root_cause_method = 'cinco_porques' AND (NEW.category IS NOT NULL OR NEW.seq > 5) THEN
    RAISE EXCEPTION 'En 5 porqués van hasta cinco causas en orden, sin categoría' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER nonconformity_causes_guard BEFORE INSERT OR UPDATE OR DELETE ON public.nonconformity_causes
  FOR EACH ROW EXECUTE FUNCTION private.guard_nonconformity_cause();

-- Acciones (D4, D5, D6)
CREATE FUNCTION private.guard_corrective_action() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  n public.nonconformities%ROWTYPE;
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  SELECT * INTO n FROM public.nonconformities WHERE id = NEW.nonconformity_id;
  IF n.verified_on IS NOT NULL OR n.closed_at IS NOT NULL THEN
    RAISE EXCEPTION 'La NC ya se verificó: sus acciones no cambian' USING ERRCODE = '42501';
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.completed_on IS NOT NULL THEN
      RAISE EXCEPTION 'Una acción nace abierta' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
  END IF;
  IF NEW.nonconformity_id <> OLD.nonconformity_id OR NEW.due_on IS DISTINCT FROM OLD.due_on THEN
    RAISE EXCEPTION 'La fecha compromiso se mueve con una reprogramación autorizada (RN-CAL-06)' USING ERRCODE = '42501';
  END IF;
  IF NOT (SELECT private.can_write_documents(n.area))
     AND (to_jsonb(NEW) - 'completed_on') IS DISTINCT FROM (to_jsonb(OLD) - 'completed_on') THEN
    RAISE EXCEPTION 'El responsable solo marca su acción como terminada' USING ERRCODE = '42501';
  END IF;
  IF NEW.completed_on > current_date THEN
    RAISE EXCEPTION 'Una acción no se termina en el futuro' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER corrective_actions_guard BEFORE INSERT OR UPDATE ON public.corrective_actions
  FOR EACH ROW EXECUTE FUNCTION private.guard_corrective_action();

CREATE FUNCTION private.guard_corrective_action_file() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user = 'authenticated' AND EXISTS (
       SELECT 1 FROM public.nonconformities n WHERE n.id = (SELECT private.action_nc(NEW.action_id))
          AND (n.verified_on IS NOT NULL OR n.closed_at IS NOT NULL)) THEN
    RAISE EXCEPTION 'La NC ya se verificó: no se agregan evidencias' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER corrective_action_files_guard BEFORE INSERT ON public.corrective_action_files
  FOR EACH ROW EXECUTE FUNCTION private.guard_corrective_action_file();

-- Reprogramación (D5): sella la fecha anterior y quién autoriza; luego el sistema mueve la fecha de la acción.
CREATE FUNCTION private.guard_action_reschedule() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  a public.corrective_actions%ROWTYPE;
  n public.nonconformities%ROWTYPE;
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  SELECT * INTO a FROM public.corrective_actions WHERE id = NEW.action_id;
  SELECT * INTO n FROM public.nonconformities WHERE id = a.nonconformity_id;
  IF a.completed_on IS NOT NULL OR n.verified_on IS NOT NULL OR n.closed_at IS NOT NULL THEN
    RAISE EXCEPTION 'Solo se reprograma una acción abierta' USING ERRCODE = '23514';
  END IF;
  NEW.previous_due_on := a.due_on;
  NEW.authorized_by := (SELECT auth.uid());
  NEW.created_at := now();
  RETURN NEW;
END $$;
CREATE TRIGGER corrective_action_reschedules_guard BEFORE INSERT ON public.corrective_action_reschedules
  FOR EACH ROW EXECUTE FUNCTION private.guard_action_reschedule();

CREATE FUNCTION private.apply_action_reschedule() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  UPDATE public.corrective_actions SET due_on = NEW.new_due_on WHERE id = NEW.action_id;
  RETURN NULL;
END $$;
CREATE TRIGGER corrective_action_reschedules_apply AFTER INSERT ON public.corrective_action_reschedules
  FOR EACH ROW EXECUTE FUNCTION private.apply_action_reschedule();

CREATE FUNCTION private.guard_customer_complaint() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  IF NEW.project_id IS NOT NULL
     AND (SELECT p.client_id FROM public.projects_backoffice p WHERE p.id = NEW.project_id) IS DISTINCT FROM NEW.company_id THEN
    RAISE EXCEPTION 'La empresa no es el cliente del proyecto' USING ERRCODE = '23514';
  END IF;
  IF NEW.nonconformity_id IS NOT NULL AND NOT (SELECT private.nc_fits_complaint(NEW.nonconformity_id, NEW.company_id)) THEN
    RAISE EXCEPTION 'La queja solo se liga a una NC de origen cliente del mismo cliente' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER customer_complaints_guard BEFORE INSERT OR UPDATE ON public.customer_complaints
  FOR EACH ROW EXECUTE FUNCTION private.guard_customer_complaint();

-- 5) Aviso el mismo día en la campana (D3, RN-CAL-06). DEFINER: es el sistema quien avisa. ----------------------------------
CREATE FUNCTION private.notify_nonconformity() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  PERFORM private.notify_user(ur.user_id, 'sistema', 'Nueva no conformidad ' || NEW.folio, left(NEW.description, 300), NULL)
     FROM public.user_roles ur
    WHERE ur.role_key = CASE NEW.area WHEN 'calidad' THEN 'quality' ELSE 'hse' END
      AND ur.user_id IS DISTINCT FROM NEW.reported_by;
  RETURN NULL;
END $$;
CREATE TRIGGER nonconformities_notify AFTER INSERT ON public.nonconformities
  FOR EACH ROW EXECUTE FUNCTION private.notify_nonconformity();

CREATE FUNCTION private.notify_corrective_action() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  PERFORM private.notify_user(c.user_id, 'sistema', 'Acción correctiva asignada (' || n.folio || ')',
                              left(NEW.description, 300) || ' · Fecha compromiso: ' || to_char(NEW.due_on, 'DD/MM/YYYY'), NULL)
     FROM public.collaborators c JOIN public.nonconformities n ON n.id = NEW.nonconformity_id
    WHERE c.id = NEW.responsible_id;
  RETURN NULL;
END $$;
CREATE TRIGGER corrective_actions_notify AFTER INSERT ON public.corrective_actions
  FOR EACH ROW EXECUTE FUNCTION private.notify_corrective_action();

REVOKE EXECUTE ON FUNCTION private.apply_action_reschedule(), private.notify_nonconformity(), private.notify_corrective_action()
  FROM PUBLIC, anon, authenticated;

-- 6) Etapa de la NC y estado de cada acción (D4, D5). security_invoker: cada quien ve lo que su RLS le deja. ----------------
CREATE VIEW public.corrective_action_status WITH (security_invoker = true) AS
SELECT a.id AS action_id, a.nonconformity_id, n.folio, n.area, a.description, a.responsible_id, a.due_on,
       coalesce(r.first_previous_due_on, a.due_on) AS original_due_on, r.reschedules, a.completed_on,
       CASE WHEN a.completed_on IS NULL AND a.due_on < current_date THEN 'VENCIDA'
            WHEN a.completed_on IS NULL THEN 'ABIERTA'
            WHEN a.completed_on <= a.due_on THEN 'CERRADA_EN_PLAZO'
            ELSE 'CERRADA_FUERA_DE_PLAZO' END AS action_state
  FROM public.corrective_actions a
  JOIN public.nonconformities n ON n.id = a.nonconformity_id
  CROSS JOIN LATERAL (SELECT (array_agg(x.previous_due_on ORDER BY x.created_at, x.id))[1] AS first_previous_due_on,
                             count(*) AS reschedules
                        FROM public.corrective_action_reschedules x WHERE x.action_id = a.id) r;

CREATE VIEW public.nonconformity_status WITH (security_invoker = true) AS
SELECT n.id AS nonconformity_id, n.area, n.folio, n.origin_code, n.project_id, n.company_id, n.detected_on, n.kpi_code,
       n.response_due_on, n.evidence_sent_at, n.client_validated_on, n.verified_on, n.closed_at,
       CASE WHEN n.closed_at IS NOT NULL THEN 'CERRADA'
            WHEN n.verified_on IS NOT NULL THEN 'VERIFICADA'
            WHEN n.containment IS NULL THEN 'CONTENCION'
            WHEN NOT EXISTS (SELECT 1 FROM public.nonconformity_causes c WHERE c.nonconformity_id = n.id) THEN 'CAUSA_RAIZ'
            WHEN NOT EXISTS (SELECT 1 FROM public.corrective_actions a WHERE a.nonconformity_id = n.id)
              OR EXISTS (SELECT 1 FROM public.corrective_actions a WHERE a.nonconformity_id = n.id AND a.completed_on IS NULL)
              THEN 'ACCIONES'
            ELSE 'VERIFICACION' END AS stage,
       (SELECT count(*) FROM public.corrective_actions a WHERE a.nonconformity_id = n.id AND a.completed_on IS NULL) AS open_actions,
       CASE WHEN n.response_due_on IS NOT NULL
            THEN n.evidence_sent_at IS NOT NULL
                 AND (n.evidence_sent_at AT TIME ZONE 'America/Mexico_City')::date <= n.response_due_on END AS responded_on_time,
       n.client_validated_on - (n.evidence_sent_at AT TIME ZONE 'America/Mexico_City')::date AS client_validation_days
  FROM public.nonconformities n;

-- 7) RLS, privilegios, archivos y auditoría (D3, D5, D6, D7) -------------------------------------------------------------
ALTER TABLE public.nonconformity_origins ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.nonconformities ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.nonconformity_causes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.corrective_actions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.corrective_action_files ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.corrective_action_reschedules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_complaints ENABLE ROW LEVEL SECURITY;

CREATE POLICY nonconformity_origins_select ON public.nonconformity_origins FOR SELECT TO authenticated
  USING ((SELECT private.is_staff()));
CREATE POLICY nonconformity_origins_write ON public.nonconformity_origins FOR ALL TO authenticated
  USING ((SELECT private.is_document_area_head('calidad')) OR (SELECT private.is_document_area_head('hse')) OR (SELECT private.is_dev()))
  WITH CHECK ((SELECT private.is_document_area_head('calidad')) OR (SELECT private.is_document_area_head('hse')) OR (SELECT private.is_dev()));

-- La política de lectura usa las columnas de la fila (no can_read_nc) para que el «insert … select» vea la fila nueva.
CREATE POLICY nonconformities_select ON public.nonconformities FOR SELECT TO authenticated
  USING (private.can_read_documents(area) OR reported_by = (SELECT auth.uid()) OR private.is_nc_responsible(id));
CREATE POLICY nonconformities_insert ON public.nonconformities FOR INSERT TO authenticated
  WITH CHECK (private.can_write_documents(area)
              OR (area = 'calidad' AND origin_code = 'retrabajo' AND (SELECT private.can_register_rework())));
CREATE POLICY nonconformities_update ON public.nonconformities FOR UPDATE TO authenticated
  USING (private.can_write_documents(area)) WITH CHECK (private.can_write_documents(area));

CREATE POLICY nonconformity_causes_select ON public.nonconformity_causes FOR SELECT TO authenticated
  USING (private.can_read_nc(nonconformity_id));
CREATE POLICY nonconformity_causes_write ON public.nonconformity_causes FOR ALL TO authenticated
  USING (private.can_write_documents(private.nc_area(nonconformity_id)))
  WITH CHECK (private.can_write_documents(private.nc_area(nonconformity_id)));

CREATE POLICY corrective_actions_select ON public.corrective_actions FOR SELECT TO authenticated
  USING (private.can_read_nc(nonconformity_id));
CREATE POLICY corrective_actions_insert ON public.corrective_actions FOR INSERT TO authenticated
  WITH CHECK (private.can_write_documents(private.nc_area(nonconformity_id)));
CREATE POLICY corrective_actions_update ON public.corrective_actions FOR UPDATE TO authenticated
  USING (private.can_write_documents(private.nc_area(nonconformity_id)) OR private.is_action_responsible(id))
  WITH CHECK (private.can_write_documents(private.nc_area(nonconformity_id)) OR private.is_action_responsible(id));

CREATE POLICY corrective_action_files_select ON public.corrective_action_files FOR SELECT TO authenticated
  USING (private.can_read_nc(private.action_nc(action_id)));
CREATE POLICY corrective_action_files_insert ON public.corrective_action_files FOR INSERT TO authenticated
  WITH CHECK (private.can_write_documents(private.nc_area(private.action_nc(action_id))) OR private.is_action_responsible(action_id));

CREATE POLICY corrective_action_reschedules_select ON public.corrective_action_reschedules FOR SELECT TO authenticated
  USING (private.can_read_nc(private.action_nc(action_id)));
CREATE POLICY corrective_action_reschedules_insert ON public.corrective_action_reschedules FOR INSERT TO authenticated
  WITH CHECK (private.is_document_area_head(private.nc_area(private.action_nc(action_id))));

CREATE POLICY customer_complaints_select ON public.customer_complaints FOR SELECT TO authenticated
  USING ((SELECT private.has_permission('quality', 'read')));
CREATE POLICY customer_complaints_insert ON public.customer_complaints FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.has_permission('quality', 'write')));
CREATE POLICY customer_complaints_update ON public.customer_complaints FOR UPDATE TO authenticated
  USING ((SELECT private.has_permission('quality', 'write'))) WITH CHECK ((SELECT private.has_permission('quality', 'write')));

REVOKE ALL ON public.nonconformity_origins, public.nonconformities, public.nonconformity_causes, public.corrective_actions,
  public.corrective_action_files, public.corrective_action_reschedules, public.customer_complaints,
  public.nonconformity_status, public.corrective_action_status FROM anon;
REVOKE DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.nonconformities, public.corrective_actions, public.corrective_action_files,
  public.customer_complaints FROM authenticated;
REVOKE UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.corrective_action_files, public.corrective_action_reschedules
  FROM authenticated;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.nonconformity_origins, public.nonconformity_causes FROM authenticated;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['nonconformity_origins', 'nonconformities', 'nonconformity_causes', 'corrective_actions',
                           'corrective_action_files', 'corrective_action_reschedules', 'customer_complaints'] LOOP
    EXECUTE format('CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.%I
                      FOR EACH ROW EXECUTE FUNCTION private.audit_row_change()', t);
  END LOOP;
END $$;

-- Evidencias: nc-evidence/{NC}/{acción}/archivo. Regla de lectura de stored_files que base_01 (D6) deja a cada módulo.
INSERT INTO storage.buckets (id, name, public) VALUES ('nc-evidence', 'nc-evidence', false) ON CONFLICT (id) DO NOTHING;
CREATE POLICY nc_evidence_files_select ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'nc-evidence' AND private.can_read_nc(private.try_uuid(split_part(name, '/', 1))));
CREATE POLICY nc_evidence_files_insert ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'nc-evidence'
              AND (private.can_write_documents(private.nc_area(private.try_uuid(split_part(name, '/', 1))))
                   OR (private.is_action_responsible(private.try_uuid(split_part(name, '/', 2)))
                       AND private.action_nc(private.try_uuid(split_part(name, '/', 2))) = private.try_uuid(split_part(name, '/', 1)))));
CREATE POLICY stored_files_select_nc_evidence ON public.stored_files FOR SELECT TO authenticated
  USING (bucket = 'nc-evidence' AND private.can_read_nc(private.try_uuid(split_part(path, '/', 1))));

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP POLICY stored_files_select_nc_evidence ON public.stored_files;
--   DROP POLICY nc_evidence_files_select ON storage.objects; DROP POLICY nc_evidence_files_insert ON storage.objects;
--   DROP VIEW public.nonconformity_status, public.corrective_action_status;
--   DROP TABLE public.customer_complaints, public.corrective_action_reschedules, public.corrective_action_files,
--     public.corrective_actions, public.nonconformity_causes, public.nonconformities, public.nonconformity_origins;
--   DELETE FROM public.stored_files WHERE bucket = 'nc-evidence'; DELETE FROM storage.buckets WHERE id = 'nc-evidence';
--   DELETE FROM public.notifications WHERE kind = 'sistema' AND (title LIKE 'Nueva no conformidad %' OR title LIKE 'Acción correctiva asignada %');
--   DROP FUNCTION private.notify_corrective_action(), private.notify_nonconformity(), private.guard_customer_complaint(),
--     private.apply_action_reschedule(), private.guard_action_reschedule(), private.guard_corrective_action_file(),
--     private.guard_corrective_action(), private.guard_nonconformity_cause(), private.guard_nonconformity(),
--     private.nc_fits_complaint(uuid, uuid), private.can_register_rework(), private.can_read_nc(uuid),
--     private.is_nc_responsible(uuid), private.is_action_responsible(uuid), private.action_nc(uuid), private.nc_area(uuid),
--     private.next_nc_folio(text);
-- COMMIT;
