-- rbac_04 · 2026-11-30 · aprobado y probado (20/20 con RLS real, revertido) antes de aplicar
-- Gerencia asigna sub-roles; nadie activa ni desactiva cuentas.
--
-- Medido en pruebas (tddtfhmkjlpbcqtahcgf) antes de escribir esto:
--   * update_user_role y private.guard_user_profile_update en la base son idénticas a las del repo
--     (20261127181000 y 20261125220000).
--   * authenticated tiene GRANT UPDATE de columna sobre: allowed_modules, avatar_url, full_name, is_active, updated_at.
--   * Las 5 cuentas están activas (client 1, dev 1, management 3): congelar is_active no deja a nadie fuera.
--   * Ninguna función del repo escribe is_active; solo lo hacía el botón de AdminPage (ya quitado).
--
-- Qué cambia:
--   1) update_user_role: management puede asignar a otros client, technician o management + sub_role, y cambiar
--      el sub_role de otras cuentas de gerencia. Se quitan las dos reglas «solo un dev ...management».
--      Lo que NO cambia:
--        * solo el Master Dev asigna 'dev'
--        * management no toca cuentas dev (un dev sí puede cambiar a otro dev: decisión del usuario 2026-11-30)
--        * nadie cambia su propio rol (salvo el Master); la fila del Master está protegida
--        * 'management' exige sub_role válido; el resto lo prohíbe (y el UPDATE sigue siendo atómico)
--   2) guard_user_profile_update: cualquier cambio de is_active desde una sesión de usuario (auth.uid() no nulo,
--      incluido el Master y funciones SECURITY DEFINER llamadas por un usuario) se rechaza. El service role y el
--      editor SQL (auth.uid() nulo) pueden seguir haciéndolo como salida de emergencia.
--   3) REVOKE UPDATE (is_active) a authenticated: segunda barrera, la API ni siquiera acepta la columna.
--
-- La columna is_active se conserva: las funciones is_admin/is_dev/is_staff siguen leyéndola con coalesce(..., true).


-- ============================== 1) update_user_role ==============================
CREATE OR REPLACE FUNCTION public.update_user_role(
  target_user_id uuid,
  new_role text,
  new_sub_role text DEFAULT NULL
)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  master_email constant text := 'enrique.hernandez@bo.vindgroup.com.mx';
  caller_is_master boolean := (lower(coalesce((SELECT auth.jwt() ->> 'email'), '')) = 'enrique.hernandez@bo.vindgroup.com.mx');
  caller_is_dev boolean := (SELECT private.is_dev());
  target_email text;
  target_role text;
BEGIN
  -- Actor: management o dev activo (is_admin() cubre ambos), o el Master Dev.
  IF NOT caller_is_master AND NOT (SELECT private.is_admin()) THEN
    RAISE EXCEPTION 'Access denied: only active management or dev users can update roles'
      USING ERRCODE = '42501';
  END IF;

  IF new_role IS NULL OR new_role NOT IN ('dev', 'management', 'technician', 'client') THEN
    RAISE EXCEPTION 'Invalid role: %', new_role USING ERRCODE = '22023';
  END IF;

  IF new_role = 'management' THEN
    IF new_sub_role IS NULL OR new_sub_role NOT IN ('administrative', 'hr', 'quality') THEN
      RAISE EXCEPTION 'El rol management requiere un sub_role valido (administrative, hr o quality)'
        USING ERRCODE = '22023';
    END IF;
  ELSIF new_sub_role IS NOT NULL THEN
    RAISE EXCEPTION 'Solo el rol management lleva sub_role' USING ERRCODE = '22023';
  END IF;

  -- Solo el Master Dev asigna 'dev'.
  IF new_role = 'dev' AND NOT caller_is_master THEN
    RAISE EXCEPTION 'Solo % puede asignar el rol dev', master_email USING ERRCODE = '42501';
  END IF;

  SELECT lower(email), role::text INTO target_email, target_role
  FROM public.user_profiles
  WHERE id = target_user_id;

  IF target_email = master_email AND NOT caller_is_master THEN
    RAISE EXCEPTION 'El rol de % esta protegido', master_email USING ERRCODE = '42501';
  END IF;

  IF NOT caller_is_master AND target_user_id = (SELECT auth.uid()) THEN
    RAISE EXCEPTION 'No puedes cambiar tu propio rol' USING ERRCODE = '42501';
  END IF;

  -- Gerencia no toca cuentas dev (un dev sí puede).
  IF NOT caller_is_master AND NOT caller_is_dev AND target_role = 'dev' THEN
    RAISE EXCEPTION 'Solo un dev puede cambiar el rol de una cuenta dev' USING ERRCODE = '42501';
  END IF;

  UPDATE public.user_profiles
  SET role = new_role::public.access_role_enum,
      sub_role = CASE WHEN new_role = 'management'
                      THEN new_sub_role::public.management_sub_role_enum
                      ELSE NULL END,
      updated_at = pg_catalog.now()
  WHERE id = target_user_id;

  RETURN FOUND;
END;
$function$;

REVOKE ALL ON FUNCTION public.update_user_role(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_user_role(uuid, text, text) TO authenticated;

-- ============================== 2) guard_user_profile_update ==============================
CREATE OR REPLACE FUNCTION private.guard_user_profile_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE
  master_email     constant text := 'enrique.hernandez@bo.vindgroup.com.mx';
  v_uid            uuid := (SELECT auth.uid());
  caller_is_master boolean := (lower(coalesce((SELECT auth.jwt() ->> 'email'), '')) = 'enrique.hernandez@bo.vindgroup.com.mx');
  -- Escritura directa por la API (PostgREST). Dentro de una función SECURITY DEFINER current_user es su dueño.
  v_api            boolean := (current_user IN ('authenticated', 'anon'));
BEGIN
  -- (1) Protección del Master Dev: solo él puede modificar su propia fila desde una sesión autenticada.
  IF v_uid IS NOT NULL
     AND lower(coalesce(OLD.email, '')) = master_email
     AND NOT caller_is_master
  THEN
    RAISE EXCEPTION 'No tienes permisos para modificar el perfil del Master Dev'
      USING ERRCODE = '42501';
  END IF;

  -- (N) Activar/desactivar ya no existe para ningún rol (incluido el Master Dev). Solo service role / SQL.
  IF v_uid IS NOT NULL AND OLD.is_active IS DISTINCT FROM NEW.is_active THEN
    RAISE EXCEPTION 'Activar o desactivar cuentas no esta permitido'
      USING ERRCODE = '42501';
  END IF;

  -- (2) Escritura directa de un no-dev: solo campos no protegidos (is_active ya quedó cubierto arriba).
  IF v_uid IS NOT NULL
     AND v_api
     AND NOT (SELECT private.is_dev())
  THEN
    IF (to_jsonb(NEW) - ARRAY['full_name', 'email', 'avatar_url', 'updated_at']::text[])
       IS DISTINCT FROM
       (to_jsonb(OLD) - ARRAY['full_name', 'email', 'avatar_url', 'updated_at']::text[])
    THEN
      RAISE EXCEPTION 'Only active dev users may change protected profile fields'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

-- ============================== 3) Sin permiso de columna ==============================
REVOKE UPDATE (is_active) ON public.user_profiles FROM authenticated;


-- ============================== Pruebas (begin … rollback, con RLS real) ==============================
-- Cada caso: set local role authenticated + request.jwt.claims del actor, llamar y revertir.
--   G = management (no Master), D = dev (no Master), M = Master Dev
--   1  G: technician -> client                         OK
--   2  G: client -> management/hr                      OK   (antes: error)
--   3  G: management/hr -> management/quality (otro)   OK   (antes: error)
--   4  G: management -> technician (otro)              OK   (antes: error)
--   5  G: client -> dev                                ERROR «Solo ... puede asignar el rol dev»
--   6  G: dev -> client                                ERROR «Solo un dev puede cambiar ... cuenta dev»
--   7  G: su propia fila -> client / otro sub_role     ERROR «No puedes cambiar tu propio rol»
--   8  G: fila del Master                              ERROR «protegido»
--   9  G: management sin sub_role                      ERROR 22023
--   10 D: dev -> technician (otro dev)                 OK   (sin cambios: decisión 2026-11-30)
--   11 D: client -> dev                                ERROR (solo el Master)
--   12 M: client -> dev                                OK
--   13 G / D / M: UPDATE user_profiles SET is_active = false WHERE id = <otro>   ERROR (permiso de columna)
--   14 G / D / M: UPDATE user_profiles SET full_name = 'x' WHERE id = <propio>   OK   (no se rompe el perfil)
--   15 G: UPDATE user_profiles SET sub_role = 'quality' directo                  ERROR (sigue solo vía RPC)
