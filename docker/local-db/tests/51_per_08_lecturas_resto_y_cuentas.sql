-- Pruebas de supabase/proposals/per_08_lecturas_resto_y_cuentas.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/per_08_lecturas_resto_y_cuentas.sql; sed '' docker/local-db/tests/51_per_08_lecturas_resto_y_cuentas.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/51_per_08_lecturas_resto_y_cuentas.sql
-- KEVIN cambia de rol (lo asigna TI) · FER = técnico real · lo esperado se calcula como postgres

BEGIN;

-- Datos de prueba: un vehículo y un plan anual
INSERT INTO public.vehicles (license_plate, year) VALUES ('PRB-051', 2025);
INSERT INTO public.training_plans (plan_year) VALUES (2097);
SELECT set_config('t.contactos', (SELECT count(*)::text FROM public.company_contacts), true),
       set_config('t.personal', (SELECT count(*)::text FROM public.staff_members), true),
       set_config('t.cerrado', (SELECT id::text FROM public.repair_damages WHERE status = 'finalizado' ORDER BY id LIMIT 1), true);

CREATE FUNCTION pg_temp.como_kevin(p_rol text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', p_rol);
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
END $$;

-- T1 qué ve cada rol, con RLS real -----------------------------------------------------------------------------------------
DO $$
DECLARE r record; contactos bigint; vehiculo bigint; plan bigint; personal bigint; invitaciones_ok boolean; incidentes boolean; accesos boolean;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    -- rol,          contactos, vehículo, plan anual, lista de personal, incidentes HSE, accesos de técnicos
    ('supervisor',   true,  true,  false, true,  false, true),   -- clientes y asigna vehículos; administra accesos a inspecciones
    ('comercial',    false, false, false, false, false, true),   -- administra proyectos: consulta accesos
    ('gestor_doc',   false, true,  true,  false, false, true),   -- consulta Capacitación (RN-DOC-01, per_01)
    ('hr_admin',     false, true,  true,  true,  false, true),    -- consulta Documentación (per_01): ve los accesos
    ('hse',          true,  true,  false, false, true,  true),    -- registra la validación del cliente en NC (RN-HSE-08)
    ('almacen',      false, false, false, false, false, false)
  ) AS x(rol, ve_contactos, ve_vehiculo, ve_plan, ve_personal, ve_incidentes, ve_accesos) LOOP
    PERFORM pg_temp.como_kevin(r.rol);
    EXECUTE 'SET LOCAL ROLE authenticated';
    SELECT count(*) INTO contactos FROM public.company_contacts;
    SELECT count(*) INTO vehiculo FROM public.vehicles WHERE license_plate = 'PRB-051';
    SELECT count(*) INTO plan FROM public.training_plans WHERE plan_year = 2097;
    SELECT count(*) INTO personal FROM public.staff_members;
    incidentes := private.can_read_incidents();
    accesos := private.can_read_access();
    EXECUTE 'RESET ROLE';
    ASSERT (contactos > 0) = r.ve_contactos, format('T1 %s y los contactos de clientes (%s)', r.rol, contactos);
    ASSERT (vehiculo = 1) = r.ve_vehiculo, format('T1 %s y los vehículos', r.rol);
    ASSERT (plan = 1) = r.ve_plan, format('T1 %s y el plan anual de cursos', r.rol);
    ASSERT (personal = current_setting('t.personal')::bigint) = r.ve_personal, format('T1 %s y la lista de personal (%s)', r.rol, personal);
    ASSERT r.ve_personal OR personal = 1, format('T1 %s no ve su propia cuenta', r.rol);
    ASSERT incidentes = r.ve_incidentes, format('T1 %s y los incidentes', r.rol);
    ASSERT accesos = r.ve_accesos, format('T1 %s y los accesos de técnicos', r.rol);
  END LOOP;
  ASSERT current_setting('t.contactos')::bigint > 0, 'T1 no hay contactos para probar';
END $$;

-- T2 el técnico: solo lo suyo -------------------------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.staff_members) = 1, 'T2 el técnico ve cuentas ajenas';
  ASSERT (SELECT count(*) FROM public.user_roles) = 1, 'T2 el técnico ve roles ajenos';
  ASSERT (SELECT count(*) FROM public.vehicles WHERE license_plate = 'PRB-051') = 0, 'T2 el técnico ve un vehículo que no es de su equipo';
  ASSERT (SELECT count(*) FROM public.company_contacts) = 0, 'T2 el técnico ve contactos de clientes';
  ASSERT NOT EXISTS (SELECT 1 FROM public.collaborator_trainings WHERE collaborator_id <> (SELECT private.my_collaborator_id())),
         'T2 el técnico ve constancias ajenas';
END $$;
RESET ROLE;

-- T3 invitar personal: RH y TI; el supervisor ya no --------------------------------------------------------------------------
DO $$
DECLARE ok_rh boolean := false; ok_sup boolean := true;
BEGIN
  PERFORM pg_temp.como_kevin('supervisor');
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    INSERT INTO public.staff_invitations (email, full_name, role, sub_role) VALUES ('inv.sup@vindgroup.test', 'Inv Sup', 'technician', NULL);
  EXCEPTION WHEN insufficient_privilege THEN ok_sup := false; END;
  EXECUTE 'RESET ROLE';
  ASSERT NOT ok_sup, 'T3 el supervisor invitó personal';
  PERFORM pg_temp.como_kevin('hr_admin');
  EXECUTE 'SET LOCAL ROLE authenticated';
  INSERT INTO public.staff_invitations (email, full_name, role, sub_role) VALUES ('inv.rh@vindgroup.test', 'Inv RH', 'technician', NULL);
  ok_rh := (SELECT count(*) FROM public.staff_invitations WHERE email = 'inv.rh@vindgroup.test') = 1;
  EXECUTE 'RESET ROLE';
  ASSERT ok_rh, 'T3 RH no pudo invitar ni ver la invitación';
END $$;

-- T4 un daño finalizado solo lo edita quien lo reabre (coordinador de palas) -------------------------------------------------------
DO $$
DECLARE n int;
BEGIN
  PERFORM pg_temp.como_kevin('quality');
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN UPDATE public.repair_damages SET description = 'cambio' WHERE id = current_setting('t.cerrado')::uuid;
    ASSERT false, 'T4 Calidad cambió un daño finalizado';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  EXECUTE 'RESET ROLE';
  PERFORM pg_temp.como_kevin('coord_palas');
  EXECUTE 'SET LOCAL ROLE authenticated';
  UPDATE public.repair_damages SET description = 'corregido por el coordinador' WHERE id = current_setting('t.cerrado')::uuid;
  GET DIAGNOSTICS n = ROW_COUNT;
  EXECUTE 'RESET ROLE';
  ASSERT n = 1, 'T4 el coordinador de palas no pudo corregir el daño finalizado';
END $$;

SELECT 'OK: todas las pruebas de per_08 (lecturas restantes y cuentas) pasaron' AS resultado;

ROLLBACK;
