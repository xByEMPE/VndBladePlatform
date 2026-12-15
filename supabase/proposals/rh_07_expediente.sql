-- rh_07_expediente.sql  (APLICADO en avances-norm-db el 2026-12-15; prueba 23 en verde)
-- Bloque 3 (RH), parte 1: expediente del colaborador (RU1). docs/MODELO_DATOS_PORTAL.md §6.2; docs/REGLAS_DE_NEGOCIO.md
-- RN-RH-07, RN-RH-08 y RN-PER-05.
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué hace:
--   • 5 tablas: document_types, collaborator_identity (CURP, RFC, NSS), collaborator_health (tipo de sangre),
--     collaborator_consents y collaborator_documents. DDL generado del spec del diagrama V5 (spec2sql.mjs rh07).
--   • Migra CURP, RFC, NSS y tipo de sangre desde legacy_archive.collaborators_pre_rh05 (respaldo de rh_05), solo lo que
--     tiene formato válido y no se repite.
--   • Datos personales y de salud: solo RH (permiso nuevo personal_data). Abrir el expediente queda en la auditoría.
--   • Bucket privado hr-documents para los archivos del expediente.
--
-- DECISIONES A CONFIRMAR (por omisión, las recomendadas):
--   D1 Solo RH (rol hr_admin) lee y escribe datos personales y de salud, con el permiso nuevo personal_data:read/write.
--      TI ya no los ve aunque tenga el registro «rh» (RN-PER-05). Dirección los leerá cuando exista su rol.
--   D2 «Cada consulta queda registrada»: el portal abre el expediente con public.get_collaborator_personal_record(), que
--      deja una fila READ en audit_logs. Postgres no registra lecturas directas por la API (en la nube se puede sumar
--      pgaudit); esas solo las puede hacer RH.
--   D3 Tipos de documento del alta (RD1 de RH): acta de nacimiento, CURP, RFC, INE (vence), comprobante de domicilio,
--      contrato firmado y estudios médicos (dato de salud). Todos obligatorios para el alta.
--   D4 Migración del respaldo: entra la CURP con formato válido; RFC y NSS entran solo si son válidos y no se repiten
--      (si dos personas tienen el mismo, no entra ninguno). Lo que no entra se queda en el respaldo para que RH lo revise.
--   D5 Tipo de sangre: se normaliza («O Positivo», «0+», «ORH+» → O+); lo ambiguo («O*», «/») no entra. Lo migrado no tiene
--      consentimiento registrado: RH lo regulariza. Desde ahora, sin consentimiento de datos de salud no se captura sangre
--      ni se sube un estudio médico (RN-RH-08).
--   D6 Pendientes del alta (RN-RH-07): public.collaborator_document_pending() da, por colaborador activo, cuántos
--      documentos obligatorios faltan y cuántos vencieron, sin mostrar cuáles; la ve todo el personal para saber quién es
--      asignable.
--   D7 Si se borra un colaborador, se borran sus datos personales (ON DELETE CASCADE).
--
-- Pruebas: docker/local-db/tests/23_rh_07_expediente.sql

BEGIN;

-- 0) Guardias ----------------------------------------------------------------------------------------------------------
DO $$
BEGIN
  IF to_regclass('legacy_archive.collaborators_pre_rh05') IS NULL THEN RAISE EXCEPTION 'Falta el respaldo de rh_05'; END IF;
  IF to_regprocedure('private.has_permission(text, text)') IS NULL THEN RAISE EXCEPTION 'Falta app_02 (has_permission)'; END IF;
END $$;

-- 1) Tablas (generadas de final_spec.mjs con spec2sql.mjs rh07) ----------------------------------------------------------

CREATE TABLE public.document_types (
  code text PRIMARY KEY CHECK (code ~ '^[a-z][a-z0-9_]*$'),
  name text NOT NULL,
  applies_to text NOT NULL CHECK (applies_to IN ('collaborator', 'vehicle')),
  is_mandatory_for_hire boolean NOT NULL DEFAULT false,
  requires_expiry boolean NOT NULL DEFAULT false,
  is_health boolean NOT NULL DEFAULT false
);

CREATE TABLE public.collaborator_identity (
  collaborator_id uuid PRIMARY KEY REFERENCES public.collaborators (id) ON DELETE CASCADE,
  curp text NOT NULL UNIQUE CHECK (curp ~ '^[A-Z]{4}[0-9]{6}[HM][A-Z]{5}[A-Z0-9][0-9]$'),
  rfc text UNIQUE CHECK (rfc ~ '^[A-ZÑ&]{4}[0-9]{6}[A-Z0-9]{3}$'),
  nss text UNIQUE CHECK (nss ~ '^[0-9]{11}$')
);

CREATE TABLE public.collaborator_health (
  collaborator_id uuid PRIMARY KEY REFERENCES public.collaborators (id) ON DELETE CASCADE,
  blood_type text CHECK (blood_type IN ('A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'))
);

CREATE TABLE public.collaborator_consents (
  collaborator_id uuid NOT NULL REFERENCES public.collaborators (id) ON DELETE CASCADE,
  consent_type text NOT NULL CHECK (consent_type IN ('datos_personales', 'datos_salud')),
  granted_on date NOT NULL,
  file_id uuid REFERENCES public.stored_files (id),
  PRIMARY KEY (collaborator_id, consent_type)
);

CREATE TABLE public.collaborator_documents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  collaborator_id uuid NOT NULL REFERENCES public.collaborators (id) ON DELETE CASCADE,
  document_type_code text NOT NULL REFERENCES public.document_types (code) ON UPDATE CASCADE,
  file_id uuid NOT NULL UNIQUE REFERENCES public.stored_files (id),
  issued_on date,
  expires_on date,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (expires_on IS NULL OR issued_on IS NULL OR expires_on >= issued_on)
);


CREATE INDEX collaborator_documents_collaborator_idx ON public.collaborator_documents (collaborator_id, document_type_code);

-- 2) Permiso de datos personales (D1) y tipos de documento (D3) --------------------------------------------------------
INSERT INTO public.app_modules (code, name, hub) VALUES ('personal_data', 'Datos personales y de salud', 'rh');
INSERT INTO public.module_actions (module_code, action, description) VALUES
  ('personal_data', 'read', 'Consultar'), ('personal_data', 'write', 'Crear y editar');
INSERT INTO public.role_permissions (role_key, module_code, action) VALUES
  ('hr_admin', 'personal_data', 'read'), ('hr_admin', 'personal_data', 'write');

INSERT INTO public.document_types (code, name, applies_to, is_mandatory_for_hire, requires_expiry, is_health) VALUES
  ('acta_nacimiento', 'Acta de nacimiento', 'collaborator', true, false, false),
  ('curp', 'CURP', 'collaborator', true, false, false),
  ('rfc', 'Constancia de situación fiscal (RFC)', 'collaborator', true, false, false),
  ('ine', 'INE', 'collaborator', true, true, false),
  ('comprobante_domicilio', 'Comprobante de domicilio', 'collaborator', true, false, false),
  ('contrato', 'Contrato firmado', 'collaborator', true, false, false),
  ('estudios_medicos', 'Estudios médicos', 'collaborator', true, false, true);

-- 3) Migración del respaldo de rh_05 (D4, D5) ---------------------------------------------------------------------------
WITH src AS (
  SELECT l.id AS collaborator_id, upper(btrim(l.curp)) AS curp, upper(btrim(l.rfc)) AS rfc,
         nullif(regexp_replace(coalesce(l.nss, ''), '\D', '', 'g'), '') AS nss
    FROM legacy_archive.collaborators_pre_rh05 l JOIN public.collaborators c ON c.id = l.id
), counted AS (
  SELECT s.*, count(*) OVER (PARTITION BY curp) AS n_curp, count(*) OVER (PARTITION BY rfc) AS n_rfc,
         count(*) OVER (PARTITION BY nss) AS n_nss
    FROM src s
)
INSERT INTO public.collaborator_identity (collaborator_id, curp, rfc, nss)
SELECT collaborator_id, curp,
       CASE WHEN rfc ~ '^[A-ZÑ&]{4}[0-9]{6}[A-Z0-9]{3}$' AND n_rfc = 1 THEN rfc END,
       CASE WHEN nss ~ '^[0-9]{11}$' AND n_nss = 1 THEN nss END
  FROM counted
 WHERE curp ~ '^[A-Z]{4}[0-9]{6}[HM][A-Z]{5}[A-Z0-9][0-9]$' AND n_curp = 1;

INSERT INTO public.collaborator_health (collaborator_id, blood_type)
SELECT l.id, x.v
  FROM legacy_archive.collaborators_pre_rh05 l
  JOIN public.collaborators c ON c.id = l.id
  CROSS JOIN LATERAL (SELECT regexp_replace(replace(replace(replace(replace(upper(coalesce(l.blood_type, '')),
                               'POSITIVO', '+'), 'NEGATIVO', '-'), 'RH', ''), ' ', ''), '^0', 'O') AS v) x
 WHERE x.v IN ('A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-');

-- 4) Reglas del expediente -----------------------------------------------------------------------------------------------
-- RN-RH-08: sin consentimiento de datos de salud no se sube un estudio médico; los documentos son de tipo «colaborador».
CREATE FUNCTION private.guard_collaborator_document() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
DECLARE
  v_type public.document_types%ROWTYPE;
BEGIN
  SELECT * INTO v_type FROM public.document_types WHERE code = NEW.document_type_code;
  IF v_type.applies_to <> 'collaborator' THEN
    RAISE EXCEPTION 'El tipo de documento % no es del expediente del colaborador', NEW.document_type_code USING ERRCODE = '23514';
  END IF;
  IF v_type.is_health AND NOT EXISTS (SELECT 1 FROM public.collaborator_consents k
                                       WHERE k.collaborator_id = NEW.collaborator_id AND k.consent_type = 'datos_salud') THEN
    RAISE EXCEPTION 'Sin consentimiento de datos de salud no se sube un estudio médico' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER collaborator_documents_guard BEFORE INSERT OR UPDATE ON public.collaborator_documents
  FOR EACH ROW EXECUTE FUNCTION private.guard_collaborator_document();

-- Lo que se captura por la API también exige consentimiento (lo migrado de rh_05 se regulariza aparte, D5)
CREATE FUNCTION private.guard_collaborator_health() RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER SET search_path TO '' AS $$
BEGIN
  IF current_user = 'authenticated' AND NOT EXISTS (SELECT 1 FROM public.collaborator_consents k
       WHERE k.collaborator_id = NEW.collaborator_id AND k.consent_type = 'datos_salud') THEN
    RAISE EXCEPTION 'Sin consentimiento de datos de salud no se captura el tipo de sangre' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER collaborator_health_guard BEFORE INSERT OR UPDATE ON public.collaborator_health
  FOR EACH ROW EXECUTE FUNCTION private.guard_collaborator_health();

-- 5) Abrir el expediente queda registrado (D2) ---------------------------------------------------------------------------
CREATE FUNCTION public.get_collaborator_personal_record(p_collaborator uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v_uid uuid := (SELECT auth.uid());
  v_role text;
  v_email text;
BEGIN
  IF NOT (SELECT private.has_permission('personal_data', 'read')) THEN
    RAISE EXCEPTION 'Solo Recursos Humanos consulta datos personales' USING ERRCODE = '42501';
  END IF;
  SELECT a.role, a.email INTO v_role, v_email FROM private.actor_identity(v_uid) a;
  INSERT INTO public.audit_logs (user_id, user_role, action, table_name, record_id, metadata)
  VALUES (v_uid, v_role, 'READ', 'public.collaborator_identity', p_collaborator::text,
          jsonb_build_object('actor_email', coalesce((SELECT auth.jwt() ->> 'email'), v_email), 'motivo', 'expediente'));
  RETURN jsonb_build_object(
    'identity', (SELECT to_jsonb(i) - 'collaborator_id' FROM public.collaborator_identity i WHERE i.collaborator_id = p_collaborator),
    'health', (SELECT to_jsonb(h) - 'collaborator_id' FROM public.collaborator_health h WHERE h.collaborator_id = p_collaborator),
    'consents', coalesce((SELECT jsonb_agg(to_jsonb(k) - 'collaborator_id' ORDER BY k.consent_type)
                            FROM public.collaborator_consents k WHERE k.collaborator_id = p_collaborator), '[]'),
    'documents', coalesce((SELECT jsonb_agg(to_jsonb(d) - 'collaborator_id' ORDER BY d.document_type_code, d.created_at)
                             FROM public.collaborator_documents d WHERE d.collaborator_id = p_collaborator), '[]'));
END $$;

-- 6) Pendientes del alta sin mostrar cuáles (D6, RN-RH-07) ---------------------------------------------------------------
CREATE FUNCTION public.collaborator_document_pending()
RETURNS TABLE (collaborator_id uuid, missing_count integer, expired_count integer)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT c.id,
         count(*) FILTER (WHERE last_doc.id IS NULL)::integer,
         count(*) FILTER (WHERE last_doc.id IS NOT NULL AND t.requires_expiry AND last_doc.expires_on < current_date)::integer
    FROM public.collaborators c
    CROSS JOIN public.document_types t
    LEFT JOIN LATERAL (SELECT d.id, d.expires_on FROM public.collaborator_documents d
                        WHERE d.collaborator_id = c.id AND d.document_type_code = t.code
                        ORDER BY d.created_at DESC LIMIT 1) last_doc ON true
   WHERE c.is_active AND t.applies_to = 'collaborator' AND t.is_mandatory_for_hire AND (SELECT private.is_staff())
   GROUP BY c.id;
$$;

REVOKE EXECUTE ON FUNCTION public.get_collaborator_personal_record(uuid), public.collaborator_document_pending() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_collaborator_personal_record(uuid), public.collaborator_document_pending() TO authenticated;

-- 7) RLS, privilegios, bucket y auditoría (D1) ---------------------------------------------------------------------------
ALTER TABLE public.document_types ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.collaborator_identity ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.collaborator_health ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.collaborator_consents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.collaborator_documents ENABLE ROW LEVEL SECURITY;

CREATE POLICY document_types_select ON public.document_types FOR SELECT TO authenticated USING ((SELECT private.is_staff()));
CREATE POLICY document_types_write ON public.document_types FOR ALL TO authenticated
  USING ((SELECT private.can_access_registry('rh'))) WITH CHECK ((SELECT private.can_access_registry('rh')));

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['collaborator_identity', 'collaborator_health', 'collaborator_consents', 'collaborator_documents'] LOOP
    EXECUTE format('CREATE POLICY %I ON public.%I FOR SELECT TO authenticated
                      USING ((SELECT private.has_permission(''personal_data'', ''read'')))', t || '_select', t);
    EXECUTE format('CREATE POLICY %I ON public.%I FOR ALL TO authenticated
                      USING ((SELECT private.has_permission(''personal_data'', ''write'')))
                      WITH CHECK ((SELECT private.has_permission(''personal_data'', ''write'')))', t || '_write', t);
    EXECUTE format('CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.%I
                      FOR EACH ROW EXECUTE FUNCTION private.audit_row_change()', t);
  END LOOP;
END $$;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.document_types
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

REVOKE ALL ON public.document_types, public.collaborator_identity, public.collaborator_health, public.collaborator_consents,
  public.collaborator_documents FROM anon;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.document_types, public.collaborator_identity, public.collaborator_health,
  public.collaborator_consents, public.collaborator_documents FROM authenticated;

INSERT INTO storage.buckets (id, name, public) VALUES ('hr-documents', 'hr-documents', false) ON CONFLICT (id) DO NOTHING;
CREATE POLICY hr_documents_select ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'hr-documents' AND (SELECT private.has_permission('personal_data', 'read')));
CREATE POLICY hr_documents_write ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'hr-documents' AND (SELECT private.has_permission('personal_data', 'write')));
CREATE POLICY hr_documents_update ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'hr-documents' AND (SELECT private.has_permission('personal_data', 'write')))
  WITH CHECK (bucket_id = 'hr-documents' AND (SELECT private.has_permission('personal_data', 'write')));

-- 8) Verificación -------------------------------------------------------------------------------------------------------
DO $$
BEGIN
  ASSERT (SELECT count(*) FROM public.document_types WHERE is_mandatory_for_hire) = 7, 'V1 deben ser los 7 documentos del alta';
  ASSERT (SELECT count(*) FROM public.collaborator_identity) > 0, 'V2 no se migró ninguna CURP';
  ASSERT (SELECT array_agg(DISTINCT role_key) FROM public.role_permissions WHERE module_code = 'personal_data') = ARRAY['hr_admin'],
         'V3 datos personales deben ser solo de RH';
END $$;

COMMIT;

-- Reversa (solo Docker):
-- BEGIN;
--   DROP POLICY hr_documents_select ON storage.objects; DROP POLICY hr_documents_write ON storage.objects;
--   DROP POLICY hr_documents_update ON storage.objects;
--   DELETE FROM storage.buckets WHERE id = 'hr-documents';
--   DROP FUNCTION public.collaborator_document_pending(), public.get_collaborator_personal_record(uuid),
--     private.guard_collaborator_health(), private.guard_collaborator_document() CASCADE;
--   DROP TABLE public.collaborator_documents, public.collaborator_consents, public.collaborator_health,
--     public.collaborator_identity, public.document_types;
--   DELETE FROM public.role_permissions WHERE module_code = 'personal_data';
--   DELETE FROM public.module_actions WHERE module_code = 'personal_data';
--   DELETE FROM public.app_modules WHERE code = 'personal_data';
-- COMMIT;
