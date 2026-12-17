-- avi_02_aviso_constancias_7_dias.sql  (APLICADO 2026-12-17 en avances-norm-db; regresión 18–71 en verde)
-- P-19 del documento de indicadores (17-dic): a RH se le avisa de las constancias que vencen en 7 días (antes 30). Los equipos
-- de emergencia ya avisan a HSE a 7 días (equipment_expiry_notice_days). El parámetro lo sigue pudiendo cambiar RH desde el
-- portal; la revisión diaria (avi_01) y el estado «por vencer» de las constancias lo leen de aquí.
-- Pruebas 26 y 59 ajustadas: su constancia «por vencer» ahora vence en 5 días.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Pruebas: docker/local-db/tests/71_avi_02_aviso_constancias_7_dias.sql

BEGIN;

UPDATE public.business_parameters
   SET value = 7,
       note = 'Aviso antes de que venza una capacitación o constancia (P-19 del documento de indicadores, 17-dic: 7 días).'
 WHERE code = 'training_expiry_notice_days';

DO $$ BEGIN
  ASSERT (SELECT value FROM public.business_parameters WHERE code = 'training_expiry_notice_days') = 7, 'avi_02: el aviso no quedó en 7 días';
END $$;

COMMIT;

-- Reversa (solo Docker): UPDATE public.business_parameters SET value = 30 WHERE code = 'training_expiry_notice_days';
