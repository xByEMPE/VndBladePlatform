-- =====================================================================================================================
-- BORRADOR (NO APLICAR SIN APROBACIÓN) · Destino: SOLO Docker local (avances-local-db). NO es para la nube.
-- Alta directa de personal interno: «Registrar Usuario» crea la cuenta de acceso y su fila en staff_members de una
-- vez, con una contraseña inicial que define quien registra. La persona la cambia después desde su Perfil.
-- Sustituye el flujo de invitaciones (staff_invitations queda sin uso; no se borra, por la regla de no eliminar).
--
-- POR QUÉ ES SOLO DOCKER: en la nube las cuentas las crea GoTrue (auth.users + auth.identities + hash propio);
--   insertar en auth.users a mano allí está desaconsejado. En la nube el equivalente es una Edge Function
--   `admin-create-staff-user` (service role) que llama auth.admin.createUser({ email, password, email_confirm: true,
--   app_metadata: { role, sub_role }, user_metadata: { full_name } }). handle_new_user (staff_01 §7, camino 2) ya
--   convierte ese app_metadata en la fila de staff_members, así que la Edge Function no toca tablas.
--   En Docker no hay GoTrue ni runtime de funciones: el gateway local responde /functions/v1/admin-create-staff-user
--   llamando a esta RPC con el JWT de quien registra. El frontend usa supabase.functions.invoke en ambos entornos.
--
-- LOGIN LOCAL: el gateway de Docker acepta la contraseña compartida LOCAL_DEV_PASSWORD para cualquier perfil; la
--   contraseña inicial se guarda cifrada (bcrypt) por fidelidad, pero en Docker NO se valida al iniciar sesión.
--
-- REGLAS (las mismas que update_user_role / guard_staff_invitation):
--   * Registra gerencia o dev activos (o el Master Dev). Solo el Master Dev registra 'dev'.
--   * Rol dev | management (+ sub_role obligatorio) | technician. Nunca client (los clientes van por Authentication).
--   * Correo válido, normalizado, no reservado al Master Dev y sin cuenta previa.
--   * Contraseña inicial: 8+ caracteres, mayúscula, minúscula y carácter especial (misma regla que InvitePage).
-- =====================================================================================================================

BEGIN;

-- bcrypt para la contraseña inicial (extensión disponible en la imagen, aún no instalada).
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

CREATE OR REPLACE FUNCTION public.register_staff_member(
  p_email     text,
  p_full_name text,
  p_role      text,
  p_sub_role  text DEFAULT NULL,
  p_password  text DEFAULT NULL
)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  master_email     constant text := 'enrique.hernandez@bo.vindgroup.com.mx';
  caller_is_master boolean := (lower(coalesce((SELECT auth.jwt() ->> 'email'), '')) = master_email);
  v_email          text := lower(btrim(coalesce(p_email, '')));
  v_name           text := btrim(coalesce(p_full_name, ''));
  v_id             uuid := gen_random_uuid();
BEGIN
  IF NOT caller_is_master AND NOT (SELECT private.is_admin()) THEN
    RAISE EXCEPTION 'Solo gerencia o dev activos registran personal' USING ERRCODE = '42501';
  END IF;

  IF p_role IS NULL OR p_role NOT IN ('dev', 'management', 'technician') THEN
    RAISE EXCEPTION 'Rol de personal no valido: %', p_role USING ERRCODE = '22023';
  END IF;
  IF p_role = 'management' THEN
    IF p_sub_role IS NULL OR p_sub_role NOT IN ('administrative', 'hr', 'quality') THEN
      RAISE EXCEPTION 'El rol management requiere un sub_role valido (administrative, hr o quality)' USING ERRCODE = '22023';
    END IF;
  ELSIF p_sub_role IS NOT NULL THEN
    RAISE EXCEPTION 'Solo el rol management lleva sub_role' USING ERRCODE = '22023';
  END IF;
  IF p_role = 'dev' AND NOT caller_is_master THEN
    RAISE EXCEPTION 'Solo % puede registrar el rol dev', master_email USING ERRCODE = '42501';
  END IF;

  IF length(v_name) NOT BETWEEN 2 AND 120 THEN
    RAISE EXCEPTION 'Nombre no valido (2 a 120 caracteres)' USING ERRCODE = '22023';
  END IF;
  IF length(v_email) > 254 OR v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' THEN
    RAISE EXCEPTION 'Correo no valido' USING ERRCODE = '22023';
  END IF;
  IF v_email = master_email THEN
    RAISE EXCEPTION 'Ese correo esta reservado para el Master Dev' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM auth.users AS u WHERE lower(u.email) = v_email) THEN
    RAISE EXCEPTION 'Ese correo ya tiene cuenta' USING ERRCODE = '23505';
  END IF;

  IF p_password IS NULL OR length(p_password) < 8
     OR p_password !~ '[A-Z]' OR p_password !~ '[a-z]' OR p_password !~ '[^A-Za-z0-9]' THEN
    RAISE EXCEPTION 'La contrasena inicial debe tener 8+ caracteres, mayuscula, minuscula y un caracter especial'
      USING ERRCODE = '22023';
  END IF;

  -- Simula lo que haría GoTrue con auth.admin.createUser (cuenta confirmada, rol en app_metadata).
  -- handle_new_user (camino 2) crea la fila de staff_members a partir de app_metadata.
  INSERT INTO auth.users (id, aud, role, email, encrypted_password, email_confirmed_at,
                          raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  VALUES (
    v_id, 'authenticated', 'authenticated', v_email,
    extensions.crypt(p_password, extensions.gen_salt('bf')),
    now(),
    jsonb_strip_nulls(jsonb_build_object('provider', 'email', 'providers', jsonb_build_array('email'),
                                         'role', p_role, 'sub_role', p_sub_role)),
    jsonb_build_object('full_name', v_name),
    now(), now()
  );

  -- handle_new_user atrapa sus errores para no bloquear a Auth: aquí sí exigimos que el alta haya quedado completa.
  IF NOT EXISTS (SELECT 1 FROM public.staff_members AS sm WHERE sm.user_id = v_id) THEN
    RAISE EXCEPTION 'No se pudo crear la ficha de personal' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.staff_members SET invited_by = (SELECT auth.uid()) WHERE user_id = v_id;
  RETURN v_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.register_staff_member(text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.register_staff_member(text, text, text, text, text) TO authenticated;

NOTIFY pgrst, 'reload schema';

COMMIT;

-- =====================================================================================================================
-- PRUEBAS PREVISTAS (cada una en BEGIN … ROLLBACK, SET LOCAL ROLE authenticated + request.jwt.claims reales):
--   1) dev.local registra un technician → auth.users + staff_members (rol, nombre, invited_by); 0 filas en user_profiles.
--   2) gerencia (hr) registra management+quality → OK; registra 'dev' → 42501.
--   3) client demo registra → 42501.  4) correo repetido → 23505.  5) contraseña débil → 22023.
--   6) management sin sub_role → 22023.  7) rol 'client' → 22023.
-- =====================================================================================================================
