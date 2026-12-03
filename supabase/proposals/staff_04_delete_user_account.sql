-- =====================================================================================================================
-- BORRADOR (NO APLICAR SIN APROBACIÓN) · Destino: SOLO Docker local (avances-local-db).
-- Eliminar cuentas desde Gestión de Usuarios. Solo pueden hacerlo:
--   * el Master Dev, y
--   * gerencia activa con sub-rol RH (management + hr).
-- Un dev que no es el Master NO puede eliminar.
--
-- QUÉ BORRA: la CUENTA completa (auth.users). En cascada se van su ficha (staff_members o user_profiles), sus
--   asignaciones (project_access), sesiones e identidades. Se CONSERVA: la bitácora (audit_logs registra el DELETE
--   con los datos anteriores y quién lo hizo), los proyectos que creó (created_by no tiene FK) y los archivos WTG
--   (created_by queda en NULL).
--
-- REGLAS:
--   * Nadie se elimina a sí mismo. La cuenta del Master Dev no se elimina.
--   * RH no elimina cuentas dev (igual que gerencia no las modifica). El Master sí.
--   * Sirve para personal y para clientes.
--
-- PARTES:
--   §1 precheck reutilizable (también lo usará la Edge Function de la nube, como admin_email_change_precheck).
--   §2 limpieza de projects.staff_list al borrar a alguien del personal (trigger: vale para Docker y para la nube).
--   §3 staff_invitations.invited_by deja de bloquear el borrado (nullable + ON DELETE SET NULL).
--   §4 RPC de Docker delete_user_account (en la nube: Edge Function admin-delete-user → auth.admin.deleteUser).
-- =====================================================================================================================

BEGIN;

-- ============================== §1) ¿Quien llama puede eliminar a este usuario? ==============================
CREATE OR REPLACE FUNCTION public.admin_delete_user_precheck(p_target uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  master_email     constant text := 'enrique.hernandez@bo.vindgroup.com.mx';
  v_actor          uuid := (SELECT auth.uid());
  caller_is_master boolean := (lower(coalesce((SELECT auth.jwt() ->> 'email'), '')) = master_email);
  caller_is_hr     boolean;
  v_email          text;
  v_role           text;
BEGIN
  SELECT EXISTS (
    SELECT 1 FROM public.staff_members AS sm
    WHERE sm.user_id = v_actor AND sm.is_active AND sm.role::text = 'management' AND sm.sub_role::text = 'hr'
  ) INTO caller_is_hr;

  IF v_actor IS NULL OR NOT (caller_is_master OR caller_is_hr) THEN
    RAISE EXCEPTION 'Solo el Master Dev o RH pueden eliminar usuarios' USING ERRCODE = '42501';
  END IF;
  IF p_target IS NULL OR p_target = v_actor THEN
    RAISE EXCEPTION 'No puedes eliminar tu propia cuenta' USING ERRCODE = '42501';
  END IF;

  SELECT lower(u.email) INTO v_email FROM auth.users AS u WHERE u.id = p_target;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Usuario no encontrado' USING ERRCODE = 'P0002';
  END IF;
  IF v_email = master_email THEN
    RAISE EXCEPTION 'La cuenta del Master Dev no se puede eliminar' USING ERRCODE = '42501';
  END IF;

  SELECT coalesce(
           (SELECT sm.role::text FROM public.staff_members AS sm WHERE sm.user_id = p_target),
           (SELECT up.role::text FROM public.user_profiles AS up WHERE up.id = p_target)
         ) INTO v_role;
  IF v_role = 'dev' AND NOT caller_is_master THEN
    RAISE EXCEPTION 'Solo el Master Dev puede eliminar cuentas dev' USING ERRCODE = '42501';
  END IF;

  RETURN jsonb_build_object('ok', true, 'target_id', p_target, 'email', v_email, 'role', v_role);
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_delete_user_precheck(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_delete_user_precheck(uuid) TO authenticated;

-- ============================== §2) Quitar al personal borrado de projects.staff_list ==============================
-- Sin esto, la persona quedaría citada en el JSON y normalize_project_staff rechazaría la siguiente edición del
-- proyecto. Re-asignar staff_list dispara los triggers de siempre (normalización y project_access).
CREATE OR REPLACE FUNCTION private.remove_deleted_staff_from_projects()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  UPDATE public.projects AS p
  SET staff_list = (
    SELECT coalesce(jsonb_agg(e ORDER BY ord), '[]'::jsonb)
    FROM jsonb_array_elements(p.staff_list) WITH ORDINALITY AS t(e, ord)
    WHERE NOT (jsonb_typeof(e) = 'object' AND e ->> 'user_id' = OLD.user_id::text)
  )
  WHERE jsonb_typeof(p.staff_list) = 'array'
    AND p.staff_list @> jsonb_build_array(jsonb_build_object('user_id', OLD.user_id::text));
  RETURN OLD;
END;
$function$;

-- BEFORE: mientras la fila todavía existe, normalize_project_staff sigue validando al resto del equipo.
CREATE TRIGGER staff_members_remove_from_projects BEFORE DELETE ON public.staff_members
  FOR EACH ROW EXECUTE FUNCTION private.remove_deleted_staff_from_projects();

-- ============================== §3) Invitaciones: no bloquear el borrado de quien invitó ==============================
ALTER TABLE public.staff_invitations ALTER COLUMN invited_by DROP NOT NULL;
ALTER TABLE public.staff_invitations DROP CONSTRAINT staff_invitations_invited_by_fkey;
ALTER TABLE public.staff_invitations
  ADD CONSTRAINT staff_invitations_invited_by_fkey FOREIGN KEY (invited_by) REFERENCES auth.users(id) ON DELETE SET NULL;

-- ============================== §4) RPC de Docker: eliminar la cuenta ==============================
-- En la nube NO se usa: la Edge Function admin-delete-user llama a admin_delete_user_precheck con el JWT de quien
-- elimina y después a auth.admin.deleteUser (service role). El trigger §2 y las cascadas hacen el resto.
CREATE OR REPLACE FUNCTION public.delete_user_account(p_target uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_info jsonb := public.admin_delete_user_precheck(p_target);
BEGIN
  DELETE FROM auth.users WHERE id = p_target;
  RETURN v_info;
END;
$function$;

REVOKE ALL ON FUNCTION public.delete_user_account(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delete_user_account(uuid) TO authenticated;

NOTIFY pgrst, 'reload schema';

COMMIT;

-- =====================================================================================================================
-- PRUEBAS PREVISTAS (BEGIN … ROLLBACK, SET LOCAL ROLE authenticated + request.jwt.claims reales):
--   1) RH (management+hr) elimina a un técnico de prueba asignado a un proyecto → se va de auth.users, staff_members,
--      project_access y del staff_list del proyecto; audit_logs registra el DELETE con el actor.
--   2) RH elimina un cliente de prueba → se va de user_profiles.
--   3) RH intenta eliminar un dev → 42501.   4) Gerencia NO RH (administrative) → 42501.
--   5) dev que no es el Master → 42501.      6) Nadie se elimina a sí mismo → 42501.
--   7) Master elimina a un dev de prueba → OK. 8) Nadie elimina al Master → 42501.
-- =====================================================================================================================
