-- Pruebas de supabase/proposals/rh_03_quitar_employee_number.sql. Todo se revierte (ROLLBACK).
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/rh_03_quitar_employee_number.sql; sed '' docker/local-db/tests/12_quitar_employee_number.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- DEV = dev.local · TEC = fernando (technician)

DO $$ BEGIN
  ASSERT (SELECT count(*) FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'collaborators' AND column_name = 'employee_number') = 0, 'T1 sigue la columna';
  ASSERT (SELECT count(*) FROM legacy_archive.collaborators_employee_number) = (SELECT count(*) FROM public.collaborators), 'T2 respaldo completo';
  ASSERT (SELECT count(*) FROM legacy_archive.collaborators_employee_number WHERE employee_number IS NOT NULL) = 70, 'T2b el respaldo conserva los 70 números';
  ASSERT (SELECT count(*) FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'collaborators') = 42, 'T3 42 columnas';
END $$;

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE v uuid; BEGIN
  INSERT INTO public.collaborators (full_name, work_email) VALUES ('Prueba Sin Numero', 'sin.numero@vindgroup.test') RETURNING id INTO v;
  UPDATE public.collaborators SET department = 'Ensayo' WHERE id = v;
  ASSERT (SELECT department FROM public.collaborators WHERE id = v) = 'Ensayo', 'T4 el dev da de alta y edita';
  BEGIN INSERT INTO public.collaborators (full_name, employee_number) VALUES ('X', 1); ASSERT false, 'T4 aceptó employee_number';
  EXCEPTION WHEN undefined_column THEN NULL; END;
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; BEGIN
  ASSERT (SELECT count(*) FROM public.collaborators) >= 259, 'T5 el técnico lee';
  UPDATE public.collaborators SET department = 'x'; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T5 el técnico no edita';
END $$;

RESET ROLE;
SELECT 'OK: todas las pruebas de quitar employee_number pasaron' AS resultado;
ROLLBACK;
