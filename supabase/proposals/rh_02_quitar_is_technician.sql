-- rh_02_quitar_is_technician.sql
-- Quita collaborators.is_technician: quién es técnico lo dice el ROL POR PUESTO (job_position_roles.role_key = 'repairer',
-- «Técnico»), no una casilla aparte. El asistente de proyectos arma su lista de técnicos con ese rol.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Efecto conocido: los colaboradores marcados como técnicos que NO tienen puesto con rol Técnico (hoy 29 sin puesto y 8 con otro
-- rol) dejan de salir en la lista de técnicos del asistente hasta que se les asigne puesto. Las asignaciones ya hechas
-- (project_technicians) no cambian. Respaldo: legacy_archive.collaborators_is_technician (id + valor anterior).

BEGIN;

CREATE TABLE legacy_archive.collaborators_is_technician AS SELECT id, is_technician FROM public.collaborators;
REVOKE ALL ON legacy_archive.collaborators_is_technician FROM PUBLIC, anon, authenticated;

ALTER TABLE public.collaborators DROP COLUMN is_technician;

NOTIFY pgrst, 'reload schema';
COMMIT;

-- ROLLBACK (manual): ALTER TABLE public.collaborators ADD COLUMN is_technician boolean NOT NULL DEFAULT false;
--   UPDATE public.collaborators c SET is_technician = a.is_technician FROM legacy_archive.collaborators_is_technician a WHERE a.id = c.id;
