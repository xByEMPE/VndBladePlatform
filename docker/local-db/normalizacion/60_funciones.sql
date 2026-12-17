-- =====================================================================================
-- 60 · FASE B — Funciones que leían columnas que el modelo elimina (auditoría H24) pasan a la estructura normalizada.
--   · sync_staff_project_access : altas de acceso desde project_members (antes staff_list)
--   · sync_project_relations    : parque desde projects.wind_farm_id (antes texto wind_farm, mismo filtro por cliente)
--                                 y correos de rol desde project_members (antes *_email)
--   · admin_email_change_precheck: proyectos con el correo viejo desde project_members (antes staff_list::text ILIKE)
-- Misma semántica para la app. Mientras la app escriba staff_list:
--   · normalize_project_staff (valida el JSON que llega) se queda igual;
--   · remove_deleted_staff_from_projects / sync_staff_list_* se quedan: mantienen el JSON y 50 lo refleja en project_members;
--   · la baja de accesos compara el staff_list ANTERIOR (OLD) con los miembros actuales.
-- Las definiciones originales se guardan en legacy_archive.function_backup (99 las restaura). Requiere 50.
-- =====================================================================================
\set ON_ERROR_STOP 1
BEGIN;

CREATE TABLE IF NOT EXISTS legacy_archive.function_backup (
  signature text PRIMARY KEY, definition text NOT NULL, saved_at timestamptz NOT NULL DEFAULT now());
INSERT INTO legacy_archive.function_backup (signature, definition)
SELECT p.oid::regprocedure::text, pg_get_functiondef(p.oid)
FROM pg_proc p
WHERE p.oid IN ('private.sync_staff_project_access()'::regprocedure, 'public.sync_project_relations()'::regprocedure,
                'public.admin_email_change_precheck(uuid,text,text)'::regprocedure)
ON CONFLICT (signature) DO NOTHING;            -- correr 60 dos veces no pisa el original

CREATE OR REPLACE FUNCTION private.sync_staff_project_access()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE
  v_old jsonb := CASE WHEN TG_OP = 'UPDATE' AND jsonb_typeof(OLD.staff_list) = 'array' THEN OLD.staff_list ELSE '[]'::jsonb END;
BEGIN
  -- miembros con usuario de personal interno → acceso al proyecto (project_members lo mantiene 50 antes de este trigger)
  INSERT INTO public.project_access (project_id, user_id, role)
  SELECT NEW.id, sm.user_id, sm.role
  FROM public.project_members AS pm
  JOIN public.staff_members AS sm ON sm.user_id = pm.user_id
  WHERE pm.project_id = NEW.id
  ON CONFLICT (project_id, user_id) DO NOTHING;

  -- quien estaba en la lista anterior y ya no es miembro pierde el acceso (salvo creador o correo de rol)
  DELETE FROM public.project_access AS pa
  USING public.staff_members AS sm
  WHERE pa.project_id = NEW.id
    AND sm.user_id = pa.user_id
    AND pa.user_id IN (
      SELECT (o.e ->> 'user_id')::uuid FROM jsonb_array_elements(v_old) AS o(e)
      WHERE jsonb_typeof(o.e) = 'object' AND o.e ? 'user_id')
    AND NOT EXISTS (SELECT 1 FROM public.project_members AS pm WHERE pm.project_id = NEW.id AND pm.user_id = pa.user_id)
    AND pa.user_id IS DISTINCT FROM NEW.created_by
    AND lower(btrim(coalesce(sm.email, ''))) NOT IN (
      SELECT lower(btrim(pm.email)) FROM public.project_members AS pm
      WHERE pm.project_id = NEW.id AND pm.role IN ('park_manager', 'technical_lead', 'review_personnel') AND pm.email IS NOT NULL);
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.sync_project_relations()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
BEGIN
  DELETE FROM public.project_farms WHERE project_id = NEW.id;

  -- parque del proyecto (wind_farm_id) siempre que pertenezca a la empresa cliente, como antes
  INSERT INTO public.project_farms (project_id, farm_id)
  SELECT NEW.id, wf.id
  FROM public.wind_farms AS wf
  JOIN public.companies AS c ON c.id = wf.company_id
  WHERE wf.id = NEW.wind_farm_id
    AND lower(trim(c.name)) = lower(trim(coalesce(NEW.client, '')))
  ON CONFLICT (project_id, farm_id) DO NOTHING;

  INSERT INTO public.project_access (project_id, user_id)
  SELECT DISTINCT NEW.id, p.id
  FROM (
    SELECT sm.user_id AS id, sm.email FROM public.staff_members AS sm
    UNION ALL
    SELECT up.id, up.email FROM public.user_profiles AS up
  ) AS p
  WHERE lower(trim(p.email)) IN (
      SELECT lower(trim(pm.email)) FROM public.project_members AS pm
      WHERE pm.project_id = NEW.id AND pm.role IN ('park_manager', 'technical_lead', 'review_personnel') AND pm.email IS NOT NULL)
    AND coalesce(trim(p.email), '') <> ''
  ON CONFLICT (project_id, user_id) DO NOTHING;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_email_change_precheck(p_target uuid, p_new_email text, p_reason text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE
  master_email constant text := 'enrique.hernandez@bo.vindgroup.com.mx';
  max_per_hour constant int := 10;
  v_actor    uuid := auth.uid();
  v_new      text := lower(btrim(coalesce(p_new_email, '')));
  v_old      text;
  v_recent   int;
  v_projects int;
BEGIN
  IF v_actor IS NULL OR NOT (SELECT private.is_admin()) THEN
    RAISE EXCEPTION 'Access denied: only active admin or dev users can change emails' USING ERRCODE = '42501';
  END IF;
  IF p_target = v_actor THEN
    RAISE EXCEPTION 'Para cambiar tu propio correo usa tu perfil' USING ERRCODE = '42501';
  END IF;

  SELECT u.email INTO v_old FROM auth.users AS u WHERE u.id = p_target;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Usuario no encontrado' USING ERRCODE = 'P0002';
  END IF;
  IF lower(coalesce(v_old, '')) = master_email THEN
    RAISE EXCEPTION 'El correo del Master Dev esta protegido y no puede cambiarse' USING ERRCODE = '42501';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.user_profiles AS up WHERE up.id = p_target) THEN
    RAISE EXCEPTION 'Solo se puede cambiar el correo de cuentas client por esta via' USING ERRCODE = '42501';
  END IF;

  IF length(btrim(coalesce(p_reason, ''))) < 5 THEN
    RAISE EXCEPTION 'El motivo es obligatorio (minimo 5 caracteres)' USING ERRCODE = '22023';
  END IF;
  IF length(v_new) > 254 OR v_new !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' THEN
    RAISE EXCEPTION 'Correo nuevo invalido' USING ERRCODE = '22023';
  END IF;
  IF v_new = lower(coalesce(v_old, '')) THEN
    RAISE EXCEPTION 'El correo nuevo es igual al actual' USING ERRCODE = '22023';
  END IF;
  IF v_new = master_email THEN
    RAISE EXCEPTION 'Ese correo esta reservado para el Master Dev' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM auth.users AS u WHERE lower(u.email) = v_new) THEN
    RAISE EXCEPTION 'Ese correo ya esta en uso por otra cuenta' USING ERRCODE = '23505';
  END IF;

  SELECT count(*) INTO v_recent FROM public.audit_logs AS l
  WHERE l.user_id = v_actor AND l.action = 'EMAIL_CHANGE' AND l.created_at > now() - interval '1 hour';
  IF v_recent >= max_per_hour THEN
    RAISE EXCEPTION 'Limite de cambios de correo por hora alcanzado' USING ERRCODE = '53400';
  END IF;

  -- proyectos donde aparece el correo (miembros de staff_list y correos de rol, ya normalizados en project_members)
  SELECT count(DISTINCT pm.project_id) INTO v_projects
  FROM public.project_members AS pm
  WHERE lower(pm.email) = lower(v_old);

  RETURN jsonb_build_object('ok', true, 'target_id', p_target, 'old_email', v_old,
                            'new_email', v_new, 'projects_with_old_email', v_projects);
END;
$function$;

COMMIT;
