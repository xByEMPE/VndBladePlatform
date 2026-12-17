-- Pruebas de supabase/proposals/rh_13_borrar_colaboradores_sin_puesto.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/rh_13_borrar_colaboradores_sin_puesto.sql; sed '' docker/local-db/tests/73_rh_13_borrar_colaboradores_sin_puesto.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada:
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/73_rh_13_borrar_colaboradores_sin_puesto.sql

BEGIN;

DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.collaborators WHERE is_active AND job_position_id IS NULL), 'T1 quedan activos sin puesto';
  ASSERT (SELECT count(*) FROM legacy_archive.collaborators_pre_rh13) = 40, 'T1 el respaldo no tiene los 40';
  ASSERT NOT EXISTS (SELECT 1 FROM public.collaborators c JOIN legacy_archive.collaborators_pre_rh13 b ON b.id = c.id),
         'T1 sigue en la base un colaborador respaldado';
  -- lo que se perdió está respaldado
  ASSERT (SELECT count(*) FROM legacy_archive.project_technicians_pre_rh13) = 130, 'T2 faltan asignaciones en el respaldo';
  ASSERT (SELECT count(*) FROM legacy_archive.projects_backoffice_roles_pre_rh13) = 144, 'T2 faltan proyectos en el respaldo de roles';
  ASSERT NOT EXISTS (SELECT 1 FROM public.projects_backoffice p JOIN legacy_archive.collaborators_pre_rh13 b
                      ON b.id IN (p.planner_id, p.supervisor_id, p.coordinator_id)), 'T2 un proyecto apunta a un colaborador borrado';
  -- las cuentas de prueba siguen con su ficha
  ASSERT (SELECT count(*) FROM public.collaborators WHERE user_id IN ('c0738b61-0f7f-45a7-b57f-d643bfa2fd64',
            '5f4615a4-c138-49ba-9485-710f46b6fdc8')) = 2, 'T3 se borró la ficha de JOSE o de FER';
END $$;

SELECT 'OK: todas las pruebas de rh_13 (colaboradores sin puesto) pasaron' AS resultado;

ROLLBACK;
