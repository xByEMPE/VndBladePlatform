-- Pruebas de supabase/proposals/base_02_liga_colaborador_y_buckets.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/base_02_liga_colaborador_y_buckets.sql; sed '' docker/local-db/tests/20_base_02_liga_colaborador_y_buckets.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/20_base_02_liga_colaborador_y_buckets.sql
-- DEV = dev.local · TEC = fernando (técnico) · GER = kevin (pasa a RH dentro de la prueba) · ANNY y OSMAR = cuentas ligadas

BEGIN;

-- T1 estructura ---------------------------------------------------------------------------------------------------------
DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.columns
                      WHERE table_schema = 'public' AND table_name = 'staff_members' AND column_name = 'collaborator_id'),
         'T1 sigue staff_members.collaborator_id';
  ASSERT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.collaborators'::regclass AND contype = 'u'
                  AND pg_get_constraintdef(oid) = 'UNIQUE (user_id)'), 'T1 collaborators.user_id sin único';
  ASSERT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = 'public.collaborators'::regclass AND contype = 'f'
                  AND confrelid = 'auth.users'::regclass), 'T1 collaborators.user_id sin FK a auth.users';
  ASSERT to_regprocedure('private.staff_link_collaborator()') IS NULL, 'T1 sigue la función de liga vieja';
  ASSERT (SELECT count(*) FROM storage.buckets WHERE id IN ('field-photos', 'signatures') AND NOT public) = 2,
         'T1 faltan los buckets privados';
END $$;

-- T2 las 8 ligas pasaron y todas son de cuentas de personal con su mismo correo -----------------------------------------
DO $$
BEGIN
  -- rh_13 borró 2 fichas ligadas (con respaldo): lo que queda más lo respaldado son las 8 ligas
  ASSERT (SELECT count(*) FROM public.collaborators WHERE user_id IS NOT NULL)
       + (SELECT count(*) FROM legacy_archive.collaborators_pre_rh13 WHERE user_id IS NOT NULL) = 8, 'T2 deben quedar 8 ligas';
  ASSERT NOT EXISTS (SELECT 1 FROM public.collaborators c
                      WHERE c.user_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.staff_members s WHERE s.user_id = c.user_id)),
         'T2 una liga apunta a una cuenta que no es de personal';
END $$;

-- T3 la app: el técnico encuentra a su colaborador y no puede ligarse a otro ---------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; BEGIN
  ASSERT (SELECT count(*) FROM public.collaborators WHERE user_id = (SELECT auth.uid())) = 1, 'T3 la app no encuentra al colaborador de la cuenta';
  UPDATE public.collaborators SET user_id = NULL WHERE user_id = (SELECT auth.uid()); GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T3 el técnico cambió su liga';
END $$;
RESET ROLE;

-- rh_13 (17-dic) borró la ficha de colaborador de ANNY (su cuenta sigue): la prueba la restaura del respaldo para T4 y T5
INSERT INTO public.collaborators (id, first_name, last_name, second_last_name, job_position_id, hire_date, work_email, is_active,
                                  department_code, user_id)
SELECT b.id, b.first_name, b.last_name, b.second_last_name, b.job_position_id, b.hire_date, b.work_email, b.is_active,
       b.department_code, b.user_id
  FROM legacy_archive.collaborators_pre_rh13 b
 WHERE b.user_id = '77443e72-4006-4a46-97b6-67c015761db9'
   AND NOT EXISTS (SELECT 1 FROM public.collaborators c WHERE c.user_id = b.user_id);

-- T4 RH edita al colaborador pero no su liga ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', 'hr_admin');
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; v uuid; BEGIN
  SELECT id INTO v FROM public.collaborators WHERE user_id IS NULL ORDER BY id LIMIT 1;
  UPDATE public.collaborators SET hire_date = hire_date WHERE id = v; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, 'T4 RH ya no puede editar colaboradores';
  -- rol_02 (17-dic): las ligas cuenta↔colaborador las cambian TI y RH («Sistema · Configurar»); antes, solo TI
  UPDATE public.collaborators SET user_id = NULL WHERE lower(work_email) = 'anny.martinez@bo.vindgroup.com.mx';
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, 'T4 RH no pudo quitar una liga (rol_02: TI y RH)';
END $$;
RESET ROLE;

-- T5 TI sí corrige una liga ----------------------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; BEGIN
  UPDATE public.collaborators SET user_id = NULL WHERE lower(work_email) = 'anny.martinez@bo.vindgroup.com.mx'; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, 'T5 TI no pudo quitar una liga';
END $$;
RESET ROLE;

-- T6 la liga se rehace sola por correo; al borrar la cuenta, la persona queda sin liga ----------------------------------
SELECT set_config('request.jwt.claims', '{}', true);
DO $$ DECLARE v uuid; BEGIN
  UPDATE public.staff_members SET email = email WHERE email = 'anny.martinez@bo.vindgroup.com.mx';
  ASSERT (SELECT c.user_id FROM public.collaborators c WHERE lower(c.work_email) = 'anny.martinez@bo.vindgroup.com.mx')
       = (SELECT s.user_id FROM public.staff_members s WHERE s.email = 'anny.martinez@bo.vindgroup.com.mx'),
         'T6 la liga no se rehízo por correo';
  SELECT user_id INTO v FROM public.staff_members WHERE email = 'osmar.orozco@vindgroup.com.mx';
  DELETE FROM public.staff_members WHERE user_id = v;
  ASSERT NOT EXISTS (SELECT 1 FROM public.collaborators WHERE user_id = v), 'T6 la persona sigue ligada a una cuenta borrada';
  ASSERT EXISTS (SELECT 1 FROM public.collaborators WHERE lower(work_email) = 'osmar.orozco@vindgroup.com.mx'), 'T6 se borró la persona';
END $$;

SELECT 'OK: todas las pruebas de base_02 (liga y buckets) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND (c.table_name, c.column_name) IN (('collaborators', 'user_id'), ('staff_members', 'collaborator_id'))),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f') AND con.conrelid = 'public.collaborators'::regclass));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
