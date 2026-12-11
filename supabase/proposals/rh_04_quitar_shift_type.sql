-- rh_04_quitar_shift_type.sql
-- Quita collaborators.shift_type (Turno): RH ya no lo captura ni lo muestra.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
-- Sin dependencias en la base (ni funciones, ni vistas, ni restricciones); su índice cae con la columna. 200 de 259 lo tenían.
-- El catálogo public.shift_types NO se toca (queda sin uso por ahora). Respaldo: legacy_archive.collaborators_shift_type.

BEGIN;

CREATE TABLE legacy_archive.collaborators_shift_type AS SELECT id, shift_type FROM public.collaborators;
REVOKE ALL ON legacy_archive.collaborators_shift_type FROM PUBLIC, anon, authenticated;

ALTER TABLE public.collaborators DROP COLUMN shift_type;

NOTIFY pgrst, 'reload schema';
COMMIT;

-- ROLLBACK (manual): ALTER TABLE public.collaborators ADD COLUMN shift_type text;
--   UPDATE public.collaborators c SET shift_type = a.shift_type FROM legacy_archive.collaborators_shift_type a WHERE a.id = c.id;
--   CREATE INDEX collaborators_shift_type_idx ON public.collaborators (shift_type);
