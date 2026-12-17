-- Pruebas de supabase/proposals/rh_12_constancias_sin_matriz.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/rh_12_constancias_sin_matriz.sql; sed '' docker/local-db/tests/65_rh_12_constancias_sin_matriz.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/65_rh_12_constancias_sin_matriz.sql
-- dev.local = TI (courses:write, como RH) · JOSE y FER = técnicos

BEGIN;

SELECT set_config('t.fer', (SELECT id::text FROM public.collaborators WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8'), true),
       set_config('t.jose', (SELECT id::text FROM public.collaborators WHERE user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64'), true);

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE f uuid := current_setting('t.fer')::uuid; j uuid := current_setting('t.jose')::uuid;
BEGIN
  INSERT INTO public.courses (code, name, default_validity_months) VALUES ('prb065_gwo', 'GWO 4 módulos (prueba)', 24),
                                                                          ('prb065_induccion', 'Inducción del cliente (prueba)', NULL);

  -- T1 con fecha de emisión y sin vencimiento: lo calcula con la vigencia del catálogo (como en rh_09)
  INSERT INTO public.collaborator_trainings (collaborator_id, course_code, completed_on) VALUES (j, 'prb065_gwo', DATE '2026-01-10');
  ASSERT (SELECT expires_on = DATE '2028-01-10' AND NOT no_expiry FROM public.collaborator_trainings
           WHERE collaborator_id = j AND course_code = 'prb065_gwo'), 'T1 no calculó el vencimiento con la vigencia del catálogo';

  -- T2 N/A explícito: no vence aunque el catálogo le dé vigencia, y gana aunque traiga fecha
  INSERT INTO public.collaborator_trainings (collaborator_id, course_code, completed_on, expires_on, no_expiry)
  VALUES (f, 'prb065_gwo', DATE '2026-02-01', DATE '2027-02-01', true);
  ASSERT (SELECT expires_on IS NULL AND no_expiry FROM public.collaborator_trainings WHERE collaborator_id = f AND course_code = 'prb065_gwo'),
         'T2 el N/A no quitó el vencimiento';
  ASSERT (SELECT status FROM public.collaborator_training_status WHERE collaborator_id = f AND course_code = 'prb065_gwo') = 'sin_vencimiento',
         'T2 la constancia N/A no sale «sin vencimiento»';

  -- T3 sin fecha de emisión: con vencimiento capturado, vale; sin nada, queda N/A
  INSERT INTO public.collaborator_trainings (collaborator_id, course_code, expires_on) VALUES (f, 'prb065_induccion', current_date + 400);
  ASSERT (SELECT status FROM public.collaborator_training_status WHERE collaborator_id = f AND course_code = 'prb065_induccion') = 'vigente',
         'T3 una constancia sin fecha de emisión y con vencimiento no quedó vigente';
  INSERT INTO public.collaborator_trainings (collaborator_id, course_code) VALUES (j, 'prb065_induccion');
  ASSERT (SELECT completed_on IS NULL AND expires_on IS NULL AND no_expiry FROM public.collaborator_trainings
           WHERE collaborator_id = j AND course_code = 'prb065_induccion'), 'T3 sin fechas no quedó como N/A';

  -- T4 la misma constancia no se carga dos veces, aunque no tenga fecha de emisión (RN-RH-10)
  BEGIN
    INSERT INTO public.collaborator_trainings (collaborator_id, course_code) VALUES (j, 'prb065_induccion');
    ASSERT false, 'T4 se cargó dos veces la misma constancia sin fecha de emisión';
  EXCEPTION WHEN unique_violation THEN NULL; END;

  -- T5 vencimiento vacío ⇔ N/A, también al editar: quitar el N/A sin poner fecha la deja en N/A
  UPDATE public.collaborator_trainings SET no_expiry = false WHERE collaborator_id = j AND course_code = 'prb065_induccion';
  ASSERT (SELECT no_expiry AND expires_on IS NULL FROM public.collaborator_trainings
           WHERE collaborator_id = j AND course_code = 'prb065_induccion'), 'T5 quedó una constancia sin vencimiento y sin N/A';
  UPDATE public.collaborator_trainings SET no_expiry = false, expires_on = DATE '2027-12-31'
   WHERE collaborator_id = j AND course_code = 'prb065_induccion';
  ASSERT (SELECT NOT no_expiry FROM public.collaborator_trainings WHERE collaborator_id = j AND course_code = 'prb065_induccion'),
         'T5 no se pudo pasar de N/A a una fecha';
END $$;
RESET ROLE;

-- T6 el técnico no carga constancias (solo RH, courses:write)
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN
    INSERT INTO public.collaborator_trainings (collaborator_id, course_code) VALUES (current_setting('t.jose')::uuid, 'prb065_gwo');
    ASSERT false, 'T6 el técnico cargó su propia constancia';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de rh_12 (constancias sin matriz) pasaron' AS resultado;

ROLLBACK;
