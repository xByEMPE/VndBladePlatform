-- soporte_02_asignar_solo_master.sql
-- Asignar un ticket a un desarrollador es SOLO del Master Dev (role_key = 'ti_lead'). Los demás desarrolladores siguen
-- cambiando el estado y la severidad (política tickets_update intacta). La regla vive en la base, no solo en la pantalla.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.

BEGIN;

CREATE FUNCTION private.tickets_assign_guard() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NEW.assigned_to IS DISTINCT FROM OLD.assigned_to
     AND (SELECT auth.uid()) IS NOT NULL  -- las tareas internas de la base (sin sesión) no pasan por aquí
     AND NOT EXISTS (SELECT 1 FROM public.staff_members sm WHERE sm.user_id = (SELECT auth.uid()) AND sm.role_key = 'ti_lead' AND sm.is_active)
  THEN
    RAISE EXCEPTION 'Solo el Master Dev asigna tickets' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION private.tickets_assign_guard() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER tickets_assign_guard BEFORE UPDATE OF assigned_to ON public.tickets
  FOR EACH ROW EXECUTE FUNCTION private.tickets_assign_guard();

NOTIFY pgrst, 'reload schema';
COMMIT;

-- ROLLBACK (manual): DROP TRIGGER tickets_assign_guard ON public.tickets; DROP FUNCTION private.tickets_assign_guard();
