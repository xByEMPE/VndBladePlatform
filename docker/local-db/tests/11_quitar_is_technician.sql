-- Pruebas de supabase/proposals/rh_02_quitar_is_technician.sql. Todo se revierte (ROLLBACK).
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/rh_02_quitar_is_technician.sql; sed '' docker/local-db/tests/11_quitar_is_technician.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- DEV = dev.local · TEC = fernando (technician)

DO $$ BEGIN
  ASSERT (SELECT count(*) FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'collaborators' AND column_name = 'is_technician') = 0, 'T1 sigue la columna';
  ASSERT (SELECT count(*) FROM legacy_archive.collaborators_is_technician) = (SELECT count(*) FROM public.collaborators), 'T2 respaldo completo';
  ASSERT (SELECT count(*) FROM legacy_archive.collaborators_is_technician WHERE is_technician) > 80, 'T2b el respaldo conserva a los técnicos';
  -- Las asignaciones a proyectos no cambian
  ASSERT (SELECT count(DISTINCT collaborator_id) FROM public.project_technicians) = 178, 'T3 asignaciones de técnicos';
  -- La lista de técnicos sale del rol por puesto: 54 Técnicos activos (51 que ya estaban marcados + 3 que no)
  ASSERT (SELECT count(*) FROM public.collaborators c JOIN public.job_position_roles r ON r.job_position_id = c.job_position_id
            WHERE c.is_active AND r.role_key = 'repairer') = 54, 'T4 técnicos activos por rol';
END $$;

-- T5) con RLS real: el dev da de alta y edita sin la columna; el técnico lee la lista por rol y no escribe
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE v uuid; BEGIN
  INSERT INTO public.collaborators (full_name, work_email) VALUES ('Prueba Sin Casilla', 'sin.casilla@vindgroup.test') RETURNING id INTO v;
  UPDATE public.collaborators SET department = 'Ensayo' WHERE id = v;
  ASSERT (SELECT department FROM public.collaborators WHERE id = v) = 'Ensayo', 'T5 el dev edita';
  BEGIN INSERT INTO public.collaborators (full_name, is_technician) VALUES ('X', true); ASSERT false, 'T5 aceptó is_technician';
  EXCEPTION WHEN undefined_column THEN NULL; END;
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; BEGIN
  SELECT count(*) INTO n FROM public.collaborators c JOIN public.job_positions j ON j.id = c.job_position_id
    JOIN public.job_position_roles r ON r.job_position_id = j.id WHERE c.is_active AND r.role_key = 'repairer';
  ASSERT n = 54, 'T5 el técnico lee la lista por rol';
  UPDATE public.collaborators SET department = 'x'; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T5 el técnico no edita';
END $$;
RESET ROLE; SET LOCAL ROLE anon;
DO $$ BEGIN
  -- sin sesión no se ve ninguna fila (RLS) o se niega el acceso: de cualquier forma, nada se filtra
  BEGIN ASSERT (SELECT count(*) FROM public.collaborators) = 0, 'T6 anon leyó filas';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;

RESET ROLE;
SELECT 'OK: todas las pruebas de quitar is_technician pasaron' AS resultado;
ROLLBACK;
