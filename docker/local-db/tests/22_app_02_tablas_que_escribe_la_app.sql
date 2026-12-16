-- Pruebas de supabase/proposals/app_02_tablas_que_escribe_la_app.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/app_02_tablas_que_escribe_la_app.sql; sed '' docker/local-db/tests/22_app_02_tablas_que_escribe_la_app.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/22_app_02_tablas_que_escribe_la_app.sql
-- JOSE = técnico dentro del equipo (se agrega dentro de la prueba) · FER = técnico fuera del proyecto
-- DANY = Calidad (repair_reviews:approve) · ANNY = planner (registro «proyectos») · KEVIN = gerencia

BEGIN;

-- Escenario: un proyecto con un equipo activo y dos daños abiertos con torre; JOSE entra al equipo y FER queda fuera.
SELECT set_config('t.dano', (SELECT d.id::text FROM public.repair_damages d
         WHERE d.status = 'en_proceso' AND d.turbine_id IS NOT NULL
           AND EXISTS (SELECT 1 FROM public.project_teams t WHERE t.project_id = d.project_id AND t.is_active)
           AND (SELECT count(*) FROM public.repair_damages d2 WHERE d2.project_id = d.project_id AND d2.status = 'en_proceso') >= 2
         ORDER BY d.id LIMIT 1), true);
SELECT set_config('t.proy', (SELECT project_id::text FROM public.repair_damages WHERE id = current_setting('t.dano')::uuid), true),
       set_config('t.torre', (SELECT turbine_id::text FROM public.repair_damages WHERE id = current_setting('t.dano')::uuid), true);
SELECT set_config('t.equipo', (SELECT id::text FROM public.project_teams WHERE project_id = current_setting('t.proy')::uuid AND is_active ORDER BY id LIMIT 1), true),
       set_config('t.dano2', (SELECT id::text FROM public.repair_damages WHERE project_id = current_setting('t.proy')::uuid
                                AND status = 'en_proceso' AND id <> current_setting('t.dano')::uuid ORDER BY id LIMIT 1), true),
       set_config('t.otro_proy', (SELECT id::text FROM public.projects_backoffice WHERE id <> current_setting('t.proy')::uuid ORDER BY id LIMIT 1), true),
       set_config('t.material', (SELECT id::text FROM public.materials ORDER BY id LIMIT 1), true),
       set_config('t.jose', (SELECT id::text FROM public.collaborators WHERE user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64'), true),
       set_config('t.fer', (SELECT id::text FROM public.collaborators WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8'), true);
INSERT INTO public.project_technicians (project_id, collaborator_id, team_id, is_active)
VALUES (current_setting('t.proy')::uuid, current_setting('t.jose')::uuid, current_setting('t.equipo')::uuid, true)
ON CONFLICT (project_id, collaborator_id) DO UPDATE SET team_id = EXCLUDED.team_id, is_active = true;
UPDATE public.project_technicians SET is_active = false
 WHERE project_id = current_setting('t.proy')::uuid AND collaborator_id = current_setting('t.fer')::uuid;
SELECT set_config('t.rep', 'aaaaaaaa-0000-5000-8000-000000000001', true),
       set_config('t.foto_hito', 'aaaaaaaa-0000-5000-8000-0000000000f1', true),
       set_config('t.foto_rep', 'aaaaaaaa-0000-5000-8000-0000000000f2', true),
       set_config('t.run1', 'aaaaaaaa-0000-5000-8000-0000000000a1', true),
       set_config('t.run2', 'aaaaaaaa-0000-5000-8000-0000000000a2', true),
       set_config('t.cons', 'aaaaaaaa-0000-5000-8000-0000000000c1', true);

-- T1 estructura y privilegios ------------------------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['daily_reports', 'daily_report_crew', 'photos', 'daily_report_milestones', 'daily_report_segments',
                           'daily_report_time_totals', 'report_signatures', 'process_runs', 'repair_material_consumptions'] LOOP
    ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = ('public.' || t)::regclass), format('T1 %s sin RLS', t);
    ASSERT NOT has_table_privilege('anon', 'public.' || t, 'select'), format('T1 anon lee %s', t);
    ASSERT NOT has_table_privilege('authenticated', 'public.' || t, 'delete'), format('T1 se puede borrar en %s', t);
  END LOOP;
  ASSERT (SELECT count(*) FROM pg_policies WHERE schemaname = 'storage' AND policyname LIKE 'app_files_%') = 3, 'T1 faltan las reglas de los buckets';
END $$;

-- T2 JOSE captura con la app -------------------------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE
  p uuid := current_setting('t.proy')::uuid; eq uuid := current_setting('t.equipo')::uuid; r uuid := current_setting('t.rep')::uuid;
  d uuid := current_setting('t.dano')::uuid; j uuid := current_setting('t.jose')::uuid; n int;
BEGIN
  INSERT INTO public.daily_reports (id, project_id, team_id, report_date, flow, status, planned_minutes, technician_count,
                                    is_non_working_day, opened_by, opened_at)
  VALUES (r, p, eq, '2026-12-15', 'REPARACION_PALAS', 'OPEN', 562, 1, false, j, now());
  -- reenvío: upsert por id, sin duplicar
  INSERT INTO public.daily_reports (id, project_id, team_id, report_date, flow, status, planned_minutes, technician_count,
                                    is_non_working_day, opened_by, opened_at)
  VALUES (r, p, eq, '2026-12-15', 'REPARACION_PALAS', 'OPEN', 562, 1, false, j, now())
  ON CONFLICT (id) DO UPDATE SET status = EXCLUDED.status;
  ASSERT (SELECT count(*) FROM public.daily_reports) = 1, 'T2 el reenvío duplicó el reporte';
  BEGIN
    INSERT INTO public.daily_reports (id, project_id, team_id, report_date, flow, status, planned_minutes, technician_count,
                                      is_non_working_day, opened_by, opened_at)
    VALUES (gen_random_uuid(), current_setting('t.otro_proy')::uuid, eq, '2026-12-16', 'MANTENIMIENTO', 'OPEN', 562, 1, false, j, now());
    ASSERT false, 'T2 aceptó un reporte cuyo equipo es de otro proyecto';
  EXCEPTION WHEN foreign_key_violation OR insufficient_privilege THEN NULL; END;

  INSERT INTO public.daily_report_crew VALUES (r, j, 'PRINCIPAL', true, 'JOSE ROBERTO SANTIAGO NUÑEZ', 'Técnico de mantenimiento');
  INSERT INTO public.photos (id, context, project_id, report_id, photo_kind, taken_by, captured_at, capture_elapsed_ms,
                             capture_boot_count, storage_path, sha256, width_px, height_px, size_bytes, watermark_applied,
                             watermark_text, is_active, comment)
  VALUES (current_setting('t.foto_hito')::uuid, 'DAILY_REPORT', p, r, 'HITO', j, now(), 123456, 7,
          'field-photos/' || p || '/' || r || '/hito.jpg', repeat('a', 64), 1080, 1920, 250000, true, 'WTG-01 15/12/2026', true,
          'Llegada al parque');
  INSERT INTO public.daily_report_milestones (id, report_id, seq, milestone, photo_id, occurred_at, recorded_by, counts_for_hours)
  VALUES (gen_random_uuid(), r, 1, 'LLEGADA_PARQUE', current_setting('t.foto_hito')::uuid, now(), j, true);
  INSERT INTO public.daily_report_segments (report_id, seq, pdf_row, kind, started_at, ended_at, minutes, bucket)
  VALUES (r, 1, 1, 'TRABAJO', now() - interval '2 hours', now(), 120, 'ORDINARIA');
  INSERT INTO public.daily_report_time_totals VALUES (r, 562, 0, 120, 0, 0, 0, 0, 120, now() - interval '2 hours', now(), now());
  INSERT INTO public.report_signatures VALUES (r, 'ENCARGADO_PARQUE', 'Encargado de prueba', repeat('b', 64),
                                               'signatures/' || p || '/' || r || '/' || r || '.png', now(), 0);

  INSERT INTO public.photos (id, context, project_id, damage_id, process_id, photo_type_id, taken_by, taken_by_role, captured_at,
                             capture_elapsed_ms, storage_path, sha256, width_px, height_px, size_bytes, watermark_applied,
                             watermark_text, is_active)
  VALUES (current_setting('t.foto_rep')::uuid, 'REPAIR', p, d, 1, 1, j, 'PRINCIPAL', now(), 5, 'field-photos/' || p || '/' || d || '/rep.jpg',
          repeat('c', 64), 1080, 1920, 250000, true, 'Daño', true);
  BEGIN
    INSERT INTO public.photos (id, context, project_id, damage_id, taken_by, captured_at, capture_elapsed_ms, storage_path, sha256,
                               width_px, height_px, size_bytes, watermark_applied, watermark_text, is_active)
    VALUES (gen_random_uuid(), 'REPAIR', p, d, j, now(), 5, 'x/sin-proceso.jpg', repeat('d', 64), 10, 10, 10, false, '', true);
    ASSERT false, 'T2 aceptó una foto de reparación sin proceso ni tipo';
  EXCEPTION WHEN check_violation THEN NULL; END;

  INSERT INTO public.process_runs (id, damage_id, process_id, collaborator_id, status, params, submitted_at)
  VALUES (current_setting('t.run1')::uuid, d, 1, j, 'ENVIADO_A_CALIDAD', '{"profundidad": 2}', now()),
         (current_setting('t.run2')::uuid, d, 2, j, 'ENVIADO_A_CALIDAD', '{}', now());
  BEGIN UPDATE public.process_runs SET status = 'APROBADO' WHERE id = current_setting('t.run1')::uuid;
    ASSERT false, 'T2 el técnico aprobó su propio proceso';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  INSERT INTO public.repair_material_consumptions (id, project_id, turbine_id, damage_id, material_id, quantity, unit,
                                                   recorded_by, recorded_at)
  VALUES (current_setting('t.cons')::uuid, p, current_setting('t.torre')::uuid, d, current_setting('t.material')::uuid, 2.5, 'kg', j, now());
  BEGIN
    INSERT INTO public.repair_material_consumptions (id, project_id, turbine_id, damage_id, material_id, quantity, unit, recorded_by, recorded_at)
    VALUES (gen_random_uuid(), p, current_setting('t.torre')::uuid, d, current_setting('t.material')::uuid, 0, 'kg', j, now());
    ASSERT false, 'T2 aceptó cantidad 0';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN
    INSERT INTO public.repair_material_consumptions (id, project_id, turbine_id, damage_id, material_id, quantity, unit, recorded_by, recorded_at)
    VALUES (gen_random_uuid(), p, current_setting('t.torre')::uuid, d, current_setting('t.material')::uuid, 1, 'litro', j, now());
    ASSERT false, 'T2 aceptó una unidad que no es de la app';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN DELETE FROM public.repair_material_consumptions WHERE id = current_setting('t.cons')::uuid;
    ASSERT false, 'T2 el técnico borró un consumo';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  INSERT INTO storage.objects (bucket_id, name) VALUES ('field-photos', p || '/' || r || '/hito.jpg');
  BEGIN INSERT INTO storage.objects (bucket_id, name) VALUES ('field-photos', current_setting('t.otro_proy') || '/x/foto.jpg');
    ASSERT false, 'T2 subió un archivo a un proyecto que no es suyo';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  BEGIN UPDATE public.repair_damages SET description = 'cambio desde la app' WHERE id = current_setting('t.dano2')::uuid;
    ASSERT false, 'T2 la app cambió algo más que el estado del daño';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T3 FER, fuera del proyecto, no ve ni escribe -------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"5f4615a4-c138-49ba-9485-710f46b6fdc8","email":"fernando.vallejo@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.daily_reports) = 0, 'T3 un técnico de fuera ve el reporte';
  ASSERT (SELECT count(*) FROM public.photos) = 0, 'T3 un técnico de fuera ve las fotos';
  ASSERT (SELECT count(*) FROM public.repair_material_consumptions) = 0, 'T3 un técnico de fuera ve el consumo';
  BEGIN INSERT INTO public.daily_report_crew VALUES (current_setting('t.rep')::uuid, current_setting('t.fer')::uuid, 'INTEGRANTE', false, 'x', 'y');
    ASSERT false, 'T3 un técnico de fuera escribió en el reporte';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN INSERT INTO storage.objects (bucket_id, name) VALUES ('signatures', current_setting('t.proy') || '/x/firma.png');
    ASSERT false, 'T3 un técnico de fuera subió una firma';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T4 Calidad (DANY) aprueba un proceso y rechaza otro ------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9","email":"danyblasgomez@gmail.com","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  UPDATE public.process_runs SET status = 'APROBADO' WHERE id = current_setting('t.run1')::uuid;
  UPDATE public.process_runs SET status = 'RECHAZADO', quality_comment = 'Falta foto final' WHERE id = current_setting('t.run2')::uuid;
  ASSERT (SELECT quality_reviewed_by = '21ae31ae-2f87-4b3e-9a7c-ebe324ff63c9' AND quality_reviewed_at IS NOT NULL
            FROM public.process_runs WHERE id = current_setting('t.run1')::uuid), 'T4 no se selló quién y cuándo aprobó';
END $$;
RESET ROLE;

-- T5 JOSE reenvía: el rechazado vuelve con otro intento y conserva lo de Calidad; el aprobado no se toca ----------------
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  UPDATE public.process_runs SET status = 'ENVIADO_A_CALIDAD', attempt = 2, quality_comment = NULL, quality_reviewed_by = NULL
   WHERE id = current_setting('t.run2')::uuid;
  ASSERT (SELECT attempt = 2 AND status = 'ENVIADO_A_CALIDAD' AND quality_comment = 'Falta foto final'
            FROM public.process_runs WHERE id = current_setting('t.run2')::uuid), 'T5 el reenvío borró la revisión de Calidad';
  BEGIN UPDATE public.process_runs SET params = '{"profundidad": 3}' WHERE id = current_setting('t.run1')::uuid;
    ASSERT false, 'T5 la app cambió un proceso aprobado';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  -- anular un consumo: se sella y ya no se toca
  UPDATE public.repair_material_consumptions SET voided = true WHERE id = current_setting('t.cons')::uuid;
  ASSERT (SELECT voided_at IS NOT NULL AND voided_by = current_setting('t.jose')::uuid
            FROM public.repair_material_consumptions WHERE id = current_setting('t.cons')::uuid), 'T5 la anulación no quedó sellada';
  BEGIN UPDATE public.repair_material_consumptions SET quantity = 9 WHERE id = current_setting('t.cons')::uuid;
    ASSERT false, 'T5 se editó un consumo anulado';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;

  -- finalizar el daño desde la app; después ya no entra nada de ese daño
  UPDATE public.repair_damages SET status = 'finalizado' WHERE id = current_setting('t.dano')::uuid;
  ASSERT (SELECT finalized_by = current_setting('t.jose')::uuid FROM public.repair_damages WHERE id = current_setting('t.dano')::uuid),
         'T5 no quedó quién finalizó el daño';
  BEGIN
    INSERT INTO public.process_runs (id, damage_id, process_id, collaborator_id, status, params)
    VALUES (gen_random_uuid(), current_setting('t.dano')::uuid, 3, current_setting('t.jose')::uuid, 'BORRADOR', '{}');
    ASSERT false, 'T5 entró un proceso a un daño finalizado';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T6 el portal: la planner ve el reporte y corrige el daño; gerencia ve todo --------------------------------------------
-- Desde per_06 corrige datos de reparación quien revisa reparaciones: ANNY pasa a planner de palas dentro de la prueba
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key('77443e72-4006-4a46-97b6-67c015761db9', 'planner_palas');
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ DECLARE n int; BEGIN
  ASSERT (SELECT count(*) FROM public.daily_reports) = 1, 'T6 la planner no ve el reporte';
  UPDATE public.repair_damages SET description = 'corregido en el portal' WHERE id = current_setting('t.dano2')::uuid; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, 'T6 la planner no pudo corregir el daño';
END $$;
RESET ROLE;
-- Desde per_07 las fotos de reparación y de reportes las ve quien tiene alcance y afinidad (TI); el supervisor no (RN-PER-03)
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.photos) = 0, 'T6 el supervisor ve fotos de reparación';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.photos) = 2, 'T6 TI no ve las fotos';
  ASSERT (SELECT count(*) FROM storage.objects WHERE bucket_id = 'field-photos') >= 1, 'T6 TI no ve los archivos';
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de app_02 (tablas que escribe la app) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public'
              AND c.table_name IN ('daily_reports', 'daily_report_crew', 'photos', 'daily_report_milestones', 'daily_report_segments',
                                   'daily_report_time_totals', 'report_signatures', 'process_runs', 'repair_material_consumptions')),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f')
              AND con.conrelid IN ('public.daily_reports'::regclass, 'public.daily_report_crew'::regclass, 'public.photos'::regclass,
                                   'public.daily_report_milestones'::regclass, 'public.daily_report_segments'::regclass,
                                   'public.daily_report_time_totals'::regclass, 'public.report_signatures'::regclass,
                                   'public.process_runs'::regclass, 'public.repair_material_consumptions'::regclass)));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
