-- cal_02_sgi.sql  (APLICADO en avances-norm-db el 2026-12-16; pruebas 18 a 30 en verde)
-- Bloque 4 (Calidad), parte 2: control documental del SGI y documentos HSE. docs/MODELO_DATOS_PORTAL.md §6.3;
-- docs/REGLAS_DE_NEGOCIO.md RN-CAL-04, RN-CAL-08 y RN-HSE-09.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • 3 tablas: sgi_processes, controlled_documents y controlled_document_versions. DDL generado del spec del diagrama V6
--     (spec2sql.mjs cal02).
--   • Revisiones con quién las aprueba; vigente y obsoleta se calculan (nunca hay dos vigentes; nada se borra).
--   • Vista controlled_document_revisions: cada revisión con su estado; el listado maestro = las vigentes (RN-CAL-04).
--   • Bucket privado sgi-documents ({documento}/{revisión}/…).
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Dos áreas con el mismo modelo y permisos separados (HSE P9): «calidad» (SGI) con quality:read/write y «hse» con
--      hse:read/write. El área del documento es la de su proceso (FK compuesta): no se puede contradecir.
--   D2 Procesos y codificación: los configura la cabeza del área (rol quality en Calidad, rol hse en HSE) o TI. Cada
--      proceso lleva su prefijo y, si se quiere, su puesto aprobador. El código del documento se captura, no se repite y ya
--      no cambia, igual que su área (RN-CAL-04). El portal solo sugiere el código con el prefijo.
--   D3 Revisiones: borrador → en revisión → aprobada o rechazada. Las crean y envían quienes escriben en el área (en HSE,
--      también hse_aux). Una sola revisión abierta a la vez; la primera puede llevar cualquier número (para cargar los
--      documentos existentes en su revisión actual) y las siguientes, uno mayor que la última. Aprobada o rechazada ya no
--      cambia; rechazar exige comentario.
--   D4 Aprueba quien ocupa el puesto aprobador del proceso (colaborador ligado a su cuenta). Si el proceso no tiene puesto:
--      en Calidad, el rol quality; en HSE, el rol hse (jefa de QHSE). hse_aux captura pero no aprueba (RN-HSE-09). Se sella
--      quién y cuándo.
--   D5 Vigente = la última revisión aprobada; las aprobadas anteriores son obsoletas y se conservan (RN-CAL-04).
--   D6 Todo el personal ve el listado maestro y el archivo de la revisión vigente (los procedimientos son para todos).
--      Borradores, revisiones en curso, rechazadas y obsoletas: solo quien lee el área (Calidad, HSE, Dirección, TI) y el
--      aprobador del proceso. El cliente no ve nada. Solo Calidad modifica lo de Calidad (RN-CAL-08).
--   D7 Tipos de documento: manual, política, procedimiento, instructivo, formato, plan, programa, registro u otro
--      (a confirmar con Calidad).
--
-- Pruebas: docker/local-db/tests/30_cal_02_sgi.sql

BEGIN;

-- 1) Tablas (generadas de final_spec.mjs con spec2sql.mjs cal02) ---------------------------------------------------------

CREATE TABLE public.sgi_processes (
  code text PRIMARY KEY CHECK (code ~ '^\S+$'),
  name text NOT NULL,
  area text NOT NULL CHECK (area IN ('calidad', 'hse')),
  code_prefix text NOT NULL UNIQUE CHECK (code_prefix ~ '^\S+$'),
  approver_job_position_id uuid REFERENCES public.job_positions (id) ON DELETE SET NULL,
  UNIQUE (code, area)
);

CREATE TABLE public.controlled_documents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  area text NOT NULL CHECK (area IN ('calidad', 'hse')),
  process_code text NOT NULL,
  code text NOT NULL UNIQUE CHECK (code ~ '^\S+$'),
  title text NOT NULL,
  kind text NOT NULL CHECK (kind IN ('manual', 'politica', 'procedimiento', 'instructivo', 'formato', 'plan', 'programa', 'registro', 'otro')),
  FOREIGN KEY (process_code, area) REFERENCES public.sgi_processes (code, area) ON UPDATE CASCADE
);

CREATE TABLE public.controlled_document_versions (
  document_id uuid NOT NULL REFERENCES public.controlled_documents (id),
  revision_no smallint NOT NULL CHECK (revision_no >= 0),
  file_id uuid NOT NULL UNIQUE REFERENCES public.stored_files (id),
  status text NOT NULL DEFAULT 'BORRADOR' CHECK (status IN ('BORRADOR', 'EN_REVISION', 'APROBADO', 'RECHAZADO')),
  submitted_at timestamptz,
  approved_by uuid REFERENCES public.staff_members (user_id) ON DELETE SET NULL,
  approved_at timestamptz,
  rejection_comment text,
  PRIMARY KEY (document_id, revision_no),
  CHECK ((status = 'BORRADOR') = (submitted_at IS NULL)),
  CHECK ((status = 'APROBADO') = (approved_at IS NOT NULL)),
  CHECK ((status = 'RECHAZADO') = (nullif(btrim(rejection_comment), '') IS NOT NULL))
);


CREATE INDEX sgi_processes_approver_idx ON public.sgi_processes (approver_job_position_id);
CREATE INDEX controlled_documents_process_idx ON public.controlled_documents (process_code, area);
CREATE INDEX controlled_document_versions_approved_by_idx ON public.controlled_document_versions (approved_by);

-- 2) Funciones de acceso (D1, D2, D4, D6) --------------------------------------------------------------------------------
CREATE FUNCTION private.document_area(p_document uuid) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT d.area FROM public.controlled_documents d WHERE d.id = p_document;
$$;

CREATE FUNCTION private.can_read_documents(p_area text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT CASE p_area WHEN 'calidad' THEN private.has_permission('quality', 'read')
                     WHEN 'hse' THEN private.has_permission('hse', 'read') ELSE false END;
$$;

CREATE FUNCTION private.can_write_documents(p_area text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT CASE p_area WHEN 'calidad' THEN private.has_permission('quality', 'write')
                     WHEN 'hse' THEN private.has_permission('hse', 'write') ELSE false END;
$$;

-- Cabeza del área: configura procesos y codificación (D2) y aprueba cuando el proceso no tiene puesto (D4)
CREATE FUNCTION private.is_document_area_head(p_area text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT CASE p_area WHEN 'calidad' THEN private.has_role('quality') WHEN 'hse' THEN private.has_role('hse') ELSE false END;
$$;

CREATE FUNCTION private.can_approve_document(p_document uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce((
    SELECT CASE WHEN p.approver_job_position_id IS NOT NULL THEN EXISTS (
                  SELECT 1 FROM public.collaborators c
                   WHERE c.user_id = (SELECT auth.uid()) AND c.is_active AND c.job_position_id = p.approver_job_position_id)
                ELSE private.is_document_area_head(p.area) END
      FROM public.controlled_documents d JOIN public.sgi_processes p ON p.code = d.process_code
     WHERE d.id = p_document), false);
$$;

CREATE FUNCTION private.current_document_revision(p_document uuid) RETURNS smallint
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT max(v.revision_no) FROM public.controlled_document_versions v WHERE v.document_id = p_document AND v.status = 'APROBADO';
$$;

-- Lee una revisión: quien lee el área, el aprobador del proceso, o todo el personal si es la vigente (D6)
CREATE FUNCTION private.can_read_document_revision(p_document uuid, p_revision smallint) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.can_read_documents(private.document_area(p_document)) OR private.can_approve_document(p_document)
      OR (private.is_staff() AND p_revision = private.current_document_revision(p_document));
$$;

-- Archivos: {documento}/{revisión}/archivo
CREATE FUNCTION private.can_read_document_file(p_path text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT CASE WHEN split_part(p_path, '/', 2) ~ '^[0-9]{1,4}$'
              THEN private.can_read_document_revision(private.try_uuid(split_part(p_path, '/', 1)), split_part(p_path, '/', 2)::smallint)
              ELSE false END;
$$;

REVOKE EXECUTE ON FUNCTION private.document_area(uuid), private.can_read_documents(text), private.can_write_documents(text),
  private.is_document_area_head(text), private.can_approve_document(uuid), private.current_document_revision(uuid),
  private.can_read_document_revision(uuid, smallint), private.can_read_document_file(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.document_area(uuid), private.can_read_documents(text), private.can_write_documents(text),
  private.is_document_area_head(text), private.can_approve_document(uuid), private.current_document_revision(uuid),
  private.can_read_document_revision(uuid, smallint), private.can_read_document_file(text) TO authenticated;

-- 3) Guardas. INVOKER a propósito: current_user es «authenticated» cuando llega por la API. -------------------------------
-- Procesos: el área no cambia (movería documentos de módulo).
CREATE FUNCTION private.guard_sgi_process() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user = 'authenticated' AND NEW.area IS DISTINCT FROM OLD.area THEN
    RAISE EXCEPTION 'El área de un proceso no cambia' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER sgi_processes_guard BEFORE UPDATE ON public.sgi_processes
  FOR EACH ROW EXECUTE FUNCTION private.guard_sgi_process();

-- Documentos: el código y el área no cambian (RN-CAL-04).
CREATE FUNCTION private.guard_controlled_document() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user = 'authenticated' AND (NEW.code IS DISTINCT FROM OLD.code OR NEW.area IS DISTINCT FROM OLD.area) THEN
    RAISE EXCEPTION 'El código y el área de un documento no cambian (RN-CAL-04)' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER controlled_documents_guard BEFORE UPDATE ON public.controlled_documents
  FOR EACH ROW EXECUTE FUNCTION private.guard_controlled_document();

-- Revisiones (D3, D4)
CREATE FUNCTION private.guard_document_version() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  v_last smallint;
  v_area text;
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  v_area := (SELECT private.document_area(NEW.document_id));

  IF TG_OP = 'INSERT' THEN
    IF EXISTS (SELECT 1 FROM public.controlled_document_versions v
                WHERE v.document_id = NEW.document_id AND v.status IN ('BORRADOR', 'EN_REVISION')) THEN
      RAISE EXCEPTION 'El documento ya tiene una revisión abierta' USING ERRCODE = '23514';
    END IF;
    v_last := (SELECT max(v.revision_no) FROM public.controlled_document_versions v WHERE v.document_id = NEW.document_id);
    IF v_last IS NOT NULL AND NEW.revision_no <> v_last + 1 THEN
      RAISE EXCEPTION 'La revisión nueva es la %', v_last + 1 USING ERRCODE = '23514';
    END IF;
    IF NEW.status <> 'BORRADOR' OR num_nonnulls(NEW.submitted_at, NEW.approved_by, NEW.approved_at, NEW.rejection_comment) > 0 THEN
      RAISE EXCEPTION 'Una revisión nace como borrador' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
  END IF;

  IF OLD.status IN ('APROBADO', 'RECHAZADO') THEN
    RAISE EXCEPTION 'Una revisión aprobada o rechazada ya no cambia' USING ERRCODE = '42501';
  END IF;

  IF OLD.status = 'BORRADOR' THEN
    IF NOT (SELECT private.can_write_documents(v_area)) THEN
      RAISE EXCEPTION 'Solo quien escribe en el área cambia o envía el borrador' USING ERRCODE = '42501';
    END IF;
    IF NEW.status = 'BORRADOR' THEN
      IF (to_jsonb(NEW) - 'file_id') IS DISTINCT FROM (to_jsonb(OLD) - 'file_id') THEN
        RAISE EXCEPTION 'Del borrador solo se cambia el archivo' USING ERRCODE = '42501';
      END IF;
    ELSIF NEW.status = 'EN_REVISION' AND (to_jsonb(NEW) - ARRAY['status', 'submitted_at']) = (to_jsonb(OLD) - ARRAY['status', 'submitted_at']) THEN
      NEW.submitted_at := now();
    ELSE
      RAISE EXCEPTION 'El borrador solo se envía a revisión' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;

  -- En revisión: solo el aprobador decide
  IF NOT (SELECT private.can_approve_document(NEW.document_id)) THEN
    RAISE EXCEPTION 'Solo el aprobador del proceso aprueba o rechaza' USING ERRCODE = '42501';
  END IF;
  IF NEW.status = 'APROBADO'
     AND (to_jsonb(NEW) - ARRAY['status', 'approved_by', 'approved_at']) = (to_jsonb(OLD) - ARRAY['status', 'approved_by', 'approved_at']) THEN
    NEW.approved_by := (SELECT auth.uid());
    NEW.approved_at := now();
  ELSIF NEW.status = 'RECHAZADO'
     AND (to_jsonb(NEW) - ARRAY['status', 'rejection_comment']) = (to_jsonb(OLD) - ARRAY['status', 'rejection_comment']) THEN
    NULL;  -- el comentario lo exige el CHECK; quién y cuándo quedan en la auditoría
  ELSE
    RAISE EXCEPTION 'Una revisión en curso solo se aprueba o se rechaza' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER controlled_document_versions_guard BEFORE INSERT OR UPDATE ON public.controlled_document_versions
  FOR EACH ROW EXECUTE FUNCTION private.guard_document_version();

-- 4) Estado de cada revisión y listado maestro (D5). security_invoker: cada quien ve lo que su RLS le deja. ----------------
CREATE VIEW public.controlled_document_revisions WITH (security_invoker = true) AS
SELECT d.id AS document_id, d.area, d.process_code, p.name AS process_name, d.code, d.title, d.kind,
       v.revision_no, v.status, v.file_id, v.submitted_at, v.approved_by, v.approved_at, v.rejection_comment,
       CASE WHEN v.status <> 'APROBADO' THEN v.status
            WHEN v.revision_no = max(v.revision_no) FILTER (WHERE v.status = 'APROBADO') OVER (PARTITION BY v.document_id)
            THEN 'VIGENTE' ELSE 'OBSOLETA' END AS revision_state
  FROM public.controlled_document_versions v
  JOIN public.controlled_documents d ON d.id = v.document_id
  JOIN public.sgi_processes p ON p.code = d.process_code;

-- 5) RLS, privilegios, archivos y auditoría (D1, D2, D6) -----------------------------------------------------------------
ALTER TABLE public.sgi_processes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.controlled_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.controlled_document_versions ENABLE ROW LEVEL SECURITY;

CREATE POLICY sgi_processes_select ON public.sgi_processes FOR SELECT TO authenticated USING ((SELECT private.is_staff()));
CREATE POLICY sgi_processes_write ON public.sgi_processes FOR ALL TO authenticated
  USING (private.is_document_area_head(area) OR (SELECT private.is_dev()))
  WITH CHECK (private.is_document_area_head(area) OR (SELECT private.is_dev()));

CREATE POLICY controlled_documents_select ON public.controlled_documents FOR SELECT TO authenticated USING ((SELECT private.is_staff()));
CREATE POLICY controlled_documents_insert ON public.controlled_documents FOR INSERT TO authenticated
  WITH CHECK (private.can_write_documents(area));
CREATE POLICY controlled_documents_update ON public.controlled_documents FOR UPDATE TO authenticated
  USING (private.can_write_documents(area)) WITH CHECK (private.can_write_documents(area));

CREATE POLICY controlled_document_versions_select ON public.controlled_document_versions FOR SELECT TO authenticated
  USING (private.can_read_document_revision(document_id, revision_no));
CREATE POLICY controlled_document_versions_insert ON public.controlled_document_versions FOR INSERT TO authenticated
  WITH CHECK (private.can_write_documents(private.document_area(document_id)));
CREATE POLICY controlled_document_versions_update ON public.controlled_document_versions FOR UPDATE TO authenticated
  USING (private.can_write_documents(private.document_area(document_id)) OR private.can_approve_document(document_id))
  WITH CHECK (private.can_write_documents(private.document_area(document_id)) OR private.can_approve_document(document_id));

REVOKE ALL ON public.sgi_processes, public.controlled_documents, public.controlled_document_versions,
  public.controlled_document_revisions FROM anon;
REVOKE DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.controlled_documents, public.controlled_document_versions FROM authenticated;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.sgi_processes FROM authenticated;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['sgi_processes', 'controlled_documents', 'controlled_document_versions'] LOOP
    EXECUTE format('CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.%I
                      FOR EACH ROW EXECUTE FUNCTION private.audit_row_change()', t);
  END LOOP;
END $$;

-- Archivos de las revisiones. Regla de lectura de stored_files que base_01 (D6) deja a cada módulo.
INSERT INTO storage.buckets (id, name, public) VALUES ('sgi-documents', 'sgi-documents', false) ON CONFLICT (id) DO NOTHING;
CREATE POLICY sgi_documents_files_select ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'sgi-documents' AND private.can_read_document_file(name));
CREATE POLICY sgi_documents_files_insert ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'sgi-documents'
              AND private.can_write_documents(private.document_area(private.try_uuid(split_part(name, '/', 1)))));
CREATE POLICY stored_files_select_sgi_documents ON public.stored_files FOR SELECT TO authenticated
  USING (bucket = 'sgi-documents' AND private.can_read_document_file(path));

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP POLICY stored_files_select_sgi_documents ON public.stored_files;
--   DROP POLICY sgi_documents_files_select ON storage.objects; DROP POLICY sgi_documents_files_insert ON storage.objects;
--   DROP VIEW public.controlled_document_revisions;
--   DROP TABLE public.controlled_document_versions, public.controlled_documents, public.sgi_processes;
--   DELETE FROM public.stored_files WHERE bucket = 'sgi-documents'; DELETE FROM storage.buckets WHERE id = 'sgi-documents';
--   DROP FUNCTION private.guard_document_version(), private.guard_controlled_document(), private.guard_sgi_process(),
--     private.can_read_document_file(text), private.can_read_document_revision(uuid, smallint),
--     private.current_document_revision(uuid), private.can_approve_document(uuid), private.is_document_area_head(text),
--     private.can_write_documents(text), private.can_read_documents(text), private.document_area(uuid);
-- COMMIT;
