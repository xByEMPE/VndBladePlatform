-- rh_10_vacaciones.sql  (APLICADO en avances-norm-db el 2026-12-15; prueba 27 en verde)
-- Bloque 3 (RH), parte 4: vacaciones y permisos (RU4). docs/MODELO_DATOS_PORTAL.md §6.2; docs/REGLAS_DE_NEGOCIO.md RN-RH-11.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • 4 tablas: leave_types, vacation_entitlements, leave_requests y leave_request_approvals. DDL generado del spec del
--     diagrama V5 (spec2sql.mjs rh10). Extensión btree_gist (esquema extensions) para impedir fechas traslapadas.
--   • El estado de la solicitud lo pone el sistema con las autorizaciones; el saldo se calcula (public.vacation_balance).
--   • Permiso nuevo leave (read, write) para RH.
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Días por antigüedad de la Ley Federal del Trabajo (art. 76, reforma 2023): 1 año 12 días, 2 → 14, 3 → 16, 4 → 18,
--      5 → 20, 6 a 10 → 22, 11 a 15 → 24, 16 a 20 → 26, 21 a 25 → 28, 26 a 30 → 30, 31 a 35 → 32. RH los ajusta.
--   D2 Tipos: vacaciones (descuenta saldo), permiso con goce y permiso sin goce (no descuentan). RH agrega más.
--   D3 Saldo: en cada año de servicio se usan los días de los años cumplidos; se cuentan los días de lunes a viernes de las
--      solicitudes aprobadas y pendientes. Los festivos no se descuentan aquí (vienen de la librería del portal), así que
--      la base puede quedarse corta por un festivo; sin fecha de ingreso no se piden vacaciones.
--   D4 Quién autoriza (RN-RH-11): el jefe directo; si no está, RH y una planner (las dos); las urgentes, supervisor y RH.
--      Cualquier rechazo la rechaza. Nadie autoriza lo suyo.
--   D5 Convive con el correo: RH registra la autorización que llegó por correo a nombre de quien la dio (jefe directo,
--      planner o supervisor), con un comentario obligatorio que diga de quién y cuándo. Hoy ningún jefe directo tiene
--      cuenta en el portal (0 de 76), así que por ahora así se autorizan.
--   D6 La pide la persona a su nombre o RH por otra. La ven la persona, su jefe directo, gerencia y dev. Se puede cancelar
--      (la persona mientras esté pendiente; RH también aprobada). No se borra.
--
-- Pruebas: docker/local-db/tests/27_rh_10_vacaciones.sql

BEGIN;

CREATE EXTENSION IF NOT EXISTS btree_gist WITH SCHEMA extensions;

-- 1) Tablas (generadas de final_spec.mjs con spec2sql.mjs rh10) ----------------------------------------------------------

CREATE TABLE public.leave_types (
  code text PRIMARY KEY CHECK (code ~ '^[a-z][a-z0-9_]*$'),
  name text NOT NULL,
  counts_against_vacation boolean NOT NULL DEFAULT false
);

CREATE TABLE public.vacation_entitlements (
  from_year smallint NOT NULL CHECK (from_year >= 1),
  to_year smallint NOT NULL,
  days smallint NOT NULL CHECK (days > 0),
  PRIMARY KEY (from_year, to_year),
  CHECK (to_year >= from_year),
  EXCLUDE USING gist (int4range(from_year, to_year, '[]') WITH &&)
);

CREATE TABLE public.leave_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  collaborator_id uuid NOT NULL REFERENCES public.collaborators (id) ON DELETE CASCADE,
  leave_type_code text NOT NULL REFERENCES public.leave_types (code) ON UPDATE CASCADE,
  start_date date NOT NULL,
  end_date date NOT NULL,
  reason text,
  status text NOT NULL DEFAULT 'PENDIENTE' CHECK (status IN ('PENDIENTE', 'APROBADA', 'RECHAZADA', 'CANCELADA')),
  is_urgent boolean NOT NULL DEFAULT false,
  requested_at timestamptz NOT NULL DEFAULT now(),
  CHECK (end_date >= start_date),
  EXCLUDE USING gist (collaborator_id extensions.gist_uuid_ops WITH =, daterange(start_date, end_date, '[]') WITH &&) WHERE (status IN ('PENDIENTE', 'APROBADA'))
);

CREATE TABLE public.leave_request_approvals (
  request_id uuid NOT NULL REFERENCES public.leave_requests (id) ON DELETE CASCADE,
  approver_id uuid NOT NULL REFERENCES public.staff_members (user_id),
  approver_role text NOT NULL CHECK (approver_role IN ('jefe_directo', 'rh', 'planner', 'supervisor')),
  decision text NOT NULL CHECK (decision IN ('APROBADA', 'RECHAZADA')),
  decided_at timestamptz NOT NULL DEFAULT now(),
  comment text,
  PRIMARY KEY (request_id, approver_id)
);


CREATE INDEX leave_requests_type_idx ON public.leave_requests (leave_type_code);
CREATE INDEX leave_request_approvals_approver_idx ON public.leave_request_approvals (approver_id);

-- 2) Catálogos (D1, D2) y permiso ----------------------------------------------------------------------------------------
INSERT INTO public.vacation_entitlements (from_year, to_year, days) VALUES
  (1, 1, 12), (2, 2, 14), (3, 3, 16), (4, 4, 18), (5, 5, 20), (6, 10, 22), (11, 15, 24), (16, 20, 26), (21, 25, 28),
  (26, 30, 30), (31, 35, 32);
INSERT INTO public.leave_types (code, name, counts_against_vacation) VALUES
  ('vacaciones', 'Vacaciones', true), ('permiso_con_goce', 'Permiso con goce de sueldo', false),
  ('permiso_sin_goce', 'Permiso sin goce de sueldo', false);

INSERT INTO public.app_modules (code, name, hub) VALUES ('leave', 'Vacaciones y permisos', 'rh');
INSERT INTO public.module_actions (module_code, action, description) VALUES ('leave', 'read', 'Consultar'), ('leave', 'write', 'Crear y editar');
INSERT INTO public.role_permissions (role_key, module_code, action) VALUES ('hr_admin', 'leave', 'read'), ('hr_admin', 'leave', 'write');

-- 3) Saldo (D3) ---------------------------------------------------------------------------------------------------------
CREATE FUNCTION private.business_days(p_from date, p_to date) RETURNS integer
LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT count(*)::integer FROM generate_series(p_from, p_to, interval '1 day') d WHERE extract(isodow FROM d) < 6;
$$;

-- Año de servicio que contiene una fecha: inicio y años cumplidos
CREATE FUNCTION private.service_period(p_hire date, p_on date, OUT period_start date, OUT service_years integer)
LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT (p_hire + make_interval(years => extract(year FROM age(p_on, p_hire))::integer))::date,
         extract(year FROM age(p_on, p_hire))::integer;
$$;

CREATE FUNCTION private.vacation_days_used(p_collaborator uuid, p_period_start date, p_exclude uuid) RETURNS integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce(sum(private.business_days(r.start_date, r.end_date)), 0)::integer
    FROM public.leave_requests r JOIN public.leave_types t ON t.code = r.leave_type_code
   WHERE r.collaborator_id = p_collaborator AND t.counts_against_vacation AND r.status IN ('PENDIENTE', 'APROBADA')
     AND r.start_date >= p_period_start AND r.start_date < p_period_start + interval '1 year'
     AND r.id IS DISTINCT FROM p_exclude;
$$;

CREATE FUNCTION private.vacation_days_entitled(p_service_years integer) RETURNS integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT coalesce((SELECT e.days FROM public.vacation_entitlements e WHERE p_service_years BETWEEN e.from_year AND e.to_year), 0)::integer;
$$;

-- Saldo de hoy de una persona (quien no puede ver sus solicitudes, no ve nada)
CREATE FUNCTION public.vacation_balance(p_collaborator uuid)
RETURNS TABLE (service_years integer, entitled_days integer, used_days integer, available_days integer)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path TO '' AS $$
  SELECT sp.service_years, private.vacation_days_entitled(sp.service_years),
         private.vacation_days_used(c.id, sp.period_start, NULL),
         private.vacation_days_entitled(sp.service_years) - private.vacation_days_used(c.id, sp.period_start, NULL)
    FROM public.collaborators c CROSS JOIN LATERAL private.service_period(c.hire_date, current_date) sp
   WHERE c.id = p_collaborator AND c.hire_date IS NOT NULL
     AND (c.id = (SELECT private.my_collaborator_id()) OR c.manager_id = (SELECT private.my_collaborator_id())
          OR (SELECT private.is_admin()));
$$;

CREATE FUNCTION private.guard_vacation_balance() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_hire date;
  v_period record;
  v_entitled integer;
  v_used integer;
BEGIN
  IF NEW.status NOT IN ('PENDIENTE', 'APROBADA')
     OR NOT (SELECT t.counts_against_vacation FROM public.leave_types t WHERE t.code = NEW.leave_type_code) THEN
    RETURN NEW;
  END IF;
  SELECT c.hire_date INTO v_hire FROM public.collaborators c WHERE c.id = NEW.collaborator_id;
  IF v_hire IS NULL THEN
    RAISE EXCEPTION 'Sin fecha de ingreso no se piden vacaciones: RH la captura primero' USING ERRCODE = '23514';
  END IF;
  SELECT * INTO v_period FROM private.service_period(v_hire, NEW.start_date);
  v_entitled := private.vacation_days_entitled(v_period.service_years);
  v_used := private.vacation_days_used(NEW.collaborator_id, v_period.period_start, NEW.id);
  IF v_used + private.business_days(NEW.start_date, NEW.end_date) > v_entitled THEN
    RAISE EXCEPTION 'Pide más días que su saldo: tiene %, ya usó o pidió %', v_entitled, v_used USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER leave_requests_balance BEFORE INSERT OR UPDATE ON public.leave_requests
  FOR EACH ROW EXECUTE FUNCTION private.guard_vacation_balance();

-- 4) Estado y autorizaciones (D4 a D6). INVOKER donde importa quién llama por la API. --------------------------------------
CREATE FUNCTION private.has_role(p_role text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = (SELECT auth.uid()) AND ur.role_key = p_role);
$$;
REVOKE EXECUTE ON FUNCTION private.has_role(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.has_role(text) TO authenticated;

CREATE FUNCTION private.guard_leave_request() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  v_hr boolean := (SELECT private.has_permission('leave', 'write'));
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'PENDIENTE' THEN RAISE EXCEPTION 'Una solicitud nace pendiente' USING ERRCODE = '23514'; END IF;
    RETURN NEW;
  END IF;
  IF NEW.status IS DISTINCT FROM OLD.status THEN
    IF NEW.status <> 'CANCELADA' THEN
      RAISE EXCEPTION 'El estado lo ponen las autorizaciones' USING ERRCODE = '42501';
    END IF;
    IF OLD.status = 'APROBADA' AND NOT v_hr THEN
      RAISE EXCEPTION 'Una solicitud aprobada solo la cancela RH' USING ERRCODE = '42501';
    END IF;
  ELSIF OLD.status <> 'PENDIENTE' THEN
    RAISE EXCEPTION 'Solo se edita una solicitud pendiente' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER leave_requests_guard BEFORE INSERT OR UPDATE ON public.leave_requests
  FOR EACH ROW EXECUTE FUNCTION private.guard_leave_request();

CREATE FUNCTION private.guard_leave_approval() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  v_req public.leave_requests%ROWTYPE;
  v_me uuid := (SELECT private.my_collaborator_id());
  v_hr boolean := (SELECT private.has_role('hr_admin'));
  v_own_role boolean;
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;
  SELECT * INTO v_req FROM public.leave_requests WHERE id = NEW.request_id;
  IF v_req.status <> 'PENDIENTE' THEN RAISE EXCEPTION 'La solicitud ya no está pendiente' USING ERRCODE = '23514'; END IF;
  IF NEW.approver_id <> (SELECT auth.uid()) THEN RAISE EXCEPTION 'Se autoriza a nombre propio' USING ERRCODE = '42501'; END IF;
  IF v_req.collaborator_id = v_me THEN RAISE EXCEPTION 'Nadie autoriza lo suyo' USING ERRCODE = '42501'; END IF;
  v_own_role := CASE NEW.approver_role
    WHEN 'jefe_directo' THEN (SELECT c.manager_id FROM public.collaborators c WHERE c.id = v_req.collaborator_id) = v_me
    WHEN 'rh' THEN v_hr
    WHEN 'planner' THEN (SELECT private.has_role('planner_palas')) OR (SELECT private.has_role('planner_mtto'))
    WHEN 'supervisor' THEN (SELECT private.has_role('supervisor'))
  END;
  IF NOT coalesce(v_own_role, false) THEN
    -- D5: RH registra lo que llegó por correo, con comentario
    IF v_hr AND nullif(btrim(NEW.comment), '') IS NOT NULL THEN RETURN NEW; END IF;
    RAISE EXCEPTION 'No puede autorizar como %: RH lo registra con comentario si llegó por correo', NEW.approver_role USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER leave_request_approvals_guard BEFORE INSERT ON public.leave_request_approvals
  FOR EACH ROW EXECUTE FUNCTION private.guard_leave_approval();

CREATE FUNCTION private.leave_request_resolve() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_req public.leave_requests%ROWTYPE;
  v_roles text[];
BEGIN
  SELECT * INTO v_req FROM public.leave_requests WHERE id = NEW.request_id;
  IF EXISTS (SELECT 1 FROM public.leave_request_approvals a WHERE a.request_id = NEW.request_id AND a.decision = 'RECHAZADA') THEN
    UPDATE public.leave_requests SET status = 'RECHAZADA' WHERE id = NEW.request_id;
    RETURN NULL;
  END IF;
  SELECT array_agg(a.approver_role) INTO v_roles FROM public.leave_request_approvals a
   WHERE a.request_id = NEW.request_id AND a.decision = 'APROBADA';
  IF (v_req.is_urgent AND v_roles @> ARRAY['supervisor', 'rh'])
     OR (NOT v_req.is_urgent AND ('jefe_directo' = ANY (v_roles) OR v_roles @> ARRAY['rh', 'planner'])) THEN
    UPDATE public.leave_requests SET status = 'APROBADA' WHERE id = NEW.request_id;
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER leave_request_approvals_resolve AFTER INSERT ON public.leave_request_approvals
  FOR EACH ROW EXECUTE FUNCTION private.leave_request_resolve();

-- 5) RLS, privilegios y auditoría (D6) ----------------------------------------------------------------------------------
ALTER TABLE public.leave_types ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vacation_entitlements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.leave_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.leave_request_approvals ENABLE ROW LEVEL SECURITY;

CREATE POLICY leave_types_select ON public.leave_types FOR SELECT TO authenticated USING ((SELECT private.is_staff()));
CREATE POLICY leave_types_write ON public.leave_types FOR ALL TO authenticated
  USING ((SELECT private.can_access_registry('rh'))) WITH CHECK ((SELECT private.can_access_registry('rh')));
CREATE POLICY vacation_entitlements_select ON public.vacation_entitlements FOR SELECT TO authenticated USING ((SELECT private.is_staff()));
CREATE POLICY vacation_entitlements_write ON public.vacation_entitlements FOR ALL TO authenticated
  USING ((SELECT private.can_access_registry('rh'))) WITH CHECK ((SELECT private.can_access_registry('rh')));

CREATE POLICY leave_requests_select ON public.leave_requests FOR SELECT TO authenticated
  USING (collaborator_id = (SELECT private.my_collaborator_id()) OR (SELECT private.is_admin())
         OR EXISTS (SELECT 1 FROM public.collaborators c WHERE c.id = collaborator_id AND c.manager_id = (SELECT private.my_collaborator_id())));
CREATE POLICY leave_requests_insert ON public.leave_requests FOR INSERT TO authenticated
  WITH CHECK (((SELECT private.is_staff()) AND collaborator_id = (SELECT private.my_collaborator_id()))
              OR (SELECT private.has_permission('leave', 'write')));
CREATE POLICY leave_requests_update ON public.leave_requests FOR UPDATE TO authenticated
  USING (collaborator_id = (SELECT private.my_collaborator_id()) OR (SELECT private.has_permission('leave', 'write')))
  WITH CHECK (collaborator_id = (SELECT private.my_collaborator_id()) OR (SELECT private.has_permission('leave', 'write')));

CREATE POLICY leave_request_approvals_select ON public.leave_request_approvals FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.leave_requests r WHERE r.id = request_id));
CREATE POLICY leave_request_approvals_insert ON public.leave_request_approvals FOR INSERT TO authenticated
  WITH CHECK ((SELECT private.is_staff()) AND EXISTS (SELECT 1 FROM public.leave_requests r WHERE r.id = request_id));

REVOKE ALL ON public.leave_types, public.vacation_entitlements, public.leave_requests, public.leave_request_approvals FROM anon;
REVOKE DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.leave_requests FROM authenticated;
REVOKE UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON public.leave_request_approvals FROM authenticated;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.leave_types, public.vacation_entitlements FROM authenticated;
REVOKE EXECUTE ON FUNCTION public.vacation_balance(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.vacation_balance(uuid) TO authenticated;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['leave_types', 'vacation_entitlements', 'leave_requests', 'leave_request_approvals'] LOOP
    EXECUTE format('CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.%I
                      FOR EACH ROW EXECUTE FUNCTION private.audit_row_change()', t);
  END LOOP;
END $$;

-- 6) Verificación -------------------------------------------------------------------------------------------------------
DO $$
BEGIN
  ASSERT private.vacation_days_entitled(1) = 12 AND private.vacation_days_entitled(7) = 22, 'V1 días por antigüedad';
  ASSERT private.business_days('2026-12-14', '2026-12-20') = 5, 'V2 una semana son 5 días hábiles';
END $$;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP TABLE public.leave_request_approvals, public.leave_requests, public.vacation_entitlements, public.leave_types;
--   DROP FUNCTION public.vacation_balance(uuid), private.leave_request_resolve(), private.guard_leave_approval(),
--     private.guard_leave_request(), private.has_role(text), private.guard_vacation_balance(), private.vacation_days_entitled(integer),
--     private.vacation_days_used(uuid, date, uuid), private.service_period(date, date), private.business_days(date, date);
--   DELETE FROM public.role_permissions WHERE module_code = 'leave'; DELETE FROM public.module_actions WHERE module_code = 'leave';
--   DELETE FROM public.app_modules WHERE code = 'leave';
--   DROP EXTENSION btree_gist;
-- COMMIT;
