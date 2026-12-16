-- Pruebas de supabase/proposals/per_01_permisos_validados.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/per_01_permisos_validados.sql; sed '' docker/local-db/tests/44_per_01_permisos_validados.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/44_per_01_permisos_validados.sql
-- DEV = TI · KEVIN pasa a Recursos Humanos · ANNY pasa a Dirección · OTRO = el otro supervisor · FER = técnico

BEGIN;

SELECT set_config('t.kevin', '02943747-e646-4f85-9513-79b789b53c7b', true),
       set_config('t.anny', '77443e72-4006-4a46-97b6-67c015761db9', true),
       set_config('t.otro', '20b49c06-89d3-41ce-b028-42b16fc960e3', true),
       set_config('t.fer', '5f4615a4-c138-49ba-9485-710f46b6fdc8', true);

-- T1 catálogo: acción nueva, permisos del Excel y nombre del rol -------------------------------------------------------------
DO $$
DECLARE has boolean;
BEGIN
  ASSERT EXISTS (SELECT 1 FROM public.module_actions WHERE module_code = 'vehicles' AND action = 'write'), 'T1 falta vehicles:write';
  FOR has IN SELECT x.esperado = EXISTS (SELECT 1 FROM public.role_permissions p WHERE p.role_key = x.rol AND p.module_code = x.modulo AND p.action = x.accion)
               FROM (VALUES
                 ('comercial', 'projects', 'write', true), ('ti_lead', 'repair_reviews', 'read_published', true),
                 ('client', 'repair_reviews', 'read_published', true), ('ti_dev', 'repair_reviews', 'approve', false),
                 ('ti_lead', 'repair_reviews', 'approve', true), ('planner_mtto', 'catalogs:materiales', 'write', true),
                 ('coord_palas', 'catalogs:servicios', 'write', true), ('gestor_doc', 'vehicles', 'write', true),
                 ('gestor_doc', 'vehicles', 'read', true), ('hr_admin', 'vehicles', 'write', false),
                 ('repairer', 'courses', 'read', false), ('auxiliar', 'courses', 'read', false),
                 ('hse_aux', 'equipment', 'write', false), ('hse_aux', 'equipment', 'read', true),
                 ('supervisor', 'leave', 'write', true), ('hr_admin', 'staffing', 'approve', true),
                 ('hr_admin', 'courses', 'approve', true), ('direccion', 'staffing', 'approve', true),
                 ('quality', 'hse', 'read', false)) x(rol, modulo, accion, esperado) LOOP
    ASSERT has, 'T1 un permiso no quedó como dice el Excel';
  END LOOP;
  ASSERT (SELECT name FROM public.role_keys WHERE key = 'auxiliar') = 'Auxiliar de reparación de palas', 'T1 nombre del rol auxiliar';
END $$;

-- T2 puestos: los nuevos existen y cada puesto sugiere el rol del Excel ---------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.job_positions WHERE company = 'VND GROUP' AND company_id IS NOT NULL
            AND name IN ('DIRECTOR QHSE', 'AUXILIAR DE COORDINADOR DE PALAS', 'AUXILIAR DE REPARACION DE PALAS', 'DIRECCION')) = 4,
         'T2 faltan los puestos nuevos (o su empresa)';
  ASSERT (SELECT count(*) FROM public.job_position_roles) = 17, 'T2 deben quedar 17 puestos con rol sugerido';
  ASSERT (SELECT r.role_key FROM public.job_position_roles r JOIN public.job_positions jp ON jp.id = r.job_position_id
           WHERE jp.name = 'DIRECTOR QHSE') = 'quality', 'T2 DIRECTOR QHSE no sugiere Calidad';
  ASSERT (SELECT r.role_key FROM public.job_position_roles r JOIN public.job_positions jp ON jp.id = r.job_position_id
           WHERE jp.name = 'DIRECCION') = 'comercial', 'T2 DIRECCION no sugiere Gestor comercial';
  ASSERT NOT EXISTS (SELECT 1 FROM public.job_position_roles r JOIN public.job_positions jp ON jp.id = r.job_position_id
                      WHERE jp.name IN ('TECNICO DE MANTENIMIENTO-VISUS', 'COORDINADOR DE CALIDAD', 'INSTRUCTOR', 'PLANEACION Y DESARROLLO')),
         'T2 un puesto que ya no existe sigue sugiriendo rol';
END $$;

-- Preparación: TI deja a KEVIN en Recursos Humanos y a ANNY en Dirección; una requisición y dos planes pendientes
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  PERFORM public.set_user_role_key(current_setting('t.kevin')::uuid, 'hr_admin');
  PERFORM public.set_user_role_key(current_setting('t.anny')::uuid, 'direccion');
END $$;
RESET ROLE;
DO $$
DECLARE r1 uuid; r2 uuid;
BEGIN
  INSERT INTO public.staffing_requests (requested_by, job_position_id, department_code)
  VALUES ((SELECT id FROM public.collaborators WHERE is_active ORDER BY id LIMIT 1),
          (SELECT id FROM public.job_positions WHERE name = 'SUPERVISOR DE OPERACIONES'), 'operaciones') RETURNING id INTO r1;
  INSERT INTO public.staffing_requests (requested_by, job_position_id, department_code)
  VALUES ((SELECT id FROM public.collaborators WHERE is_active ORDER BY id LIMIT 1),
          (SELECT id FROM public.job_positions WHERE name = 'SUPERVISOR DE OPERACIONES'), 'operaciones') RETURNING id INTO r2;
  PERFORM set_config('t.req1', r1::text, true), set_config('t.req2', r2::text, true);
  INSERT INTO public.training_plans (plan_year) VALUES (2098), (2099);
END $$;

-- T3 RN-RH-14: RH registra lo que Dirección autorizó, con comentario obligatorio --------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN UPDATE public.staffing_requests SET status = 'AUTORIZADA' WHERE id = current_setting('t.req1')::uuid;
    ASSERT false, 'T3 RH autorizó sin decir cómo autorizó Dirección';
  EXCEPTION WHEN check_violation THEN NULL; END;
  UPDATE public.staffing_requests SET status = 'AUTORIZADA', decision_comment = 'Autorizó Dirección en reunión del 16-dic'
   WHERE id = current_setting('t.req1')::uuid;
  ASSERT FOUND, 'T3 RH no pudo registrar la autorización';
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT decided_by FROM public.staffing_requests WHERE id = current_setting('t.req1')::uuid) = current_setting('t.kevin')::uuid,
         'T3 no quedó quién registró la decisión';
END $$;

-- Dirección decide sin comentario
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  UPDATE public.staffing_requests SET status = 'RECHAZADA' WHERE id = current_setting('t.req2')::uuid;
  ASSERT FOUND, 'T3 Dirección no pudo decidir sin comentario';
  -- T4 RN-RH-15 (Dirección): autoriza el plan anual sin comentario
  UPDATE public.training_plans SET approved_at = now() WHERE plan_year = 2098;
  ASSERT FOUND, 'T4 Dirección no pudo autorizar el plan';
END $$;
RESET ROLE;

-- T4 RN-RH-15 (RH): registra la autorización del plan anual con comentario obligatorio ----------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN UPDATE public.training_plans SET approved_at = now() WHERE plan_year = 2099;
    ASSERT false, 'T4 RH autorizó el plan sin comentario';
  EXCEPTION WHEN check_violation THEN NULL; END;
  UPDATE public.training_plans SET approved_at = now(), approval_comment = 'Autorizó Dirección en reunión del 16-dic' WHERE plan_year = 2099;
  ASSERT FOUND, 'T4 RH no pudo registrar la autorización del plan';
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT approved_by FROM public.training_plans WHERE plan_year = 2099) = current_setting('t.kevin')::uuid, 'T4 no quedó quién registró el plan';
END $$;

-- T5 los permisos nuevos llegan a has_permission -------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"20b49c06-89d3-41ce-b028-42b16fc960e3","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT private.has_permission('leave', 'write'), 'T5 el supervisor no captura vacaciones';
  ASSERT private.has_permission('staffing', 'read'), 'T5 el supervisor no consulta requisiciones';
  ASSERT NOT private.has_permission('staffing', 'approve'), 'T5 el supervisor autoriza requisiciones';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT NOT private.has_permission('courses', 'read'), 'T5 el técnico sigue viendo Capacitación';
  ASSERT private.has_permission('repair_reviews', 'read_published'), 'T5 el técnico no ve las reparaciones publicadas';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de per_01 (permisos validados) pasaron' AS resultado;

ROLLBACK;
