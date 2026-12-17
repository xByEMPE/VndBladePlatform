-- Pruebas de supabase/proposals/avi_02_aviso_constancias_7_dias.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/avi_02_aviso_constancias_7_dias.sql; sed '' docker/local-db/tests/71_avi_02_aviso_constancias_7_dias.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/71_avi_02_aviso_constancias_7_dias.sql

BEGIN;

INSERT INTO public.courses (code, name) VALUES ('prb071_curso', 'Curso de prueba 071');
INSERT INTO public.collaborator_trainings (collaborator_id, course_code, completed_on, expires_on)
SELECT c.id, 'prb071_curso', current_date - 300, current_date + x.dias
  FROM (SELECT id, row_number() OVER (ORDER BY id) AS n FROM public.collaborators WHERE is_active ORDER BY id LIMIT 2) c
  JOIN (VALUES (1, 5), (2, 10)) AS x(n, dias) ON x.n = c.n;

DO $$ BEGIN
  ASSERT (SELECT value FROM public.business_parameters WHERE code = 'training_expiry_notice_days') = 7, 'T1 el aviso no está en 7 días';
  ASSERT (SELECT status FROM public.collaborator_training_status WHERE course_code = 'prb071_curso' AND expires_on = current_date + 5) = 'por_vencer',
         'T1 la que vence en 5 días no está por vencer';
  ASSERT (SELECT status FROM public.collaborator_training_status WHERE course_code = 'prb071_curso' AND expires_on = current_date + 10) = 'vigente',
         'T1 la que vence en 10 días ya no debe avisar';
END $$;

SELECT 'OK: todas las pruebas de avi_02 (aviso de constancias a 7 días) pasaron' AS resultado;

ROLLBACK;
