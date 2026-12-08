-- =====================================================================================================================
-- BORRADOR (NO APLICAR SIN APROBACIÓN) · Destino: SOLO Docker local. Corrige staff_01 §4.
-- Bug encontrado en la prueba T4/T5: private.guard_single_identity() usa NEW.id y NEW.user_id en la misma función.
-- PL/pgSQL prepara la expresión completa del IF aunque la primera condición sea falsa, así que en staff_members falla
-- con «record "new" has no field "id"» y en user_profiles con «... no field "user_id"».
-- Efecto actual en Docker: handle_new_user atrapa el error y TODA cuenta nueva queda sin perfil (falla cerrado,
-- sin acceso). Arreglo: anidar los IF para que cada rama solo se prepare en su propia tabla.
-- =====================================================================================================================
BEGIN;

CREATE OR REPLACE FUNCTION private.guard_single_identity()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF TG_TABLE_NAME = 'staff_members' THEN
    IF EXISTS (SELECT 1 FROM public.user_profiles AS up WHERE up.id = NEW.user_id) THEN
      RAISE EXCEPTION 'Ese usuario ya es cliente (user_profiles)' USING ERRCODE = '23505';
    END IF;
  ELSIF TG_TABLE_NAME = 'user_profiles' THEN
    IF EXISTS (SELECT 1 FROM public.staff_members AS sm WHERE sm.user_id = NEW.id) THEN
      RAISE EXCEPTION 'Ese usuario ya es personal interno (staff_members)' USING ERRCODE = '23505';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

COMMIT;
