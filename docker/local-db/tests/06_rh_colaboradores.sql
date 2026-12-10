-- Pruebas de supabase/proposals/rh_01_simplificar_colaboradores.sql (v2). Todo se revierte (ROLLBACK).
-- Roles reales: dev d001 (RH sí), técnico osmar (staff sin RH). Cualquier falla aborta (ON_ERROR_STOP).
-- Ensayo en seco (la propuesta termina en COMMIT, se cambia por un comentario):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/rh_01_simplificar_colaboradores.sql; sed '' docker/local-db/tests/06_rh_colaboradores.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -

DO $$
BEGIN
  ASSERT (SELECT count(*) FROM information_schema.columns WHERE table_schema='public' AND table_name='collaborators') = 44, 'T1 se esperaban 44 columnas';
  ASSERT (SELECT count(*) FROM information_schema.columns WHERE table_schema='public' AND table_name='collaborators'
            AND column_name IN ('personal_phone','home_phone','work_phone','personal_email','emergency_contact_name','emergency_contact_curp',
                                'emergency_contact_relationship','emergency_contact_phone','health_restrictions','specialty')) = 0, 'T1b siguen columnas planas';
  ASSERT (SELECT count(*) FROM information_schema.columns WHERE table_schema='public' AND table_name='collaborators'
            AND column_name IN ('work_email','curp','is_technician','job_position_id','manager_id','first_name')) = 6, 'T1c faltan columnas que se conservan';
  ASSERT (SELECT count(*) FROM public.collaborators) = 259, 'T2 se perdieron filas';
  ASSERT (SELECT count(*) FROM legacy_archive.collaborators_pre_rh01) = 259, 'T3 foto incompleta';
  -- las tablas hijas siguen intactas
  ASSERT (SELECT count(*) FROM public.collaborator_phones) = 245, 'T4 teléfonos';
  ASSERT (SELECT count(*) FROM public.collaborator_emails) = 396, 'T4b correos';
  ASSERT (SELECT count(*) FROM public.collaborator_emergency_contacts) = 145, 'T4c emergencia';
  ASSERT (SELECT count(*) FROM public.collaborator_health_restrictions) = 13, 'T4d salud';
  ASSERT (SELECT count(*) FROM public.collaborator_specialties) = 215, 'T4e especialidades';
  ASSERT to_regprocedure('private.norm_refresh_collaborator(uuid,text[])') IS NULL, 'T5 sigue el refresco general';
  ASSERT (SELECT count(*) FROM pg_trigger WHERE tgrelid='public.collaborators'::regclass AND NOT tgisinternal) = 3, 'T5b triggers esperados: 3';
  ASSERT (SELECT count(DISTINCT collaborator_id) FROM public.project_technicians) = 178, 'T6 asignaciones de técnicos cambiaron';
  ASSERT (SELECT count(*) FROM public.project_technicians pt JOIN public.collaborators c ON c.id = pt.collaborator_id WHERE NOT c.is_technician) = 0, 'T6b asignado que no es técnico';
  ASSERT (SELECT count(*) FROM public.collaborators WHERE is_active AND is_technician) = 88, 'T6c técnicos activos';
END $$;

-- T7: nadie con rol de la API lee la foto
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","role":"authenticated"}', true);
DO $$ BEGIN
  BEGIN PERFORM 1 FROM legacy_archive.collaborators_pre_rh01 LIMIT 1; ASSERT false, 'T7 authenticated leyó la foto';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;

-- T8..T11 como dev (RH): el correo de empresa sigue espejándose en collaborator_emails; el personal no se pierde
DO $$
DECLARE v_id uuid;
BEGIN
  INSERT INTO public.collaborators (full_name, work_email, is_technician) VALUES ('Prueba Ensayo Colaborador', 'Ensayo.RH@vindgroup.test', true) RETURNING id INTO v_id;
  ASSERT (SELECT first_name || '|' || last_name || '|' || second_last_name FROM public.collaborators WHERE id = v_id) = 'Prueba|Ensayo|Colaborador', 'T8 no partió el nombre';
  ASSERT (SELECT count(*) FROM public.collaborator_emails WHERE collaborator_id = v_id AND email = 'ensayo.rh@vindgroup.test' AND email_type = 'trabajo') = 1, 'T9 no espejó el correo de empresa';
  INSERT INTO public.collaborator_emails (collaborator_id, email, email_type) VALUES (v_id, 'personal.ensayo@vindgroup.test', 'personal');
  UPDATE public.collaborators SET work_email = 'nuevo.ensayo@vindgroup.test', department = 'Ensayo' WHERE id = v_id;
  ASSERT (SELECT count(*) FROM public.collaborator_emails WHERE collaborator_id = v_id AND email_type = 'trabajo' AND email = 'nuevo.ensayo@vindgroup.test') = 1, 'T10 no reemplazó el correo de empresa';
  ASSERT (SELECT count(*) FROM public.collaborator_emails WHERE collaborator_id = v_id) = 2, 'T10b perdió o duplicó correos (debe haber 1 trabajo + 1 personal)';
  UPDATE public.collaborators SET work_email = NULL WHERE id = v_id;
  ASSERT (SELECT count(*) FROM public.collaborator_emails WHERE collaborator_id = v_id AND email_type = 'trabajo') = 0, 'T11 no quitó el correo de empresa al vaciarlo';
END $$;

-- T12..T14 como técnico (staff sin RH): lee, no escribe; «Mis proyectos» sigue resolviendo por collaborator_emails
RESET ROLE;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims', '{"sub":"68f11a7d-f66e-43b2-9db3-5e04f8f5ade6","role":"authenticated"}', true);
DO $$
DECLARE n int;
BEGIN
  ASSERT (SELECT count(*) FROM public.collaborators) >= 259, 'T12 el técnico no lee colaboradores';
  ASSERT (SELECT count(*) FROM public.collaborator_emails WHERE email ILIKE 'osmar.orozco@vindgroup.com.mx') = 1, 'T13 «Mis proyectos» no resuelve por correo';
  UPDATE public.collaborators SET department = 'x' WHERE is_technician;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T14 el técnico pudo editar colaboradores';
END $$;

RESET ROLE;
SELECT 'OK: todas las pruebas de rh_01 pasaron' AS resultado;
ROLLBACK;
