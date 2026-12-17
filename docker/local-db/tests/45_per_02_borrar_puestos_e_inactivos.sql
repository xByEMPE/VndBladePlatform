-- Pruebas de supabase/proposals/per_02_borrar_puestos_e_inactivos.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/per_02_borrar_puestos_e_inactivos.sql; sed '' docker/local-db/tests/45_per_02_borrar_puestos_e_inactivos.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/45_per_02_borrar_puestos_e_inactivos.sql

BEGIN;

-- T1 ya no hay inactivos ni puestos que ya no existen; de VISUS no queda ni el puesto ni su gente ---------------------------
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.collaborators WHERE NOT is_active), 'T1 quedan colaboradores inactivos';
  ASSERT (SELECT count(*) FROM public.collaborators) + (SELECT count(*) FROM legacy_archive.collaborators_pre_rh13) = 117, 'T1 se borró a alguien activo (deben quedar los 117 activos)';
  ASSERT NOT EXISTS (SELECT 1 FROM public.job_positions WHERE company ILIKE '%visus%' OR name ILIKE '%visus%'), 'T1 quedó un puesto de VISUS';
  ASSERT NOT EXISTS (SELECT 1 FROM public.job_positions
                      WHERE upper(trim(name)) IN ('CONTROL DE CALIDAD', 'COORDINADOR DE CALIDAD', 'COORDINADOR DEL SISTEMA DE GESTIÓN',
                                                  'INSTRUCTOR', 'INSTRUCTOR LIDER', 'PLANEACION Y DESARROLLO', 'SERVICIO DE HIGIENE SALVACON',
                                                  'PROJECT MANAGER', 'DIRECTOR COMERCIAL', 'RESPONSABLE QHSE')),
         'T1 quedó un puesto que ya no existe';
END $$;

-- T2 los puestos que siguen y la gente activa siguen ahí -----------------------------------------------------------------------
DO $$ BEGIN
  ASSERT EXISTS (SELECT 1 FROM public.job_positions WHERE name = 'TECNICO DE MANTENIMIENTO'), 'T2 se borró un puesto vigente';
  ASSERT EXISTS (SELECT 1 FROM public.job_positions WHERE name = 'SUPERVISOR DE OPERACIONES'), 'T2 se borró un puesto vigente';
  ASSERT (SELECT count(*) FROM legacy_archive.collaborators_pre_rh13) >= 11,  -- rh_13 los borró con respaldo
         'T2 los 11 activos de puestos borrados deberían quedar sin puesto';
  ASSERT NOT EXISTS (SELECT 1 FROM public.staff_members s WHERE NOT EXISTS (SELECT 1 FROM public.collaborators c WHERE c.user_id = s.user_id)
                       AND EXISTS (SELECT 1 FROM public.collaborators c2 WHERE c2.work_email = s.email AND NOT c2.is_active)),
         'T2 una cuenta del portal perdió a su colaborador';
END $$;

-- T3 los proyectos siguen completos (solo pierden a la gente borrada) ------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.projects_backoffice) = 824, 'T3 se borró un proyecto';
  ASSERT NOT EXISTS (SELECT 1 FROM public.projects_backoffice WHERE contractor ILIKE '%visus%'), 'T3 VISUS sigue de contratista';
  ASSERT (SELECT count(*) FROM public.projects_backoffice WHERE contractor IS NULL) >= 25, 'T3 los proyectos de VISUS no quedaron sin contratista';
  ASSERT EXISTS (SELECT 1 FROM public.project_technicians), 'T3 se borraron todos los equipos de proyecto';
END $$;

SELECT 'OK: todas las pruebas de per_02 (borrar puestos e inactivos) pasaron' AS resultado;

ROLLBACK;
