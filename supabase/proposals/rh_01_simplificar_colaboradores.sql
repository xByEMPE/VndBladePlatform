-- rh_01_simplificar_colaboradores.sql  (v2, alineada con el diagrama normalizado)
-- Fase C parcial de RH: quita de public.collaborators las 10 columnas PLANAS cuya información ya vive en su tabla hija
-- normalizada (collaborator_phones, collaborator_emails, collaborator_emergency_contacts, collaborator_health_restrictions,
-- collaborator_specialties). Las tablas hijas SE CONSERVAN: son el modelo destino (Normalización.xlsx / diagrama relacional).
-- Los demás datos personales (curp, nss, rfc, domicilio, estudios, contrato, riesgo…) NO se tocan aquí: se deciden aparte.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Columnas que se quitan (10): personal_phone, home_phone, work_phone, personal_email, emergency_contact_name,
--   emergency_contact_curp, emergency_contact_relationship, emergency_contact_phone, health_restrictions, specialty.
-- Se conserva work_email (la app lo escribe) y su espejo en collaborator_emails (tipo 'trabajo'); los correos personales
-- ya cargados en la tabla hija quedan como están.
-- Respaldo: legacy_archive.collaborators ya guarda la fila original con esas columnas; además se guarda una foto completa.

BEGIN;

-- 0) Guardia: aborta si alguna de esas columnas tiene datos que NO estén ya en su tabla hija ---------------------------
DO $$
DECLARE n int;
BEGIN
  SELECT count(*) INTO n FROM public.collaborators c, LATERAL (VALUES (c.personal_phone), (c.work_phone), (c.home_phone)) v(p)
   WHERE length(regexp_replace(coalesce(v.p, ''), '\D', '', 'g')) >= 8
     AND NOT EXISTS (SELECT 1 FROM public.collaborator_phones x WHERE x.collaborator_id = c.id AND x.phone_number = regexp_replace(v.p, '\D', '', 'g'));
  IF n > 0 THEN RAISE EXCEPTION 'Faltan % teléfonos en collaborator_phones', n; END IF;
  SELECT count(*) INTO n FROM public.collaborators c WHERE c.personal_email ~ '@'
     AND NOT EXISTS (SELECT 1 FROM public.collaborator_emails x WHERE x.collaborator_id = c.id AND x.email = lower(btrim(c.personal_email)));
  IF n > 0 THEN RAISE EXCEPTION 'Faltan % correos personales en collaborator_emails', n; END IF;
  SELECT count(*) INTO n FROM public.collaborators c WHERE c.work_email ~ '@'
     AND NOT EXISTS (SELECT 1 FROM public.collaborator_emails x WHERE x.collaborator_id = c.id AND x.email = lower(btrim(c.work_email)));
  IF n > 0 THEN RAISE EXCEPTION 'Faltan % correos de empresa en collaborator_emails', n; END IF;
  SELECT count(*) INTO n FROM public.collaborators c WHERE NOT legacy_archive.is_nullish(c.emergency_contact_name)
     AND NOT EXISTS (SELECT 1 FROM public.collaborator_emergency_contacts x WHERE x.collaborator_id = c.id);
  IF n > 0 THEN RAISE EXCEPTION 'Faltan % contactos de emergencia', n; END IF;
  SELECT count(*) INTO n FROM public.collaborators c WHERE NOT legacy_archive.is_nullish(c.specialty)
     AND NOT EXISTS (SELECT 1 FROM public.collaborator_specialties x WHERE x.collaborator_id = c.id);
  IF n > 0 THEN RAISE EXCEPTION 'Faltan % especialidades', n; END IF;
  SELECT count(*) INTO n FROM public.collaborators c WHERE NOT legacy_archive.is_nullish(c.health_restrictions)
     AND legacy_archive.norm_key(c.health_restrictions) !~ '^(NINGUNA|NINGUNO|NINGINO|NO|NADA|SIN RESTRICCION(ES)?)$'
     AND NOT EXISTS (SELECT 1 FROM public.collaborator_health_restrictions x WHERE x.collaborator_id = c.id);
  IF n > 0 THEN RAISE EXCEPTION 'Faltan % restricciones de salud', n; END IF;
END $$;

-- 1) Foto completa antes del cambio (solo postgres la lee) -------------------------------------------------------------
CREATE TABLE legacy_archive.collaborators_pre_rh01 AS TABLE public.collaborators;
REVOKE ALL ON legacy_archive.collaborators_pre_rh01 FROM PUBLIC, anon, authenticated;

-- 2) La sincronización plana→hija queda solo para el correo de empresa -------------------------------------------------
CREATE OR REPLACE FUNCTION private.norm_refresh_collaborator_work_email(p_id uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  DELETE FROM public.collaborator_emails WHERE collaborator_id = p_id AND email_type = 'trabajo';
  INSERT INTO public.collaborator_emails (collaborator_id, email, email_type)
  SELECT c.id, lower(btrim(c.work_email)), 'trabajo' FROM public.collaborators c
   WHERE c.id = p_id AND c.work_email ~ '@'
  ON CONFLICT DO NOTHING;
END $$;

CREATE OR REPLACE FUNCTION private.norm_sync_collaborators_after() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF legacy_archive.changed(CASE WHEN TG_OP = 'UPDATE' THEN to_jsonb(OLD) END, to_jsonb(NEW), 'work_email') THEN
    PERFORM private.norm_refresh_collaborator_work_email(NEW.id);
  END IF;
  RETURN NULL;
END $$;

-- 3) Las 10 columnas planas --------------------------------------------------------------------------------------------
ALTER TABLE public.collaborators
  DROP COLUMN personal_phone, DROP COLUMN home_phone, DROP COLUMN work_phone, DROP COLUMN personal_email,
  DROP COLUMN emergency_contact_name, DROP COLUMN emergency_contact_curp, DROP COLUMN emergency_contact_relationship,
  DROP COLUMN emergency_contact_phone, DROP COLUMN health_restrictions, DROP COLUMN specialty;

-- 4) Ya nadie usa el refresco general (leía las columnas retiradas)
DROP FUNCTION private.norm_refresh_collaborator(uuid, text[]);

NOTIFY pgrst, 'reload schema';
COMMIT;

-- ROLLBACK (manual): ADD COLUMN de las 10 (text) y volcarlas desde legacy_archive.collaborators_pre_rh01;
-- restaurar private.norm_refresh_collaborator y norm_sync_collaborators_after desde docker/local-db/normalizacion/50_sync_triggers.sql.
