-- Pruebas de supabase/proposals/base_03_roles_nuevos.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/base_03_roles_nuevos.sql; sed '' docker/local-db/tests/25_base_03_roles_nuevos.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/25_base_03_roles_nuevos.sql
-- DEV = dev.local asigna · ANNY pasa a Dirección · KEVIN pasa a Almacén · PRUEBA pasa a Auxiliar de seguridad · FER = técnico

BEGIN;

SELECT set_config('t.prueba', (SELECT user_id::text FROM public.staff_members WHERE email = 'prueba.nuevo@example.com'), true),
       set_config('t.colab', (SELECT collaborator_id::text FROM public.collaborator_identity ORDER BY collaborator_id LIMIT 1), true),
       set_config('t.fer', (SELECT id::text FROM public.collaborators WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8'), true),
       set_config('t.puesto', (SELECT job_position_id::text FROM public.collaborators WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8'), true);

-- T1 catálogo, puestos y CHECK ----------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.role_keys WHERE key IN ('direccion', 'almacen', 'hse_aux')) = 3, 'T1 faltan roles';
  ASSERT (SELECT r.role_key FROM public.job_position_roles r JOIN public.job_positions j ON j.id = r.job_position_id
           WHERE upper(j.name) = 'ENCARGADO DE ALMACEN') = 'almacen', 'T1 el encargado de almacén no sugiere Almacén';
  -- per_01 (16-dic): solo AUXILIAR QHS sugiere hse_aux (SOPORTE TECNICO DE QHSE ya no existe)
  ASSERT (SELECT r.role_key FROM public.job_position_roles r JOIN public.job_positions j ON j.id = r.job_position_id
           WHERE upper(j.name) = 'AUXILIAR QHS') = 'hse_aux', 'T1 el auxiliar de QHSE no sugiere hse_aux';
  BEGIN UPDATE public.job_position_roles SET role_key = 'ti_dev' WHERE role_key = 'almacen'; ASSERT false, 'T1 un puesto dio rol de TI';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.job_position_roles SET role_key = 'client' WHERE role_key = 'almacen'; ASSERT false, 'T1 un puesto dio rol de cliente';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.job_position_roles SET role_key = 'no_existe' WHERE role_key = 'almacen'; ASSERT false, 'T1 un puesto dio un rol inexistente';
  EXCEPTION WHEN foreign_key_violation THEN NULL; END;
END $$;

-- T2 TI asigna los roles nuevos; user_roles los sigue ----------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  PERFORM public.set_user_role_key('77443e72-4006-4a46-97b6-67c015761db9', 'direccion');
  PERFORM public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'almacen');
  PERFORM public.set_user_role_key(current_setting('t.prueba')::uuid, 'hse_aux');
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT array_agg(role_key) FROM public.user_roles WHERE user_id = '77443e72-4006-4a46-97b6-67c015761db9') = ARRAY['direccion'],
         'T2 no quedó Dirección';
  ASSERT (SELECT array_agg(role_key) FROM public.user_roles WHERE user_id = '02943747-e646-4f85-9513-79b789b53c7b') = ARRAY['almacen'],
         'T2 user_roles no siguió a Almacén';
  ASSERT (SELECT role::text || '/' || sub_role::text FROM public.staff_members WHERE user_id = current_setting('t.prueba')::uuid)
       = 'management/administrative', 'T2 el rol grueso de hse_aux no es el esperado';
END $$;

-- T3 un técnico no asigna roles -------------------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN PERFORM public.set_user_role_key('5f4615a4-c138-49ba-9485-710f46b6fdc8', 'direccion'); ASSERT false, 'T3 un técnico se dio Dirección';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  -- y pide una requisición a su nombre para que Dirección la autorice
  INSERT INTO public.staffing_requests (requested_by, job_position_id, department_code)
  VALUES (current_setting('t.fer')::uuid, current_setting('t.puesto')::uuid, 'operaciones');
END $$;
RESET ROLE;

-- T4 Dirección: lee datos personales y autoriza requisiciones, pero no escribe datos personales -------------------------
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ DECLARE r jsonb; n int; BEGIN
  r := public.get_collaborator_personal_record(current_setting('t.colab')::uuid);
  ASSERT r -> 'identity' IS NOT NULL, 'T4 Dirección no abre el expediente';
  UPDATE public.staffing_requests SET status = 'AUTORIZADA' WHERE requested_by = current_setting('t.fer')::uuid; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, 'T4 Dirección no autorizó la requisición';
  BEGIN INSERT INTO public.collaborator_consents (collaborator_id, consent_type, granted_on)
        VALUES (current_setting('t.colab')::uuid, 'datos_personales', current_date);
    ASSERT false, 'T4 Dirección escribió datos personales';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T5 Almacén y Auxiliar de seguridad tienen sus permisos y no los de otros ----------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT private.has_permission('catalogs:materiales', 'write'), 'T5 Almacén no escribe materiales';
  ASSERT NOT private.has_permission('personal_data', 'read'), 'T5 Almacén lee datos personales';
  ASSERT NOT private.has_permission('staffing', 'approve'), 'T5 Almacén autoriza requisiciones';
  ASSERT (SELECT count(*) FROM public.collaborator_identity) = 0, 'T5 Almacén ve CURP';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', json_build_object('sub', current_setting('t.prueba'), 'email', 'prueba.nuevo@example.com', 'role', 'authenticated')::text, true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT private.has_permission('hse', 'write'), 'T5 el auxiliar de seguridad no escribe HSE';
  ASSERT NOT private.has_permission('catalogs:materiales', 'write'), 'T5 el auxiliar de seguridad escribe materiales';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de base_03 (roles nuevos) pasaron' AS resultado;
ROLLBACK;
