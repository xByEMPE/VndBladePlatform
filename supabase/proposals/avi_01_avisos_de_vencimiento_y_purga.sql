-- avi_01_avisos_de_vencimiento_y_purga.sql  (APLICADO en avances-norm-db 2026-12-17; pruebas 18 a 59 en verde)
-- Avisos diarios de vencimiento y purga de versiones de planeación: reglas validadas que hoy no se cumplen porque nadie
-- revisa las fechas. Una sola función, private.run_daily_alerts(), hace todo y devuelve cuánto avisó y borró.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué avisa (a la campana de notificaciones, tipo «sistema»):
--   • Constancias (DC-3) por vencer, una vez por constancia: RH, el Gestor documental (también vigila los cursos de cada
--     técnico, RN-DOC-01) y la persona (RN-RH-10). Plazo: training_expiry_notice_days (30). No avisa si ya hay una
--     constancia más nueva del mismo curso.
--   • Pólizas de vehículo por vencer o vencidas: el Gestor documental, y se repite cada insurance_notice_repeat_days (7,
--     nuevo) hasta que se registre la póliza nueva (RN-VEH-04). Plazo: insurance_expiry_notice_days (30).
--   • Documentos de vehículo por vencer, una vez por documento: el Gestor documental (RN-DOC-01). Plazo:
--     document_expiry_notice_days (30, nuevo; lo edita Documentación).
--   • Caducidad y recarga del equipo de HSE, una vez por fecha: HSE y su auxiliar (RN-HSE-07). Plazo:
--     equipment_expiry_notice_days (7). La recarga es la próxima fecha de servicio del equipo.
-- Qué borra: las versiones de planeación con más de planning_versions_retention_months (3) meses (RN-SRV-06).
-- Lo que ya se avisó queda en private.alert_log para no repetirlo.
--
-- En la nube se programa con pg_cron (en Docker no está instalado; aquí se llama a mano):
--   SELECT cron.schedule('avisos-diarios', '0 13 * * *', $$SELECT private.run_daily_alerts()$$);   -- 7:00 en el centro de México
-- El envío por correo (notifications.emailed_at) sigue pendiente: necesita una Edge Function con el servidor de correo.
--
-- Pruebas: docker/local-db/tests/59_avi_01_avisos_de_vencimiento_y_purga.sql

BEGIN;

-- 1) Parámetros nuevos (datos editables, RN-KPI-08) ------------------------------------------------------------------
INSERT INTO public.business_parameters (code, name, value, unit, area, note) VALUES
  ('insurance_notice_repeat_days', 'Repetir el aviso de póliza cada', 7, 'días', 'Operaciones',
   'RN-VEH-04: el aviso de póliza se repite hasta que se registra la nueva'),
  ('document_expiry_notice_days', 'Aviso de vencimiento de documentos de vehículo', 30, 'días', 'Documentación',
   'RN-DOC-01: el Gestor documental actualiza lo cargado antes de que venza');

-- El área Documentación edita sus parámetros con «Documentación · Crear y editar» (Gestor documental y TI)
CREATE OR REPLACE FUNCTION private.can_write_parameter_area(p_area text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT CASE p_area
    WHEN 'HSE' THEN private.has_permission('hse', 'write')
    WHEN 'Calidad' THEN private.has_permission('quality', 'write')
    WHEN 'Operaciones' THEN private.has_permission('planning', 'write')
    WHEN 'Almacén' THEN private.has_permission('warehouse', 'write')
    WHEN 'Recursos Humanos' THEN private.has_permission('hr', 'write')
    WHEN 'Documentación' THEN private.has_permission('documents', 'write')
    ELSE false END
$$;

-- 2) Lo que ya se avisó ------------------------------------------------------------------------------------------------
CREATE TABLE private.alert_log (
  alert_code   text NOT NULL CHECK (alert_code IN ('curso', 'poliza', 'documento_vehiculo', 'equipo_caducidad', 'equipo_recarga')),
  record_id    uuid NOT NULL,
  due_on       date NOT NULL,
  first_sent_on date NOT NULL DEFAULT current_date,
  last_sent_on date NOT NULL DEFAULT current_date,
  sent_count   integer NOT NULL DEFAULT 1 CHECK (sent_count >= 1),
  PRIMARY KEY (alert_code, record_id, due_on)
);
COMMENT ON TABLE private.alert_log IS 'Avisos de vencimiento ya enviados (avi_01), para no repetirlos';
REVOKE ALL ON private.alert_log FROM PUBLIC, anon, authenticated;

-- Personal activo con alguno de esos roles
CREATE FUNCTION private.alert_recipients(p_role_keys text[]) RETURNS SETOF uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT DISTINCT ur.user_id FROM public.user_roles ur JOIN public.staff_members sm ON sm.user_id = ur.user_id AND sm.is_active
   WHERE ur.role_key = ANY (p_role_keys)
$$;

-- 3) La revisión diaria ------------------------------------------------------------------------------------------------
CREATE FUNCTION private.run_daily_alerts() RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_today    date := current_date;
  v_param    jsonb := (SELECT jsonb_object_agg(code, value) FROM public.business_parameters);
  v_repeat   integer := coalesce((v_param ->> 'insurance_notice_repeat_days')::integer, 7);
  v_ins_days integer := coalesce((v_param ->> 'insurance_expiry_notice_days')::integer, 30);
  v_doc_days integer := coalesce((v_param ->> 'document_expiry_notice_days')::integer, 30);
  v_eq_days  integer := coalesce((v_param ->> 'equipment_expiry_notice_days')::integer, 7);
  v_months   integer := coalesce((v_param ->> 'planning_versions_retention_months')::integer, 3);
  n_cursos integer := 0; n_polizas integer := 0; n_docs integer := 0; n_equipo integer := 0; n_purga integer := 0;
  r record;
BEGIN
  -- Constancias por vencer (RN-RH-10, RN-DOC-01): RH, Gestor documental y la persona; una vez por constancia
  FOR r IN
    SELECT s.id, s.expires_on, c.full_name, c.user_id, coalesce(co.name, s.course_code) AS curso
      FROM public.collaborator_training_status s
      JOIN public.collaborators c ON c.id = s.collaborator_id AND c.is_active
      LEFT JOIN public.courses co ON co.code = s.course_code
     WHERE s.status = 'por_vencer'
       AND NOT EXISTS (SELECT 1 FROM public.collaborator_trainings n          -- ya la renovó
                        WHERE n.collaborator_id = s.collaborator_id AND n.course_code = s.course_code AND n.expires_on > s.expires_on)
       AND NOT EXISTS (SELECT 1 FROM private.alert_log a WHERE a.alert_code = 'curso' AND a.record_id = s.id AND a.due_on = s.expires_on)
  LOOP
    PERFORM private.notify_user(x.u, 'sistema', 'Constancia por vencer: ' || r.curso,
                                r.full_name || ' · vence el ' || to_char(r.expires_on, 'DD/MM/YYYY'), '/rh/capacitaciones')
       FROM (SELECT private.alert_recipients(ARRAY['hr_admin', 'gestor_doc']) AS u UNION SELECT r.user_id) x WHERE x.u IS NOT NULL;
    INSERT INTO private.alert_log (alert_code, record_id, due_on) VALUES ('curso', r.id, r.expires_on);
    n_cursos := n_cursos + 1;
  END LOOP;

  -- Pólizas por vencer o vencidas (RN-VEH-04): la última de cada vehículo; se repite hasta que haya una nueva
  FOR r IN
    SELECT DISTINCT ON (p.vehicle_id) p.id, p.expires_on, p.policy_number, v.license_plate
      FROM public.vehicle_insurance_policies p JOIN public.vehicles v ON v.id = p.vehicle_id
     ORDER BY p.vehicle_id, p.expires_on DESC
  LOOP
    CONTINUE WHEN r.expires_on > v_today + v_ins_days;
    CONTINUE WHEN EXISTS (SELECT 1 FROM private.alert_log a WHERE a.alert_code = 'poliza' AND a.record_id = r.id
                           AND a.due_on = r.expires_on AND a.last_sent_on > v_today - v_repeat);
    PERFORM private.notify_user(u, 'sistema',
                                CASE WHEN r.expires_on < v_today THEN 'Póliza vencida: ' ELSE 'Póliza por vencer: ' END || r.license_plate,
                                'Póliza ' || r.policy_number || ' · vence el ' || to_char(r.expires_on, 'DD/MM/YYYY'), '/documentacion/vehiculos')
       FROM private.alert_recipients(ARRAY['gestor_doc']) AS u;
    INSERT INTO private.alert_log (alert_code, record_id, due_on) VALUES ('poliza', r.id, r.expires_on)
    ON CONFLICT (alert_code, record_id, due_on)
    DO UPDATE SET last_sent_on = v_today, sent_count = private.alert_log.sent_count + 1;
    n_polizas := n_polizas + 1;
  END LOOP;

  -- Documentos de vehículo por vencer (RN-DOC-01): el Gestor documental; una vez por documento
  FOR r IN
    SELECT d.id, d.expires_on, v.license_plate, coalesce(dt.name, d.document_type_code) AS tipo
      FROM public.vehicle_documents d JOIN public.vehicles v ON v.id = d.vehicle_id
      LEFT JOIN public.document_types dt ON dt.code = d.document_type_code
     WHERE d.expires_on BETWEEN v_today AND v_today + v_doc_days
       AND NOT EXISTS (SELECT 1 FROM public.vehicle_documents n            -- ya hay uno más nuevo del mismo tipo
                        WHERE n.vehicle_id = d.vehicle_id AND n.document_type_code = d.document_type_code AND n.expires_on > d.expires_on)
       AND NOT EXISTS (SELECT 1 FROM private.alert_log a WHERE a.alert_code = 'documento_vehiculo' AND a.record_id = d.id AND a.due_on = d.expires_on)
  LOOP
    PERFORM private.notify_user(u, 'sistema', 'Documento de vehículo por vencer: ' || r.license_plate,
                                r.tipo || ' · vence el ' || to_char(r.expires_on, 'DD/MM/YYYY'), '/documentacion/vehiculos')
       FROM private.alert_recipients(ARRAY['gestor_doc']) AS u;
    INSERT INTO private.alert_log (alert_code, record_id, due_on) VALUES ('documento_vehiculo', r.id, r.expires_on);
    n_docs := n_docs + 1;
  END LOOP;

  -- Caducidad y recarga del equipo de HSE (RN-HSE-07): HSE y su auxiliar; una vez por fecha
  FOR r IN
    SELECT c.equipment_id, c.internal_code, t.name AS tipo, 'equipo_caducidad' AS codigo, 'Caducidad' AS que, c.expires_on AS fecha
      FROM public.equipment_condition c JOIN public.equipment_types t ON t.code = c.equipment_type_code
     WHERE c.expiring_soon
    UNION ALL
    SELECT c.equipment_id, c.internal_code, t.name, 'equipo_recarga', 'Recarga o servicio', c.next_service_on
      FROM public.equipment_condition c JOIN public.equipment_types t ON t.code = c.equipment_type_code
     WHERE c.next_service_on BETWEEN v_today AND v_today + v_eq_days
  LOOP
    CONTINUE WHEN EXISTS (SELECT 1 FROM private.alert_log a WHERE a.alert_code = r.codigo AND a.record_id = r.equipment_id AND a.due_on = r.fecha);
    PERFORM private.notify_user(u, 'sistema', r.que || ' próxima: ' || coalesce(r.internal_code, r.tipo),
                                r.tipo || ' · ' || to_char(r.fecha, 'DD/MM/YYYY'), NULL)
       FROM private.alert_recipients(ARRAY['hse', 'hse_aux']) AS u;
    INSERT INTO private.alert_log (alert_code, record_id, due_on) VALUES (r.codigo, r.equipment_id, r.fecha);
    n_equipo := n_equipo + 1;
  END LOOP;

  -- Versiones de planeación vencidas (RN-SRV-06) y bitácora de avisos vieja
  DELETE FROM public.planning_versions WHERE created_at < now() - make_interval(months => v_months);
  GET DIAGNOSTICS n_purga = ROW_COUNT;
  DELETE FROM private.alert_log WHERE due_on < v_today - 365;

  RETURN jsonb_build_object('cursos', n_cursos, 'polizas', n_polizas, 'documentos_vehiculo', n_docs, 'equipo', n_equipo,
                            'versiones_borradas', n_purga);
END $$;
COMMENT ON FUNCTION private.run_daily_alerts() IS
  'Revisión diaria (avi_01): avisos de vencimiento y purga de versiones de planeación. La programa pg_cron en la nube';
REVOKE ALL ON FUNCTION private.run_daily_alerts(), private.alert_recipients(text[]) FROM PUBLIC, anon, authenticated;

-- 4) Seguro -----------------------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT NOT has_function_privilege('authenticated', 'private.run_daily_alerts()', 'execute'),
         'avi_01: la revisión diaria no debe correrla una cuenta de la app';
  ASSERT (SELECT count(*) FROM public.business_parameters
           WHERE code IN ('insurance_notice_repeat_days', 'document_expiry_notice_days')) = 2, 'avi_01: faltan los parámetros';
END $$;

COMMIT;

-- Reversa (solo Docker): DROP FUNCTION private.run_daily_alerts(), private.alert_recipients(text[]);
-- DROP TABLE private.alert_log; DELETE FROM public.business_parameters WHERE code IN ('insurance_notice_repeat_days',
-- 'document_expiry_notice_days'); y volver a private.can_write_parameter_area de rol_02 (sin Documentación).
