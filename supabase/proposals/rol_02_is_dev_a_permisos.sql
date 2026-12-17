-- rol_02_is_dev_a_permisos.sql  (APLICADO en avances-norm-db 2026-12-17; pruebas 18 a 55 en verde)
-- Paso 4 de §1.4, parte A: las 20 políticas y 5 funciones que todavía decidían con el rol grueso «dev» (is_dev) o con
-- is_planner pasan a permisos. El rol grueso y el sub-rol se retiran en las partes B (cuentas), C (front) y D (contraer).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Decisiones del usuario (17-dic):
--   • Permiso nuevo «Sistema · Configurar» (system:configure) para TI (Master Dev y Desarrollador) y Recursos Humanos:
--     catálogo de roles y permisos, módulos, liga puesto→rol, zonas y estados, orígenes de NC y procesos del SGI (junto con
--     la cabeza del área), archivos, ligas cuenta↔colaborador y cuenta↔contacto, y datos del perfil del cliente.
--   • Parámetros de negocio: cada área edita los suyos (RN-KPI-08): HSE (hse:write), Calidad (quality:write), Operaciones
--     (planning:write), Almacén (warehouse:write) y RH (hr:write). TI tiene todos esos permisos.
-- Protección (RN-CTA-05 y RN-PER-04): nadie cambia los permisos de su propio rol, y los de TI solo los cambia el Master Dev.
--
-- Sin cambio de quién: auditoría (audit:read, TI), tickets (tickets:manage, TI; el Master Dev sigue igual), nota semanal
-- (planning:write = planners y TI, igual que is_planner o dev), planear y registrar requisiciones (planners, coordinador de
-- palas y TI, ahora por su rol fino).
--
-- Pruebas: docker/local-db/tests/55_rol_02_is_dev_a_permisos.sql

BEGIN;

-- 1) Permiso nuevo -----------------------------------------------------------------------------------------------------
INSERT INTO public.app_modules (code, name, hub) VALUES ('system', 'Sistema', 'sis');
INSERT INTO public.module_actions (module_code, action, description)
VALUES ('system', 'configure', 'Configurar roles, permisos, catálogos del sistema y archivos');
INSERT INTO public.role_permissions (role_key, module_code, action) VALUES
  ('ti_lead', 'system', 'configure'), ('ti_dev', 'system', 'configure'), ('hr_admin', 'system', 'configure');

-- 2) Funciones nuevas ----------------------------------------------------------------------------------------------------
-- Parámetros de negocio: los edita el área dueña (RN-KPI-08)
CREATE FUNCTION private.can_write_parameter_area(p_area text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT CASE p_area
    WHEN 'HSE' THEN private.has_permission('hse', 'write')
    WHEN 'Calidad' THEN private.has_permission('quality', 'write')
    WHEN 'Operaciones' THEN private.has_permission('planning', 'write')
    WHEN 'Almacén' THEN private.has_permission('warehouse', 'write')
    WHEN 'Recursos Humanos' THEN private.has_permission('hr', 'write')
    ELSE false END
$$;
REVOKE ALL ON FUNCTION private.can_write_parameter_area(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.can_write_parameter_area(text) TO authenticated;

-- Catálogo de roles y permisos: nadie toca su propio rol; los roles de TI, solo el Master Dev
CREATE FUNCTION private.guard_role_catalog() RETURNS trigger
LANGUAGE plpgsql SET search_path TO '' AS $$
DECLARE
  v_col text := CASE TG_TABLE_NAME WHEN 'role_permissions' THEN 'role_key' ELSE 'key' END;
  v_keys text[];
  k text;
BEGIN
  IF current_user <> 'authenticated' OR (SELECT private.is_master_dev()) THEN
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
  END IF;
  v_keys := ARRAY[CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) ->> v_col END,
                  CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) ->> v_col END];
  FOREACH k IN ARRAY v_keys LOOP
    CONTINUE WHEN k IS NULL;
    IF k IN ('ti_lead', 'ti_dev') THEN
      RAISE EXCEPTION 'Los roles y permisos de TI solo los cambia el Master Dev (RN-PER-04)' USING ERRCODE = '42501';
    END IF;
    IF EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = (SELECT auth.uid()) AND ur.role_key = k) THEN
      RAISE EXCEPTION 'Nadie cambia los permisos de su propio rol (RN-CTA-05)' USING ERRCODE = '42501';
    END IF;
  END LOOP;
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END $$;
CREATE TRIGGER guard_role_catalog BEFORE INSERT OR UPDATE OR DELETE ON public.role_permissions
  FOR EACH ROW EXECUTE FUNCTION private.guard_role_catalog();
CREATE TRIGGER guard_role_catalog BEFORE INSERT OR UPDATE OR DELETE ON public.role_keys
  FOR EACH ROW EXECUTE FUNCTION private.guard_role_catalog();

-- 3) Las 20 políticas que decidían con el rol grueso «dev» ------------------------------------------------------------
ALTER POLICY "app_modules_write" ON public.app_modules
  USING ((SELECT private.has_permission('system'::text, 'configure'::text)))
  WITH CHECK ((SELECT private.has_permission('system'::text, 'configure'::text)));
ALTER POLICY "audit_logs_select_dev" ON public.audit_logs
  USING ((SELECT private.has_permission('audit'::text, 'read'::text)));
ALTER POLICY "business_parameters_write" ON public.business_parameters
  USING ((SELECT private.can_write_parameter_area(area)))
  WITH CHECK ((SELECT private.can_write_parameter_area(area)));
ALTER POLICY "job_position_roles_write" ON public.job_position_roles
  USING ((SELECT private.has_permission('system'::text, 'configure'::text)))
  WITH CHECK ((SELECT private.has_permission('system'::text, 'configure'::text)));
ALTER POLICY "module_actions_write" ON public.module_actions
  USING ((SELECT private.has_permission('system'::text, 'configure'::text)))
  WITH CHECK ((SELECT private.has_permission('system'::text, 'configure'::text)));
ALTER POLICY "mx_states_write" ON public.mx_states
  USING (((SELECT private.has_permission('system'::text, 'configure'::text)) OR ( SELECT private.has_role('hse'::text) AS has_role)))
  WITH CHECK (((SELECT private.has_permission('system'::text, 'configure'::text)) OR ( SELECT private.has_role('hse'::text) AS has_role)));
ALTER POLICY "nonconformity_origins_write" ON public.nonconformity_origins
  USING ((( SELECT private.is_document_area_head('calidad'::text) AS is_document_area_head) OR ( SELECT private.is_document_area_head('hse'::text) AS is_document_area_head) OR (SELECT private.has_permission('system'::text, 'configure'::text))))
  WITH CHECK ((( SELECT private.is_document_area_head('calidad'::text) AS is_document_area_head) OR ( SELECT private.is_document_area_head('hse'::text) AS is_document_area_head) OR (SELECT private.has_permission('system'::text, 'configure'::text))));
ALTER POLICY "operating_zones_write" ON public.operating_zones
  USING ((SELECT private.has_permission('system'::text, 'configure'::text)))
  WITH CHECK ((SELECT private.has_permission('system'::text, 'configure'::text)));
ALTER POLICY "role_keys_write" ON public.role_keys
  USING ((SELECT private.has_permission('system'::text, 'configure'::text)))
  WITH CHECK ((SELECT private.has_permission('system'::text, 'configure'::text)));
ALTER POLICY "role_permissions_write" ON public.role_permissions
  USING ((SELECT private.has_permission('system'::text, 'configure'::text)))
  WITH CHECK ((SELECT private.has_permission('system'::text, 'configure'::text)));
ALTER POLICY "sgi_processes_write" ON public.sgi_processes
  USING ((private.is_document_area_head(area) OR (SELECT private.has_permission('system'::text, 'configure'::text))))
  WITH CHECK ((private.is_document_area_head(area) OR (SELECT private.has_permission('system'::text, 'configure'::text))));
ALTER POLICY "stored_files_delete" ON public.stored_files
  USING ((SELECT private.has_permission('system'::text, 'configure'::text)));
ALTER POLICY "stored_files_select" ON public.stored_files
  USING (((uploaded_by = ( SELECT auth.uid() AS uid)) OR (SELECT private.has_permission('system'::text, 'configure'::text))));
ALTER POLICY "team_weekly_notes_insert" ON public.team_weekly_notes
  WITH CHECK ((SELECT private.has_permission('planning'::text, 'write'::text)));
ALTER POLICY "team_weekly_notes_update" ON public.team_weekly_notes
  USING ((SELECT private.has_permission('planning'::text, 'write'::text)))
  WITH CHECK ((SELECT private.has_permission('planning'::text, 'write'::text)));
ALTER POLICY "ticket_attachments_insert" ON public.ticket_attachments
  WITH CHECK ((private.is_staff() AND (created_by = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM tickets t
  WHERE ((t.id = ticket_attachments.ticket_id) AND ((SELECT private.has_permission('tickets'::text, 'manage'::text)) OR (t.status <> 'cerrado'::text))))) AND ((comment_id IS NULL) OR (EXISTS ( SELECT 1
   FROM ticket_comments c
  WHERE (c.id = ticket_attachments.comment_id))))));
ALTER POLICY "ticket_comments_insert" ON public.ticket_comments
  WITH CHECK ((private.is_staff() AND (author_id = ( SELECT auth.uid() AS uid)) AND ((NOT is_internal) OR (SELECT private.has_permission('tickets'::text, 'manage'::text))) AND (EXISTS ( SELECT 1
   FROM tickets t
  WHERE ((t.id = ticket_comments.ticket_id) AND ((SELECT private.has_permission('tickets'::text, 'manage'::text)) OR (t.status <> 'cerrado'::text)))))));
ALTER POLICY "ticket_comments_select" ON public.ticket_comments
  USING (((EXISTS ( SELECT 1
   FROM tickets t
  WHERE (t.id = ticket_comments.ticket_id))) AND ((NOT is_internal) OR (SELECT private.has_permission('tickets'::text, 'manage'::text)))));
ALTER POLICY "tickets_select" ON public.tickets
  USING ((private.is_master_dev() OR (reporter_id = ( SELECT auth.uid() AS uid)) OR ((SELECT private.has_permission('tickets'::text, 'manage'::text)) AND (assigned_to = ( SELECT auth.uid() AS uid)))));
ALTER POLICY "tickets_update" ON public.tickets
  USING ((private.is_master_dev() OR ((SELECT private.has_permission('tickets'::text, 'manage'::text)) AND (assigned_to = ( SELECT auth.uid() AS uid)))))
  WITH CHECK ((private.is_master_dev() OR ((SELECT private.has_permission('tickets'::text, 'manage'::text)) AND (assigned_to = ( SELECT auth.uid() AS uid)))));

-- 4) Funciones que usaban is_dev (asignar roles va en la parte B) ---------------------------------------------------
CREATE OR REPLACE FUNCTION private.guard_user_profile_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE
  master_email     constant text := 'enrique.hernandez@bo.vindgroup.com.mx';
  v_uid            uuid := (SELECT auth.uid());
  caller_is_master boolean := (lower(coalesce((SELECT auth.jwt() ->> 'email'), '')) = 'enrique.hernandez@bo.vindgroup.com.mx');
  -- Escritura directa por la API (PostgREST). Dentro de una función SECURITY DEFINER current_user es su dueño.
  v_api            boolean := (current_user IN ('authenticated', 'anon'));
BEGIN
  -- (1) Protección del Master Dev: solo él puede modificar su propia fila desde una sesión autenticada.
  IF v_uid IS NOT NULL
     AND lower(coalesce(OLD.email, '')) = master_email
     AND NOT caller_is_master
  THEN
    RAISE EXCEPTION 'No tienes permisos para modificar el perfil del Master Dev'
      USING ERRCODE = '42501';
  END IF;

  -- (N) Activar/desactivar ya no existe para ningún rol (incluido el Master Dev). Solo service role / SQL.
  IF v_uid IS NOT NULL AND OLD.is_active IS DISTINCT FROM NEW.is_active THEN
    RAISE EXCEPTION 'Activar o desactivar cuentas no esta permitido'
      USING ERRCODE = '42501';
  END IF;

  -- (2) Escritura directa de un no-dev: solo campos no protegidos (is_active ya quedó cubierto arriba).
  IF v_uid IS NOT NULL
     AND v_api
     AND NOT (SELECT private.has_permission('system', 'configure'))  -- rol_02: TI y RH
  THEN
    IF (to_jsonb(NEW) - ARRAY['full_name', 'email', 'avatar_url', 'updated_at']::text[])
       IS DISTINCT FROM
       (to_jsonb(OLD) - ARRAY['full_name', 'email', 'avatar_url', 'updated_at']::text[])
    THEN
      RAISE EXCEPTION 'Only active dev users may change protected profile fields'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION private.guard_collaborator_user_id()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
  IF NEW.user_id IS DISTINCT FROM (CASE WHEN TG_OP = 'UPDATE' THEN OLD.user_id END)
     AND current_user = 'authenticated' AND NOT (SELECT private.has_permission('system', 'configure')) THEN  -- rol_02
    RAISE EXCEPTION 'Solo TI y Recursos Humanos ligan una cuenta con un colaborador' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $function$;

CREATE OR REPLACE FUNCTION private.guard_contact_user_id()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
  IF NEW.user_id IS DISTINCT FROM (CASE WHEN TG_OP = 'UPDATE' THEN OLD.user_id END) THEN
    IF current_user = 'authenticated' AND NOT (SELECT private.has_permission('system', 'configure')) THEN  -- rol_02
      RAISE EXCEPTION 'Solo TI y Recursos Humanos ligan una cuenta con un contacto del cliente' USING ERRCODE = '42501';
    END IF;
    IF NEW.user_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM public.user_roles ur WHERE ur.user_id = NEW.user_id AND ur.role_key = 'client') THEN
      RAISE EXCEPTION 'Al contacto solo se liga una cuenta con rol cliente' USING ERRCODE = '23514';
    END IF;
  END IF;
  RETURN NEW;
END $function$;

CREATE OR REPLACE FUNCTION private.can_plan()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT private.has_role('planner_palas') OR private.has_role('planner_mtto') OR private.has_role('coord_palas') OR private.has_role('ti_lead') OR private.has_role('ti_dev');  -- rol_02: TI por su rol, ya no por el rol grueso
$function$;

CREATE OR REPLACE FUNCTION private.can_register_requisition()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT private.has_role('planner_palas') OR private.has_role('planner_mtto') OR private.has_role('ti_lead') OR private.has_role('ti_dev');  -- rol_02
$function$;

-- 5) Seguro -----------------------------------------------------------------------------------------------------------
DO $$ BEGIN
  -- is_planner sale del rol fino (planner_palas, planner_mtto), no del rol grueso: reabrir el semanal sigue igual
  ASSERT NOT EXISTS (SELECT 1 FROM pg_policies WHERE coalesce(qual, '') || coalesce(with_check, '') ~ 'is_dev\('),
         'rol_02: quedó una política con is_dev';
  ASSERT (SELECT array_agg(p.proname::text ORDER BY p.proname) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE n.nspname IN ('public', 'private') AND p.prosrc ~ 'is_dev\(' AND p.proname <> 'is_dev') = ARRAY['update_user_role'],
         'rol_02: solo update_user_role (parte B) debe seguir con is_dev';
END $$;

COMMIT;

-- Reversa (solo Docker): volver a poner private.is_dev() (y is_planner() en la nota semanal) en las 20 políticas y las 5
-- funciones (definiciones previas en los borradores que las crearon), borrar el disparador guard_role_catalog, las funciones
-- can_write_parameter_area y guard_role_catalog, y el permiso system:configure con su módulo.
