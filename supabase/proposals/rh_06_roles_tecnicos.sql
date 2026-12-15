-- rh_06_roles_tecnicos.sql  (BORRADOR — no aplicado)
-- Rol técnico normalizado: catálogo + roles por persona (varios), SOLO para el puesto Técnico de mantenimiento.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Antes: collaborators.technician_role, texto libre de UN valor (11 variantes: «Técnico»/«Tecnico», «Reparador de Palas»…).
-- Después:
--   public.technician_roles (catálogo, lista validada por el usuario 2026-12-14):
--     verticales_of_basic  «Técnico de verticales Nivel Of Basic»   grupo verticales
--     verticales_nivel_ii  «Técnico de verticales Nivel II»         grupo verticales
--     verticales_nivel_iii «Técnico de verticales Nivel III»        grupo verticales
--     reparacion_palas     «Técnico en reparación de palas»         grupo palas
--   public.collaborator_technician_roles (collaborator_id, role_code): una fila por rol de cada persona.
--     • Varios roles por persona, pero UN solo nivel de verticales (UNIQUE collaborator + grupo).
--     • «N/A» = la persona no tiene filas (no se guarda un valor que significa «nada»).
--   collaborators.technician_role se elimina.
--
-- Regla del usuario: los roles técnicos solo existen «siempre y cuando el puesto sea Técnico de mantenimiento».
--   Se identifica por el rol de plataforma del puesto (job_position_roles.role_key = 'repairer'), que hoy tienen
--   exactamente TECNICO DE MANTENIMIENTO (VND GROUP, 137) y TECNICO DE MANTENIMIENTO-VISUS (VISUS, 2).
--   • No se puede dar un rol técnico a alguien con otro puesto (trigger → error).
--   • Si a alguien le cambian el puesto a otro, o su puesto deja de ser técnico, sus roles se borran solos (queda N/A).
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Un solo nivel de verticales por persona (+ reparación de palas). Si hubiera dos niveles, se queda el MÁS ALTO.
--   D2 N/A = sin roles (no es opción del catálogo).
--   D3 Migración solo con equivalencias claras, y solo para quien HOY tiene puesto técnico:
--        technician_role «Técnico de verticales Nivel Of Basic» → Of Basic · «Tecnico de verticales Nivel III» → Nivel III ·
--        «Técnico de verticales Nivel II» → Nivel II · «Técnico en reparación de palas» y «Reparador de Palas» → reparación.
--        Especialidades respaldadas (legacy_archive.*_pre_rh05): «Reparación de palas» → reparación ·
--        «ANETVA NIVEL III» → Nivel III · «Anetva Of Basic» → Of Basic.
--        Todo lo demás queda N/A: «Técnico en mantenimiento» (95, ya lo dice el puesto), auxiliar/inspección de palas,
--        «ANETVA NIVEL I», «Técnico en verticales» sin nivel… y las 12 personas con rol de la lista pero SIN puesto técnico
--        (8 sin puesto, 4 con otro). Todo queda en el respaldo para capturarlo a mano.
--
-- Cambios del FRONT que van en el mismo paso: ver el resumen de la propuesta (formulario con nivel de verticales +
-- casilla de reparación, visibles solo con puesto técnico; tarjeta con chips o «N/A»; guardado de la tabla hija).
-- Respaldo: legacy_archive.collaborators_technician_role_pre_rh06 (id, puesto y valor anterior).

BEGIN;

-- 0) Guardia: los dos puestos técnicos existen con su rol de plataforma -------------------------------------------------
DO $$
DECLARE n int;
BEGIN
  SELECT count(*) INTO n FROM public.job_position_roles WHERE role_key = 'repairer';
  IF n = 0 THEN RAISE EXCEPTION 'No hay puestos con rol Técnico (repairer): la regla dejaría a todos en N/A'; END IF;
END $$;

-- 1) Respaldo ----------------------------------------------------------------------------------------------------------
CREATE TABLE legacy_archive.collaborators_technician_role_pre_rh06 AS
  SELECT id, job_position_id, technician_role FROM public.collaborators;
REVOKE ALL ON legacy_archive.collaborators_technician_role_pre_rh06 FROM PUBLIC, anon, authenticated;

-- 2) Catálogo ----------------------------------------------------------------------------------------------------------
CREATE TABLE public.technician_roles (
  code       text PRIMARY KEY,
  name       text NOT NULL UNIQUE,
  role_group text NOT NULL CHECK (role_group IN ('verticales', 'palas')),
  level      smallint,                                   -- orden dentro del grupo (verticales: Of Basic < II < III)
  sort_order smallint NOT NULL UNIQUE,
  UNIQUE (code, role_group)                              -- destino de la FK compuesta de la tabla hija
);
INSERT INTO public.technician_roles (code, name, role_group, level, sort_order) VALUES
  ('verticales_of_basic',  'Técnico de verticales Nivel Of Basic', 'verticales', 1, 1),
  ('verticales_nivel_ii',  'Técnico de verticales Nivel II',       'verticales', 2, 2),
  ('verticales_nivel_iii', 'Técnico de verticales Nivel III',      'verticales', 3, 3),
  ('reparacion_palas',     'Técnico en reparación de palas',       'palas',      NULL, 4);

-- 3) Roles por persona (D1: varios, uno por grupo) ---------------------------------------------------------------------
CREATE TABLE public.collaborator_technician_roles (
  collaborator_id uuid NOT NULL REFERENCES public.collaborators (id) ON DELETE CASCADE,
  role_code       text NOT NULL,
  role_group      text NOT NULL,
  created_at      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (collaborator_id, role_code),
  UNIQUE (collaborator_id, role_group),                  -- un solo nivel de verticales
  FOREIGN KEY (role_code, role_group) REFERENCES public.technician_roles (code, role_group) ON UPDATE CASCADE
);
CREATE INDEX collaborator_technician_roles_role_idx ON public.collaborator_technician_roles (role_code);

-- 4) Regla del puesto técnico ------------------------------------------------------------------------------------------
CREATE FUNCTION private.is_technician_position(p_job_position_id uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.job_position_roles WHERE job_position_id = p_job_position_id AND role_key = 'repairer');
$$;

-- 4a) Al dar un rol: el grupo sale del catálogo y el puesto debe ser técnico
CREATE FUNCTION private.technician_roles_before_write() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  SELECT r.role_group INTO NEW.role_group FROM public.technician_roles r WHERE r.code = NEW.role_code;
  IF NOT private.is_technician_position((SELECT c.job_position_id FROM public.collaborators c WHERE c.id = NEW.collaborator_id)) THEN
    RAISE EXCEPTION 'Los roles técnicos solo aplican al puesto Técnico de mantenimiento' USING ERRCODE = 'check_violation';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER technician_roles_before_write BEFORE INSERT OR UPDATE ON public.collaborator_technician_roles
  FOR EACH ROW EXECUTE FUNCTION private.technician_roles_before_write();

-- 4b) Si cambia el puesto a uno no técnico, sus roles se borran (queda N/A)
CREATE FUNCTION private.technician_roles_on_position_change() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NOT private.is_technician_position(NEW.job_position_id) THEN
    DELETE FROM public.collaborator_technician_roles WHERE collaborator_id = NEW.id;
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER technician_roles_on_position_change AFTER UPDATE OF job_position_id ON public.collaborators
  FOR EACH ROW WHEN (OLD.job_position_id IS DISTINCT FROM NEW.job_position_id)
  EXECUTE FUNCTION private.technician_roles_on_position_change();

-- 4c) Si un puesto deja de ser técnico, sus colaboradores pierden los roles
CREATE FUNCTION private.technician_roles_on_position_role_change() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NOT private.is_technician_position(OLD.job_position_id) THEN
    DELETE FROM public.collaborator_technician_roles t USING public.collaborators c
     WHERE c.id = t.collaborator_id AND c.job_position_id = OLD.job_position_id;
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER technician_roles_on_position_role_change AFTER UPDATE OR DELETE ON public.job_position_roles
  FOR EACH ROW EXECUTE FUNCTION private.technician_roles_on_position_role_change();

-- 5) Permisos: leen todos los del personal, escribe RH (igual que departments) y auditoría -------------------------------
ALTER TABLE public.technician_roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.collaborator_technician_roles ENABLE ROW LEVEL SECURITY;
CREATE POLICY technician_roles_select ON public.technician_roles FOR SELECT TO authenticated USING (private.is_staff());
CREATE POLICY technician_roles_admin_write ON public.technician_roles FOR ALL TO authenticated
  USING ((SELECT private.can_access_registry('rh'))) WITH CHECK ((SELECT private.can_access_registry('rh')));
CREATE POLICY collaborator_technician_roles_select ON public.collaborator_technician_roles FOR SELECT TO authenticated USING (private.is_staff());
CREATE POLICY collaborator_technician_roles_admin_write ON public.collaborator_technician_roles FOR ALL TO authenticated
  USING ((SELECT private.can_access_registry('rh'))) WITH CHECK ((SELECT private.can_access_registry('rh')));
REVOKE ALL ON public.technician_roles, public.collaborator_technician_roles FROM anon;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.collaborator_technician_roles
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.technician_roles
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

-- 6) Migración (D3): solo equivalencias claras y solo con puesto técnico; D1: si hay dos niveles, el más alto -----------
WITH fuentes AS (
  SELECT c.id AS collaborator_id,
         CASE legacy_archive.norm_key(c.technician_role)
           WHEN legacy_archive.norm_key('Técnico de verticales Nivel Of Basic') THEN 'verticales_of_basic'
           WHEN legacy_archive.norm_key('Técnico de verticales Nivel II')       THEN 'verticales_nivel_ii'
           WHEN legacy_archive.norm_key('Técnico de verticales Nivel III')      THEN 'verticales_nivel_iii'
           WHEN legacy_archive.norm_key('Técnico en reparación de palas')       THEN 'reparacion_palas'
           WHEN legacy_archive.norm_key('Reparador de Palas')                   THEN 'reparacion_palas'
         END AS role_code
    FROM public.collaborators c
  UNION
  SELECT cs.collaborator_id,
         CASE legacy_archive.norm_key(s.name)
           WHEN legacy_archive.norm_key('Reparación de palas') THEN 'reparacion_palas'
           WHEN legacy_archive.norm_key('ANETVA NIVEL III')    THEN 'verticales_nivel_iii'
           WHEN legacy_archive.norm_key('Anetva Of Basic')     THEN 'verticales_of_basic'
         END
    FROM legacy_archive.collaborator_specialties_pre_rh05 cs
    JOIN legacy_archive.specialties_pre_rh05 s ON s.code = cs.specialty
), validas AS (
  SELECT DISTINCT ON (f.collaborator_id, r.role_group) f.collaborator_id, r.code
    FROM fuentes f
    JOIN public.technician_roles r ON r.code = f.role_code
    JOIN public.collaborators c ON c.id = f.collaborator_id
   WHERE private.is_technician_position(c.job_position_id)
   ORDER BY f.collaborator_id, r.role_group, r.level DESC NULLS LAST
)
INSERT INTO public.collaborator_technician_roles (collaborator_id, role_code)
SELECT collaborator_id, code FROM validas;

-- 7) Adiós al texto libre ----------------------------------------------------------------------------------------------
ALTER TABLE public.collaborators DROP COLUMN technician_role;

NOTIFY pgrst, 'reload schema';
COMMIT;

-- ROLLBACK (manual):
--   ALTER TABLE public.collaborators ADD COLUMN technician_role text; UPDATE … FROM legacy_archive.collaborators_technician_role_pre_rh06;
--   DROP TRIGGER technician_roles_on_position_change ON public.collaborators;
--   DROP TRIGGER technician_roles_on_position_role_change ON public.job_position_roles;
--   DROP TABLE public.collaborator_technician_roles, public.technician_roles;
--   DROP FUNCTION private.technician_roles_before_write(), private.technician_roles_on_position_change(),
--     private.technician_roles_on_position_role_change(), private.is_technician_position(uuid);
