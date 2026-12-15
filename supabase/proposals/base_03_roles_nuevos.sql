-- base_03_roles_nuevos.sql  (APLICADO en avances-norm-db el 2026-12-15; prueba 25 en verde)
-- Roles nuevos del modelo: Dirección, Almacén y Auxiliar de seguridad. docs/REGLAS_DE_NEGOCIO.md §1.4 (roles nuevos) y §5.4
-- (permisos de Almacén); RN-PER-05 y RN-RH-14.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • Da de alta direccion, almacen y hse_aux en role_keys y los hace asignables a una cuenta (set_user_role_key,
--     register_staff_with_key) y a un puesto (job_position_roles).
--   • Sus permisos en role_permissions (base de datos). El portal (catalog.js) todavía no los conoce: hasta que lea los
--     permisos de la base, una cuenta con estos roles no ve menú (falla cerrado).
--   • Puestos que los sugieren al dar el alta: DIRECTOR OPERATIVO → direccion; ENCARGADO DE ALMACEN → almacen;
--     AUXILIAR QHS y SOPORTE TECNICO DE QHSE → hse_aux (hoy sugieren hse).
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Mientras exista el rol grueso, los 3 son management con sub-rol administrative (como hse, comercial y gestor
--      documental). Eso les da los registros del sub-rol administrativo hasta el paso 3 de roles (brecha B1, ya conocida).
--   D2 Dirección: consulta todo (proyectos, planeación, reportes, inspecciones, documentos, vehículos, Calidad, HSE, RH,
--      capacitación), lee datos personales (RN-PER-05) y autoriza requisiciones de personal (RN-RH-14). No edita.
--      Autorizar el plan de cursos llega con rh_09.
--   D3 Almacén: materiales (leer y escribir) y proyectos (leer). Entradas, movimientos y consumo llegan con el bloque Almacén.
--   D4 Auxiliar de seguridad: lo mismo que HSE hoy (HSE leer y escribir, proyectos y vehículos leer). La diferencia (no
--      aprueba documentos) llega con el bloque HSE.
--   D5 Todos reportan problemas (tickets:report), como el resto del personal.
--   D6 La lista fija de roles de job_position_roles se cambia por «cualquier rol del catálogo menos cliente y TI»: un rol
--      nuevo ya no exige tocar el CHECK (cierra parte de la brecha B6).
--   D7 DIRECTOR COMERCIAL sigue como comercial (aprueba lo comercial).
--
-- Pruebas: docker/local-db/tests/25_base_03_roles_nuevos.sql

BEGIN;

-- 1) Catálogo ----------------------------------------------------------------------------------------------------------
INSERT INTO public.role_keys (key, name, area) VALUES
  ('direccion', 'Dirección', 'Dirección'),
  ('almacen', 'Almacén', 'Finanzas'),
  ('hse_aux', 'Auxiliar de seguridad', 'HSE');

-- 2) Asignables a una cuenta (D1): las funciones que traducen el rol fino al rol grueso y sub-rol ------------------------
CREATE OR REPLACE FUNCTION private.coarse_role_of_key(p_key text) RETURNS text
LANGUAGE sql IMMUTABLE AS $function$
  SELECT CASE
    WHEN p_key IN ('ti_lead', 'ti_dev') THEN 'dev'
    WHEN p_key IN ('repairer', 'auxiliar') THEN 'technician'
    WHEN p_key IN ('hr_admin', 'quality', 'supervisor', 'planner_palas', 'planner_mtto', 'coord_palas', 'comercial', 'gestor_doc', 'hse',
                   'direccion', 'almacen', 'hse_aux') THEN 'management'
  END
$function$;

CREATE OR REPLACE FUNCTION private.coarse_sub_role_of_key(p_key text) RETURNS text
LANGUAGE sql IMMUTABLE AS $function$
  SELECT CASE
    WHEN p_key = 'hr_admin' THEN 'hr'
    WHEN p_key = 'quality' THEN 'quality'
    WHEN p_key IN ('supervisor', 'planner_palas', 'planner_mtto', 'coord_palas', 'comercial', 'gestor_doc', 'hse',
                   'direccion', 'almacen', 'hse_aux') THEN 'administrative'
  END
$function$;

-- 3) Asignables a un puesto (D6, D7) -----------------------------------------------------------------------------------
ALTER TABLE public.job_position_roles DROP CONSTRAINT job_position_roles_role_key_check;
ALTER TABLE public.job_position_roles ADD CONSTRAINT job_position_roles_role_key_check
  CHECK (role_key NOT IN ('client', 'ti_lead', 'ti_dev'));

INSERT INTO public.job_position_roles (job_position_id, role_key)
SELECT j.id, 'direccion' FROM public.job_positions j WHERE upper(j.name) = 'DIRECTOR OPERATIVO'
ON CONFLICT (job_position_id) DO UPDATE SET role_key = EXCLUDED.role_key, updated_at = now();
INSERT INTO public.job_position_roles (job_position_id, role_key)
SELECT j.id, 'almacen' FROM public.job_positions j WHERE upper(j.name) = 'ENCARGADO DE ALMACEN'
ON CONFLICT (job_position_id) DO UPDATE SET role_key = EXCLUDED.role_key, updated_at = now();
UPDATE public.job_position_roles r SET role_key = 'hse_aux', updated_at = now()
  FROM public.job_positions j
 WHERE j.id = r.job_position_id AND upper(j.name) IN ('AUXILIAR QHS', 'SOPORTE TECNICO DE QHSE');

-- 4) Permisos (D2 a D5) ------------------------------------------------------------------------------------------------
INSERT INTO public.role_permissions (role_key, module_code, action) VALUES
  -- Dirección: consulta, datos personales y autoriza requisiciones
  ('direccion', 'projects', 'read'), ('direccion', 'planning', 'read'), ('direccion', 'field_reports', 'read'),
  ('direccion', 'inspections', 'read'), ('direccion', 'documents', 'read'), ('direccion', 'vehicles', 'read'),
  ('direccion', 'quality', 'read'), ('direccion', 'hse', 'read'), ('direccion', 'hr', 'read'), ('direccion', 'courses', 'read'),
  ('direccion', 'personal_data', 'read'), ('direccion', 'staffing', 'read'), ('direccion', 'staffing', 'approve'),
  ('direccion', 'tickets', 'report'),
  -- Almacén
  ('almacen', 'projects', 'read'), ('almacen', 'catalogs:materiales', 'read'), ('almacen', 'catalogs:materiales', 'write'),
  ('almacen', 'tickets', 'report'),
  -- Auxiliar de seguridad
  ('hse_aux', 'projects', 'read'), ('hse_aux', 'hse', 'read'), ('hse_aux', 'hse', 'write'), ('hse_aux', 'vehicles', 'read'),
  ('hse_aux', 'tickets', 'report');

-- 5) Verificación -------------------------------------------------------------------------------------------------------
DO $$
BEGIN
  ASSERT private.coarse_role_of_key('almacen') = 'management' AND private.coarse_sub_role_of_key('direccion') = 'administrative',
         'V1 los roles nuevos no son asignables';
  ASSERT (SELECT count(*) FROM public.job_position_roles WHERE role_key IN ('direccion', 'almacen', 'hse_aux')) = 4,
         'V2 deben ser 4 puestos con rol nuevo';
  ASSERT (SELECT count(*) FROM public.job_position_roles WHERE role_key = 'hse') = 6, 'V2 HSE debe conservar sus otros 6 puestos';
  ASSERT (SELECT array_agg(DISTINCT role_key ORDER BY role_key) FROM public.role_permissions WHERE module_code = 'personal_data')
       = ARRAY['direccion', 'hr_admin'], 'V3 datos personales: solo RH y Dirección (RN-PER-05)';
  ASSERT (SELECT array_agg(role_key) FROM public.role_permissions WHERE module_code = 'staffing' AND action = 'approve')
       = ARRAY['direccion'], 'V4 solo Dirección autoriza requisiciones';
END $$;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DELETE FROM public.role_permissions WHERE role_key IN ('direccion', 'almacen', 'hse_aux');
--   UPDATE public.job_position_roles SET role_key = 'hse' WHERE role_key = 'hse_aux';
--   DELETE FROM public.job_position_roles WHERE role_key IN ('direccion', 'almacen');
--   ALTER TABLE public.job_position_roles DROP CONSTRAINT job_position_roles_role_key_check;
--   ALTER TABLE public.job_position_roles ADD CONSTRAINT job_position_roles_role_key_check CHECK (role_key = ANY (ARRAY['planner_palas',
--     'planner_mtto', 'supervisor', 'coord_palas', 'comercial', 'gestor_doc', 'quality', 'hse', 'hr_admin', 'repairer', 'auxiliar']));
--   (y regresar coarse_role_of_key y coarse_sub_role_of_key a la versión sin los 3 roles; antes, quitarlos de staff_members)
--   DELETE FROM public.role_keys WHERE key IN ('direccion', 'almacen', 'hse_aux');
-- COMMIT;
