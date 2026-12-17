-- per_08_lecturas_resto_y_cuentas.sql  (APLICADO en avances-norm-db 2026-12-16; pruebas 18 a 51 en verde)
-- Paso 3 de §1.4, partes E3–E6 y F: lo que quedaba leyendo con «cualquier persona del personal» (is_staff) o «cualquier
-- gerencia» (is_admin), fuera de la plataforma de inspección con dron (per_09).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Fuentes validadas: Excel de permisos (16-dic), RN-PER-05, RN-RH-06 y RN-RH-11, RN-VEH-01 (quién asigna vehículos), RN-SRV-04
-- (accesos), RN-CTA-03 y RN-PER-04 (usuarios), RN-CAL-07 (calificación del cliente) y la pregunta 8 de la app (reabre el
-- coordinador de palas).
--
-- Qué cambia:
--   E3 Catálogos de referencia: siguen para todo el personal (la app y casi todas las pantallas los usan; nada sensible).
--      Excepción: los contactos de clientes (nombres, correos y teléfonos) los leen quien consulta Clientes, quien registra la
--      validación del cliente en una NC (Calidad y HSE, RN-HSE-08) y el propio contacto.
--   E4 Personas: colaboradores, puestos y departamentos siguen como directorio para todo el personal (RN-RH-06: el front solo
--      usa id y nombre; el expediente ya va aparte desde rh_07).
--   E5 Vehículos: «Vehículos · Consultar» y quien asigna vehículos (planners y supervisor); el equipo ve su camioneta.
--   E6 Registros propios de RH (capacitación, plan de cursos, equipo, uniformes, vacaciones): los propios, el jefe directo en
--      vacaciones y quien tiene el permiso del módulo. Calendario SST: HSE y el responsable del evento. Saldo de vacaciones:
--      el propio, el jefe y quien consulta vacaciones. Incidentes: solo quien consulta HSE.
--      Documentos del SGI: siguen para todo el personal (los procedimientos vigentes son de todos).
--   F Cuentas: cada quien ve la suya; las listas de personal y clientes, quien gestiona usuarios (RH y TI), quien administra
--      accesos a inspecciones o quien audita (private.can_read_people). Invitar personal y editar cuentas: RH y TI.
--      Calificaciones del cliente: Calidad y el propio contacto.
--   Archivos de la app (fotos de campo y firmas): el equipo, o el proyecto visible (per_07) con reportes o reparaciones.
--   Daño finalizado: lo edita solo quien lo puede reabrir (coordinador de palas y TI); antes, cualquier gerencia.
--   Accesos de técnicos (RN-SRV-04): leen el Gestor documental, HSE y las coordinadoras y planners; antes, cualquier gerencia.
--   Informes de servicio: ya no basta con ser gerencia.
--
-- Pruebas: docker/local-db/tests/51_per_08_lecturas_resto_y_cuentas.sql

BEGIN;

-- 1) Quién ve listas de personas ---------------------------------------------------------------------------------------
CREATE FUNCTION private.can_read_people() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT (SELECT private.has_permission('users', 'create')) OR (SELECT private.has_permission('users', 'assign_role'))
      OR (SELECT private.has_permission('users', 'change_email')) OR (SELECT private.has_permission('users', 'delete'))
      OR (SELECT private.has_permission('inspections', 'write'))   -- administra el acceso a los proyectos de inspección
      OR (SELECT private.has_permission('audit', 'read'))
$$;
REVOKE ALL ON FUNCTION private.can_read_people() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.can_read_people() TO authenticated;

-- 2) (sin datos nuevos: los permisos ya existen) ----------------------------------------------------------------------------

-- 3) Políticas --------------------------------------------------------------------------------------------------------
-- E3 Contactos de clientes: quien consulta Clientes (TI, planners, supervisor), quien registra la validación del cliente
--    en una NC (Calidad y HSE, RN-HSE-08) y el propio contacto
ALTER POLICY "company_contacts_select" ON public.company_contacts
  USING ((SELECT private.has_permission('catalogs:clientes'::text, 'read'::text)) OR (SELECT private.has_permission('quality'::text, 'write'::text)) OR (SELECT private.has_permission('hse'::text, 'write'::text)) OR user_id = (SELECT auth.uid()));

-- E5 Vehículos: «Vehículos · Consultar» y quien asigna (planners y supervisor, RN-VEH-01); el equipo ve su camioneta
ALTER POLICY "vehicle_models_select" ON public.vehicle_models
  USING (((SELECT private.has_permission('vehicles'::text, 'read'::text)) OR (SELECT private.can_assign_vehicles())));
ALTER POLICY "vehicle_documents_select" ON public.vehicle_documents
  USING (((SELECT private.has_permission('vehicles'::text, 'read'::text)) OR (SELECT private.can_assign_vehicles())));
ALTER POLICY "vehicle_insurance_policies_select" ON public.vehicle_insurance_policies
  USING (((SELECT private.has_permission('vehicles'::text, 'read'::text)) OR (SELECT private.can_assign_vehicles())));
ALTER POLICY "vehicle_services_select" ON public.vehicle_services
  USING (((SELECT private.has_permission('vehicles'::text, 'read'::text)) OR (SELECT private.can_assign_vehicles())));
ALTER POLICY "vehicles_select" ON public.vehicles
  USING (((SELECT private.has_permission('vehicles'::text, 'read'::text)) OR (SELECT private.can_assign_vehicles())) OR EXISTS (SELECT 1 FROM public.vehicle_assignments va WHERE va.vehicle_id = vehicles.id AND private.is_team_member(va.team_id)));
ALTER POLICY "vehicle_assignments_select" ON public.vehicle_assignments
  USING (((SELECT private.has_permission('vehicles'::text, 'read'::text)) OR (SELECT private.can_assign_vehicles())) OR private.is_team_member(team_id));
ALTER POLICY "stored_files_select_vehicle_files" ON public.stored_files
  USING (bucket = 'vehicle-files'::text AND (((SELECT private.has_permission('vehicles'::text, 'read'::text)) OR (SELECT private.can_assign_vehicles())) OR (SELECT private.can_load_vehicle_documents())));
ALTER POLICY "vehicle_files_select" ON storage.objects
  USING (bucket_id = 'vehicle-files'::text AND (((SELECT private.has_permission('vehicles'::text, 'read'::text)) OR (SELECT private.can_assign_vehicles())) OR (SELECT private.can_load_vehicle_documents())));

-- E6 Registros propios de RH: los propios y quien tiene el permiso del módulo; Calendario SST: HSE y el responsable
ALTER POLICY "collaborator_trainings_select" ON public.collaborator_trainings
  USING (collaborator_id = (SELECT private.my_collaborator_id()) OR (SELECT private.has_permission('courses'::text, 'read'::text)));
ALTER POLICY "training_plan_items_select" ON public.training_plan_items
  USING (collaborator_id = (SELECT private.my_collaborator_id()) OR (SELECT private.has_permission('courses'::text, 'read'::text)));
ALTER POLICY "training_plans_select" ON public.training_plans
  USING ((SELECT private.has_permission('courses'::text, 'read'::text)));
ALTER POLICY "equipment_assignments_select" ON public.equipment_assignments
  USING (collaborator_id = (SELECT private.my_collaborator_id()) OR (SELECT private.has_permission('equipment'::text, 'read'::text)));
ALTER POLICY "uniform_deliveries_select" ON public.uniform_deliveries
  USING (collaborator_id = (SELECT private.my_collaborator_id()) OR (SELECT private.has_permission('equipment'::text, 'read'::text)));
ALTER POLICY "leave_requests_select" ON public.leave_requests
  USING (collaborator_id = (SELECT private.my_collaborator_id()) OR (SELECT private.has_permission('leave'::text, 'read'::text)) OR EXISTS (SELECT 1 FROM public.collaborators c WHERE c.id = leave_requests.collaborator_id AND c.manager_id = (SELECT private.my_collaborator_id())));
ALTER POLICY "certificates_select" ON storage.objects
  USING (bucket_id = 'certificates'::text AND (private.try_uuid(split_part(name, '/'::text, 1)) = (SELECT private.my_collaborator_id()) OR (SELECT private.has_permission('courses'::text, 'read'::text))));
ALTER POLICY "sst_calendar_events_select" ON public.sst_calendar_events
  USING ((SELECT private.has_permission('hse'::text, 'read'::text)) OR responsible_id = (SELECT private.my_collaborator_id()));

-- Archivos de la app (fotos de campo y firmas): el equipo, o el proyecto visible con reportes o reparaciones (per_07)
ALTER POLICY "app_files_select" ON storage.objects
  USING (bucket_id = ANY (ARRAY['field-photos'::text, 'signatures'::text]) AND (private.is_project_team_member(private.try_uuid(split_part(name, '/'::text, 1))) OR (private.try_uuid(split_part(name, '/'::text, 1)) IN (SELECT private.visible_project_ids()) AND ((SELECT private.has_permission('field_reports'::text, 'read'::text)) OR (SELECT private.has_permission('repairs'::text, 'capture'::text)) OR (SELECT private.has_permission('repair_reviews'::text, 'approve'::text))))));

-- F Cuentas: cada quien la suya; las listas, quien gestiona usuarios (RH y TI), administra accesos a inspecciones o audita
ALTER POLICY "staff_select" ON public.staff_members
  USING (user_id = (SELECT auth.uid()) OR (SELECT private.can_read_people()));
ALTER POLICY "staff_update" ON public.staff_members
  USING (user_id = (SELECT auth.uid()) OR (SELECT private.has_permission('users'::text, 'assign_role'::text)))
  WITH CHECK (user_id = (SELECT auth.uid()) OR (SELECT private.has_permission('users'::text, 'assign_role'::text)));
ALTER POLICY "profiles_select" ON public.user_profiles
  USING (id = (SELECT auth.uid()) OR (SELECT private.can_read_people()));
ALTER POLICY "profiles_update" ON public.user_profiles
  USING (id = (SELECT auth.uid()) OR (SELECT private.has_permission('users'::text, 'assign_role'::text)))
  WITH CHECK (id = (SELECT auth.uid()) OR (SELECT private.has_permission('users'::text, 'assign_role'::text)));
ALTER POLICY "user_roles_select" ON public.user_roles
  USING (user_id = (SELECT auth.uid()) OR (SELECT private.can_read_people()));
ALTER POLICY "user_modules_select" ON public.user_modules
  USING (user_id = (SELECT auth.uid()) OR (SELECT private.can_read_people()));
ALTER POLICY "user_modules_admin_write" ON public.user_modules
  USING ((SELECT private.has_permission('users'::text, 'assign_role'::text)))
  WITH CHECK ((SELECT private.has_permission('users'::text, 'assign_role'::text)));
ALTER POLICY "staff_inv_select" ON public.staff_invitations
  USING ((SELECT private.has_permission('users'::text, 'create'::text)));
ALTER POLICY "staff_inv_insert" ON public.staff_invitations
  WITH CHECK ((SELECT private.has_permission('users'::text, 'create'::text)));
ALTER POLICY "service_ratings_select" ON public.service_ratings
  USING ((SELECT private.has_permission('quality'::text, 'read'::text)) OR rated_by = (SELECT private.client_contact_id()));

-- 4) Funciones que decidían con «cualquier gerencia» (is_admin) -------------------------------------------------------
CREATE OR REPLACE FUNCTION private.guard_staff_invitation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  master_email     constant text := 'enrique.hernandez@bo.vindgroup.com.mx';
  caller_is_master boolean := (lower(coalesce((SELECT auth.jwt() ->> 'email'), '')) = master_email);
BEGIN
  NEW.email      := lower(btrim(NEW.email));
  NEW.full_name  := btrim(NEW.full_name);
  NEW.invited_by := (SELECT auth.uid());           -- no se acepta un invited_by enviado por el cliente
  NEW.accepted_at := NULL;
  NEW.accepted_user_id := NULL;

  -- per_08: invitar personal es dar de alta un acceso (users:create, RH y TI; RN-CTA-03)
  IF NOT caller_is_master AND NOT (SELECT private.has_permission('users', 'create')) THEN
    RAISE EXCEPTION 'Solo Recursos Humanos y TI registran personal' USING ERRCODE = '42501';
  END IF;
  IF NEW.role::text = 'dev' AND NOT caller_is_master THEN
    RAISE EXCEPTION 'Solo % puede registrar el rol dev', master_email USING ERRCODE = '42501';
  END IF;
  IF NEW.email = master_email THEN
    RAISE EXCEPTION 'Ese correo esta reservado para el Master Dev' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM auth.users AS u WHERE lower(u.email) = NEW.email) THEN
    RAISE EXCEPTION 'Ese correo ya tiene cuenta; cambia su rol desde la lista' USING ERRCODE = '23505';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION private.can_read_incidents()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT private.has_permission('hse', 'read')  -- per_08: sin «cualquier gerencia»;
$function$;

CREATE OR REPLACE FUNCTION public.vacation_balance(p_collaborator uuid)
 RETURNS TABLE(service_years integer, entitled_days integer, used_days integer, available_days integer)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  SELECT sp.service_years, private.vacation_days_entitled(sp.service_years),
         private.vacation_days_used(c.id, sp.period_start, NULL),
         private.vacation_days_entitled(sp.service_years) - private.vacation_days_used(c.id, sp.period_start, NULL)
    FROM public.collaborators c CROSS JOIN LATERAL private.service_period(c.hire_date, current_date) sp
   WHERE c.id = p_collaborator AND c.hire_date IS NOT NULL
     AND (c.id = (SELECT private.my_collaborator_id()) OR c.manager_id = (SELECT private.my_collaborator_id())
          OR (SELECT private.has_permission('leave', 'read')));  -- per_08: RH y quien consulta vacaciones
$function$;

CREATE OR REPLACE FUNCTION private.repair_damage_finalize()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
  IF TG_OP = 'UPDATE' AND OLD.status = 'finalizado' AND current_user = 'authenticated'
     AND NOT (SELECT private.has_permission('repair_reviews', 'reopen')) THEN  -- per_08: solo quien reabre (coordinador de palas y TI)
    RAISE EXCEPTION 'El daño está finalizado y no admite cambios' USING ERRCODE = '42501';
  END IF;
  IF NEW.status = 'finalizado' AND (TG_OP = 'INSERT' OR OLD.status IS DISTINCT FROM 'finalizado') THEN
    NEW.finalized_at := coalesce(NEW.finalized_at, now());
    NEW.finalized_by := coalesce(NEW.finalized_by,
                                 (SELECT c.id FROM public.collaborators c WHERE c.user_id = (SELECT auth.uid())));
  ELSIF NEW.status IS DISTINCT FROM 'finalizado' THEN
    NEW.finalized_at := NULL;
    NEW.finalized_by := NULL;
  END IF;
  RETURN NEW;
END $function$;

CREATE OR REPLACE FUNCTION private.guard_finalized_damage_children()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
  IF NEW.damage_id IS NOT NULL AND current_user = 'authenticated' AND NOT (SELECT private.has_permission('repair_reviews', 'reopen'))  -- per_08
     AND EXISTS (SELECT 1 FROM public.repair_damages d WHERE d.id = NEW.damage_id AND d.status = 'finalizado') THEN
    RAISE EXCEPTION 'El daño está finalizado y no admite cambios' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $function$;

CREATE OR REPLACE FUNCTION private.can_read_report_of(p_project uuid, p_report uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  -- per_08: sin «cualquier gerencia»; leen el equipo, quien administra proyectos, Calidad, quien revisa y el cliente lo aceptado
  SELECT private.is_project_team_member(p_project)
      OR private.can_access_registry('proyectos') OR private.has_permission('quality', 'read')
      OR private.has_permission('repair_reviews', 'approve')
      OR (private.is_project_client(p_project)
          AND EXISTS (SELECT 1 FROM public.service_report_versions v WHERE v.report_id = p_report AND v.status = 'ACEPTADO'));
$function$;

CREATE OR REPLACE FUNCTION private.can_read_access()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  -- per_08 (RN-SRV-04): gestiona el Gestor documental; consultan HSE y las coordinadoras y planners (proyectos e inspecciones)
  SELECT private.has_permission('documents', 'read') OR private.has_permission('hse', 'read')
      OR private.has_permission('projects', 'write') OR private.has_permission('inspections', 'write');
$function$;

-- 5) Seguro -----------------------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM pg_policies WHERE ((schemaname = 'public' AND tablename IN ('company_contacts', 'vehicles', 'vehicle_models', 'vehicle_documents', 'vehicle_insurance_policies', 'vehicle_services', 'vehicle_assignments', 'collaborator_trainings', 'training_plan_items', 'training_plans', 'equipment_assignments', 'uniform_deliveries', 'leave_requests', 'sst_calendar_events', 'staff_members', 'user_profiles', 'user_roles', 'user_modules', 'staff_invitations', 'service_ratings'))
                        OR (schemaname = 'storage' AND policyname IN ('vehicle_files_select', 'certificates_select', 'app_files_select')))
                       AND cmd <> 'INSERT'   -- pedir uno mismo (vacaciones) sigue siendo de todo el personal
                       AND coalesce(qual, '') || coalesce(with_check, '') ~ '(is_staff|is_admin)\('),
         'per_08: quedó una lectura o edición con is_staff o is_admin';
  ASSERT NOT EXISTS (SELECT 1 FROM pg_proc WHERE proname IN ('guard_staff_invitation', 'can_read_incidents', 'vacation_balance',
                       'repair_damage_finalize', 'guard_finalized_damage_children', 'can_read_report_of', 'can_read_access')
                       AND prosrc ~ 'is_admin\('), 'per_08: quedó una función con is_admin';
END $$;

COMMIT;

-- Reversa (solo Docker): volver a poner is_staff()/is_admin() en las políticas y funciones (definiciones previas en el
-- historial de git de los borradores que las crearon) y borrar private.can_read_people().
