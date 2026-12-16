-- per_04_registros_por_permiso.sql  (APLICADO en avances-norm-db 2026-12-16; pruebas 18 a 47 en verde)
-- Paso 3 de §1.4, parte A (docs/REGLAS_DE_NEGOCIO.md): la escritura en catálogos, vehículos y RH deja de depender del
-- sub-rol y pasa a los permisos (role_permissions). Cierra la brecha B1 en esos registros (RN-CTA-10 → RN-PER-01).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Cómo: todas las políticas de escritura de esos registros pasan por private.can_access_registry('<registro>'). En vez de
-- reescribir 62 políticas, la función consulta una tabla nueva, private.registry_write_permissions (registro → permiso), y
-- responde con private.has_permission. Los registros que no están en la tabla (solo «proyectos», parte C) siguen con la
-- matriz de sub-roles de siempre. my_registry_access() usa la misma función: el Centro Administrativo no cambia de código.
--
-- Registro → permiso:
--   pe → catalogs:parques:write · fabricantes → catalogs:fabricantes:write · componentes → catalogs:componentes:write
--   servicios → catalogs:servicios:write · materiales → catalogs:materiales:write · cliente → catalogs:clientes:write
--   vehiculos → vehicles:write · rh → hr:write · procedimientos e indicadores → quality:write (SGI y KPI de Calidad)
-- Además, la tabla components pasa del registro «servicios» al suyo («componentes»).
--
-- Efecto sobre quién escribe (antes: sub-rol; ahora: permiso del Excel validado):
--   • Parques, fabricantes y componentes: TI, planners, supervisor y coordinador de palas. Ya no: comercial, gestor
--     documental, HSE, auxiliar de seguridad, almacén ni dirección (los tenían por ser «administrativos»).
--   • Servicios: además el coordinador de palas.
--   • Materiales: TI, planners, coordinador de palas y almacén. Ya no: supervisor, calidad y los demás administrativos.
--   • Clientes: TI, planners y supervisor. Ya no RH.
--   • Vehículos: TI y gestor documental (RN-VEH-02). Ya no RH.
--   • RH: TI y Recursos Humanos (igual que hoy).
--   • Procedimientos e indicadores: TI y Calidad. Ya no los administrativos.
-- La lectura no cambia en esta parte (sigue con is_staff; parte E).
--
-- Pruebas: docker/local-db/tests/47_per_04_registros_por_permiso.sql

BEGIN;

-- 1) Registro → permiso ------------------------------------------------------------------------------------------------
CREATE TABLE private.registry_write_permissions (
  registry_id text PRIMARY KEY REFERENCES private.admin_registries (registry_id),
  module_code text NOT NULL,
  action text NOT NULL,
  FOREIGN KEY (module_code, action) REFERENCES public.module_actions (module_code, action)
);
COMMENT ON TABLE private.registry_write_permissions IS
  'Permiso que exige escribir en cada registro del Centro Administrativo (§1.4 paso 3). Sin fila: matriz de sub-roles (se retira en el paso 4)';
REVOKE ALL ON private.registry_write_permissions FROM PUBLIC, anon, authenticated;

INSERT INTO private.registry_write_permissions (registry_id, module_code, action) VALUES
  ('pe',             'catalogs:parques',     'write'),
  ('fabricantes',    'catalogs:fabricantes', 'write'),
  ('componentes',    'catalogs:componentes', 'write'),
  ('servicios',      'catalogs:servicios',   'write'),
  ('materiales',     'catalogs:materiales',  'write'),
  ('cliente',        'catalogs:clientes',    'write'),
  ('vehiculos',      'vehicles',             'write'),
  ('rh',             'hr',                   'write'),
  ('procedimientos', 'quality',              'write'),
  ('indicadores',    'quality',              'write');

-- 2) La función de siempre, ahora por permiso -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.can_access_registry(p_registry_id text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT CASE
    -- Registros que ya van por permiso (§1.4 paso 3): lo decide role_permissions, igual que has_permission en la RLS
    WHEN EXISTS (SELECT 1 FROM private.registry_write_permissions w WHERE w.registry_id = p_registry_id) THEN
      EXISTS (SELECT 1 FROM private.registry_write_permissions w
               WHERE w.registry_id = p_registry_id AND (SELECT private.has_permission(w.module_code, w.action)))
    -- Los demás («proyectos», parte C): la matriz de sub-roles de siempre
    ELSE EXISTS (
      SELECT 1
      FROM public.staff_members AS sm
      WHERE sm.user_id = (SELECT auth.uid())
        AND sm.is_active
        AND (
          (sm.role::text = 'dev'
            AND EXISTS (SELECT 1 FROM private.admin_registries AS r WHERE r.registry_id = p_registry_id))
          OR
          (sm.role::text = 'management'
            AND EXISTS (
              SELECT 1 FROM private.sub_role_registry_access AS a
              WHERE a.sub_role = sm.sub_role AND a.registry_id = p_registry_id
            ))
        )
    )
  END
$$;

-- 3) Componentes con su propio registro ------------------------------------------------------------------------------------
DROP POLICY components_admin_write ON public.components;
CREATE POLICY components_admin_write ON public.components AS PERMISSIVE FOR ALL TO authenticated
  USING ((SELECT private.can_access_registry('componentes')))
  WITH CHECK ((SELECT private.can_access_registry('componentes')));

COMMIT;

-- Reversa (solo Docker): DROP TABLE private.registry_write_permissions; y volver a crear can_access_registry y la política de
-- components como estaban (matriz de sub-roles; components con 'servicios').
