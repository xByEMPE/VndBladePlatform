-- base_02_liga_colaborador_y_buckets.sql  (APLICADO en avances-norm-db el 2026-12-15; prueba 20 en verde)
-- Ajuste del bloque Base por la app de campo («Tablas que usa la app de campo», Enrique, 15-dic):
-- docs/MODELO_DATOS_PORTAL.md §4 y §8; docs/REGLAS_DE_NEGOCIO.md RN-APP-03 y RN-APP-08.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • La liga cuenta ↔ persona pasa de staff_members.collaborator_id (base_01) a collaborators.user_id, la única vía que
--     acepta la app (collaborators.user_id = auth.uid()). Se copian las 8 ligas y se quita la columna vieja: así la misma
--     liga no queda guardada dos veces.
--   • Crea los buckets privados field-photos (fotos de jornada, de reparación y de consumo) y signatures (firmas del
--     reporte diario, aparte por decisión del 15-dic).
--   • No cambia nada que use hoy el front: staff_members.collaborator_id no lo lee nadie todavía.
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 La liga se sigue haciendo sola por correo al crear la cuenta o cambiar su correo (como base_01 D3): si hay un solo
--      colaborador con ese correo de trabajo y no tiene cuenta, se liga. Así funciona el alta de acceso de RH
--      (register_staff_with_key) sin cambios.
--   D2 Si se borra la cuenta de personal, el colaborador queda sin liga (no se borra la persona).
--   D3 Desde el portal solo TI (dev) cambia collaborators.user_id. RH sigue editando todo lo demás del colaborador. Las
--      funciones del sistema (alta de acceso, liga por correo) sí la escriben.
--   D4 Los buckets se crean privados. Quién sube y quién lee cada archivo (por proyecto y equipo) va con el bloque de la
--      app. En Docker storage.buckets solo tiene id, nombre y público; en la nube se crean desde Supabase con límite de
--      tamaño y tipos (jpg, png).
--
-- Pruebas: docker/local-db/tests/20_base_02_liga_colaborador_y_buckets.sql

BEGIN;

-- 0) Guardias ----------------------------------------------------------------------------------------------------------
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'staff_members' AND column_name = 'collaborator_id') THEN
    RAISE EXCEPTION 'Falta base_01: no existe staff_members.collaborator_id';
  END IF;
  IF to_regclass('storage.buckets') IS NULL THEN RAISE EXCEPTION 'Falta storage.buckets'; END IF;
END $$;

-- 1) Columna nueva (spec: collaborators.user_id uuid UQ FK auth.users) ---------------------------------------------------
ALTER TABLE public.collaborators ADD COLUMN user_id uuid UNIQUE REFERENCES auth.users (id) ON DELETE SET NULL;

-- 2) Pasar las ligas y quitar la vieja ---------------------------------------------------------------------------------
UPDATE public.collaborators c SET user_id = s.user_id FROM public.staff_members s WHERE s.collaborator_id = c.id;

DROP TRIGGER staff_members_link_collaborator ON public.staff_members;
DROP FUNCTION private.staff_link_collaborator();
ALTER TABLE public.staff_members DROP COLUMN collaborator_id;

-- 3) Liga por correo al crear la cuenta o cambiar su correo (D1) y fuera al borrarla (D2) --------------------------------
CREATE FUNCTION private.link_collaborator_account() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_ids uuid[];
BEGIN
  IF TG_OP = 'DELETE' THEN
    UPDATE public.collaborators SET user_id = NULL WHERE user_id = OLD.user_id;
    RETURN NULL;
  END IF;
  IF NEW.email IS NULL OR EXISTS (SELECT 1 FROM public.collaborators c WHERE c.user_id = NEW.user_id) THEN
    RETURN NULL;
  END IF;
  SELECT array_agg(c.id) INTO v_ids FROM public.collaborators c WHERE lower(c.work_email) = lower(NEW.email);
  IF cardinality(v_ids) = 1 THEN
    UPDATE public.collaborators SET user_id = NEW.user_id WHERE id = v_ids[1] AND user_id IS NULL;
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER staff_members_link_collaborator AFTER INSERT OR UPDATE OF email ON public.staff_members
  FOR EACH ROW EXECUTE FUNCTION private.link_collaborator_account();
CREATE TRIGGER staff_members_unlink_collaborator AFTER DELETE ON public.staff_members
  FOR EACH ROW EXECUTE FUNCTION private.link_collaborator_account();

-- 4) Solo TI cambia la liga desde el portal (D3) -------------------------------------------------------------------------
-- INVOKER a propósito: current_user es «authenticated» cuando el cambio llega por la API y el dueño (postgres) cuando lo
-- hace una función del sistema (alta de acceso, liga por correo).
CREATE FUNCTION private.guard_collaborator_user_id() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF NEW.user_id IS DISTINCT FROM (CASE WHEN TG_OP = 'UPDATE' THEN OLD.user_id END)
     AND current_user = 'authenticated' AND NOT (SELECT private.is_dev()) THEN
    RAISE EXCEPTION 'Solo TI liga una cuenta con un colaborador' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER collaborators_guard_user_id BEFORE INSERT OR UPDATE OF user_id ON public.collaborators
  FOR EACH ROW EXECUTE FUNCTION private.guard_collaborator_user_id();

-- 5) Buckets privados (D4) ---------------------------------------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public) VALUES
  ('field-photos', 'field-photos', false),
  ('signatures', 'signatures', false)
ON CONFLICT (id) DO NOTHING;

-- 6) Verificación: si algo no cuadra, se aborta todo --------------------------------------------------------------------
DO $$
BEGIN
  ASSERT (SELECT count(*) FROM public.collaborators WHERE user_id IS NOT NULL) = 8, 'V1 deben pasar las 8 ligas de base_01';
  ASSERT NOT EXISTS (SELECT 1 FROM public.collaborators c JOIN public.staff_members s ON s.user_id = c.user_id
                      WHERE lower(c.work_email) IS DISTINCT FROM lower(s.email)), 'V1 una liga no coincide con su correo';
  ASSERT (SELECT count(*) FROM storage.buckets WHERE id IN ('field-photos', 'signatures') AND NOT public) = 2,
         'V2 faltan los buckets privados';
END $$;

COMMIT;

-- Reversa (solo Docker): vuelve al estado de base_01
-- BEGIN;
--   ALTER TABLE public.staff_members ADD COLUMN collaborator_id uuid UNIQUE REFERENCES public.collaborators (id) ON DELETE SET NULL;
--   UPDATE public.staff_members s SET collaborator_id = c.id FROM public.collaborators c WHERE c.user_id = s.user_id;
--   DROP TRIGGER collaborators_guard_user_id ON public.collaborators;
--   DROP TRIGGER staff_members_link_collaborator ON public.staff_members;
--   DROP TRIGGER staff_members_unlink_collaborator ON public.staff_members;
--   DROP FUNCTION private.guard_collaborator_user_id(), private.link_collaborator_account();
--   ALTER TABLE public.collaborators DROP COLUMN user_id;
--   DELETE FROM storage.buckets WHERE id IN ('field-photos', 'signatures');
--   -- y recrear private.staff_link_collaborator() con su trigger (base_01 §6)
-- COMMIT;
