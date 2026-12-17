-- Pruebas de supabase/proposals/hrs_01_ajustes_de_horas.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/hrs_01_ajustes_de_horas.sql; sed '' docker/local-db/tests/63_hrs_01_ajustes_de_horas.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/63_hrs_01_ajustes_de_horas.sql
-- JOSE = técnico del equipo (manda el reporte con la app) · ANNY = planner de palas (field_reports:write)
-- KEVIN = supervisor (sin field_reports:write)

BEGIN;

-- Escenario: proyecto de palas con equipo activo; JOSE entra al equipo; ANNY pasa a planner de palas
SELECT set_config('t.dano', (SELECT d.id::text FROM public.repair_damages d
         WHERE d.status = 'en_proceso' AND d.turbine_id IS NOT NULL
           AND EXISTS (SELECT 1 FROM public.project_teams t WHERE t.project_id = d.project_id AND t.is_active)
         ORDER BY d.id LIMIT 1), true);
SELECT set_config('t.proy', (SELECT project_id::text FROM public.repair_damages WHERE id = current_setting('t.dano')::uuid), true);
SELECT set_config('t.equipo', (SELECT id::text FROM public.project_teams WHERE project_id = current_setting('t.proy')::uuid AND is_active ORDER BY id LIMIT 1), true),
       set_config('t.jose', (SELECT id::text FROM public.collaborators WHERE user_id = 'c0738b61-0f7f-45a7-b57f-d643bfa2fd64'), true),
       set_config('t.fer', (SELECT id::text FROM public.collaborators WHERE user_id = '5f4615a4-c138-49ba-9485-710f46b6fdc8'), true),
       set_config('t.rep', 'aaaaaaaa-0000-5000-8000-000000000063', true);
INSERT INTO public.project_technicians (project_id, collaborator_id, team_id, is_active)
VALUES (current_setting('t.proy')::uuid, current_setting('t.jose')::uuid, current_setting('t.equipo')::uuid, true)
ON CONFLICT (project_id, collaborator_id) DO UPDATE SET team_id = EXCLUDED.team_id, is_active = true;
SELECT set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
SELECT public.set_user_role_key('77443e72-4006-4a46-97b6-67c015761db9', 'planner_palas');
RESET ROLE;

-- T1 estructura y privilegios ------------------------------------------------------------------------------------------
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['hour_adjustment_reasons', 'daily_report_adjustments'] LOOP
    ASSERT (SELECT relrowsecurity FROM pg_class WHERE oid = ('public.' || t)::regclass), format('T1 %s sin RLS', t);
    ASSERT NOT has_table_privilege('anon', 'public.' || t, 'select'), format('T1 anon lee %s', t);
    ASSERT NOT has_table_privilege('authenticated', 'public.' || t, 'delete'), format('T1 se puede borrar en %s', t);
  END LOOP;
  ASSERT NOT has_table_privilege('authenticated', 'public.daily_report_adjustments', 'update'), 'T1 un ajuste se puede editar';
  ASSERT (SELECT count(*) FROM public.hour_adjustment_reasons) = 0, 'T1 el catálogo de motivos debía empezar vacío';
  ASSERT (SELECT bool_and(coalesce(reloptions::text, '') LIKE '%security_invoker=true%') FROM pg_class
           WHERE relname IN ('daily_report_segments_effective', 'daily_report_time_totals_effective')), 'T1 las vistas no usan la RLS de quien consulta';
END $$;

-- T2 JOSE manda el reporte firmado con la app ---------------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE p uuid := current_setting('t.proy')::uuid; r uuid := current_setting('t.rep')::uuid; j uuid := current_setting('t.jose')::uuid;
BEGIN
  INSERT INTO public.daily_reports (id, project_id, team_id, report_date, flow, status, planned_minutes, technician_count,
                                    is_non_working_day, opened_by, opened_at)
  VALUES (r, p, current_setting('t.equipo')::uuid, '2026-12-17', 'REPARACION_PALAS', 'CLOSED', 562, 2, false, j, now());
  INSERT INTO public.daily_report_crew VALUES (r, j, 'PRINCIPAL', true, 'JOSE', 'Técnico'),
                                              (r, current_setting('t.fer')::uuid, 'AYUDANTE', false, 'FER', 'Técnico');
  INSERT INTO public.daily_report_segments (report_id, seq, pdf_row, kind, started_at, ended_at, minutes, bucket)
  VALUES (r, 1, 1, 'TRASLADO', now() - interval '3 hours', now() - interval '150 minutes', 30, 'ORDINARIA'),
         (r, 2, 2, 'TRABAJO', now() - interval '150 minutes', now() - interval '30 minutes', 120, 'ORDINARIA');
  INSERT INTO public.daily_report_time_totals VALUES (r, 562, 30, 120, 0, 0, 0, 0, 150, now() - interval '3 hours', now(), now());
  INSERT INTO public.report_signatures VALUES (r, 'ENCARGADO_PARQUE', 'Encargado', repeat('b', 64),
                                               'signatures/' || p || '/' || r || '/' || r || '.png', now(), 0);
END $$;
RESET ROLE;

-- T3 la planner ya no sobrescribe el dato de la app ----------------------------------------------------------------------
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE r uuid := current_setting('t.rep')::uuid; n int;
BEGIN
  ASSERT (SELECT count(*) FROM public.daily_reports WHERE id = r) = 1, 'T3 la planner no ve el reporte';
  UPDATE public.daily_report_segments SET minutes = 90 WHERE report_id = r AND seq = 2; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T3 la planner sobrescribió un renglón de la app';
  UPDATE public.daily_report_time_totals SET total_minutes = 100 WHERE report_id = r; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T3 la planner sobrescribió los totales de la app';
  UPDATE public.daily_report_crew SET day_role = 'INTEGRANTE' WHERE report_id = r; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T3 la planner cambió los integrantes';
  UPDATE public.report_signatures SET signer_name = 'Otro' WHERE report_id = r; GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 0, 'T3 la planner cambió la firma';

  -- sin motivo en el catálogo no se ajusta
  BEGIN
    INSERT INTO public.daily_report_adjustments (report_id, seq, field, new_value, reason_code, justification)
    VALUES (r, 2, 'minutes', '90', 'error_captura', 'El técnico olvidó cerrar el tramo');
    ASSERT false, 'T3 se ajustó con un motivo que no existe';
  EXCEPTION WHEN check_violation OR foreign_key_violation THEN NULL; END;
  INSERT INTO public.hour_adjustment_reasons (code, name) VALUES ('error_captura', 'Error de captura en la app'),
                                                                  ('motivo_viejo', 'Motivo que ya no se usa');
  UPDATE public.hour_adjustment_reasons SET is_active = false WHERE code = 'motivo_viejo';
END $$;

-- T4 la planner ajusta renglones; la vista da app + último ajuste y el total del día se recalcula solo ------------------
DO $$
DECLARE r uuid := current_setting('t.rep')::uuid;
BEGIN
  INSERT INTO public.daily_report_adjustments (report_id, seq, field, new_value, reason_code, justification)
  VALUES (r, 2, 'minutes', '090', 'error_captura', 'El técnico olvidó cerrar el tramo a tiempo');
  ASSERT (SELECT old_value = '120' AND new_value = '90' AND adjusted_by = '77443e72-4006-4a46-97b6-67c015761db9'
            FROM public.daily_report_adjustments WHERE report_id = r AND field = 'minutes'),
         'T4 el valor anterior, el valor nuevo o quién no quedaron bien';
  INSERT INTO public.daily_report_adjustments (report_id, seq, field, new_value, reason_code, justification)
  VALUES (r, 2, 'minutes', '100', 'error_captura', 'Corrección con el registro del encargado');
  ASSERT (SELECT old_value FROM public.daily_report_adjustments WHERE report_id = r AND field = 'minutes' AND new_value = '100') = '90',
         'T4 el segundo ajuste no tomó como anterior el primer ajuste';
  INSERT INTO public.daily_report_adjustments (report_id, seq, field, new_value, reason_code, justification)
  VALUES (r, 2, 'is_rework', 'TRUE', 'error_captura', 'La torre tenía NC de retrabajo abierta');
  ASSERT (SELECT minutes = 100 AND is_rework AND app_minutes = 120 AND NOT app_is_rework AND adjustments = 3
            FROM public.daily_report_segments_effective WHERE report_id = r AND seq = 2), 'T4 la vista de renglones no da app + último ajuste';
  ASSERT (SELECT minutes = 30 AND adjustments = 0 FROM public.daily_report_segments_effective WHERE report_id = r AND seq = 1),
         'T4 un renglón sin ajustes cambió en la vista';
  -- total recalculado: 150 de la app − 20 del trabajo ajustado (120 → 100) = 130; × 2 integrantes = 260 minutos-hombre
  ASSERT (SELECT total_minutes = 130 AND work_minutes = 100 AND travel_minutes = 30 AND app_total_minutes = 150
             AND technician_count = 2 AND man_minutes = 260 AND is_signed AND adjusted_rows = 1
            FROM public.daily_report_time_totals_effective WHERE report_id = r), 'T4 el total del día no se recalculó con el renglón ajustado';
  -- el trabajo sube a 180 min y cruza el fin de la jornada (ordinary_end_at): 150 ordinarios + 30 extra, como lo parte la app
  INSERT INTO public.daily_report_adjustments (report_id, seq, field, new_value, reason_code, justification)
  VALUES (r, 2, 'minutes', '180', 'error_captura', 'El encargado confirma que terminaron más tarde');
  ASSERT (SELECT bucket IS NULL AND ordinary_minutes = 150 AND extra_minutes = 30 AND work_minutes = 150 AND overtime_minutes = 30
            FROM public.daily_report_segments_effective WHERE report_id = r AND seq = 2), 'T4 el renglón que cruza la jornada no se partió';
  ASSERT (SELECT work_minutes = 150 AND overtime_minutes = 30 AND total_minutes = 210 AND man_minutes = 420
            FROM public.daily_report_time_totals_effective WHERE report_id = r), 'T4 lo que pasó de la jornada no se fue a extra';
  -- el traslado era comida: pasa a no computable (a cualquier hora) y sale del total (210 − 30 = 180)
  INSERT INTO public.daily_report_adjustments (report_id, seq, field, new_value, reason_code, justification)
  VALUES (r, 1, 'kind', 'comida', 'error_captura', 'El tramo fue la comida, no un traslado');
  ASSERT (SELECT bucket = 'NO_COMPUTABLE' AND non_computable_minutes = 30 AND travel_minutes = 0
            FROM public.daily_report_segments_effective WHERE report_id = r AND seq = 1), 'T4 la comida no quedó no computable';
  ASSERT (SELECT total_minutes = 180 AND travel_minutes = 0 AND non_computable_minutes = 30 AND work_minutes = 150
             AND overtime_minutes = 30 AND man_minutes = 360 AND adjusted_rows = 2
            FROM public.daily_report_time_totals_effective WHERE report_id = r), 'T4 el total no se recalculó al cambiar el tipo';
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT minutes FROM public.daily_report_segments WHERE report_id = current_setting('t.rep')::uuid AND seq = 2) = 120
     AND (SELECT total_minutes FROM public.daily_report_time_totals WHERE report_id = current_setting('t.rep')::uuid) = 150
     AND (SELECT signer_name FROM public.report_signatures WHERE report_id = current_setting('t.rep')::uuid) = 'Encargado',
         'T4 el dato de la app o la firma cambiaron';
END $$;

-- T5 reglas: valores inválidos, motivo inactivo, igual al vigente, campo que no va, y no se edita ni borra un ajuste -----
SELECT set_config('request.jwt.claims', '{"sub":"77443e72-4006-4a46-97b6-67c015761db9","email":"anny.martinez@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE r uuid := current_setting('t.rep')::uuid;
BEGIN
  BEGIN
    INSERT INTO public.daily_report_adjustments (report_id, seq, field, new_value, reason_code, justification)
    VALUES (r, 2, 'minutes', '180', 'error_captura', 'Mismo valor que el vigente');
    ASSERT false, 'T5 aceptó un ajuste igual al valor vigente';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN
    INSERT INTO public.daily_report_adjustments (report_id, seq, field, new_value, reason_code, justification)
    VALUES (r, 2, 'minutes', 'una hora', 'error_captura', 'Valor que no es número');
    ASSERT false, 'T5 aceptó minutos que no son número';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  BEGIN
    INSERT INTO public.daily_report_adjustments (report_id, seq, field, new_value, reason_code, justification)
    VALUES (r, 2, 'kind', 'DESCANSO', 'error_captura', 'Tipo que no existe en la app');
    ASSERT false, 'T5 aceptó un tipo de renglón que no existe';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  BEGIN
    INSERT INTO public.daily_report_adjustments (report_id, seq, field, new_value, reason_code, justification)
    VALUES (r, 1, 'minutes', '25', 'motivo_viejo', 'Motivo desactivado por Operaciones');
    ASSERT false, 'T5 aceptó un motivo inactivo';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN
    INSERT INTO public.daily_report_adjustments (report_id, seq, field, new_value, reason_code, justification)
    VALUES (r, 1, 'minutes', '25', 'error_captura', 'corto');
    ASSERT false, 'T5 aceptó una justificación de menos de 10 caracteres';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN
    INSERT INTO public.daily_report_adjustments (report_id, seq, field, new_value, reason_code, justification)
    VALUES (r, 1, 'total_minutes', '140', 'error_captura', 'El total ya no se ajusta a mano');
    ASSERT false, 'T5 aceptó ajustar el total a mano (se recalcula solo)';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN
    INSERT INTO public.daily_report_adjustments (report_id, seq, field, new_value, reason_code, justification)
    VALUES (r, 1, 'bucket', 'HORAS_EXTRAS', 'error_captura', 'La clasificación sale de las reglas de la app');
    ASSERT false, 'T5 aceptó ajustar la clasificación a mano';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN
    INSERT INTO public.daily_report_adjustments (report_id, seq, field, new_value, reason_code, justification)
    VALUES (r, NULL, 'minutes', '140', 'error_captura', 'Ajuste sin renglón');
    ASSERT false, 'T5 aceptó un ajuste sin renglón';
  EXCEPTION WHEN not_null_violation THEN NULL; END;
  BEGIN
    INSERT INTO public.daily_report_adjustments (report_id, seq, field, new_value, reason_code, justification)
    VALUES (r, 9, 'minutes', '10', 'error_captura', 'Renglón que no existe');
    ASSERT false, 'T5 aceptó un renglón que no existe';
  EXCEPTION WHEN foreign_key_violation THEN NULL; END;
  BEGIN
    UPDATE public.daily_report_adjustments SET new_value = '999' WHERE report_id = r;
    ASSERT false, 'T5 se editó un ajuste';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    DELETE FROM public.daily_report_adjustments WHERE report_id = r;
    ASSERT false, 'T5 se borró un ajuste';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

-- T6 el técnico y el supervisor no ajustan; el técnico ve los ajustes de su reporte y la app sigue reenviando -------------
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$
DECLARE r uuid := current_setting('t.rep')::uuid; n int;
BEGIN
  ASSERT (SELECT count(*) FROM public.daily_report_adjustments WHERE report_id = r) = 5, 'T6 el técnico no ve los ajustes de su reporte';
  BEGIN
    INSERT INTO public.daily_report_adjustments (report_id, seq, field, new_value, reason_code, justification)
    VALUES (r, 1, 'minutes', '25', 'error_captura', 'El técnico intenta ajustar');
    ASSERT false, 'T6 el técnico ajustó horas';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  -- reenvío de la app (upsert del mismo renglón)
  INSERT INTO public.daily_report_segments (report_id, seq, pdf_row, kind, started_at, ended_at, minutes, bucket)
  SELECT report_id, seq, pdf_row, kind, started_at, ended_at, minutes, bucket FROM public.daily_report_segments WHERE report_id = r AND seq = 1
  ON CONFLICT (report_id, seq) DO UPDATE SET minutes = EXCLUDED.minutes;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 1, 'T6 la app ya no puede reenviar sus renglones';
END $$;
RESET ROLE;
SELECT set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  BEGIN
    INSERT INTO public.daily_report_adjustments (report_id, seq, field, new_value, reason_code, justification)
    VALUES (current_setting('t.rep')::uuid, 1, 'minutes', '25', 'error_captura', 'El supervisor intenta ajustar');
    ASSERT false, 'T6 el supervisor ajustó horas';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    INSERT INTO public.hour_adjustment_reasons (code, name) VALUES ('del_supervisor', 'Motivo del supervisor');
    ASSERT false, 'T6 el supervisor agregó motivos';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;

SELECT 'OK: todas las pruebas de hrs_01 (ajustes de horas) pasaron' AS resultado;

-- Para comparar con el diagrama (spec_vs_db.mjs)
\pset format unaligned
\pset tuples_only on
\echo SPEC_DB_JSON
SELECT json_build_object(
  'cols', (SELECT json_agg(json_build_object('t', c.table_name, 'c', c.column_name, 'type', c.udt_name, 'nn', c.is_nullable = 'NO'))
             FROM information_schema.columns c
            WHERE c.table_schema = 'public' AND c.table_name IN ('hour_adjustment_reasons', 'daily_report_adjustments')),
  'cons', (SELECT json_agg(json_build_object('t', con.conrelid::regclass::text, 'type', con.contype,
                    'cols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
                               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n),
                    'ref', CASE WHEN con.contype = 'f' THEN con.confrelid::regclass::text END,
                    'refcols', (SELECT json_agg(a.attname ORDER BY k.o) FROM unnest(con.confkey) WITH ORDINALITY k(n, o)
                                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.n)))
             FROM pg_constraint con
            WHERE con.contype IN ('p', 'f')
              AND con.conrelid IN ('public.hour_adjustment_reasons'::regclass, 'public.daily_report_adjustments'::regclass)));
\echo FIN_SPEC_DB_JSON

ROLLBACK;
