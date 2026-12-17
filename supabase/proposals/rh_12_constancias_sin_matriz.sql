-- rh_12_constancias_sin_matriz.sql  (APLICADO 2026-12-17 en avances-norm-db; regresión 18–67 en verde)
-- Decisión del usuario (17-dic): la matriz de capacitaciones por zona y puesto (P-04, P-05, P-14) no se trabaja por ahora.
-- En su lugar, un apartado de constancias: se sube el documento, el nombre de la capacitación y su vigencia (N/A si no
-- tiene). La tabla de rh_09 (collaborator_trainings) ya lo cubre; aquí solo se ajusta:
--   1 La fecha de emisión (completed_on) pasa a ser opcional.
--   2 N/A explícito: no_expiry. Marcado, la constancia no vence aunque el catálogo le dé vigencia a esa capacitación.
--   3 Sin fecha de vencimiento y sin N/A, la base la calcula con la vigencia del catálogo (como en rh_09) cuando hay fecha
--     de emisión; si aun así no hay fecha (la capacitación no vence o no hay fecha de emisión), queda en N/A.
--     Así siempre se cumple: vencimiento vacío ⇔ N/A (en la vista de estado es «sin_vencimiento»).
--   4 «La misma constancia no se carga dos veces» (RN-RH-10) se conserva aunque no tenga fecha de emisión
--     (UNIQUE NULLS NOT DISTINCT).
-- Sin matriz, SEG-08 no se calcula. Una constancia sin fecha de emisión no marca como cumplido el plan anual
-- (training_plan_item_status usa el año de emisión).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Pruebas: docker/local-db/tests/65_rh_12_constancias_sin_matriz.sql

BEGIN;

ALTER TABLE public.collaborator_trainings ALTER COLUMN completed_on DROP NOT NULL;
ALTER TABLE public.collaborator_trainings ADD COLUMN no_expiry boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN public.collaborator_trainings.completed_on IS 'Fecha de emisión de la constancia (opcional desde rh_12).';
COMMENT ON COLUMN public.collaborator_trainings.no_expiry IS 'Vigencia N/A: la constancia no vence. Vencimiento vacío ⇔ N/A.';

-- Las que ya existen sin vencimiento quedan como N/A (hoy no hay ninguna)
UPDATE public.collaborator_trainings SET no_expiry = true WHERE expires_on IS NULL;
ALTER TABLE public.collaborator_trainings ADD CONSTRAINT collaborator_trainings_no_expiry_check
  CHECK (no_expiry = (expires_on IS NULL));

ALTER TABLE public.collaborator_trainings DROP CONSTRAINT collaborator_trainings_collaborator_id_course_code_complete_key;
ALTER TABLE public.collaborator_trainings ADD CONSTRAINT collaborator_trainings_collaborator_id_course_code_complete_key
  UNIQUE NULLS NOT DISTINCT (collaborator_id, course_code, completed_on);

CREATE OR REPLACE FUNCTION private.training_default_expiry()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
  IF NEW.no_expiry THEN
    NEW.expires_on := NULL;  -- N/A explícito: no vence aunque el catálogo le dé vigencia
  ELSIF NEW.expires_on IS NULL THEN
    NEW.expires_on := (SELECT (NEW.completed_on + make_interval(months => c.default_validity_months))::date
                         FROM public.courses c WHERE c.code = NEW.course_code);
    NEW.no_expiry := NEW.expires_on IS NULL;  -- sin vigencia en el catálogo o sin fecha de emisión: N/A
  END IF;
  RETURN NEW;
END $function$;

DO $$ BEGIN
  ASSERT (SELECT is_nullable = 'YES' FROM information_schema.columns
           WHERE table_name = 'collaborator_trainings' AND column_name = 'completed_on'), 'rh_12: la fecha de emisión sigue obligatoria';
  ASSERT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'collaborator_trainings_no_expiry_check'), 'rh_12: falta la regla de N/A';
END $$;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   ALTER TABLE public.collaborator_trainings DROP CONSTRAINT collaborator_trainings_no_expiry_check, DROP COLUMN no_expiry;
--   ALTER TABLE public.collaborator_trainings DROP CONSTRAINT collaborator_trainings_collaborator_id_course_code_complete_key;
--   ALTER TABLE public.collaborator_trainings ADD CONSTRAINT collaborator_trainings_collaborator_id_course_code_complete_key
--     UNIQUE (collaborator_id, course_code, completed_on);
--   ALTER TABLE public.collaborator_trainings ALTER COLUMN completed_on SET NOT NULL;  -- falla si hay constancias sin fecha
--   -- y volver a crear private.training_default_expiry() como en rh_09
-- COMMIT;
