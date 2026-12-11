-- Pruebas de supabase/proposals/rh_04_quitar_shift_type.sql. Todo se revierte (ROLLBACK).
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/rh_04_quitar_shift_type.sql; sed '' docker/local-db/tests/13_quitar_shift_type.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- DEV = dev.local · TEC = fernando (technician)

DO $$ BEGIN
  ASSERT (SELECT count(*) FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'collaborators' AND column_name = 'shift_type') = 0, 'T1 sigue la columna';
  ASSERT (SELECT count(*) FROM legacy_archive.collaborators_shift_type) = (SELECT count(*) FROM public.collaborators), 'T2 respaldo completo';
  ASSERT (SELECT count(*) FROM legacy_archive.collaborators_shift_type WHERE shift_type IS NOT NULL) = 200, 'T2b el respaldo conserva los 200 turnos';
  ASSERT (SELECT count(*) FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'collaborators') = 41, 'T3 41 columnas';
  ASSERT to_regclass('public.shift_types') IS NOT NULL, 'T4 el catálogo shift_types no se toca';
  ASSERT (SELECT count(*) FROM pg_indexes WHERE tablename = 'collaborators' AND indexdef ILIKE '%shift_type%') = 0, 'T5 el índice cae con la columna';
END $$;

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE v uuid; BEGIN
  INSERT INTO public.collaborators (full_name, work_email) VALUES ('Prueba Sin Turno', 'sin.turno@vindgroup.test') RETURNING id INTO v;
  UPDATE public.collaborators SET department = 'Ensayo' WHERE id = v;
  ASSERT (SELECT department FROM public.collaborators WHERE id = v) = 'Ensayo', 'T6 el dev da de alta y edita';
  BEGIN INSERT INTO public.collaborators (full_name, shift_type) VALUES ('X', 'MIXTO'); ASSERT false, 'T6 aceptó shift_type';
  EXCEPTION WHEN undefined_column THEN NULL; END;
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; BEGIN
  ASSERT (SELECT count(*) FROM public.collaborators) >= 259, 'T7 el técnico lee';
  UPDATE public.collaborators SET department = 'x'; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T7 el técnico no edita';
END $$;

RESET ROLE;
SELECT 'OK: todas las pruebas de quitar shift_type pasaron' AS resultado;
ROLLBACK;
