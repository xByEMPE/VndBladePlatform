-- roles_03_alta_rh_y_dev.sql
-- El alta de acceso al crear un colaborador (register_staff_with_key) la hacen SOLO Recursos Humanos (hr_admin) y TI
-- (DEV master / DEV). Hasta ahora heredaba la regla amplia de register_staff_member (cualquier gerencia o dev).
--   · RH y DEV dan cualquier rol por puesto; solo el DEV master da «DEV» (lo sigue validando register_staff_member).
--   · Supervisor, Calidad, Comercial, HSE, técnicos… NO crean accesos por esta vía.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.

BEGIN;

CREATE OR REPLACE FUNCTION public.register_staff_with_key(p_email text, p_full_name text, p_role_key text, p_password text) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_id uuid;
BEGIN
  IF coalesce((SELECT sm.role_key FROM public.staff_members sm WHERE sm.user_id = (SELECT auth.uid()) AND sm.is_active), '')
       NOT IN ('ti_lead', 'ti_dev', 'hr_admin') THEN
    RAISE EXCEPTION 'Solo Recursos Humanos y TI dan de alta accesos' USING ERRCODE = '42501';
  END IF;
  IF private.coarse_role_of_key(p_role_key) IS NULL OR p_role_key = 'ti_lead' THEN
    RAISE EXCEPTION 'Rol no valido: %', p_role_key USING ERRCODE = '22023';
  END IF;
  -- register_staff_member valida quién registra a quién (solo el Master registra dev), correo, nombre y contraseña
  v_id := public.register_staff_member(p_email, p_full_name, private.coarse_role_of_key(p_role_key), private.coarse_sub_role_of_key(p_role_key), p_password);
  UPDATE public.staff_members SET role_key = p_role_key WHERE user_id = v_id;
  RETURN v_id;
END $$;

NOTIFY pgrst, 'reload schema';
COMMIT;

-- ROLLBACK (manual): volver a la definición de roles_02_role_key.sql (sin la primera validación).
