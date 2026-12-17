-- roles_01_puesto_rol.sql
-- Qué rol de la plataforma corresponde a cada PUESTO (docs/mapeo-puestos-roles.md, aprobado el 2026-12-10).
-- Gestión de usuarios usa esta tabla para listar a los colaboradores activos con el rol que les toca por su puesto.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- «DEV master» (ti_lead) y «DEV» (ti_dev) NO salen de un puesto: se asignan a mano, por eso no están en el CHECK.
-- Cliente tampoco (los clientes no son colaboradores). Un puesto sin fila aquí = no se jala a Gestión de usuarios.

BEGIN;

CREATE TABLE public.job_position_roles (
  job_position_id uuid        PRIMARY KEY REFERENCES public.job_positions(id) ON DELETE CASCADE,
  role_key        text        NOT NULL CHECK (role_key IN (
    'planner_palas', 'planner_mtto', 'supervisor', 'coord_palas', 'comercial', 'gestor_doc',
    'quality', 'hse', 'hr_admin', 'repairer', 'auxiliar')),
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX job_position_roles_role_idx ON public.job_position_roles (role_key);

CREATE TRIGGER update_job_position_roles_modtime BEFORE UPDATE ON public.job_position_roles
  FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.job_position_roles
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

-- Lee el personal; solo TI (dev) cambia el mapeo.
REVOKE ALL ON public.job_position_roles FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.job_position_roles TO authenticated;
GRANT INSERT, UPDATE, DELETE ON public.job_position_roles TO authenticated;
ALTER TABLE public.job_position_roles ENABLE ROW LEVEL SECURITY;
CREATE POLICY job_position_roles_select ON public.job_position_roles FOR SELECT TO authenticated USING (private.is_staff());
CREATE POLICY job_position_roles_write  ON public.job_position_roles FOR ALL    TO authenticated
  USING (private.is_dev()) WITH CHECK (private.is_dev());

-- Datos: el borrador aprobado (por nombre de puesto) -------------------------------------------------------------------
INSERT INTO public.job_position_roles (job_position_id, role_key)
SELECT jp.id, m.role_key
FROM (VALUES
  ('TECNICO DE MANTENIMIENTO', 'repairer'), ('TECNICO DE MANTENIMIENTO-VISUS', 'repairer'),
  ('AUXILIAR DE CERTIFICACIONES', 'auxiliar'), ('SOPORTE DE OPERACIONES', 'auxiliar'),
  ('SUPERVISOR DE OPERACIONES', 'supervisor'),
  ('COORDINADOR DE PALAS', 'coord_palas'),
  ('COORDINADOR DE MANTENIMIENTO', 'planner_mtto'), ('COORDINADOR DE ELEVADORES', 'planner_mtto'),
  ('PLANEACION Y DESARROLLO', 'planner_mtto'), ('PLANNER DE CERTIFICACION Y MANTENIMIENTO', 'planner_mtto'),
  ('PLANNER DE PALAS Y VERTICALES', 'planner_palas'), ('PROJECT MANAGER', 'planner_palas'),
  ('GESTOR COMERCIAL', 'comercial'), ('GESTOR COMERCIAL ZE', 'comercial'), ('GESTOR DE CUENTAS', 'comercial'),
  ('AUXILIAR COMERCIAL', 'comercial'), ('DIRECTOR COMERCIAL', 'comercial'),
  ('GESTOR DOCUMENTAL', 'gestor_doc'),
  ('COORDINADOR DE CALIDAD', 'quality'), ('CONTROL DE CALIDAD', 'quality'), ('COORDINADOR DEL SISTEMA DE GESTIÓN', 'quality'),
  ('RESPONSABLE DE HSE', 'hse'), ('RESPONSABLE QHSE', 'hse'), ('AUDITOR INTERNO QHSE', 'hse'), ('COORDINADOR DE SST', 'hse'),
  ('AUXILIAR QHS', 'hse'), ('SOPORTE TECNICO DE QHSE', 'hse'), ('SERVICIO DE HIGIENE SALVACON', 'hse'), ('SERVICIO DE HIGIENE VND', 'hse'),
  ('ADMINISTRADORA DE RECURSOS HUMANOS', 'hr_admin'), ('RECLUTAMIENTO Y SELECCIÓN DE PERSONAL', 'hr_admin'),
  ('INSTRUCTOR', 'hr_admin'), ('INSTRUCTOR LIDER', 'hr_admin'), ('AUXILIAR DE FORMACIONES', 'hr_admin'), ('DIRECCIÓN ACADÉMICA', 'hr_admin')
) AS m(name, role_key)
JOIN public.job_positions jp ON jp.name = m.name;

-- Guardia: el borrador tiene 35 puestos y todos deben existir (un nombre distinto dejaría un puesto sin rol en silencio)
DO $$
DECLARE n int;
BEGIN
  SELECT count(*) INTO n FROM public.job_position_roles;
  IF n <> 35 THEN RAISE EXCEPTION 'Se esperaban 35 puestos con rol y quedaron %', n; END IF;
END $$;

NOTIFY pgrst, 'reload schema';
COMMIT;

-- ROLLBACK (manual): DROP TABLE public.job_position_roles;
