-- rh_03_quitar_employee_number.sql
-- Quita collaborators.employee_number (no. de empleado): RH ya no lo captura ni lo muestra.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
-- Sin dependencias en la base (ni funciones, ni vistas, ni índices, ni restricciones). 70 de 259 colaboradores lo tenían.
-- Respaldo: legacy_archive.collaborators_employee_number (id + valor anterior).

BEGIN;

CREATE TABLE legacy_archive.collaborators_employee_number AS SELECT id, employee_number FROM public.collaborators;
REVOKE ALL ON legacy_archive.collaborators_employee_number FROM PUBLIC, anon, authenticated;

ALTER TABLE public.collaborators DROP COLUMN employee_number;

NOTIFY pgrst, 'reload schema';
COMMIT;

-- ROLLBACK (manual): ALTER TABLE public.collaborators ADD COLUMN employee_number integer;
--   UPDATE public.collaborators c SET employee_number = a.employee_number FROM legacy_archive.collaborators_employee_number a WHERE a.id = c.id;
