-- Pruebas de supabase/proposals/rh_09_capacitaciones.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/rh_09_capacitaciones.sql; sed '' docker/local-db/tests/26_rh_09_capacitaciones.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/26_rh_09_capacitaciones.sql
-- DEV asigna · KEVIN pasa a RH · ANNY pasa a Dirección · FER y JOSE = técnicos

BEGIN;

SELECT set_config('t.fer', (SELECT id::text FROM public.collaborators WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8'), true),
       set_config('t.jose', (SELECT id::text FROM public.collaborators WHERE user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64'), true),
       set_config('t.otro', (SELECT id::text FROM public.collaborators WHERE user_id IS NULL AND is_active ORDER BY id LIMIT 1), true),
       set_config('t.anio', (extract(year FROM current_date)::integer + 1)::text, true);

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'hr_admin'),
       public.set_user_role_key('77443e72-4006-4a46-97b6-67c015761db9', 'direccion');
RESET ROLE;

-- T1 estructura -------------------------------------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['courses', 'collaborator_trainings', 'training_plans', 'training_plan_items'] LOOP
    ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = ('public.' || t)::regclass), format('T1 %s sin RLS', t);
    ASSERT NOT has_table_privilege('anon', 'public.' || t, 'select'), format('T1 anon lee %s', t);
  END LOOP;
  ASSERT NOT has_table_privilege('anon', 'public.collaborator_training_status', 'select'), 'T1 anon lee el estado de constancias';
  ASSERT (SELECT NOT public FROM storage.buckets WHERE id = 'certificates'), 'T1 el bucket de constancias no es privado';
END $$;

-- T2 RH captura cursos y constancias ----------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE f uuid := current_setting('t.fer')::uuid; j uuid := current_setting('t.jose')::uuid; o uuid := current_setting('t.otro')::uuid;
BEGIN
  INSERT INTO public.courses (code, name, is_height_work, default_validity_months) VALUES ('trabajo_alturas', 'Trabajo en alturas', true, 12);
  -- vencida (hace 13 meses), vigente (hace 1 mes) y por vencer (vence en 10 días)
  INSERT INTO public.collaborator_trainings (collaborator_id, course_code, completed_on, dc3_folio)
  VALUES (f, 'trabajo_alturas', current_date - interval '13 months', 'DC3-0001'),
         (j, 'trabajo_alturas', current_date - interval '1 month', 'DC3-0002'),
         (o, 'trabajo_alturas', current_date - interval '1 year' + interval '10 days', 'DC3-0003');
  ASSERT (SELECT expires_on = (completed_on + interval '12 months')::date FROM public.collaborator_trainings WHERE collaborator_id = j),
         'T2 el vencimiento no salió de la vigencia del curso';
  BEGIN INSERT INTO public.collaborator_trainings (collaborator_id, course_code, completed_on)
        VALUES (j, 'trabajo_alturas', current_date - interval '1 month');
    ASSERT false, 'T2 se cargó la misma constancia dos veces (RN-RH-10)';
  EXCEPTION WHEN unique_violation THEN NULL; END;
  ASSERT (SELECT status FROM public.collaborator_training_status WHERE collaborator_id = f) = 'vencida', 'T2 no marca la vencida';
  ASSERT (SELECT status FROM public.collaborator_training_status WHERE collaborator_id = j) = 'vigente', 'T2 no marca la vigente';
  ASSERT (SELECT status FROM public.collaborator_training_status WHERE collaborator_id = o) = 'por_vencer', 'T2 no avisa la que vence en 10 días';

  INSERT INTO storage.objects (bucket_id, name) VALUES ('certificates', f || '/DC3-0001.pdf'), ('certificates', j || '/DC3-0002.pdf');

  -- plan del año siguiente: RH lo arma; registrar la autorización exige decir cómo autorizó Dirección (RN-RH-15, per_01)
  INSERT INTO public.training_plans (plan_year) VALUES (current_setting('t.anio')::smallint);
  INSERT INTO public.training_plan_items (plan_year, course_code, collaborator_id, planned_month)
  VALUES (current_setting('t.anio')::smallint, 'trabajo_alturas', f, 2);
  BEGIN UPDATE public.training_plans SET approved_at = now() WHERE plan_year = current_setting('t.anio')::smallint;
    ASSERT false, 'T2 RH autorizó el plan sin comentario';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;
RESET ROLE;

-- T3 Dirección autoriza; después RH ya no lo cambia ---------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  UPDATE public.training_plans SET approved_at = now() WHERE plan_year = current_setting('t.anio')::smallint;
  ASSERT (SELECT approved_by = '77443e72-4006-4a46-97b6-67c015761db9' FROM public.training_plans
           WHERE plan_year = current_setting('t.anio')::smallint), 'T3 no se selló quién autorizó';
END $$;
RESET ROLE;
-- Quien captura cursos pero no autoriza (TI) ya no cambia el plan autorizado. RH sí puede desde per_01: registra lo que
-- Dirección decide (RN-RH-15).
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN INSERT INTO public.training_plan_items (plan_year, course_code, collaborator_id, planned_month)
        VALUES (current_setting('t.anio')::smallint, 'trabajo_alturas', current_setting('t.jose')::uuid, 3);
    ASSERT false, 'T3 quien no autoriza cambió un plan autorizado';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T4 cada técnico ve solo lo suyo ---------------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.collaborator_trainings) = 1, 'T4 el técnico ve constancias ajenas';
  ASSERT (SELECT status FROM public.collaborator_training_status) = 'vencida', 'T4 el técnico no ve su estado';
  ASSERT (SELECT count(*) FROM storage.objects WHERE bucket_id = 'certificates') = 1, 'T4 el técnico ve archivos ajenos';
  ASSERT (SELECT count(*) FROM public.training_plans) = 0, 'T4 el técnico ve el plan';
  ASSERT (SELECT count(*) FROM public.training_plan_item_status) = 1, 'T4 el técnico no ve su renglón del plan';
  BEGIN INSERT INTO public.collaborator_trainings (collaborator_id, course_code, completed_on)
        VALUES (current_setting('t.fer')::uuid, 'trabajo_alturas', current_date);
    ASSERT false, 'T4 el técnico se cargó una constancia';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de rh_09 (capacitaciones) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND c.table_name IN ('courses', 'collaborator_trainings', 'training_plans', 'training_plan_items')),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f')
              AND con.conrelid IN ('public.courses'::regclass, 'public.collaborator_trainings'::regclass,
                                   'public.training_plans'::regclass, 'public.training_plan_items'::regclass)));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
