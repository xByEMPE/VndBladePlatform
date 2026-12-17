-- kpi_01_columnas_para_indicadores.sql  (APLICADO 2026-12-17 en avances-norm-db; regresión 18–62 en verde)
-- Columnas sueltas que piden los indicadores (documento «Indicadores de Calidad y HSE: fórmulas, responsables y pendientes»,
-- 17-dic). Las fórmulas y decisiones de ese documento son definitivas; aquí solo se agrega dónde guardar los datos.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   1 P-10 (CAL-08) daily_report_segments.is_rework: casilla «Retrabajo» del tramo de trabajo en WTG; falso por omisión, así la
--     app que todavía no la manda sigue funcionando. CAL-08 contará solo los tramos TRABAJO (no se pone CHECK por tipo para no
--     rechazar un envío de la app sin señal).
--   2 P-14 (SEG-08) project_technicians.is_assigned_driver: «conductor asignado» en ese proyecto (condición CONDUCTOR de la
--     matriz). Lo marca quien arma el equipo (projects:write), como el resto de la asignación.
--   3 P-06/P-15 (SEG-04) project_technicians.client_docs_due_on: fecha límite que fija el cliente para subir la documentación.
--     Es dato del acceso: solo la cambia el Gestor documental (documents:write), igual que el estatus (RN-SRV-04).
--     SUPUESTO: la «fecha de subida» de SEG-04 es access_requested_at, que el sistema ya sella al pasar el acceso a «Enviado al
--     cliente» (ahí se sube la documentación) y vuelve a sellar si el cliente rechaza y se reenvía; así cuenta el envío que sí
--     fue en forma. No se agrega docs_uploaded_at para no tener dos fechas de lo mismo.
--   4 P-14 (SEG-08) condiciones del proyecto: requires_lockout (bloqueo), involves_loads (cargas) y has_branded_elevator (marca
--     de elevador), casillas en falso. Las capacitaciones con esas condiciones se exigen solo si el proyecto las marca.
--   5 P-02 (SEG-04) parámetro access_docs_same_day_on_time = 0 (lo subido el mismo día de la fecha límite NO cuenta en
--     tiempo, como se decidió el 17-dic). Área HSE (lo cambia quien tiene hse:write).
--   Fuera de este borrador: P-05 (puesto del técnico en el proyecto) va con la matriz de capacitaciones (P-04), porque sus
--   puestos (Rope Access nivel 1 a 3, canastilla, maniobrista…) no son los puestos de RH de job_positions.
--
-- Pruebas: docker/local-db/tests/62_kpi_01_columnas_para_indicadores.sql

BEGIN;

-- 1) Retrabajo en los tramos (P-10) ------------------------------------------------------------------------------------------
ALTER TABLE public.daily_report_segments ADD COLUMN is_rework boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN public.daily_report_segments.is_rework IS
  'Tramo de trabajo marcado como retrabajo (CAL-08). La app lo propone si la torre tiene NC de retrabajo abierta; el técnico lo cambia hasta firmar.';

-- 2 y 3) Asignación del técnico: conductor y fecha límite del cliente --------------------------------------------------------
ALTER TABLE public.project_technicians
  ADD COLUMN is_assigned_driver boolean NOT NULL DEFAULT false,
  ADD COLUMN client_docs_due_on date;
COMMENT ON COLUMN public.project_technicians.is_assigned_driver IS
  'Conductor asignado en este proyecto: le aplican las capacitaciones con condición CONDUCTOR (SEG-08).';
COMMENT ON COLUMN public.project_technicians.client_docs_due_on IS
  'Fecha límite que fija el cliente para subir la documentación del acceso (SEG-04). Solo la cambia el Gestor documental.';

-- La fecha límite entra a los datos del acceso que solo mueve el Gestor documental (misma guarda de hse_01)
CREATE OR REPLACE FUNCTION private.guard_technician_access()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE
  v_access text[] := ARRAY['access_status', 'access_status_note', 'access_requested_at', 'access_released_at',
                           'access_docs_complete_at_request', 'client_docs_due_on'];  -- kpi_01: fecha límite del cliente
  v_from text;
BEGIN
  IF current_user <> 'authenticated' THEN RETURN NEW; END IF;

  IF TG_OP = 'INSERT' THEN
    IF coalesce(NEW.access_status, 'PENDIENTE_DOCUMENTOS') <> 'PENDIENTE_DOCUMENTOS'
       OR num_nonnulls(NEW.access_requested_at, NEW.access_released_at, NEW.access_docs_complete_at_request) > 0 THEN
      RAISE EXCEPTION 'Un técnico entra al proyecto con su acceso pendiente' USING ERRCODE = '23514';
    END IF;
    IF NEW.client_docs_due_on IS NOT NULL AND NOT (SELECT private.can_manage_access()) THEN
      RAISE EXCEPTION 'La fecha límite del cliente la captura el Gestor documental' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;

  IF (to_jsonb(NEW) - v_access) IS DISTINCT FROM (to_jsonb(OLD) - v_access)
     AND NOT (SELECT private.can_access_registry('proyectos')) THEN
    RAISE EXCEPTION 'El Gestor documental solo cambia el acceso del técnico' USING ERRCODE = '42501';
  END IF;
  IF (NEW.access_status, NEW.access_status_note, NEW.access_requested_at, NEW.access_released_at, NEW.access_docs_complete_at_request,
      NEW.client_docs_due_on)
     IS NOT DISTINCT FROM
     (OLD.access_status, OLD.access_status_note, OLD.access_requested_at, OLD.access_released_at, OLD.access_docs_complete_at_request,
      OLD.client_docs_due_on) THEN
    RETURN NEW;  -- el acceso no cambió
  END IF;
  IF NOT (SELECT private.can_manage_access()) THEN
    RAISE EXCEPTION 'El acceso del técnico solo lo mueve el Gestor documental (RN-SRV-04)' USING ERRCODE = '42501';
  END IF;

  -- Fechas y documentos completos los sella el sistema
  NEW.access_requested_at := OLD.access_requested_at;
  NEW.access_released_at := OLD.access_released_at;
  NEW.access_docs_complete_at_request := OLD.access_docs_complete_at_request;
  v_from := coalesce(OLD.access_status, 'PENDIENTE_DOCUMENTOS');
  IF NEW.access_status IS DISTINCT FROM OLD.access_status THEN
    IF NOT (CASE
         WHEN NEW.access_status = 'PENDIENTE_DOCUMENTOS' THEN v_from IN ('PENDIENTE_DOCUMENTOS', 'RECHAZADO')
         WHEN NEW.access_status = 'ENVIADO_CLIENTE' THEN v_from IN ('PENDIENTE_DOCUMENTOS', 'RECHAZADO')
         WHEN NEW.access_status IN ('LIBERADO', 'RECHAZADO') THEN v_from = 'ENVIADO_CLIENTE'
         ELSE false END) THEN
      RAISE EXCEPTION 'El acceso no pasa de % a %', v_from, NEW.access_status USING ERRCODE = '23514';
    END IF;
    IF NEW.access_status = 'ENVIADO_CLIENTE' THEN
      NEW.access_requested_at := now();
      NEW.access_released_at := NULL;
      NEW.access_docs_complete_at_request := (SELECT private.is_fit_for_project(NEW.collaborator_id, NEW.project_id));
    ELSIF NEW.access_status = 'LIBERADO' THEN
      NEW.access_released_at := now();
    END IF;
  END IF;
  IF NEW.access_status = 'RECHAZADO' AND nullif(btrim(NEW.access_status_note), '') IS NULL THEN
    RAISE EXCEPTION 'Un acceso rechazado lleva la nota del cliente' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $function$;

-- 4) Condiciones del proyecto (P-14) -----------------------------------------------------------------------------------------
ALTER TABLE public.projects_backoffice
  ADD COLUMN requires_lockout boolean NOT NULL DEFAULT false,
  ADD COLUMN involves_loads boolean NOT NULL DEFAULT false,
  ADD COLUMN has_branded_elevator boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN public.projects_backoffice.requires_lockout IS 'El trabajo implica bloqueo: se exigen las capacitaciones con condición BLOQUEO (SEG-08).';
COMMENT ON COLUMN public.projects_backoffice.involves_loads IS 'El trabajo implica cargas: se exigen las capacitaciones con condición CARGAS (SEG-08).';
COMMENT ON COLUMN public.projects_backoffice.has_branded_elevator IS 'Hay elevador de marca: se exigen las capacitaciones con condición MARCA_ELEVADOR (SEG-08).';

-- 5) Parámetro de SEG-04 (P-02) ----------------------------------------------------------------------------------------------
INSERT INTO public.business_parameters (code, name, value, unit, area, note)
VALUES ('access_docs_same_day_on_time', 'Documentación subida el mismo día de la fecha límite cuenta en tiempo', 0,
        '0 = no cuenta, 1 = sí cuenta', 'HSE',
        'SEG-04 (P-02). Decisión del 17-dic: solo cuenta en tiempo lo subido antes del día límite. Lo revisa HSE con el Gestor documental.');

-- 6) Verificación ------------------------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM information_schema.columns WHERE table_schema = 'public'
            AND (table_name, column_name) IN (('daily_report_segments', 'is_rework'), ('project_technicians', 'is_assigned_driver'),
                 ('project_technicians', 'client_docs_due_on'), ('projects_backoffice', 'requires_lockout'),
                 ('projects_backoffice', 'involves_loads'), ('projects_backoffice', 'has_branded_elevator'))) = 6,
         'kpi_01: faltan columnas';
  ASSERT EXISTS (SELECT 1 FROM public.business_parameters WHERE code = 'access_docs_same_day_on_time' AND value = 0),
         'kpi_01: falta el parámetro de SEG-04';
END $$;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   ALTER TABLE public.daily_report_segments DROP COLUMN is_rework;
--   ALTER TABLE public.project_technicians DROP COLUMN is_assigned_driver, DROP COLUMN client_docs_due_on;
--   ALTER TABLE public.projects_backoffice DROP COLUMN requires_lockout, DROP COLUMN involves_loads, DROP COLUMN has_branded_elevator;
--   DELETE FROM public.business_parameters WHERE code = 'access_docs_same_day_on_time';
--   -- y volver a crear private.guard_technician_access() como quedó en hse_01 (sin client_docs_due_on)
-- COMMIT;
