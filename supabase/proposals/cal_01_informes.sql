-- cal_01_informes.sql  (APLICADO en avances-norm-db el 2026-12-16; pruebas 18 a 29 en verde)
-- Bloque 4 (Calidad), parte 1: informes. docs/MODELO_DATOS_PORTAL.md §6.3; docs/REGLAS_DE_NEGOCIO.md RN-CAL-01, 02, 03, 07,
-- 09, RN-SRV-08 y RN-KPI-13.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • 4 tablas: service_reports, service_report_versions, service_report_observations y service_ratings. DDL generado del
--     spec del diagrama V5 (spec2sql.mjs cal01).
--   • Estados de cada versión con quién mueve cada paso; Calidad libera; el cliente firma lo liberado (RN-CAL-01, RN-SRV-08).
--   • service_report_index(): informes por cliente, año y mes de la fecha del servicio, parque y servicio (RN-CAL-03).
--   • Columna nueva company_contacts.user_id: la cuenta del cliente se liga a su contacto (y por él, a su empresa).
--   • Bucket privado service-reports ({informe}/{versión}/…) para los PDF y la firma del cliente.
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Tipos de informe: reparación (uno por daño en palas, RN-CAL-09), inspección y mantenimiento (uno por proyecto).
--   D2 Pasos: enviado a revisión → revisión del coordinador → enviado a Calidad (o rechazado por el coordinador) → revisión
--      de Calidad → aceptado o rechazado. Coordinador = quien tiene repair_reviews:approve (coordinador y planner de palas,
--      Calidad y TI, como en catalog.js); Calidad = quality:write. Aceptar = liberar: se sella quién y cuándo.
--   D3 Con observaciones abiertas no se acepta. Una versión aceptada o rechazada ya no cambia; corregir = versión nueva, y
--      solo se abre si la última fue rechazada (RN-CAL-02).
--   D4 Lo escriben el equipo del proyecto (técnicos), el portal con el registro «proyectos» y Calidad. Lo leen ellos,
--      gerencia, dev, el coordinador que revisa y Calidad (Dirección también: tiene quality:read). El cliente ve solo las
--      versiones aceptadas de los proyectos de su empresa, sin las observaciones internas (RN-SRV-08).
--   D5 Calificación del servicio (encuesta 1 a 5, RN-KPI-13): la da el cliente con su cuenta, a nombre de su contacto, o
--      Calidad la registra a nombre del contacto. El cliente ve solo las suyas.
--   D6 La fecha del servicio para organizar los informes es la de inicio real del proyecto (o la planeada si aún no hay).
--   D7 El cliente firma una vez cada versión aceptada con sign_service_report: sube su firma a
--      service-reports/{informe}/{versión}/… y la función registra el archivo y sella quién y cuándo (stored_files solo
--      acepta archivos del personal). Los archivos del informe los ve quien ve el informe; el cliente, solo los aceptados.
--   D8 Liga cuenta del cliente ↔ contacto (elegida por el usuario): company_contacts.user_id, como collaborators.user_id.
--      Se ligan solas las cuentas de cliente cuyo correo coincide con un solo contacto (4 de 9 en Docker); las demás las
--      liga TI. Desde el portal solo TI cambia la liga, y solo hacia cuentas con rol cliente. project_access sigue siendo
--      el acceso a los proyectos de inspección con drones (tabla projects), que no cambia.
--
-- Pruebas: docker/local-db/tests/29_cal_01_informes.sql

BEGIN;

-- 1) Tablas (generadas de final_spec.mjs con spec2sql.mjs cal01) ---------------------------------------------------------

CREATE TABLE public.service_reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid REFERENCES public.projects_backoffice (id),
  repair_damage_id uuid UNIQUE REFERENCES public.repair_damages (id),
  report_type text NOT NULL CHECK (report_type IN ('reparacion', 'inspeccion', 'mantenimiento')),
  folio text NOT NULL UNIQUE,
  due_on date,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK ((project_id IS NULL) <> (repair_damage_id IS NULL)),
  CHECK ((report_type = 'reparacion') = (repair_damage_id IS NOT NULL))
);

CREATE TABLE public.service_report_versions (
  report_id uuid NOT NULL REFERENCES public.service_reports (id) ON DELETE CASCADE,
  version_no smallint NOT NULL CHECK (version_no >= 1),
  status text NOT NULL DEFAULT 'ENVIADO_A_REVISION' CHECK (status IN ('ENVIADO_A_REVISION', 'REVISION_COORDINADOR', 'ENVIADO_A_CALIDAD', 'REVISION_CALIDAD', 'ACEPTADO', 'RECHAZADO')),
  file_id uuid REFERENCES public.stored_files (id),
  created_by uuid NOT NULL REFERENCES public.staff_members (user_id),
  created_at timestamptz NOT NULL DEFAULT now(),
  released_by uuid REFERENCES public.staff_members (user_id) ON DELETE SET NULL,
  released_at timestamptz,
  client_signed_by uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  client_signed_at timestamptz,
  client_signature_file_id uuid REFERENCES public.stored_files (id),
  PRIMARY KEY (report_id, version_no),
  CHECK ((status = 'ACEPTADO') = (released_at IS NOT NULL)),
  CHECK (client_signed_at IS NULL OR released_at IS NOT NULL),
  CHECK ((client_signed_at IS NULL) = (client_signature_file_id IS NULL))
);

CREATE TABLE public.service_report_observations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  report_id uuid NOT NULL,
  version_no smallint NOT NULL,
  comment text NOT NULL,
  raised_by uuid NOT NULL REFERENCES public.staff_members (user_id),
  raised_at timestamptz NOT NULL DEFAULT now(),
  resolved_at timestamptz,
  FOREIGN KEY (report_id, version_no) REFERENCES public.service_report_versions (report_id, version_no) ON DELETE CASCADE
);

CREATE TABLE public.service_ratings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid NOT NULL REFERENCES public.projects_backoffice (id),
  rated_by uuid REFERENCES public.company_contacts (id) ON DELETE SET NULL,
  score smallint NOT NULL CHECK (score BETWEEN 1 AND 5),
  rated_on date NOT NULL DEFAULT current_date,
  comment text
);


CREATE INDEX service_reports_project_idx ON public.service_reports (project_id);
CREATE INDEX service_report_observations_version_idx ON public.service_report_observations (report_id, version_no);
CREATE INDEX service_ratings_project_idx ON public.service_ratings (project_id);

-- 1b) Cuenta del cliente ↔ su contacto (D8; spec: company_contacts.user_id uuid UQ FK auth.users) ----------------------
ALTER TABLE public.company_contacts ADD COLUMN user_id uuid UNIQUE REFERENCES auth.users (id) ON DELETE SET NULL;

-- Se ligan las cuentas de cliente cuyo correo coincide con exactamente un contacto; las demás las liga TI.
UPDATE public.company_contacts cc SET user_id = u.id
  FROM auth.users u JOIN public.user_roles ur ON ur.user_id = u.id AND ur.role_key = 'client'
 WHERE lower(cc.email) = lower(u.email)
   AND (SELECT count(*) FROM public.company_contacts x WHERE lower(x.email) = lower(u.email)) = 1;

-- Solo TI liga una cuenta con un contacto desde el portal, y solo cuentas con rol cliente. INVOKER a propósito (ver base_02).
CREATE FUNCTION private.guard_contact_user_id() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF NEW.user_id IS DISTINCT FROM (CASE WHEN TG_OP = 'UPDATE' THEN OLD.user_id END) THEN
    IF current_user = 'authenticated' AND NOT (SELECT private.is_dev()) THEN
      RAISE EXCEPTION 'Solo TI liga una cuenta con un contacto del cliente' USING ERRCODE = '42501';
    END IF;
    IF NEW.user_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = NEW.user_id AND ur.role_key = 'client') THEN
      RAISE EXCEPTION 'Al contacto solo se liga una cuenta con rol cliente' USING ERRCODE = '23514';
    END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER company_contacts_guard_user_id BEFORE INSERT OR UPDATE OF user_id ON public.company_contacts
  FOR EACH ROW EXECUTE FUNCTION private.guard_contact_user_id();

-- 2) Funciones de acceso (D4) -------------------------------------------------------------------------------------------
CREATE FUNCTION private.damage_project_id(p_damage uuid) RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT d.project_id FROM public.repair_damages d WHERE d.id = p_damage;
$$;

CREATE FUNCTION private.report_project_id(p_report uuid) RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce(r.project_id, private.damage_project_id(r.repair_damage_id)) FROM public.service_reports r WHERE r.id = p_report;
$$;

-- El contacto de la cuenta del cliente y si el proyecto es de su empresa
CREATE FUNCTION private.client_contact_id() RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT cc.id FROM public.company_contacts cc
   WHERE cc.user_id = (SELECT auth.uid()) AND cc.is_active AND private.has_role('client');
$$;

CREATE FUNCTION private.is_project_client(p_project uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.company_contacts cc JOIN public.projects_backoffice p ON p.client_id = cc.company_id
                  WHERE cc.id = private.client_contact_id() AND p.id = p_project);
$$;

-- Escribe un informe del proyecto: su equipo, el portal (registro «proyectos») o Calidad
CREATE FUNCTION private.can_author_report(p_project uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.is_project_team_member(p_project) OR private.can_access_registry('proyectos')
      OR private.has_permission('quality', 'write');
$$;

-- Ve el informe: gerencia y dev, el equipo del proyecto, el portal, el coordinador que revisa y Calidad; el cliente con acceso
-- de la empresa del proyecto, solo si ya hay una versión aceptada. Recibe el proyecto para no releer la fila que se está insertando.
CREATE FUNCTION private.can_read_report_of(p_project uuid, p_report uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.is_admin() OR private.is_project_team_member(p_project)
      OR private.can_access_registry('proyectos') OR private.has_permission('quality', 'read')
      OR private.has_permission('repair_reviews', 'approve')
      OR (private.is_project_client(p_project)
          AND EXISTS (SELECT 1 FROM public.service_report_versions v WHERE v.report_id = p_report AND v.status = 'ACEPTADO'));
$$;

CREATE FUNCTION private.can_read_report(p_report uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.can_read_report_of(private.report_project_id(p_report), p_report);
$$;

-- Archivos del informe: {informe}/{versión}/archivo. El cliente solo abre los de versiones aceptadas.
CREATE FUNCTION private.can_read_report_file(p_path text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.can_read_report(private.try_uuid(split_part(p_path, '/', 1)))
     AND (NOT private.has_role('client') OR EXISTS (
           SELECT 1 FROM public.service_report_versions v
            WHERE v.report_id = private.try_uuid(split_part(p_path, '/', 1))
              AND v.version_no::text = split_part(p_path, '/', 2) AND v.status = 'ACEPTADO'));
$$;

REVOKE EXECUTE ON FUNCTION private.client_contact_id(), private.is_project_client(uuid), private.damage_project_id(uuid), private.report_project_id(uuid), private.can_author_report(uuid),
  private.can_read_report_of(uuid, uuid), private.can_read_report(uuid), private.can_read_report_file(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.client_contact_id(), private.is_project_client(uuid), private.damage_project_id(uuid), private.report_project_id(uuid), private.can_author_report(uuid),
  private.can_read_report_of(uuid, uuid), private.can_read_report(uuid), private.can_read_report_file(text) TO authenticated;

-- 3) Estados de la versión (D2, D3). INVOKER a propósito: current_user es «authenticated» cuando llega por la API. -------
CREATE FUNCTION private.guard_report_version() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  v_reviewer boolean := (SELECT private.has_permission('repair_reviews', 'approve'));
  v_quality boolean := (SELECT private.has_permission('quality', 'write'));
  v_last public.service_report_versions%ROWTYPE;
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;

  IF TG_OP = 'INSERT' THEN
    SELECT * INTO v_last FROM public.service_report_versions WHERE report_id = NEW.report_id ORDER BY version_no DESC LIMIT 1;
    IF v_last.report_id IS NOT NULL AND v_last.status <> 'RECHAZADO' THEN
      RAISE EXCEPTION 'Solo se abre una versión nueva si la última fue rechazada' USING ERRCODE = '23514';
    END IF;
    IF NEW.version_no <> coalesce(v_last.version_no, 0) + 1 THEN
      RAISE EXCEPTION 'La versión nueva es la %', coalesce(v_last.version_no, 0) + 1 USING ERRCODE = '23514';
    END IF;
    IF NEW.status <> 'ENVIADO_A_REVISION'
       OR num_nonnulls(NEW.released_by, NEW.released_at, NEW.client_signed_by, NEW.client_signed_at, NEW.client_signature_file_id) > 0 THEN
      RAISE EXCEPTION 'Una versión nace enviada a revisión, sin liberar ni firmar' USING ERRCODE = '23514';
    END IF;
    NEW.created_by := (SELECT auth.uid());
    NEW.created_at := now();
    RETURN NEW;
  END IF;

  IF OLD.status = 'ACEPTADO' THEN
    RAISE EXCEPTION 'Una versión liberada no se edita; el cliente la firma con sign_service_report' USING ERRCODE = '42501';
  END IF;
  IF OLD.status = 'RECHAZADO' THEN
    RAISE EXCEPTION 'Una versión rechazada no se edita: se corrige en una versión nueva' USING ERRCODE = '42501';
  END IF;

  IF NEW.status IS DISTINCT FROM OLD.status THEN
    IF (to_jsonb(NEW) - 'status') IS DISTINCT FROM (to_jsonb(OLD) - 'status') THEN
      RAISE EXCEPTION 'Al cambiar de paso solo cambia el estado' USING ERRCODE = '42501';
    END IF;
    IF NOT (CASE
         WHEN OLD.status = 'ENVIADO_A_REVISION' AND NEW.status = 'REVISION_COORDINADOR' THEN v_reviewer
         WHEN OLD.status = 'REVISION_COORDINADOR' AND NEW.status IN ('ENVIADO_A_CALIDAD', 'RECHAZADO') THEN v_reviewer
         WHEN OLD.status = 'ENVIADO_A_CALIDAD' AND NEW.status = 'REVISION_CALIDAD' THEN v_quality
         WHEN OLD.status = 'REVISION_CALIDAD' AND NEW.status IN ('ACEPTADO', 'RECHAZADO') THEN v_quality
         ELSE false END) THEN
      RAISE EXCEPTION 'No puede pasar el informe de % a %', OLD.status, NEW.status USING ERRCODE = '42501';
    END IF;
    IF NEW.status = 'ACEPTADO' THEN
      IF EXISTS (SELECT 1 FROM public.service_report_observations o
                  WHERE o.report_id = NEW.report_id AND o.version_no = NEW.version_no AND o.resolved_at IS NULL) THEN
        RAISE EXCEPTION 'Hay observaciones abiertas: no se acepta (RN-CAL-02)' USING ERRCODE = '23514';
      END IF;
      NEW.released_by := (SELECT auth.uid());
      NEW.released_at := now();
    END IF;
  ELSIF OLD.status <> 'ENVIADO_A_REVISION' OR (to_jsonb(NEW) - 'file_id') IS DISTINCT FROM (to_jsonb(OLD) - 'file_id')
        OR NOT (SELECT private.can_author_report(private.report_project_id(NEW.report_id))) THEN
    RAISE EXCEPTION 'Solo los autores cambian el archivo, y solo mientras está enviado a revisión' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER service_report_versions_guard BEFORE INSERT OR UPDATE ON public.service_report_versions
  FOR EACH ROW EXECUTE FUNCTION private.guard_report_version();

CREATE FUNCTION private.guard_report_observation() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  IF NOT ((SELECT private.has_permission('repair_reviews', 'approve')) OR (SELECT private.has_permission('quality', 'write'))) THEN
    RAISE EXCEPTION 'Las observaciones las levantan y las cierran el coordinador o Calidad' USING ERRCODE = '42501';
  END IF;
  IF (SELECT v.status FROM public.service_report_versions v WHERE v.report_id = NEW.report_id AND v.version_no = NEW.version_no)
     IN ('ACEPTADO', 'RECHAZADO') THEN
    RAISE EXCEPTION 'La versión ya se decidió' USING ERRCODE = '23514';
  END IF;
  IF TG_OP = 'INSERT' THEN
    NEW.raised_by := (SELECT auth.uid());
    NEW.raised_at := now();
    NEW.resolved_at := NULL;
    RETURN NEW;
  END IF;
  IF (to_jsonb(NEW) - 'resolved_at') IS DISTINCT FROM (to_jsonb(OLD) - 'resolved_at') THEN
    RAISE EXCEPTION 'De una observación solo se marca que quedó resuelta' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER service_report_observations_guard BEFORE INSERT OR UPDATE ON public.service_report_observations
  FOR EACH ROW EXECUTE FUNCTION private.guard_report_observation();

-- 4) Firma del cliente (D7). stored_files solo acepta archivos del personal: el cliente sube su firma a
--    service-reports/{informe}/{versión}/… y esta función la registra y sella quién y cuándo, una sola vez.
CREATE FUNCTION public.sign_service_report(p_report uuid, p_version smallint, p_path text, p_mime_type text,
                                           p_size_bytes bigint, p_sha256 text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v public.service_report_versions%ROWTYPE;
  f uuid;
BEGIN
  IF NOT private.is_project_client(private.report_project_id(p_report)) THEN
    RAISE EXCEPTION 'Solo el cliente del proyecto firma el informe' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v FROM public.service_report_versions WHERE report_id = p_report AND version_no = p_version FOR UPDATE;
  IF v.status IS DISTINCT FROM 'ACEPTADO' THEN
    RAISE EXCEPTION 'El cliente firma solo lo liberado' USING ERRCODE = '23514';
  END IF;
  IF v.client_signed_at IS NOT NULL THEN
    RAISE EXCEPTION 'Esta versión ya está firmada' USING ERRCODE = '23514';
  END IF;
  IF split_part(p_path, '/', 1) <> p_report::text OR split_part(p_path, '/', 2) <> p_version::text
     OR NOT EXISTS (SELECT 1 FROM storage.objects o WHERE o.bucket_id = 'service-reports' AND o.name = p_path) THEN
    RAISE EXCEPTION 'Primero se sube la firma a service-reports/%/%/…', p_report, p_version USING ERRCODE = '23514';
  END IF;
  INSERT INTO public.stored_files (bucket, path, original_name, mime_type, size_bytes, sha256)
  VALUES ('service-reports', p_path, regexp_replace(p_path, '^.*/', ''), p_mime_type, p_size_bytes, lower(p_sha256))
  RETURNING id INTO f;
  UPDATE public.service_report_versions
     SET client_signature_file_id = f, client_signed_by = (SELECT auth.uid()), client_signed_at = now()
   WHERE report_id = p_report AND version_no = p_version;
END $$;
REVOKE EXECUTE ON FUNCTION public.sign_service_report(uuid, smallint, text, text, bigint, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.sign_service_report(uuid, smallint, text, text, bigint, text) TO authenticated;

-- 5) Organización de los informes (RN-CAL-03, D6). Función y no vista con security_invoker: el cliente no lee
--    projects_backoffice (tiene datos internos), así que la función filtra ella misma con las mismas reglas que la RLS y solo
--    entrega lo necesario para organizar. Al cliente le muestra su última versión aceptada.
CREATE FUNCTION public.service_report_index()
RETURNS TABLE (report_id uuid, folio text, report_type text, project_id uuid, project_code text, project_name text,
               client_id uuid, wind_farm_id uuid, wind_farm_name text, service_id uuid, service_date date, service_year integer,
               service_month integer, repair_damage_id uuid, due_on date, last_version smallint, last_status text,
               released_at timestamptz, client_signed_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT r.id, r.folio, r.report_type, p.id, p.code, p.name, p.client_id, p.wind_farm_id, wf.name, p.service_id,
         coalesce(p.actual_start_date, p.start_date),
         extract(year FROM coalesce(p.actual_start_date, p.start_date))::integer,
         extract(month FROM coalesce(p.actual_start_date, p.start_date))::integer,
         r.repair_damage_id, r.due_on, v.version_no, v.status, v.released_at, v.client_signed_at
    FROM public.service_reports r
    JOIN public.projects_backoffice p ON p.id = coalesce(r.project_id, private.damage_project_id(r.repair_damage_id))
    LEFT JOIN public.wind_farms wf ON wf.id = p.wind_farm_id
    LEFT JOIN LATERAL (SELECT x.* FROM public.service_report_versions x
                        WHERE x.report_id = r.id AND (x.status = 'ACEPTADO' OR NOT private.has_role('client'))
                        ORDER BY x.version_no DESC LIMIT 1) v ON true
   WHERE private.can_read_report_of(p.id, r.id);
$$;
REVOKE EXECUTE ON FUNCTION public.service_report_index() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.service_report_index() TO authenticated;

-- 6) RLS, privilegios, archivos y auditoría (D4, D5) --------------------------------------------------------------------
ALTER TABLE public.service_reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.service_report_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.service_report_observations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.service_ratings ENABLE ROW LEVEL SECURITY;

CREATE POLICY service_reports_select ON public.service_reports FOR SELECT TO authenticated
  USING (private.can_read_report_of(coalesce(project_id, private.damage_project_id(repair_damage_id)), id));
CREATE POLICY service_reports_insert ON public.service_reports FOR INSERT TO authenticated
  WITH CHECK (private.can_author_report(coalesce(project_id, private.damage_project_id(repair_damage_id))));
CREATE POLICY service_reports_update ON public.service_reports FOR UPDATE TO authenticated
  USING ((SELECT private.has_permission('quality', 'write')) OR (SELECT private.can_access_registry('proyectos')))
  WITH CHECK ((SELECT private.has_permission('quality', 'write')) OR (SELECT private.can_access_registry('proyectos')));

CREATE POLICY service_report_versions_select ON public.service_report_versions FOR SELECT TO authenticated
  USING (private.can_read_report(report_id) AND (status = 'ACEPTADO' OR NOT (SELECT private.has_role('client'))));
CREATE POLICY service_report_versions_insert ON public.service_report_versions FOR INSERT TO authenticated
  WITH CHECK (private.can_author_report(private.report_project_id(report_id)));
CREATE POLICY service_report_versions_update ON public.service_report_versions FOR UPDATE TO authenticated
  USING (private.can_read_report(report_id) AND NOT (SELECT private.has_role('client')))
  WITH CHECK (private.can_read_report(report_id) AND NOT (SELECT private.has_role('client')));

CREATE POLICY service_report_observations_select ON public.service_report_observations FOR SELECT TO authenticated
  USING (private.can_read_report(report_id) AND NOT (SELECT private.has_role('client')));
CREATE POLICY service_report_observations_insert ON public.service_report_observations FOR INSERT TO authenticated
  WITH CHECK (private.can_read_report(report_id) AND NOT (SELECT private.has_role('client')));
CREATE POLICY service_report_observations_update ON public.service_report_observations FOR UPDATE TO authenticated
  USING (private.can_read_report(report_id) AND NOT (SELECT private.has_role('client')))
  WITH CHECK (private.can_read_report(report_id) AND NOT (SELECT private.has_role('client')));

CREATE POLICY service_ratings_select ON public.service_ratings FOR SELECT TO authenticated
  USING ((SELECT private.is_admin()) OR rated_by = (SELECT private.client_contact_id()));
CREATE POLICY service_ratings_client_insert ON public.service_ratings FOR INSERT TO authenticated
  WITH CHECK (rated_by = (SELECT private.client_contact_id()) AND private.is_project_client(project_id));
CREATE POLICY service_ratings_write ON public.service_ratings FOR ALL TO authenticated
  USING ((SELECT private.has_permission('quality', 'write'))) WITH CHECK ((SELECT private.has_permission('quality', 'write')));

REVOKE ALL ON public.service_reports, public.service_report_versions, public.service_report_observations, public.service_ratings
  FROM anon;
REVOKE DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.service_reports, public.service_report_versions,
  public.service_report_observations FROM authenticated;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.service_ratings FROM authenticated;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['service_reports', 'service_report_versions', 'service_report_observations', 'service_ratings'] LOOP
    EXECUTE format('CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.%I
                      FOR EACH ROW EXECUTE FUNCTION private.audit_row_change()', t);
  END LOOP;
END $$;

-- Archivos: el PDF de cada versión y la firma del cliente. Regla de lectura de stored_files que base_01 (D6) deja a cada módulo.
INSERT INTO storage.buckets (id, name, public) VALUES ('service-reports', 'service-reports', false) ON CONFLICT (id) DO NOTHING;
CREATE POLICY service_reports_files_select ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'service-reports' AND private.can_read_report_file(name));
CREATE POLICY service_reports_files_insert ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'service-reports' AND private.can_read_report_file(name));
CREATE POLICY stored_files_select_service_reports ON public.stored_files FOR SELECT TO authenticated
  USING (bucket = 'service-reports' AND private.can_read_report_file(path));

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP POLICY stored_files_select_service_reports ON public.stored_files;
--   DROP POLICY service_reports_files_select ON storage.objects; DROP POLICY service_reports_files_insert ON storage.objects;
--   DROP TABLE public.service_ratings, public.service_report_observations, public.service_report_versions, public.service_reports;
--   DELETE FROM public.stored_files WHERE bucket = 'service-reports'; DELETE FROM storage.buckets WHERE id = 'service-reports';
--   DROP FUNCTION public.service_report_index(), public.sign_service_report(uuid, smallint, text, text, bigint, text), private.guard_report_observation(),
--     private.guard_report_version(), private.can_read_report_file(text), private.can_read_report(uuid),
--     private.can_read_report_of(uuid, uuid), private.can_author_report(uuid), private.report_project_id(uuid),
--     private.damage_project_id(uuid), private.is_project_client(uuid), private.client_contact_id();
--   DROP TRIGGER company_contacts_guard_user_id ON public.company_contacts; DROP FUNCTION private.guard_contact_user_id();
--   ALTER TABLE public.company_contacts DROP COLUMN user_id;
-- COMMIT;
