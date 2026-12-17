-- rh_08_alta_requisicion.sql  (APLICADO en avances-norm-db el 2026-12-15; prueba 24 en verde)
-- Bloque 3 (RH), parte 2: alta (RU6). Requisición de personal y liga de cada contratado con la requisición que cubrió.
-- docs/MODELO_DATOS_PORTAL.md §6.2; docs/REGLAS_DE_NEGOCIO.md RN-RH-14.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • 2 tablas: staffing_requests y staffing_request_hires. DDL generado del spec del diagrama V5 (spec2sql.mjs rh08).
--   • Permiso nuevo staffing (read, write, approve): RH lee y escribe; aprobar es de Dirección.
--   • Los candidatos se quedan en SIGLAD: el portal solo liga al contratado con la requisición (Enrique).
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Cualquier persona del personal pide una requisición a su nombre (el jefe del área); RH también la captura por otro.
--      La ven quien la pidió, RH (registro «rh») y quien aprueba.
--   D2 Estados: PENDIENTE → AUTORIZADA o RECHAZADA (Dirección), o CANCELADA (quien la pidió o RH). Al decidir se sella quién y
--      cuándo. Una requisición decidida ya no se edita, salvo por quien aprueba.
--   D3 Dirección todavía no existe como rol: el permiso staffing:approve queda sin rol hasta crearlo (paso de roles
--      nuevos: direccion, almacen, hse_aux). Mientras, ninguna requisición se autoriza desde el portal.
--   D4 Solo se liga un contratado a una requisición AUTORIZADA, sin pasar del número de plazas, y con el mismo puesto que
--      pidió la requisición. «Cubierta» se calcula (contratados = plazas), no se guarda.
--
-- Pruebas: docker/local-db/tests/24_rh_08_alta_requisicion.sql

BEGIN;

DO $$
BEGIN
  IF to_regprocedure('private.my_collaborator_id()') IS NULL THEN RAISE EXCEPTION 'Falta app_02 (my_collaborator_id)'; END IF;
END $$;

-- 1) Tablas (generadas de final_spec.mjs con spec2sql.mjs rh08) ----------------------------------------------------------

CREATE TABLE public.staffing_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  requested_by uuid NOT NULL REFERENCES public.collaborators (id),
  job_position_id uuid NOT NULL REFERENCES public.job_positions (id),
  department_code text NOT NULL REFERENCES public.departments (code) ON UPDATE CASCADE,
  headcount smallint NOT NULL DEFAULT 1 CHECK (headcount > 0),
  justification text,
  status text NOT NULL DEFAULT 'PENDIENTE' CHECK (status IN ('PENDIENTE', 'AUTORIZADA', 'RECHAZADA', 'CANCELADA')),
  decided_by uuid REFERENCES public.staff_members (user_id) ON DELETE SET NULL,
  decided_at timestamptz,
  decision_comment text,
  CHECK ((status IN ('AUTORIZADA', 'RECHAZADA')) = (decided_at IS NOT NULL))
);

CREATE TABLE public.staffing_request_hires (
  collaborator_id uuid PRIMARY KEY REFERENCES public.collaborators (id) ON DELETE CASCADE,
  staffing_request_id uuid NOT NULL REFERENCES public.staffing_requests (id)
);


CREATE INDEX staffing_requests_requested_by_idx ON public.staffing_requests (requested_by);
CREATE INDEX staffing_requests_job_position_idx ON public.staffing_requests (job_position_id);
CREATE INDEX staffing_requests_department_idx ON public.staffing_requests (department_code);
CREATE INDEX staffing_request_hires_request_idx ON public.staffing_request_hires (staffing_request_id);

-- 2) Permiso (D1, D3) ---------------------------------------------------------------------------------------------------
INSERT INTO public.app_modules (code, name, hub) VALUES ('staffing', 'Requisición de personal', 'rh');
INSERT INTO public.module_actions (module_code, action, description) VALUES
  ('staffing', 'read', 'Consultar'), ('staffing', 'write', 'Crear y editar'), ('staffing', 'approve', 'Autorizar (Dirección)');
INSERT INTO public.role_permissions (role_key, module_code, action) VALUES
  ('hr_admin', 'staffing', 'read'), ('hr_admin', 'staffing', 'write');

-- 3) Reglas (D2, D4). INVOKER a propósito: current_user es «authenticated» cuando llega por la API. ----------------------
CREATE FUNCTION private.guard_staffing_request() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  v_api boolean := current_user = 'authenticated';
  v_approver boolean := (SELECT private.has_permission('staffing', 'approve'));
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF v_api AND NEW.status <> 'PENDIENTE' THEN
      RAISE EXCEPTION 'Una requisición nace pendiente' USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
  END IF;
  IF v_api AND OLD.status <> 'PENDIENTE' AND NOT v_approver THEN
    RAISE EXCEPTION 'La requisición ya se decidió y no se edita' USING ERRCODE = '42501';
  END IF;
  IF NEW.status IN ('AUTORIZADA', 'RECHAZADA') AND NEW.status IS DISTINCT FROM OLD.status THEN
    IF v_api AND NOT v_approver THEN
      RAISE EXCEPTION 'Solo Dirección autoriza o rechaza una requisición' USING ERRCODE = '42501';
    END IF;
    NEW.decided_by := coalesce(NEW.decided_by, (SELECT s.user_id FROM public.staff_members s WHERE s.user_id = (SELECT auth.uid())));
    NEW.decided_at := coalesce(NEW.decided_at, now());
  ELSIF NEW.status NOT IN ('AUTORIZADA', 'RECHAZADA') THEN
    NEW.decided_by := NULL;
    NEW.decided_at := NULL;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER staffing_requests_guard BEFORE INSERT OR UPDATE ON public.staffing_requests
  FOR EACH ROW EXECUTE FUNCTION private.guard_staffing_request();

CREATE FUNCTION private.guard_staffing_hire() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  v_req public.staffing_requests%ROWTYPE;
BEGIN
  SELECT * INTO v_req FROM public.staffing_requests WHERE id = NEW.staffing_request_id FOR UPDATE;
  IF v_req.status <> 'AUTORIZADA' THEN
    RAISE EXCEPTION 'Solo se liga un contratado a una requisición autorizada' USING ERRCODE = '23514';
  END IF;
  IF (SELECT count(*) FROM public.staffing_request_hires h
       WHERE h.staffing_request_id = NEW.staffing_request_id AND h.collaborator_id <> NEW.collaborator_id) >= v_req.headcount THEN
    RAISE EXCEPTION 'La requisición ya cubrió sus % plazas', v_req.headcount USING ERRCODE = '23514';
  END IF;
  IF (SELECT c.job_position_id FROM public.collaborators c WHERE c.id = NEW.collaborator_id) IS DISTINCT FROM v_req.job_position_id THEN
    RAISE EXCEPTION 'El contratado no tiene el puesto que pidió la requisición' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER staffing_request_hires_guard BEFORE INSERT OR UPDATE ON public.staffing_request_hires
  FOR EACH ROW EXECUTE FUNCTION private.guard_staffing_hire();

-- 4) RLS, privilegios y auditoría (D1) -----------------------------------------------------------------------------------
ALTER TABLE public.staffing_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staffing_request_hires ENABLE ROW LEVEL SECURITY;

CREATE POLICY staffing_requests_select ON public.staffing_requests FOR SELECT TO authenticated
  USING (requested_by = (SELECT private.my_collaborator_id()) OR (SELECT private.can_access_registry('rh'))
         OR (SELECT private.has_permission('staffing', 'approve')));
CREATE POLICY staffing_requests_insert ON public.staffing_requests FOR INSERT TO authenticated
  WITH CHECK (((SELECT private.is_staff()) AND requested_by = (SELECT private.my_collaborator_id()))
              OR (SELECT private.has_permission('staffing', 'write')));
CREATE POLICY staffing_requests_update ON public.staffing_requests FOR UPDATE TO authenticated
  USING (requested_by = (SELECT private.my_collaborator_id()) OR (SELECT private.has_permission('staffing', 'write'))
         OR (SELECT private.has_permission('staffing', 'approve')))
  WITH CHECK (requested_by = (SELECT private.my_collaborator_id()) OR (SELECT private.has_permission('staffing', 'write'))
              OR (SELECT private.has_permission('staffing', 'approve')));

CREATE POLICY staffing_request_hires_select ON public.staffing_request_hires FOR SELECT TO authenticated
  USING ((SELECT private.can_access_registry('rh')) OR (SELECT private.has_permission('staffing', 'approve'))
         OR EXISTS (SELECT 1 FROM public.staffing_requests r
                     WHERE r.id = staffing_request_id AND r.requested_by = (SELECT private.my_collaborator_id())));
CREATE POLICY staffing_request_hires_write ON public.staffing_request_hires FOR ALL TO authenticated
  USING ((SELECT private.has_permission('staffing', 'write'))) WITH CHECK ((SELECT private.has_permission('staffing', 'write')));

REVOKE ALL ON public.staffing_requests, public.staffing_request_hires FROM anon;
REVOKE DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.staffing_requests FROM authenticated;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.staffing_request_hires FROM authenticated;

CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.staffing_requests
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.staffing_request_hires
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

-- 5) Verificación -------------------------------------------------------------------------------------------------------
DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.role_permissions WHERE module_code = 'staffing' AND action = 'approve'),
         'V1 aprobar requisiciones queda sin rol hasta crear Dirección (D3)';
END $$;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP TABLE public.staffing_request_hires, public.staffing_requests;
--   DROP FUNCTION private.guard_staffing_hire(), private.guard_staffing_request();
--   DELETE FROM public.role_permissions WHERE module_code = 'staffing';
--   DELETE FROM public.module_actions WHERE module_code = 'staffing';
--   DELETE FROM public.app_modules WHERE code = 'staffing';
-- COMMIT;
