-- rh_09_capacitaciones.sql  (APLICADO en avances-norm-db el 2026-12-15; prueba 26 en verde)
-- Bloque 3 (RH), parte 3: capacitaciones (RU2). Cursos, constancias DC-3 y plan anual. docs/MODELO_DATOS_PORTAL.md §6.2;
-- docs/REGLAS_DE_NEGOCIO.md RN-RH-10 y RN-RH-15.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • 4 tablas: courses, collaborator_trainings, training_plans y training_plan_items. DDL generado del spec del diagrama V5
--     (spec2sql.mjs rh09).
--   • Vista collaborator_training_status: vigente, por vencer (aviso de 30 días, business_parameters) o vencida.
--   • Vista training_plan_item_status: si cada renglón del plan ya se cumplió (cumplimiento calculado).
--   • Permiso nuevo courses:approve para Dirección (autoriza el plan, RN-RH-15).
--   • Bucket privado certificates para las constancias (RH P3).
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 El catálogo de cursos nace vacío: no hay cursos ni constancias que migrar (las especialidades del respaldo de rh_05
--      no traen fechas). RH lo captura.
--   D2 Si la constancia no trae vencimiento, se calcula con la vigencia del curso (meses). La misma constancia (persona,
--      curso y fecha) no se carga dos veces.
--   D3 Escribe RH (courses:write). Las constancias las ve cada quien las suyas y gerencia y dev todas (las planners las
--      consultan al asignar: el sistema advierte, no bloquea, RN-RH-10).
--   D4 El plan anual: RH lo arma; solo Dirección lo autoriza (se sella quién y cuándo). Autorizado, ya no cambia salvo que
--      Dirección quite la autorización (así «regresa al jefe de área», RN-RH-15).
--   D5 Los archivos de constancias van al bucket certificates, en una carpeta por colaborador ({collaborator_id}/…): los
--      sube RH; cada quien lee los suyos; gerencia y dev, todos.
--
-- Pruebas: docker/local-db/tests/26_rh_09_capacitaciones.sql

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.role_keys WHERE key = 'direccion') THEN RAISE EXCEPTION 'Falta base_03 (rol Dirección)'; END IF;
END $$;

-- 1) Tablas (generadas de final_spec.mjs con spec2sql.mjs rh09) ----------------------------------------------------------

CREATE TABLE public.courses (
  code text PRIMARY KEY CHECK (code ~ '^[a-z][a-z0-9_]*$'),
  name text NOT NULL,
  is_height_work boolean NOT NULL DEFAULT false,
  default_validity_months smallint CHECK (default_validity_months > 0)
);

CREATE TABLE public.collaborator_trainings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  collaborator_id uuid NOT NULL REFERENCES public.collaborators (id) ON DELETE CASCADE,
  course_code text NOT NULL REFERENCES public.courses (code) ON UPDATE CASCADE,
  completed_on date NOT NULL,
  expires_on date,
  dc3_folio text,
  file_id uuid UNIQUE REFERENCES public.stored_files (id),
  UNIQUE (collaborator_id, course_code, completed_on),
  CHECK (expires_on IS NULL OR expires_on >= completed_on)
);

CREATE TABLE public.training_plans (
  plan_year smallint PRIMARY KEY CHECK (plan_year BETWEEN 2020 AND 2100),
  approved_by uuid REFERENCES public.staff_members (user_id) ON DELETE SET NULL,
  approved_at timestamptz,
  CHECK (approved_by IS NULL OR approved_at IS NOT NULL)
);

CREATE TABLE public.training_plan_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  plan_year smallint NOT NULL REFERENCES public.training_plans (plan_year) ON DELETE CASCADE,
  course_code text NOT NULL REFERENCES public.courses (code) ON UPDATE CASCADE,
  collaborator_id uuid REFERENCES public.collaborators (id) ON DELETE CASCADE,
  planned_month smallint NOT NULL CHECK (planned_month BETWEEN 1 AND 12),
  UNIQUE (plan_year, course_code, collaborator_id)
);


CREATE INDEX collaborator_trainings_course_idx ON public.collaborator_trainings (course_code);
CREATE INDEX training_plan_items_collaborator_idx ON public.training_plan_items (collaborator_id);

-- 2) Permiso para autorizar el plan (D4) ---------------------------------------------------------------------------------
INSERT INTO public.module_actions (module_code, action, description) VALUES ('courses', 'approve', 'Autorizar el plan anual (Dirección)');
INSERT INTO public.role_permissions (role_key, module_code, action) VALUES ('direccion', 'courses', 'approve');

-- 3) Reglas (D2, D4). INVOKER a propósito: current_user es «authenticated» cuando llega por la API. ----------------------
CREATE FUNCTION private.training_default_expiry() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF NEW.expires_on IS NULL THEN
    NEW.expires_on := (SELECT (NEW.completed_on + make_interval(months => c.default_validity_months))::date
                         FROM public.courses c WHERE c.code = NEW.course_code);
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER collaborator_trainings_default_expiry BEFORE INSERT OR UPDATE ON public.collaborator_trainings
  FOR EACH ROW EXECUTE FUNCTION private.training_default_expiry();

CREATE FUNCTION private.guard_training_plan() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  v_api boolean := current_user = 'authenticated';
  v_approver boolean := (SELECT private.has_permission('courses', 'approve'));
BEGIN
  IF (TG_OP = 'INSERT' AND NEW.approved_at IS NOT NULL)
     OR (TG_OP = 'UPDATE' AND NEW.approved_at IS DISTINCT FROM OLD.approved_at) THEN
    IF v_api AND NOT v_approver THEN
      RAISE EXCEPTION 'Solo Dirección autoriza el plan anual de cursos' USING ERRCODE = '42501';
    END IF;
    IF NEW.approved_at IS NOT NULL THEN
      NEW.approved_by := coalesce(NEW.approved_by, (SELECT s.user_id FROM public.staff_members s WHERE s.user_id = (SELECT auth.uid())));
    ELSE
      NEW.approved_by := NULL;
    END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER training_plans_guard BEFORE INSERT OR UPDATE ON public.training_plans
  FOR EACH ROW EXECUTE FUNCTION private.guard_training_plan();

CREATE FUNCTION private.guard_training_plan_item() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user = 'authenticated' AND NOT (SELECT private.has_permission('courses', 'approve'))
     AND EXISTS (SELECT 1 FROM public.training_plans p
                  WHERE p.plan_year IN (CASE WHEN TG_OP = 'DELETE' THEN OLD.plan_year ELSE NEW.plan_year END,
                                        CASE WHEN TG_OP = 'UPDATE' THEN OLD.plan_year END)
                    AND p.approved_at IS NOT NULL) THEN
    RAISE EXCEPTION 'El plan ya está autorizado: Dirección tiene que quitar la autorización para cambiarlo' USING ERRCODE = '42501';
  END IF;
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END $$;
CREATE TRIGGER training_plan_items_guard BEFORE INSERT OR UPDATE OR DELETE ON public.training_plan_items
  FOR EACH ROW EXECUTE FUNCTION private.guard_training_plan_item();

-- 4) Lo calculado (RN-RH-10 y cumplimiento del plan). security_invoker: cada quien ve solo lo que su RLS le deja. --------
CREATE VIEW public.collaborator_training_status WITH (security_invoker = true) AS
SELECT t.id, t.collaborator_id, t.course_code, t.completed_on, t.expires_on,
       CASE WHEN t.expires_on IS NULL THEN 'sin_vencimiento'
            WHEN t.expires_on < current_date THEN 'vencida'
            WHEN t.expires_on <= current_date + coalesce((SELECT b.value::integer FROM public.business_parameters b
                                                           WHERE b.code = 'training_expiry_notice_days'), 30) THEN 'por_vencer'
            ELSE 'vigente' END AS status
  FROM public.collaborator_trainings t;

CREATE VIEW public.training_plan_item_status WITH (security_invoker = true) AS
SELECT i.id, i.plan_year, i.course_code, i.collaborator_id, i.planned_month,
       CASE WHEN i.collaborator_id IS NULL THEN NULL
            ELSE EXISTS (SELECT 1 FROM public.collaborator_trainings t
                          WHERE t.collaborator_id = i.collaborator_id AND t.course_code = i.course_code
                            AND extract(year FROM t.completed_on) = i.plan_year) END AS done
  FROM public.training_plan_items i;

-- 5) RLS, privilegios, bucket y auditoría (D3, D5) ----------------------------------------------------------------------
ALTER TABLE public.courses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.collaborator_trainings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.training_plans ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.training_plan_items ENABLE ROW LEVEL SECURITY;

CREATE POLICY courses_select ON public.courses FOR SELECT TO authenticated USING ((SELECT private.is_staff()));
CREATE POLICY courses_write ON public.courses FOR ALL TO authenticated
  USING ((SELECT private.has_permission('courses', 'write'))) WITH CHECK ((SELECT private.has_permission('courses', 'write')));

CREATE POLICY collaborator_trainings_select ON public.collaborator_trainings FOR SELECT TO authenticated
  USING (collaborator_id = (SELECT private.my_collaborator_id()) OR (SELECT private.is_admin()));
CREATE POLICY collaborator_trainings_write ON public.collaborator_trainings FOR ALL TO authenticated
  USING ((SELECT private.has_permission('courses', 'write'))) WITH CHECK ((SELECT private.has_permission('courses', 'write')));

CREATE POLICY training_plans_select ON public.training_plans FOR SELECT TO authenticated USING ((SELECT private.is_admin()));
CREATE POLICY training_plans_write ON public.training_plans FOR ALL TO authenticated
  USING ((SELECT private.has_permission('courses', 'write')) OR (SELECT private.has_permission('courses', 'approve')))
  WITH CHECK ((SELECT private.has_permission('courses', 'write')) OR (SELECT private.has_permission('courses', 'approve')));

CREATE POLICY training_plan_items_select ON public.training_plan_items FOR SELECT TO authenticated
  USING (collaborator_id = (SELECT private.my_collaborator_id()) OR (SELECT private.is_admin()));
CREATE POLICY training_plan_items_write ON public.training_plan_items FOR ALL TO authenticated
  USING ((SELECT private.has_permission('courses', 'write'))) WITH CHECK ((SELECT private.has_permission('courses', 'write')));

REVOKE ALL ON public.courses, public.collaborator_trainings, public.training_plans, public.training_plan_items,
  public.collaborator_training_status, public.training_plan_item_status FROM anon;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.courses, public.collaborator_trainings, public.training_plans,
  public.training_plan_items FROM authenticated;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['courses', 'collaborator_trainings', 'training_plans', 'training_plan_items'] LOOP
    EXECUTE format('CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.%I
                      FOR EACH ROW EXECUTE FUNCTION private.audit_row_change()', t);
  END LOOP;
END $$;

INSERT INTO storage.buckets (id, name, public) VALUES ('certificates', 'certificates', false) ON CONFLICT (id) DO NOTHING;
CREATE POLICY certificates_select ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'certificates'
         AND ((SELECT private.is_admin()) OR private.try_uuid(split_part(name, '/', 1)) = (SELECT private.my_collaborator_id())));
CREATE POLICY certificates_insert ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'certificates' AND (SELECT private.has_permission('courses', 'write')));
CREATE POLICY certificates_update ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'certificates' AND (SELECT private.has_permission('courses', 'write')))
  WITH CHECK (bucket_id = 'certificates' AND (SELECT private.has_permission('courses', 'write')));

-- 6) Verificación -------------------------------------------------------------------------------------------------------
DO $$
BEGIN
  ASSERT (SELECT array_agg(role_key) FROM public.role_permissions WHERE module_code = 'courses' AND action = 'approve')
       = ARRAY['direccion'], 'V1 solo Dirección autoriza el plan';
END $$;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP POLICY certificates_select ON storage.objects; DROP POLICY certificates_insert ON storage.objects;
--   DROP POLICY certificates_update ON storage.objects; DELETE FROM storage.buckets WHERE id = 'certificates';
--   DROP VIEW public.training_plan_item_status, public.collaborator_training_status;
--   DROP TABLE public.training_plan_items, public.training_plans, public.collaborator_trainings, public.courses;
--   DROP FUNCTION private.guard_training_plan_item(), private.guard_training_plan(), private.training_default_expiry();
--   DELETE FROM public.role_permissions WHERE module_code = 'courses' AND action = 'approve';
--   DELETE FROM public.module_actions WHERE module_code = 'courses' AND action = 'approve';
-- COMMIT;
