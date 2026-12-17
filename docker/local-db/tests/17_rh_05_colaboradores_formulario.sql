-- Pruebas de supabase/proposals/rh_05_limpiar_columnas_legadas_colaboradores.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/rh_05_limpiar_columnas_legadas_colaboradores.sql; sed '' docker/local-db/tests/17_rh_05_colaboradores_formulario.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (vale igual: el BEGIN de abajo abre la transacción):
--   docker cp docker/local-db/tests/17_rh_05_colaboradores_formulario.sql avances-norm-db:/tmp/t17.sql
--   docker exec avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /tmp/t17.sql
-- DEV = dev.local · TEC = fernando (technician)

BEGIN;

DO $$ BEGIN
  ASSERT (SELECT array_agg(column_name::text ORDER BY column_name) FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = 'collaborators')
       = ARRAY['created_at','department_code','first_name','full_name','hire_date','id','is_active','job_position_id',
               'last_name','manager_id','second_last_name','technician_role','updated_at','work_email'],
         'T1 collaborators no tiene exactamente las 14 columnas del formulario';
  ASSERT (SELECT attgenerated FROM pg_attribute WHERE attrelid = 'public.collaborators'::regclass AND attname = 'full_name') = 's', 'T2 full_name no es generada';
  ASSERT (SELECT attnotnull FROM pg_attribute WHERE attrelid = 'public.collaborators'::regclass AND attname = 'first_name'), 'T2 first_name no es obligatorio';
  ASSERT (SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public' AND table_name IN (
            'collaborator_phones', 'collaborator_emails', 'collaborator_emergency_contacts', 'emergency_contacts',
            'collaborator_health_restrictions', 'collaborator_specialties', 'specialties', 'relationships', 'marital_statuses',
            'education_levels', 'contract_types', 'shift_types', 'employer_registrations')) = 0, 'T3 sigue alguna tabla eliminada';
  ASSERT EXISTS (SELECT 1 FROM public.departments WHERE code = 'tecnologia'), 'T4 falta el departamento Tecnología';
  ASSERT (SELECT count(*) FROM pg_constraint WHERE conrelid = 'public.collaborators'::regclass AND contype = 'f'
           AND confrelid = 'public.departments'::regclass) = 1, 'T4 department_code sin FK al catálogo';
  ASSERT (SELECT count(*) FROM pg_trigger WHERE tgrelid = 'public.collaborators'::regclass AND tgname LIKE 'norm_%') = 0, 'T5 quedan triggers de sincronización';
  ASSERT to_regprocedure('private.norm_refresh_collaborator_work_email(uuid)') IS NULL, 'T5 queda la función del espejo de correo';
  ASSERT (SELECT count(*) FROM information_schema.tables WHERE table_schema = 'legacy_archive' AND table_name LIKE '%\_pre\_rh05') = 14, 'T6 faltan respaldos';
  ASSERT (SELECT count(*) FROM legacy_archive.collaborators_pre_rh05) >= 259, 'T6 respaldo de colaboradores incompleto';
  ASSERT (SELECT count(*) FROM public.collaborators c JOIN legacy_archive.collaborators_pre_rh05 b USING (id) WHERE c.full_name <> b.full_name) = 0,
         'T7 algún nombre completo cambió al generarlo';
  ASSERT (SELECT count(*) FROM public.collaborators c JOIN legacy_archive.collaborators_pre_rh05 b USING (id)
           WHERE c.work_email IS DISTINCT FROM b.work_email OR c.job_position_id IS DISTINCT FROM b.job_position_id
              OR c.manager_id IS DISTINCT FROM b.manager_id OR c.hire_date IS DISTINCT FROM b.hire_date
              OR c.technician_role IS DISTINCT FROM b.technician_role OR c.is_active <> b.is_active) = 0, 'T7 cambió algún dato del formulario';
END $$;

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE v uuid; BEGIN
  INSERT INTO public.collaborators (first_name, last_name, department_code, work_email)
    VALUES ('Prueba', 'Rh cinco', 'tecnologia', 'rh05@vindgroup.test') RETURNING id INTO v;
  ASSERT (SELECT full_name FROM public.collaborators WHERE id = v) = 'Prueba Rh cinco', 'T8 el alta no armó el nombre';
  UPDATE public.collaborators SET second_last_name = 'Ensayo' WHERE id = v;
  ASSERT (SELECT full_name FROM public.collaborators WHERE id = v) = 'Prueba Rh cinco Ensayo', 'T8 la edición no recalculó el nombre';
  BEGIN INSERT INTO public.collaborators (first_name, full_name) VALUES ('X', 'A mano'); ASSERT false, 'T9 aceptó full_name escrito';
  EXCEPTION WHEN generated_always THEN NULL; END;
  BEGIN INSERT INTO public.collaborators (first_name, department_code) VALUES ('X', 'no_existe'); ASSERT false, 'T9 aceptó departamento fuera del catálogo';
  EXCEPTION WHEN foreign_key_violation THEN NULL; END;
  BEGIN INSERT INTO public.collaborators (last_name) VALUES ('Sin nombre'); ASSERT false, 'T9 aceptó alta sin first_name';
  EXCEPTION WHEN not_null_violation THEN NULL; END;
  BEGIN PERFORM 1 FROM legacy_archive.collaborators_pre_rh05 LIMIT 1; ASSERT false, 'T10 la app lee el respaldo';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  ASSERT (SELECT count(*) FROM public.collaborators WHERE work_email ILIKE 'rh05@vindgroup.test') = 1, 'T11 «Mis proyectos» no encuentra por work_email';
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; BEGIN
  ASSERT (SELECT count(*) FROM public.collaborators) >= 259, 'T12 el técnico lee';
  UPDATE public.collaborators SET technician_role = 'x'; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T12 el técnico no edita';
  BEGIN INSERT INTO public.departments (code, name) VALUES ('x_prueba', 'X'); ASSERT false, 'T13 el técnico creó un departamento';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;

RESET ROLE;
SELECT 'OK: todas las pruebas de rh_05 (colaboradores solo con el formulario) pasaron' AS resultado;
ROLLBACK;
