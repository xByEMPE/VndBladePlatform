-- RBAC 3: la ESCRITURA de cada tabla de registro exige ver ese registro (aprobada: 84 escrituras + 70 lecturas con RLS real, 0 fallos).
-- Requiere 20261127181000_role_management_subroles.sql (private.can_access_registry).
--
-- Por qué: hasta ahora las políticas "<tabla>_admin_write" de estas tablas solo pedían private.is_admin() (management
-- o dev), así que un management con sub-rol RH o Calidad podía escribir en materiales, fabricantes, etc. llamando a la
-- API directamente, aunque el menú no se lo mostrara. El sub-rol debe valer también en la base, no solo en la interfaz.
--
-- Qué hace: ALTER POLICY de la política de escritura (FOR ALL, authenticated) para que use
--   private.can_access_registry('<registro>')
-- en USING y WITH CHECK. dev ve todos los registros; management, los de su sub-rol; el resto, ninguno.
-- No se tocan las políticas de LECTURA (siguen con is_staff): decisión aprobada, ver más abajo.
--
-- Mapeo aprobado (tabla -> registro del Centro Administrativo):
--   manufacturers, manufacturer_models  -> fabricantes
--   materials                           -> materiales
--   vehicles                            -> vehiculos
--   services                            -> servicios
--   wind_farms, wind_turbines           -> pe
--   projects_backoffice                 -> proyectos
--   companies, company_contacts         -> cliente
--   collaborators, job_positions        -> rh
-- Sin registro (siguen con is_admin(), sin cambios): instruments, pilots, "app-releases", project_farms.
-- (No existen aún tablas para componentes, procedimientos ni indicadores: cuando se creen, usar la plantilla del §8
-- de la migración 20261127181000.)
--
-- LECTURA: sigue abierta a todo el personal (is_staff), incluido technician, porque pantallas operativas leen estos
-- catálogos (p. ej. GeneralProgressPage lee wind_farms y wind_turbines; catalogs.js lee companies y wind_farms).
-- Único escritor en la app hoy: WindFarmsPage (wind_farms.update, registro «pe»).
--
-- Tolerante a entornos desiguales: si una tabla o su política no existe (p. ej. producción aún sin esos módulos), se
-- avisa con NOTICE y se continúa; el resto se aplica. Idempotente.

DO $$
DECLARE
  m record;
  skipped text := '';
BEGIN
  FOR m IN
    SELECT * FROM (VALUES
      ('manufacturers',       'manufacturers_admin_write',       'fabricantes'),
      ('manufacturer_models', 'manufacturer_models_admin_write', 'fabricantes'),
      ('materials',           'materials_admin_write',           'materiales'),
      ('vehicles',            'vehicles_admin_write',            'vehiculos'),
      ('services',            'services_admin_write',            'servicios'),
      ('wind_farms',          'farms_admin_write',               'pe'),
      ('wind_turbines',       'wturb_admin_write',               'pe'),
      ('projects_backoffice', 'projects_backoffice_admin_write', 'proyectos'),
      ('companies',           'companies_admin_write',           'cliente'),
      ('company_contacts',    'company_contacts_admin_write',    'cliente'),
      ('collaborators',       'collaborators_admin_write',       'rh'),
      ('job_positions',       'job_positions_admin_write',       'rh')
    ) AS v(tbl, pol, reg)
  LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_policies
      WHERE schemaname = 'public' AND tablename = m.tbl AND policyname = m.pol
    ) THEN
      skipped := skipped || format(E'\n  %s.%s (no existe)', m.tbl, m.pol);
      CONTINUE;
    END IF;

    -- (SELECT ...) para que Postgres evalúe la función una vez por consulta y no por fila
    EXECUTE format(
      'ALTER POLICY %I ON public.%I USING ((SELECT private.can_access_registry(%L))) WITH CHECK ((SELECT private.can_access_registry(%L)))',
      m.pol, m.tbl, m.reg, m.reg
    );
  END LOOP;

  IF skipped <> '' THEN
    RAISE NOTICE 'Políticas omitidas (tabla o política inexistente en este entorno):%', skipped;
  END IF;
END
$$;

-- Verificación manual (NO ejecutar):
--   SELECT tablename, policyname, qual FROM pg_policies
--   WHERE schemaname = 'public' AND policyname LIKE '%admin_write' ORDER BY 1;
--   -- las 12 de arriba deben mostrar can_access_registry('<registro>'); instruments, pilots, app-releases,
--   -- project_farms y wtgmFile siguen con is_admin()/rol.
