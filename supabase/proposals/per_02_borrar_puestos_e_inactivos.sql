-- per_02_borrar_puestos_e_inactivos.sql  (APLICADO en avances-norm-db 2026-12-16; pruebas 18 a 45 en verde)
-- Decisión del usuario (16-dic-2026): borrar los puestos que ya no existen, todo lo de VISUS (la empresa ya no existe) y
-- a TODOS los colaboradores inactivos CON su historia («Los 144 con su historia»).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube. NO SE PUEDE DESHACER en esta base (solo
-- recargando todo desde la nube, lo que también quitaría los bloques del modelo nuevo).
--
-- Qué se borra (conteos del 16-dic; si los datos cambiaron, las aserciones detienen todo para revisarlo de nuevo):
--   • 144 colaboradores inactivos (ninguno tiene cuenta del portal), incluidos los 2 de VISUS. Con ellos, en cascada:
--       1,098 renglones de equipo en 572 proyectos (project_technicians), 108 identidades, 107 fichas de salud y
--       24 roles técnicos.
--     Se desligan (quedan vacíos): el supervisor de 715 proyectos y el planner de 7, el jefe directo de 12 colaboradores
--     activos (y de otros inactivos que también se van) y el titular de 16 eventos de rol del proyecto.
--     Se borran antes, porque la base no deja quitar a la persona mientras existan: 16 miembros de eventos de rol.
--   • 24 puestos: los 23 que ya no existen según el Excel y TECNICO DE MANTENIMIENTO-VISUS. Ninguna requisición los usa.
--     Las 11 personas ACTIVAS que los tienen se quedan SIN PUESTO hasta que RH les asigne el correcto.
--
--   • VISUS como contratista: los 25 proyectos con contratista «Visus»/«VISUS» (2022-03 a 2023-06) se quedan, con sus
--     torres y equipos, y su contratista queda vacío (decisión del usuario: «Quitar VISUS»).
--
-- Lo que NO toca:
--   • legacy_archive (copia del modelo anterior que usan los scripts de reversa de la normalización).
--   • La bitácora de auditoría: cada fila borrada queda registrada ahí (por diseño; no se apaga ni se purga).
--
-- Orden de aplicación: rol_01 → per_01 → per_02 (per_02 no depende de los otros dos).
-- Pruebas: docker/local-db/tests/45_per_02_borrar_puestos_e_inactivos.sql

BEGIN;

CREATE TEMP TABLE per02_puestos (puesto text PRIMARY KEY) ON COMMIT DROP;
INSERT INTO per02_puestos VALUES
  ('AUXILIAR DE CERTIFICACIONES'), ('SOPORTE DE OPERACIONES'), ('AUXILIAR COMERCIAL'), ('DIRECTOR COMERCIAL'),
  ('GESTOR COMERCIAL ZE'), ('GESTOR DE CUENTAS'), ('AUXILIAR DE FORMACIONES'), ('DIRECCIÓN ACADÉMICA'), ('INSTRUCTOR'),
  ('INSTRUCTOR LIDER'), ('AUDITOR INTERNO QHSE'), ('COORDINADOR DE SST'), ('RESPONSABLE QHSE'),
  ('SERVICIO DE HIGIENE SALVACON'), ('SERVICIO DE HIGIENE VND'), ('SOPORTE TECNICO DE QHSE'), ('COORDINADOR DE ELEVADORES'),
  ('COORDINADOR DE MANTENIMIENTO'), ('PLANEACION Y DESARROLLO'), ('PROJECT MANAGER'), ('CONTROL DE CALIDAD'),
  ('COORDINADOR DE CALIDAD'), ('COORDINADOR DEL SISTEMA DE GESTIÓN'), ('TECNICO DE MANTENIMIENTO-VISUS');

-- 1) Seguro: lo que se va a borrar es lo que se revisó -------------------------------------------------------------------
DO $$
DECLARE r record; n bigint;
BEGIN
  ASSERT (SELECT count(*) FROM public.collaborators WHERE NOT is_active) = 144,
         'per_02: ya no son 144 inactivos; volver a revisar antes de borrar';
  ASSERT NOT EXISTS (SELECT 1 FROM public.collaborators WHERE NOT is_active AND user_id IS NOT NULL),
         'per_02: un inactivo tiene cuenta del portal; quitarle la cuenta antes';
  ASSERT (SELECT count(*) FROM public.job_positions jp JOIN per02_puestos p ON upper(trim(jp.name)) = p.puesto) = 24,
         'per_02: ya no son los 24 puestos revisados';
  ASSERT NOT EXISTS (SELECT 1 FROM public.staffing_requests s JOIN public.job_positions jp ON jp.id = s.job_position_id
                       JOIN per02_puestos p ON upper(trim(jp.name)) = p.puesto), 'per_02: una requisición usa un puesto a borrar';
  -- De las llaves que no dejan borrar a la persona, solo los miembros de eventos de rol tienen inactivos (se borran en 2)
  FOR r IN SELECT c.conrelid::regclass::text t, a.attname col
             FROM pg_constraint c JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
            WHERE c.contype = 'f' AND c.confrelid = 'public.collaborators'::regclass AND c.confdeltype NOT IN ('c', 'n')
              AND c.conrelid <> 'public.project_role_event_members'::regclass LOOP
    EXECUTE format('SELECT count(*) FROM %s WHERE %I IN (SELECT id FROM public.collaborators WHERE NOT is_active)', r.t, r.col) INTO n;
    ASSERT n = 0, format('per_02: %s.%s tiene %s registros de inactivos; revisar antes de borrar', r.t, r.col, n);
  END LOOP;
END $$;

-- 2) Lo que impide borrar a la persona ----------------------------------------------------------------------------------
DELETE FROM public.project_role_event_members WHERE collaborator_id IN (SELECT id FROM public.collaborators WHERE NOT is_active);

-- 3) Los 144 inactivos (en cascada su expediente y sus renglones de equipo; se desligan supervisor, planner y jefe) -------
DO $$
DECLARE n bigint;
BEGIN
  DELETE FROM public.collaborators WHERE NOT is_active;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 144, format('per_02: se borraron %s colaboradores en vez de 144', n);
END $$;

-- 4) Los 24 puestos (los activos que los tenían quedan sin puesto) --------------------------------------------------------
DO $$
DECLARE n bigint;
BEGIN
  DELETE FROM public.job_positions jp USING per02_puestos p WHERE upper(trim(jp.name)) = p.puesto;
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 24, format('per_02: se borraron %s puestos en vez de 24', n);
  ASSERT NOT EXISTS (SELECT 1 FROM public.job_positions WHERE company ILIKE '%visus%' OR name ILIKE '%visus%'), 'per_02: quedó un puesto de VISUS';
END $$;

-- 5) VISUS deja de ser contratista: los proyectos se quedan con el contratista vacío ---------------------------------------
DO $$
DECLARE n bigint;
BEGIN
  UPDATE public.projects_backoffice SET contractor = NULL WHERE contractor ILIKE '%visus%';
  GET DIAGNOSTICS n = ROW_COUNT;
  ASSERT n = 25, format('per_02: se quitó VISUS de %s proyectos en vez de 25', n);
END $$;

COMMIT;
