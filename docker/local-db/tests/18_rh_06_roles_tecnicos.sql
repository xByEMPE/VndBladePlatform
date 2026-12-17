-- Pruebas de supabase/proposals/rh_06_roles_tecnicos.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/rh_06_roles_tecnicos.sql; sed '' docker/local-db/tests/18_rh_06_roles_tecnicos.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada: docker cp … avances-norm-db:/tmp/t18.sql && docker exec avances-norm-db psql -U postgres -v ON_ERROR_STOP=1 -f /tmp/t18.sql
-- DEV = dev.local · TEC = fernando (technician)

BEGIN;

DO $$ BEGIN
  ASSERT (SELECT count(*) FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'collaborators' AND column_name = 'technician_role') = 0, 'T1 sigue technician_role';
  -- 13 de rh_06; user_id (liga con la cuenta) la agrega base_02 y no cuenta aquí
  ASSERT (SELECT count(*) FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'collaborators'
           AND column_name <> 'user_id') = 13, 'T1 collaborators debe quedar con 13 columnas';
  ASSERT (SELECT array_agg(name ORDER BY sort_order) FROM public.technician_roles)
       = ARRAY['Técnico de verticales Nivel Of Basic','Técnico de verticales Nivel II','Técnico de verticales Nivel III','Técnico en reparación de palas'],
         'T2 el catálogo no es la lista validada';
  ASSERT (SELECT count(*) FROM public.collaborator_technician_roles t JOIN public.collaborators c ON c.id = t.collaborator_id
           WHERE NOT private.is_technician_position(c.job_position_id)) = 0, 'T3 hay roles fuera del puesto técnico';
  ASSERT (SELECT count(*) FROM (SELECT collaborator_id FROM public.collaborator_technician_roles WHERE role_group = 'verticales'
           GROUP BY 1 HAVING count(*) > 1) x) = 0, 'T3 alguien quedó con dos niveles de verticales';
  -- quien tenía Of Basic en su rol (con puesto técnico) conserva un nivel de verticales (si sigue en la base: per_02
  -- borró a los inactivos)
  ASSERT (SELECT count(*) FROM legacy_archive.collaborators_technician_role_pre_rh06 b
           WHERE legacy_archive.norm_key(b.technician_role) = legacy_archive.norm_key('Técnico de verticales Nivel Of Basic')
             AND EXISTS (SELECT 1 FROM public.collaborators c WHERE c.id = b.id)
             AND private.is_technician_position(b.job_position_id)
             AND NOT EXISTS (SELECT 1 FROM public.collaborator_technician_roles t WHERE t.collaborator_id = b.id AND t.role_group = 'verticales')) = 0,
         'T4 se perdió algún nivel de verticales';
  ASSERT NOT EXISTS (SELECT 1 FROM public.collaborators c
                      WHERE NOT EXISTS (SELECT 1 FROM legacy_archive.collaborators_technician_role_pre_rh06 b WHERE b.id = c.id)),
         'T5 respaldo incompleto';
END $$;

-- Resultado de la migración (antes de que las pruebas toquen datos)
SELECT r.name AS rol, count(t.*) AS personas FROM public.technician_roles r LEFT JOIN public.collaborator_technician_roles t ON t.role_code = r.code GROUP BY r.name, r.sort_order ORDER BY r.sort_order;
SELECT count(DISTINCT collaborator_id) AS personas_con_algun_rol,
       (SELECT count(*) FROM public.collaborators c WHERE private.is_technician_position(c.job_position_id)) AS personas_con_puesto_tecnico
  FROM public.collaborator_technician_roles;

-- ids de prueba: un técnico sin roles, uno de VISUS y alguien con otro puesto
SELECT set_config('t.tec', (SELECT c.id::text FROM public.collaborators c WHERE private.is_technician_position(c.job_position_id)
         AND NOT EXISTS (SELECT 1 FROM public.collaborator_technician_roles t WHERE t.collaborator_id = c.id) ORDER BY c.id LIMIT 1), true),
       set_config('t.tec2', (SELECT c.id::text FROM public.collaborators c WHERE private.is_technician_position(c.job_position_id)
         AND NOT EXISTS (SELECT 1 FROM public.collaborator_technician_roles t WHERE t.collaborator_id = c.id) ORDER BY c.id DESC LIMIT 1), true),
       set_config('t.otro', (SELECT c.id::text FROM public.collaborators c WHERE c.job_position_id IS NOT NULL
         AND NOT private.is_technician_position(c.job_position_id) ORDER BY c.id LIMIT 1), true),
       set_config('t.puesto_otro', (SELECT j.id::text FROM public.job_positions j WHERE NOT private.is_technician_position(j.id) ORDER BY j.id LIMIT 1), true);

SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE tec uuid := current_setting('t.tec')::uuid; otro uuid := current_setting('t.otro')::uuid; BEGIN
  ASSERT (SELECT count(*) FROM public.technician_roles) = 4, 'T6 el dev no lee el catálogo';
  INSERT INTO public.collaborator_technician_roles (collaborator_id, role_code) VALUES (tec, 'verticales_of_basic'), (tec, 'reparacion_palas');
  ASSERT (SELECT count(*) FROM public.collaborator_technician_roles WHERE collaborator_id = tec) = 2, 'T6 no guardó dos roles';
  ASSERT (SELECT role_group FROM public.collaborator_technician_roles WHERE collaborator_id = tec AND role_code = 'reparacion_palas') = 'palas', 'T6 grupo no se tomó del catálogo';
  BEGIN INSERT INTO public.collaborator_technician_roles (collaborator_id, role_code) VALUES (tec, 'verticales_nivel_iii'); ASSERT false, 'T7 aceptó dos niveles de verticales';
  EXCEPTION WHEN unique_violation THEN NULL; END;
  UPDATE public.collaborator_technician_roles SET role_code = 'verticales_nivel_iii' WHERE collaborator_id = tec AND role_code = 'verticales_of_basic';
  ASSERT EXISTS (SELECT 1 FROM public.collaborator_technician_roles WHERE collaborator_id = tec AND role_code = 'verticales_nivel_iii'), 'T7 no subió de nivel';
  BEGIN INSERT INTO public.collaborator_technician_roles (collaborator_id, role_code) VALUES (otro, 'reparacion_palas'); ASSERT false, 'T8 aceptó rol con otro puesto';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN INSERT INTO public.collaborator_technician_roles (collaborator_id, role_code) VALUES (tec, 'no_existe'); ASSERT false, 'T8 aceptó rol fuera del catálogo';
  EXCEPTION WHEN not_null_violation OR foreign_key_violation THEN NULL; END;
  UPDATE public.collaborators SET job_position_id = current_setting('t.puesto_otro')::uuid WHERE id = tec;
  ASSERT (SELECT count(*) FROM public.collaborator_technician_roles WHERE collaborator_id = tec) = 0, 'T9 al cambiar de puesto no quedó en N/A';
END $$;
RESET ROLE; SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true); SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; BEGIN
  ASSERT (SELECT count(*) FROM public.technician_roles) = 4, 'T10 el técnico no lee el catálogo';
  PERFORM 1 FROM public.collaborator_technician_roles LIMIT 1;
  BEGIN INSERT INTO public.collaborator_technician_roles (collaborator_id, role_code) VALUES (current_setting('t.tec2')::uuid, 'reparacion_palas'); ASSERT false, 'T10 el técnico asignó un rol';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  DELETE FROM public.collaborator_technician_roles; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T10 el técnico borró roles';
END $$;
RESET ROLE;
-- T11: si un puesto deja de ser técnico, su gente queda en N/A (un puesto técnico con gente; antes era VISUS, que ya no existe)
DO $$ DECLARE visus uuid := (SELECT r.job_position_id FROM public.job_position_roles r
                              WHERE r.role_key = 'repairer'
                                AND EXISTS (SELECT 1 FROM public.collaborators c WHERE c.job_position_id = r.job_position_id)
                              ORDER BY r.job_position_id LIMIT 1);
  persona uuid; BEGIN
  SELECT id INTO persona FROM public.collaborators WHERE job_position_id = visus LIMIT 1;
  INSERT INTO public.collaborator_technician_roles (collaborator_id, role_code) VALUES (persona, 'reparacion_palas') ON CONFLICT DO NOTHING;
  UPDATE public.job_position_roles SET role_key = 'auxiliar' WHERE job_position_id = visus;
  ASSERT (SELECT count(*) FROM public.collaborator_technician_roles t JOIN public.collaborators c ON c.id = t.collaborator_id WHERE c.job_position_id = visus) = 0,
         'T11 el puesto dejó de ser técnico y su gente conserva roles';
END $$;

SELECT 'OK: todas las pruebas de rh_06 (roles técnicos) pasaron' AS resultado;
ROLLBACK;
