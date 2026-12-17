-- rh_13_borrar_colaboradores_sin_puesto.sql  (APLICADO 2026-12-17 en avances-norm-db; regresión 18–75 en verde)
-- Decisión del usuario (17-dic): «borra los que no tienen puesto», los 40 colaboradores activos sin puesto, con respaldo.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué arrastra (contado el 17-dic, todo queda en legacy_archive.*_pre_rh13):
--   • 40 colaboradores activos sin puesto (2 con cuenta del portal: un supervisor y un planner de mantenimiento; sus
--     cuentas y roles se quedan, solo pierden su ficha de colaborador).
--   • 144 proyectos donde eran supervisor, planner o coordinador: ese campo queda vacío (la base lo pone en NULL).
--   • 130 asignaciones a proyectos (project_technicians), sus roles técnicos, identidad, salud y demás datos de RH: se
--     borran con el colaborador.
--   • 11 eventos de rol de la app vieja (project_role_events / _members): los miembros se borran; en los eventos el campo
--     queda vacío.
--   • 10 colaboradores que los tenían como jefe: el jefe queda vacío.
-- No tienen reportes, fotos, consumos, HSE, NC ni movimientos de almacén.
--
-- Pruebas: docker/local-db/tests/73_rh_13_borrar_colaboradores_sin_puesto.sql

BEGIN;

-- 1) Respaldo de todo lo que se borra o cambia -------------------------------------------------------------------------------
CREATE TABLE legacy_archive.collaborators_pre_rh13 AS
  SELECT * FROM public.collaborators WHERE is_active AND job_position_id IS NULL;

DO $$
DECLARE t record;
BEGIN
  -- tablas que se borran en cascada con el colaborador
  FOR t IN SELECT c.conrelid::regclass::text AS tab, a.attname AS col
             FROM pg_constraint c JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
            WHERE c.confrelid = 'public.collaborators'::regclass AND c.contype = 'f' AND c.confdeltype = 'c' LOOP
    EXECUTE format('CREATE TABLE legacy_archive.%I AS SELECT * FROM %s WHERE %I IN (SELECT id FROM legacy_archive.collaborators_pre_rh13)',
                   replace(t.tab, 'public.', '') || '_pre_rh13', t.tab, t.col);
  END LOOP;
END $$;
CREATE TABLE legacy_archive.project_role_event_members_pre_rh13 AS
  SELECT * FROM public.project_role_event_members WHERE collaborator_id IN (SELECT id FROM legacy_archive.collaborators_pre_rh13);
CREATE TABLE legacy_archive.project_role_events_pre_rh13 AS
  SELECT * FROM public.project_role_events e
   WHERE e.principal_id IN (SELECT id FROM legacy_archive.collaborators_pre_rh13) OR e.helper_id IN (SELECT id FROM legacy_archive.collaborators_pre_rh13)
      OR e.principal_substitute_id IN (SELECT id FROM legacy_archive.collaborators_pre_rh13)
      OR e.helper_substitute_id IN (SELECT id FROM legacy_archive.collaborators_pre_rh13);
CREATE TABLE legacy_archive.projects_backoffice_roles_pre_rh13 AS
  SELECT p.id AS project_id, p.planner_id, p.supervisor_id, p.coordinator_id FROM public.projects_backoffice p
   WHERE p.planner_id IN (SELECT id FROM legacy_archive.collaborators_pre_rh13) OR p.supervisor_id IN (SELECT id FROM legacy_archive.collaborators_pre_rh13)
      OR p.coordinator_id IN (SELECT id FROM legacy_archive.collaborators_pre_rh13);
CREATE TABLE legacy_archive.collaborators_manager_pre_rh13 AS
  SELECT c.id, c.manager_id FROM public.collaborators c WHERE c.manager_id IN (SELECT id FROM legacy_archive.collaborators_pre_rh13);

-- 2) Borrado --------------------------------------------------------------------------------------------------------------
DELETE FROM public.project_role_event_members WHERE collaborator_id IN (SELECT id FROM legacy_archive.collaborators_pre_rh13);
DELETE FROM public.collaborators WHERE id IN (SELECT id FROM legacy_archive.collaborators_pre_rh13);

-- 3) Verificación ---------------------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.collaborators WHERE is_active AND job_position_id IS NULL),
         'rh_13: quedaron colaboradores activos sin puesto';
  ASSERT (SELECT count(*) FROM legacy_archive.collaborators_pre_rh13) = 40, 'rh_13: el respaldo no tiene los 40';
END $$;

COMMIT;

-- Reversa (solo Docker): volver a insertar desde legacy_archive.*_pre_rh13 (colaboradores primero, luego las tablas en
-- cascada, los miembros de eventos, y restaurar planner/supervisor/coordinador y manager_id con los respaldos de roles).
