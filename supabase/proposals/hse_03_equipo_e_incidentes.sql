-- hse_03_equipo_e_incidentes.sql  (APLICADO en avances-norm-db el 2026-12-16; pruebas 18 a 35 en verde)
-- Bloque 5 (HSE), parte 3: revisiones del equipo, incidentes y llamadas de atención. docs/MODELO_DATOS_PORTAL.md §6.4;
-- docs/REGLAS_DE_NEGOCIO.md RN-HSE-05, 06, 07, 11, 12, 13 y 17.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • 5 tablas: equipment_checks, safety_incidents, safety_incident_people, safety_incident_injuries y
--     disciplinary_notices. DDL generado del spec del diagrama V6 (spec2sql.mjs hse03).
--   • Vista equipment_condition: última revisión, próximas fechas, caducidad y si la pieza está conforme.
--   • Bucket privado equipment-checks para la evidencia de cada revisión.
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Revisiones del equipo de HSE (extintores, botiquines, kits, canastillas, izaje): las registran HSE y hse_aux; las de
--      Almacén, el rol almacén. El equipo de RH (laptops, teléfonos) no lleva revisiones. Cada revisión es un registro: no
--      se edita ni se borra, y no se registra en el futuro.
--   D2 Estado de la pieza (RN-HSE-06, 07, 12): el de su última revisión (operable o completo = conforme), salvo que esté
--      caducada o con la recarga vencida, que la hace no conforme aunque la revisión diga lo contrario. Sin revisiones =
--      «sin revisión». Próxima revisión y próximo servicio salen del intervalo del tipo; «por caducar» = dentro de los
--      días del parámetro equipment_expiry_notice_days (7).
--   D3 Incidentes (RN-HSE-17): accidente, incidente o near miss, con folio automático INC-AAAA-NNN. El near miss se
--      registra pero no cuenta en el TRIR (eso lo hace el cálculo de SEG-03). Se liga, si aplica, a una NC de HSE.
--      Los registran HSE y hse_aux; los ven ellos, gerencia, administrativos, Dirección y TI.
--   D4 Lesiones = datos de salud: solo las ven HSE, hse_aux y Dirección (TI no, como en el expediente, RN-PER-05). Solo se
--      registra la lesión de una persona anotada en el incidente como lesionada.
--   D5 Llamadas de atención (RN-HSE-11, compartidas con RH): verbal o acta administrativa. Las de HSE las emite la jefa de
--      HSE (rol hse; hse_aux no); las de RH, RH. RH y Dirección ven todas; HSE ve las suyas. Quedan selladas: quién y
--      cuándo; no se editan ni se borran. Proponer la llamada según la banda del mes llega con las evidencias de la app.
--
-- Pruebas: docker/local-db/tests/35_hse_03_equipo_e_incidentes.sql

BEGIN;

-- 1) Tablas (generadas de final_spec.mjs con spec2sql.mjs hse03) ---------------------------------------------------------

CREATE TABLE public.equipment_checks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  equipment_id uuid NOT NULL REFERENCES public.equipment (id),
  kind text NOT NULL CHECK (kind IN ('revision', 'servicio', 'verificacion')),
  performed_on date NOT NULL,
  result text NOT NULL CHECK (result IN ('operable', 'descargado', 'sobrecargado', 'en_mantenimiento', 'no_operable', 'completo', 'incompleto')),
  performed_by uuid REFERENCES public.collaborators (id) ON DELETE SET NULL,
  notes text,
  file_id uuid UNIQUE REFERENCES public.stored_files (id)
);

CREATE TABLE public.safety_incidents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  folio text NOT NULL UNIQUE,
  kind text NOT NULL CHECK (kind IN ('accidente', 'incidente', 'near_miss')),
  occurred_at timestamptz NOT NULL,
  project_id uuid REFERENCES public.projects_backoffice (id),
  facility_id uuid REFERENCES public.facilities (id),
  description text NOT NULL,
  nonconformity_id uuid REFERENCES public.nonconformities (id)
);

CREATE TABLE public.safety_incident_people (
  incident_id uuid NOT NULL REFERENCES public.safety_incidents (id) ON DELETE CASCADE,
  collaborator_id uuid NOT NULL REFERENCES public.collaborators (id),
  involvement text NOT NULL CHECK (involvement IN ('lesionado', 'involucrado', 'testigo')),
  PRIMARY KEY (incident_id, collaborator_id)
);

CREATE TABLE public.safety_incident_injuries (
  incident_id uuid NOT NULL REFERENCES public.safety_incidents (id) ON DELETE CASCADE,
  collaborator_id uuid NOT NULL REFERENCES public.collaborators (id),
  injury_description text NOT NULL,
  medical_attention text,
  days_lost smallint CHECK (days_lost >= 0),
  PRIMARY KEY (incident_id, collaborator_id),
  FOREIGN KEY (incident_id, collaborator_id) REFERENCES public.safety_incident_people (incident_id, collaborator_id) ON DELETE CASCADE
);

CREATE TABLE public.disciplinary_notices (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  collaborator_id uuid NOT NULL REFERENCES public.collaborators (id),
  kind text NOT NULL CHECK (kind IN ('llamada_verbal', 'acta_administrativa')),
  issued_on date NOT NULL,
  issued_by uuid NOT NULL REFERENCES public.staff_members (user_id),
  area text NOT NULL CHECK (area IN ('hse', 'rh')),
  reason text NOT NULL
);


CREATE INDEX equipment_checks_equipment_idx ON public.equipment_checks (equipment_id, performed_on);
CREATE INDEX equipment_checks_performed_by_idx ON public.equipment_checks (performed_by);
CREATE INDEX safety_incidents_project_idx ON public.safety_incidents (project_id);
CREATE INDEX safety_incidents_facility_idx ON public.safety_incidents (facility_id);
CREATE INDEX safety_incidents_nc_idx ON public.safety_incidents (nonconformity_id);
CREATE INDEX safety_incident_people_collaborator_idx ON public.safety_incident_people (collaborator_id);
CREATE INDEX safety_incident_injuries_collaborator_idx ON public.safety_incident_injuries (collaborator_id);
CREATE INDEX disciplinary_notices_collaborator_idx ON public.disciplinary_notices (collaborator_id);
CREATE INDEX disciplinary_notices_issued_by_idx ON public.disciplinary_notices (issued_by);

-- 2) Funciones (D1, D3, D4, D5) -----------------------------------------------------------------------------------------
CREATE FUNCTION private.equipment_area(p_equipment uuid) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT t.area FROM public.equipment e JOIN public.equipment_types t ON t.code = e.equipment_type_code WHERE e.id = p_equipment;
$$;

CREATE FUNCTION private.can_check_equipment(p_area text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT CASE p_area WHEN 'hse' THEN private.has_permission('hse', 'write') WHEN 'almacen' THEN private.has_role('almacen')
                     ELSE false END;
$$;

CREATE FUNCTION private.can_read_equipment_checks() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.has_permission('equipment', 'read') OR private.has_permission('hse', 'read');
$$;

CREATE FUNCTION private.can_read_incidents() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.has_permission('hse', 'read') OR private.is_admin();
$$;

-- Datos de salud y disciplinarios: por rol, no por permiso de módulo (TI no los ve)
CREATE FUNCTION private.can_read_injuries() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.has_role('hse') OR private.has_role('hse_aux') OR private.has_role('direccion');
$$;

CREATE FUNCTION private.can_read_notice(p_area text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT private.has_role('hr_admin') OR private.has_role('direccion')
      OR (p_area = 'hse' AND (private.has_role('hse') OR private.has_role('hse_aux')));
$$;

CREATE FUNCTION private.can_issue_notice(p_area text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT CASE p_area WHEN 'hse' THEN private.has_role('hse') WHEN 'rh' THEN private.has_role('hr_admin') ELSE false END;
$$;

-- Folio por año. DEFINER: cuenta todos los incidentes aunque quien registra no los vea.
CREATE FUNCTION private.next_incident_folio() RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_prefix text := 'INC-' || to_char(current_date, 'YYYY') || '-';
  v_next integer;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('incident_folio:' || v_prefix));
  SELECT coalesce(max(substring(i.folio FROM length(v_prefix) + 1)::integer), 0) + 1 INTO v_next
    FROM public.safety_incidents i
   WHERE i.folio LIKE v_prefix || '%' AND substring(i.folio FROM length(v_prefix) + 1) ~ '^[0-9]+$';
  RETURN v_prefix || lpad(v_next::text, 3, '0');
END $$;

REVOKE EXECUTE ON FUNCTION private.equipment_area(uuid), private.can_check_equipment(text), private.can_read_equipment_checks(),
  private.can_read_incidents(), private.can_read_injuries(), private.can_read_notice(text), private.can_issue_notice(text),
  private.next_incident_folio() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.equipment_area(uuid), private.can_check_equipment(text), private.can_read_equipment_checks(),
  private.can_read_incidents(), private.can_read_injuries(), private.can_read_notice(text), private.can_issue_notice(text),
  private.next_incident_folio() TO authenticated;

-- 3) Guardas. INVOKER a propósito: current_user es «authenticated» cuando llega por la API. -------------------------------
CREATE FUNCTION private.guard_equipment_check() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user = 'authenticated' AND NEW.performed_on > current_date THEN
    RAISE EXCEPTION 'Una revisión no se registra en el futuro' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER equipment_checks_guard BEFORE INSERT ON public.equipment_checks
  FOR EACH ROW EXECUTE FUNCTION private.guard_equipment_check();

CREATE FUNCTION private.guard_safety_incident() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF TG_OP = 'INSERT' AND (current_user = 'authenticated' OR NEW.folio IS NULL) THEN
    NEW.folio := private.next_incident_folio();
  END IF;
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  IF TG_OP = 'UPDATE' AND NEW.folio IS DISTINCT FROM OLD.folio THEN
    RAISE EXCEPTION 'El folio de un incidente no cambia' USING ERRCODE = '42501';
  END IF;
  IF NEW.occurred_at > now() THEN
    RAISE EXCEPTION 'Un incidente no ocurre en el futuro' USING ERRCODE = '23514';
  END IF;
  IF NEW.nonconformity_id IS NOT NULL AND (SELECT private.nc_area(NEW.nonconformity_id)) IS DISTINCT FROM 'hse' THEN
    RAISE EXCEPTION 'Un incidente se liga a una NC de HSE' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER safety_incidents_guard BEFORE INSERT OR UPDATE ON public.safety_incidents
  FOR EACH ROW EXECUTE FUNCTION private.guard_safety_incident();

CREATE FUNCTION private.guard_incident_injury() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user = 'authenticated' AND NOT EXISTS (
       SELECT 1 FROM public.safety_incident_people p
        WHERE p.incident_id = NEW.incident_id AND p.collaborator_id = NEW.collaborator_id AND p.involvement = 'lesionado') THEN
    RAISE EXCEPTION 'Solo se registra la lesión de una persona anotada como lesionada' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER safety_incident_injuries_guard BEFORE INSERT OR UPDATE ON public.safety_incident_injuries
  FOR EACH ROW EXECUTE FUNCTION private.guard_incident_injury();

CREATE FUNCTION private.guard_disciplinary_notice() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  IF NEW.issued_on > current_date THEN
    RAISE EXCEPTION 'Una llamada de atención no se emite en el futuro' USING ERRCODE = '23514';
  END IF;
  NEW.issued_by := (SELECT auth.uid());
  RETURN NEW;
END $$;
CREATE TRIGGER disciplinary_notices_guard BEFORE INSERT ON public.disciplinary_notices
  FOR EACH ROW EXECUTE FUNCTION private.guard_disciplinary_notice();

-- 4) Estado de cada pieza (D2). security_invoker: cada quien ve lo que su RLS le deja. ------------------------------------
CREATE VIEW public.equipment_condition WITH (security_invoker = true) AS
SELECT e.id AS equipment_id, e.internal_code, e.equipment_type_code, t.area, e.parent_equipment_id, e.expires_on,
       lc.performed_on AS last_check_on, lc.kind AS last_check_kind, lc.result AS last_result,
       r.last_revision_on, (r.last_revision_on + make_interval(months => t.inspection_interval_months))::date AS next_inspection_on,
       s.last_service_on, (s.last_service_on + make_interval(months => t.service_interval_months))::date AS next_service_on,
       coalesce(t.tracks_expiry AND e.expires_on < current_date, false) AS expired,
       coalesce(t.tracks_expiry AND e.expires_on BETWEEN current_date AND current_date + p.notice_days, false) AS expiring_soon,
       coalesce((r.last_revision_on + make_interval(months => t.inspection_interval_months))::date < current_date, false)
         AS inspection_overdue,
       CASE WHEN t.tracks_expiry AND e.expires_on < current_date THEN 'NO_CONFORME'
            WHEN (s.last_service_on + make_interval(months => t.service_interval_months))::date < current_date THEN 'NO_CONFORME'
            WHEN lc.result IS NULL THEN 'SIN_REVISION'
            WHEN lc.result IN ('operable', 'completo') THEN 'CONFORME'
            ELSE 'NO_CONFORME' END AS condition
  FROM public.equipment e
  JOIN public.equipment_types t ON t.code = e.equipment_type_code
  CROSS JOIN LATERAL (SELECT coalesce((SELECT b.value::integer FROM public.business_parameters b
                                        WHERE b.code = 'equipment_expiry_notice_days'), 7) AS notice_days) p
  LEFT JOIN LATERAL (SELECT c.performed_on, c.kind, c.result FROM public.equipment_checks c
                      WHERE c.equipment_id = e.id ORDER BY c.performed_on DESC, c.id DESC LIMIT 1) lc ON true
  CROSS JOIN LATERAL (SELECT max(c.performed_on) AS last_revision_on FROM public.equipment_checks c
                       WHERE c.equipment_id = e.id AND c.kind = 'revision') r
  CROSS JOIN LATERAL (SELECT max(c.performed_on) AS last_service_on FROM public.equipment_checks c
                       WHERE c.equipment_id = e.id AND c.kind = 'servicio') s
 WHERE t.area <> 'rh';

-- 5) RLS, privilegios, archivos y auditoría (D1, D3, D4, D5) -------------------------------------------------------------
ALTER TABLE public.equipment_checks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.safety_incidents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.safety_incident_people ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.safety_incident_injuries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.disciplinary_notices ENABLE ROW LEVEL SECURITY;

CREATE POLICY equipment_checks_select ON public.equipment_checks FOR SELECT TO authenticated
  USING ((SELECT private.can_read_equipment_checks()));
CREATE POLICY equipment_checks_insert ON public.equipment_checks FOR INSERT TO authenticated
  WITH CHECK (private.can_check_equipment(private.equipment_area(equipment_id)));

CREATE POLICY safety_incidents_select ON public.safety_incidents FOR SELECT TO authenticated USING ((SELECT private.can_read_incidents()));
CREATE POLICY safety_incidents_insert ON public.safety_incidents FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.has_permission('hse', 'write')));
CREATE POLICY safety_incidents_update ON public.safety_incidents FOR UPDATE TO authenticated
  USING ((SELECT private.has_permission('hse', 'write'))) WITH CHECK ((SELECT private.has_permission('hse', 'write')));

CREATE POLICY safety_incident_people_select ON public.safety_incident_people FOR SELECT TO authenticated
  USING ((SELECT private.can_read_incidents()));
CREATE POLICY safety_incident_people_write ON public.safety_incident_people FOR ALL TO authenticated
  USING ((SELECT private.has_permission('hse', 'write'))) WITH CHECK ((SELECT private.has_permission('hse', 'write')));

CREATE POLICY safety_incident_injuries_select ON public.safety_incident_injuries FOR SELECT TO authenticated
  USING ((SELECT private.can_read_injuries()));
CREATE POLICY safety_incident_injuries_write ON public.safety_incident_injuries FOR ALL TO authenticated
  USING ((SELECT private.can_read_injuries()) AND (SELECT private.has_permission('hse', 'write')))
  WITH CHECK ((SELECT private.can_read_injuries()) AND (SELECT private.has_permission('hse', 'write')));

CREATE POLICY disciplinary_notices_select ON public.disciplinary_notices FOR SELECT TO authenticated
  USING (private.can_read_notice(area));
CREATE POLICY disciplinary_notices_insert ON public.disciplinary_notices FOR INSERT TO authenticated
  WITH CHECK (private.can_issue_notice(area));

REVOKE ALL ON public.equipment_checks, public.safety_incidents, public.safety_incident_people, public.safety_incident_injuries,
  public.disciplinary_notices, public.equipment_condition FROM anon;
REVOKE UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.equipment_checks, public.disciplinary_notices FROM authenticated;
REVOKE DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.safety_incidents FROM authenticated;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.safety_incident_people, public.safety_incident_injuries FROM authenticated;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['equipment_checks', 'safety_incidents', 'safety_incident_people', 'safety_incident_injuries',
                           'disciplinary_notices'] LOOP
    EXECUTE format('CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.%I
                      FOR EACH ROW EXECUTE FUNCTION private.audit_row_change()', t);
  END LOOP;
END $$;

-- Evidencia de cada revisión: equipment-checks/{pieza}/… Regla de lectura de stored_files que base_01 (D6) deja a cada módulo.
INSERT INTO storage.buckets (id, name, public) VALUES ('equipment-checks', 'equipment-checks', false) ON CONFLICT (id) DO NOTHING;
CREATE POLICY equipment_checks_files_select ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'equipment-checks' AND (SELECT private.can_read_equipment_checks()));
CREATE POLICY equipment_checks_files_insert ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'equipment-checks'
              AND private.can_check_equipment(private.equipment_area(private.try_uuid(split_part(name, '/', 1)))));
CREATE POLICY stored_files_select_equipment_checks ON public.stored_files FOR SELECT TO authenticated
  USING (bucket = 'equipment-checks' AND (SELECT private.can_read_equipment_checks()));

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP POLICY stored_files_select_equipment_checks ON public.stored_files;
--   DROP POLICY equipment_checks_files_select ON storage.objects; DROP POLICY equipment_checks_files_insert ON storage.objects;
--   DROP VIEW public.equipment_condition;
--   DROP TABLE public.disciplinary_notices, public.safety_incident_injuries, public.safety_incident_people,
--     public.safety_incidents, public.equipment_checks;
--   DELETE FROM public.stored_files WHERE bucket = 'equipment-checks'; DELETE FROM storage.buckets WHERE id = 'equipment-checks';
--   DROP FUNCTION private.guard_disciplinary_notice(), private.guard_incident_injury(), private.guard_safety_incident(),
--     private.guard_equipment_check(), private.next_incident_folio(), private.can_issue_notice(text),
--     private.can_read_notice(text), private.can_read_injuries(), private.can_read_incidents(),
--     private.can_read_equipment_checks(), private.can_check_equipment(text), private.equipment_area(uuid);
-- COMMIT;
