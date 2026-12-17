-- Pruebas de supabase/proposals/app_04_avance_diario_de_danos.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/app_04_avance_diario_de_danos.sql; sed '' docker/local-db/tests/61_app_04_avance_diario_de_danos.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/61_app_04_avance_diario_de_danos.sql
-- JOSE = técnico dentro del equipo (se agrega dentro de la prueba) · FER = técnico fuera del proyecto
-- DANY = Calidad (repair_reviews:approve) · DEMO = cliente

BEGIN;

-- Escenario: un proyecto con equipo activo y dos daños abiertos con torre; JOSE entra al equipo y FER queda fuera.
SELECT set_config('t.dano', (SELECT d.id::text FROM public.repair_damages d
         WHERE d.status = 'en_proceso' AND d.turbine_id IS NOT NULL
           AND EXISTS (SELECT 1 FROM public.project_teams t WHERE t.project_id = d.project_id AND t.is_active)
           AND (SELECT count(*) FROM public.repair_damages d2 WHERE d2.project_id = d.project_id AND d2.status = 'en_proceso'
                  AND d2.turbine_id IS NOT NULL) >= 2
         ORDER BY d.id LIMIT 1), true);
SELECT set_config('t.proy', (SELECT project_id::text FROM public.repair_damages WHERE id = current_setting('t.dano')::uuid), true),
       set_config('t.torre', (SELECT turbine_id::text FROM public.repair_damages WHERE id = current_setting('t.dano')::uuid), true);
SELECT set_config('t.equipo', (SELECT id::text FROM public.project_teams WHERE project_id = current_setting('t.proy')::uuid AND is_active ORDER BY id LIMIT 1), true),
       set_config('t.dano2', (SELECT id::text FROM public.repair_damages WHERE project_id = current_setting('t.proy')::uuid
                                AND status = 'en_proceso' AND turbine_id IS NOT NULL AND id <> current_setting('t.dano')::uuid ORDER BY id LIMIT 1), true),
       set_config('t.dano_otro', (SELECT id::text FROM public.repair_damages WHERE project_id <> current_setting('t.proy')::uuid
                                    AND turbine_id IS NOT NULL ORDER BY id LIMIT 1), true),
       set_config('t.otra_torre', (SELECT id::text FROM public.wind_turbines WHERE id <> (SELECT turbine_id FROM public.repair_damages
                                     WHERE id = current_setting('t.dano')::uuid) ORDER BY id LIMIT 1), true),
       set_config('t.jose', (SELECT id::text FROM public.collaborators WHERE user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64'), true),
       set_config('t.fer', (SELECT id::text FROM public.collaborators WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8'), true);
SELECT set_config('t.torre_otro', (SELECT turbine_id::text FROM public.repair_damages WHERE id = current_setting('t.dano_otro')::uuid), true);
INSERT INTO public.project_technicians (project_id, collaborator_id, team_id, is_active)
VALUES (current_setting('t.proy')::uuid, current_setting('t.jose')::uuid, current_setting('t.equipo')::uuid, true)
ON CONFLICT (project_id, collaborator_id) DO UPDATE SET team_id = EXCLUDED.team_id, is_active = true;
UPDATE public.project_technicians SET is_active = false
 WHERE project_id = current_setting('t.proy')::uuid AND collaborator_id = current_setting('t.fer')::uuid;
SELECT set_config('t.rep', 'aaaaaaaa-0000-5000-8000-000000000061', true),
       set_config('t.av1', 'aaaaaaaa-0000-5000-8000-0000000061a1', true),
       set_config('t.av2', 'aaaaaaaa-0000-5000-8000-0000000061a2', true);

-- T1 estructura y privilegios ------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.damage_day_progress'::regclass), 'T1 sin RLS';
  ASSERT NOT has_table_privilege('anon', 'public.damage_day_progress', 'select'), 'T1 anon lee el avance';
  ASSERT NOT has_table_privilege('authenticated', 'public.damage_day_progress', 'delete'), 'T1 se puede borrar el avance';
  ASSERT has_table_privilege('authenticated', 'public.damage_day_progress', 'insert'), 'T1 la app no puede insertar';
END $$;

-- T2 JOSE manda el avance del día con la app ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  p uuid := current_setting('t.proy')::uuid; eq uuid := current_setting('t.equipo')::uuid; r uuid := current_setting('t.rep')::uuid;
  d uuid := current_setting('t.dano')::uuid; tor uuid := current_setting('t.torre')::uuid; j uuid := current_setting('t.jose')::uuid;
  a uuid := current_setting('t.av1')::uuid;
BEGIN
  INSERT INTO public.daily_reports (id, project_id, team_id, report_date, flow, status, planned_minutes, technician_count,
                                    is_non_working_day, opened_by, opened_at)
  VALUES (r, p, eq, '2026-12-17', 'REPARACION_PALAS', 'OPEN', 562, 1, false, j, now());

  INSERT INTO public.damage_day_progress (id, project_id, turbine_id, damage_id, report_id, report_date, process_id_at_close,
                                          done_count_at_close, state, photo_id, photo_sha256, storage_path, photo_captured_at,
                                          photo_capture_elapsed_ms, photo_capture_boot_count, photo_watermark_text, gps_lat, gps_lon,
                                          gps_accuracy_m, recorded_by, recorded_at)
  VALUES (a, p, tor, d, r, '2026-12-17', 4, 3, 'ESPERANDO_CURADO', gen_random_uuid(), repeat('a', 64),
          'field-photos/' || p || '/' || d || '/avance/foto1.jpg', now(), 1000, 3, 'WTG 17/12/2026', 23.7, -99.1, 5, j, now());
  -- reenvío con otra foto: mismo id, queda la última
  INSERT INTO public.damage_day_progress (id, project_id, turbine_id, damage_id, report_id, report_date, process_id_at_close,
                                          done_count_at_close, state, photo_id, photo_sha256, storage_path, recorded_by, recorded_at)
  VALUES (a, p, tor, d, r, '2026-12-17', 4, 3, 'ESPERANDO_CURADO', gen_random_uuid(), repeat('b', 64),
          'field-photos/' || p || '/' || d || '/avance/foto2.jpg', j, now())
  ON CONFLICT (id) DO UPDATE SET photo_id = EXCLUDED.photo_id, photo_sha256 = EXCLUDED.photo_sha256,
                                 storage_path = EXCLUDED.storage_path, updated_at = now();
  ASSERT (SELECT count(*) FROM public.damage_day_progress) = 1, 'T2 el reenvío duplicó el avance';
  ASSERT (SELECT storage_path LIKE '%foto2.jpg' FROM public.damage_day_progress WHERE id = a), 'T2 no quedó la última foto';
END $$;

-- T3 reglas del documento ------------------------------------------------------------------------------------------------
DO $$
DECLARE
  p uuid := current_setting('t.proy')::uuid; r uuid := current_setting('t.rep')::uuid; j uuid := current_setting('t.jose')::uuid;
  d2 uuid := current_setting('t.dano2')::uuid; tor2 uuid := (SELECT turbine_id FROM public.repair_damages WHERE id = current_setting('t.dano2')::uuid);
  foto text := 'field-photos/' || p || '/x/avance/f.jpg';
BEGIN
  BEGIN
    INSERT INTO public.damage_day_progress (id, project_id, turbine_id, damage_id, report_id, report_date, process_id_at_close,
                                            done_count_at_close, state, photo_id, photo_sha256, storage_path, recorded_by, recorded_at)
    VALUES (gen_random_uuid(), p, tor2, d2, r, '2026-12-17', 2, 1, 'OTRO', gen_random_uuid(), repeat('c', 64), foto, j, now());
    ASSERT false, 'T3 aceptó estado OTRO sin comentario';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN
    INSERT INTO public.damage_day_progress (id, project_id, turbine_id, damage_id, report_id, report_date, process_id_at_close,
                                            done_count_at_close, state, recorded_by, recorded_at)
    VALUES (gen_random_uuid(), p, tor2, d2, r, '2026-12-17', 2, 1, 'EN_CURSO', j, now());
    ASSERT false, 'T3 aceptó un avance sin foto ni motivo';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN
    INSERT INTO public.damage_day_progress (id, project_id, turbine_id, damage_id, report_id, report_date, process_id_at_close,
                                            done_count_at_close, state, no_photo_reason, recorded_by, recorded_at)
    VALUES (gen_random_uuid(), p, tor2, d2, r, '2026-12-17', 2, 1, 'EN_CURSO', 'sin luz', j, now());
    ASSERT false, 'T3 aceptó un motivo de menos de 10 caracteres';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN
    INSERT INTO public.damage_day_progress (id, project_id, turbine_id, damage_id, report_id, report_date, process_id_at_close,
                                            done_count_at_close, state, recorded_by, recorded_at)
    VALUES (gen_random_uuid(), p, tor2, d2, r, '2026-12-17', 12, 12, 'CONCLUIDO', j, now());
    ASSERT false, 'T3 aceptó un daño concluido con proceso pendiente';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN
    INSERT INTO public.damage_day_progress (id, project_id, turbine_id, damage_id, report_id, report_date, process_id_at_close,
                                            done_count_at_close, state, no_photo_reason, recorded_by, recorded_at)
    VALUES (gen_random_uuid(), p, current_setting('t.otra_torre')::uuid, d2, r, '2026-12-17', 2, 1, 'EN_CURSO',
            'la cámara no abrió', j, now());
    ASSERT false, 'T3 aceptó una torre que no es la del daño';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN
    INSERT INTO public.damage_day_progress (id, project_id, turbine_id, damage_id, report_id, report_date, process_id_at_close,
                                            done_count_at_close, state, no_photo_reason, recorded_by, recorded_at)
    VALUES (gen_random_uuid(), p, tor2, d2, r, '2026-12-16', 2, 1, 'EN_CURSO', 'la cámara no abrió', j, now());
    ASSERT false, 'T3 aceptó una fecha distinta a la del reporte';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN
    INSERT INTO public.damage_day_progress (id, project_id, turbine_id, damage_id, report_id, report_date, process_id_at_close,
                                            done_count_at_close, state, no_photo_reason, recorded_by, recorded_at)
    VALUES (gen_random_uuid(), p, current_setting('t.torre_otro')::uuid, current_setting('t.dano_otro')::uuid, r, '2026-12-17',
            2, 1, 'EN_CURSO', 'la cámara no abrió', j, now());
    ASSERT false, 'T3 aceptó un daño de otro proyecto';
  EXCEPTION WHEN foreign_key_violation OR check_violation THEN NULL; END;

  -- válidos: concluido sin foto y detenido con motivo
  INSERT INTO public.damage_day_progress (id, project_id, turbine_id, damage_id, report_id, report_date, done_count_at_close,
                                          state, recorded_by, recorded_at)
  VALUES (current_setting('t.av2')::uuid, p, tor2, d2, r, '2026-12-17', 12, 'CONCLUIDO', j, now());
  ASSERT (SELECT count(*) FROM public.damage_day_progress) = 2, 'T3 no guardó el avance concluido';
END $$;
RESET ROLE;

-- T4 FER (fuera del proyecto) no escribe ni lee ---------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.damage_day_progress) = 0, 'T4 FER ve el avance de otro proyecto';
  BEGIN
    UPDATE public.damage_day_progress SET comment = 'x';
    ASSERT NOT FOUND, 'T4 FER cambió el avance';
  END;
  BEGIN
    INSERT INTO public.damage_day_progress (id, project_id, turbine_id, damage_id, report_id, report_date, done_count_at_close,
                                            state, recorded_by, recorded_at)
    VALUES (gen_random_uuid(), current_setting('t.proy')::uuid, current_setting('t.torre')::uuid, current_setting('t.dano')::uuid,
            current_setting('t.rep')::uuid, '2026-12-17', 12, 'CONCLUIDO', current_setting('t.fer')::uuid, now());
    ASSERT false, 'T4 FER escribió avance en un proyecto que no es suyo';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T5 Calidad lee lo que ve del daño, no escribe; el cliente no ve lo que no está liberado ---------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE ve boolean := current_setting('t.dano')::uuid IN (SELECT private.visible_damage_ids());
BEGIN
  ASSERT ve, 'T5 Calidad debería ver el daño de prueba (afinidad repair_reviews:approve)';
  ASSERT (SELECT count(*) FROM public.damage_day_progress WHERE damage_id = current_setting('t.dano')::uuid) = 1,
         'T5 Calidad no ve el avance del daño';
  BEGIN
    INSERT INTO public.damage_day_progress (id, project_id, turbine_id, damage_id, report_id, report_date, done_count_at_close,
                                            state, recorded_by, recorded_at)
    VALUES (gen_random_uuid(), current_setting('t.proy')::uuid, current_setting('t.torre')::uuid, current_setting('t.dano')::uuid,
            current_setting('t.rep')::uuid, '2026-12-17', 12, 'CONCLUIDO', current_setting('t.jose')::uuid, now());
    ASSERT false, 'T5 Calidad escribió avance (es dato de la app)';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"ffaf29ed-4ad2-47ae-8caf-9b7009ded6c6","email":"demo@vindgroup.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.damage_day_progress) = 0, 'T5 el cliente ve el avance de daños sin liberar';
END $$;
RESET ROLE;

-- T6 daño finalizado: ya no se cambia su avance; nadie borra ----------------------------------------------------------------
UPDATE public.repair_damages SET status = 'finalizado' WHERE id = current_setting('t.dano')::uuid;
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN
    UPDATE public.damage_day_progress SET comment = 'cambio tardío' WHERE id = current_setting('t.av1')::uuid;
    ASSERT false, 'T6 se cambió el avance de un daño finalizado';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    DELETE FROM public.damage_day_progress WHERE id = current_setting('t.av2')::uuid;
    ASSERT false, 'T6 la app borró un avance';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de app_04 (avance diario de daños) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND c.table_name = 'damage_day_progress'),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f') AND con.conrelid = 'public.damage_day_progress'::regclass));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
