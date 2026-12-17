-- app_03_catalogo_de_danos.sql  (APLICADO en avances-norm-db 2026-12-17; pruebas 18 a 54 en verde)
-- Catálogo de daños de pala del Excel «Catalogo de danos.xlsx» (hoja Daños_de_Palas), tal como viene (decisión del usuario,
-- 17-dic: «los del Excel son los que vamos a seguir»).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué cambia:
--   • Tabla nueva repair_damage_families con las 6 familias del Excel.
--   • repair_damage_types gana la familia y dónde se presenta (interno, externo o ambos); se quita «nature», que estaba vacía.
--   • 48 tipos activos, los del Excel:
--       – 26 ya existían con el mismo nombre: conservan su id y su historia;
--       – 2 cambian de nombre (GRIETAS EN EL CONCHA → GRIETAS EN CONCHA; PICADURAS EN CONCHAS → PICADURAS / PITTING
--         (conchas, BA, BS)); el nombre anterior queda como alias;
--       – 20 son nuevos (p. ej. IMPACTO DE AVES, ORIFICIO, DAÑO DEL NÚCLEO).
--   • 7 tipos que no vienen en el Excel dejan de ofrecerse y conservan su historia: SUCIEDAD (86 daños), BALIZADO DE PALAS,
--     INSPECCIÓN / SERVICIO, REEMPLAZO DE COMPONENTE, REPARACIÓN DE PUNTA, PITTING EN BA y PITTING EN BORDE DE SALIDA (estos
--     dos quedan como alias del tipo nuevo de pitting).
--   • Se borra «GRIETAS EN LA UNON ADHESIVA DE BS», duplicado con error de dedo y sin daños (queda como alias).
--   • Un tipo activo siempre tiene familia y lugar. Ningún daño cambia de tipo.
--
-- Pruebas: docker/local-db/tests/53_app_03_catalogo_de_danos.sql

BEGIN;

-- 1) Familias del Excel ------------------------------------------------------------------------------------------------
CREATE TABLE public.repair_damage_families (
  code text PRIMARY KEY CHECK (code ~ '^[a-z][a-z0-9_]*$'),
  name text NOT NULL UNIQUE,
  sort_order integer NOT NULL
);
COMMENT ON TABLE public.repair_damage_families IS 'Familias del catálogo de daños de pala («Catalogo de danos.xlsx», 17-dic)';
INSERT INTO public.repair_damage_families (code, name, sort_order) VALUES
  ('grietas', 'Grietas', 1),
  ('impactos', 'Impactos', 2),
  ('erosion_superficie', 'Erosión y superficie', 3),
  ('bordes_punta_raiz', 'Bordes, punta y raíz', 4),
  ('laminado_conchas_uniones', 'Laminado, conchas y uniones', 5),
  ('accesorios_proteccion', 'Accesorios y protección', 6);

ALTER TABLE public.repair_damage_families ENABLE ROW LEVEL SECURITY;
CREATE POLICY repair_damage_families_select ON public.repair_damage_families FOR SELECT TO authenticated
  USING ((SELECT private.is_staff()));
CREATE POLICY repair_damage_families_write ON public.repair_damage_families FOR ALL TO authenticated   -- como los tipos de daño
  USING ((SELECT private.has_permission('repairs', 'configure'))) WITH CHECK ((SELECT private.has_permission('repairs', 'configure')));
REVOKE ALL ON public.repair_damage_families FROM anon;
REVOKE TRUNCATE, REFERENCES, TRIGGER ON public.repair_damage_families FROM authenticated;
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.repair_damage_families
  FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

-- 2) Cada tipo dice su familia y si es interno, externo o ambos; «nature» (vacía en los 36) se quita -----------------------
ALTER TABLE public.repair_damage_types
  ADD COLUMN family_code text REFERENCES public.repair_damage_families (code) ON UPDATE CASCADE,
  ADD COLUMN location text CHECK (location IN ('interno', 'externo', 'ambos')),
  DROP COLUMN nature;
CREATE INDEX repair_damage_types_family_idx ON public.repair_damage_types (family_code);
COMMENT ON COLUMN public.repair_damage_types.location IS 'Dónde se presenta el daño en la pala: interno, externo o ambos';

-- 3) Nombres que cambian en el Excel: mismo tipo (y su historia); el nombre anterior queda como alias ----------------------
INSERT INTO public.repair_damage_type_aliases (alias, damage_type_id)
SELECT t.name, t.id FROM public.repair_damage_types t WHERE t.name IN ('GRIETAS EN EL CONCHA', 'PICADURAS EN CONCHAS')
ON CONFLICT (alias) DO NOTHING;
UPDATE public.repair_damage_types SET name = 'GRIETAS EN CONCHA' WHERE name = 'GRIETAS EN EL CONCHA';
UPDATE public.repair_damage_types SET name = 'PICADURAS / PITTING (conchas, BA, BS)' WHERE name = 'PICADURAS EN CONCHAS';
-- Los otros dos pitting quedan con su historia (inactivos en el paso 5); su nombre apunta al tipo nuevo para lo que llegue
INSERT INTO public.repair_damage_type_aliases (alias, damage_type_id)
SELECT v.alias, t.id FROM (VALUES ('PITTING EN BA'), ('PITTING EN BORDE DE SALIDA')) v(alias)
  JOIN public.repair_damage_types t ON t.name = 'PICADURAS / PITTING (conchas, BA, BS)'
ON CONFLICT (alias) DO NOTHING;
-- «GRIETAS EN LA UNON ADHESIVA DE BS» es un duplicado con error de dedo y sin daños: se borra y queda como alias
INSERT INTO public.repair_damage_type_aliases (alias, damage_type_id)
SELECT 'GRIETAS EN LA UNON ADHESIVA DE BS', t.id FROM public.repair_damage_types t WHERE t.name = 'GRIETAS EN LA UNIÓN ADHESIVA DE BS'
ON CONFLICT (alias) DO NOTHING;
UPDATE public.repair_damage_type_aliases a SET damage_type_id = t.id
  FROM public.repair_damage_types d, public.repair_damage_types t
 WHERE a.damage_type_id = d.id AND d.name = 'GRIETAS EN LA UNON ADHESIVA DE BS' AND t.name = 'GRIETAS EN LA UNIÓN ADHESIVA DE BS';
DELETE FROM public.repair_damage_types WHERE name = 'GRIETAS EN LA UNON ADHESIVA DE BS';

-- 4) Los 48 tipos del Excel: los que ya existen toman familia y lugar; los nuevos se dan de alta -------------------------
WITH excel (name, family_code, location) AS (VALUES
  ('GRIETAS', 'grietas', 'ambos'),
  ('GRIETAS EN CONCHA', 'grietas', 'ambos'),
  ('GRIETAS EN LA UNIÓN ADHESIVA DE BS', 'grietas', 'ambos'),
  ('GRIETAS EN EL LAMINADO DEL BA', 'grietas', 'ambos'),
  ('GRIETAS EN LA UNIÓN ADHESIVA DE BA', 'grietas', 'ambos'),
  ('GRIETAS EN EL PVC DEL BA', 'grietas', 'interno'),
  ('IMPACTO DE RAYO', 'impactos', 'ambos'),
  ('IMPACTO DE BALA', 'impactos', 'ambos'),
  ('GOLPE / IMPACTO MECÁNICO', 'impactos', 'externo'),
  ('IMPACTO DE AVES', 'impactos', 'externo'),
  ('EROSIÓN DE BORDE DE ATAQUE', 'erosion_superficie', 'externo'),
  ('DAÑOS EN CINTA DE PROTECCION DE BA', 'erosion_superficie', 'externo'),
  ('DAÑO ESTÉTICO (sin especificar)', 'erosion_superficie', 'externo'),
  ('DAÑO EN GEL COAT', 'erosion_superficie', 'externo'),
  ('DESCONCHES EN BA', 'erosion_superficie', 'externo'),
  ('AMPOLLAS EN EL COAT', 'erosion_superficie', 'externo'),
  ('PICADURAS / PITTING (conchas, BA, BS)', 'erosion_superficie', 'externo'),
  ('CAMBIOS DE COLOR DE PARCHES', 'erosion_superficie', 'externo'),
  ('DESPRENDIMIENTO DEL RECUBRIMIENTO O PINTURA', 'erosion_superficie', 'externo'),
  ('ACUMULACIÓN DE HIELO (condición que causa daño)', 'erosion_superficie', 'externo'),
  ('CORROSIÓN O DEPÓSITOS DE SAL EN LA SUPERFICIE', 'erosion_superficie', 'externo'),
  ('BORDE ABIERTO (BA / BS)', 'bordes_punta_raiz', 'ambos'),
  ('DAÑO EN PUNTA (TIP)', 'bordes_punta_raiz', 'externo'),
  ('BORDES DE SALIDA DESVIADOS', 'bordes_punta_raiz', 'externo'),
  ('RAIZ DESENCOLADA', 'bordes_punta_raiz', 'ambos'),
  ('FALLA DE INSERTOS O PERNOS DE RAÍZ', 'bordes_punta_raiz', 'interno'),
  ('ROTURAS DE TELAS DE BS', 'laminado_conchas_uniones', 'ambos'),
  ('DELAMINACIONES EN CONCHA', 'laminado_conchas_uniones', 'ambos'),
  ('DAÑOS EN LAMINADOS DE CONCHAS', 'laminado_conchas_uniones', 'ambos'),
  ('ABERTURA / DESPRENDIMIENTO DE CONCHAS (VALVAS)', 'laminado_conchas_uniones', 'ambos'),
  ('ORIFICIO', 'laminado_conchas_uniones', 'externo'),
  ('FALTA DE ADHESIVO O DESPEGUE EN LA UNIÓN VIGA CONCHA', 'laminado_conchas_uniones', 'interno'),
  ('DESPEGUE O DELAMINACIÓN DE LA VIGA PRINCIPAL (SPAR CAP)', 'laminado_conchas_uniones', 'interno'),
  ('GRIETAS O DESPEGUE DEL ALMA (SHEAR WEB)', 'laminado_conchas_uniones', 'interno'),
  ('DESPEGUE ENTRE PIEL Y NÚCLEO', 'laminado_conchas_uniones', 'interno'),
  ('DAÑO DEL NÚCLEO (BALSA / ESPUMA)', 'laminado_conchas_uniones', 'interno'),
  ('ARRUGAS U ONDULACIONES DEL LAMINADO (fabricación)', 'laminado_conchas_uniones', 'interno'),
  ('POROSIDAD O VACÍOS (fabricación)', 'laminado_conchas_uniones', 'interno'),
  ('ZONAS SECAS, FALTA DE RESINA (fabricación)', 'laminado_conchas_uniones', 'interno'),
  ('DEFORMACIÓN O PANDEO DE PANELES', 'laminado_conchas_uniones', 'ambos'),
  ('HUMEDAD O AGUA DENTRO DE LA PALA', 'laminado_conchas_uniones', 'interno'),
  ('DETERIORO DEL DIVERTER', 'accesorios_proteccion', 'externo'),
  ('FALTA DE LA TARJETA DE RAYOS', 'accesorios_proteccion', 'interno'),
  ('FALTA U OBTURACIÓN DE LOS AGUJEROS DE DRENAJE', 'accesorios_proteccion', 'ambos'),
  ('ROTURA O DESCONEXIÓN DEL CABLE BAJANTE DE PARARRAYOS', 'accesorios_proteccion', 'interno'),
  ('DESGASTE O DAÑO DE RECEPTORES DE RAYO', 'accesorios_proteccion', 'externo'),
  ('DAÑO O PÉRDIDA DE GENERADORES DE VÓRTICE (VG)', 'accesorios_proteccion', 'externo'),
  ('CORROSIÓN INTERNA DE COMPONENTES METÁLICOS', 'accesorios_proteccion', 'interno')
), upd AS (
  UPDATE public.repair_damage_types t SET family_code = e.family_code, location = e.location, is_active = true
    FROM excel e WHERE t.name = e.name RETURNING t.name
)
INSERT INTO public.repair_damage_types (name, family_code, location, is_active)
SELECT e.name, e.family_code, e.location, true FROM excel e WHERE e.name NOT IN (SELECT name FROM upd);

-- 5) Lo que no viene en el Excel deja de ofrecerse y conserva su historia -----------------------------------------------
--    SUCIEDAD, BALIZADO DE PALAS, INSPECCIÓN / SERVICIO, REEMPLAZO DE COMPONENTE (vórtex / receptor),
--    REPARACIÓN DE PUNTA (TIP), PITTING EN BA y PITTING EN BORDE DE SALIDA
UPDATE public.repair_damage_types SET is_active = false WHERE family_code IS NULL;
ALTER TABLE public.repair_damage_types ADD CONSTRAINT repair_damage_types_active_complete
  CHECK (NOT is_active OR (family_code IS NOT NULL AND location IS NOT NULL));

-- 6) Seguro -----------------------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.repair_damage_types WHERE is_active) = 48, 'app_03: no hay 48 tipos activos';
  ASSERT (SELECT count(*) FROM public.repair_damage_types WHERE NOT is_active) = 7, 'app_03: no quedaron 7 tipos inactivos';
  ASSERT (SELECT count(*) FROM public.repair_damages WHERE damage_type_id IS NOT NULL) = 1056, 'app_03: cambió la historia de daños';
END $$;

COMMIT;

-- Reversa (solo Docker): borrar los 20 tipos nuevos (sin daños), devolver los dos nombres, volver a crear el duplicado
-- «GRIETAS EN LA UNON ADHESIVA DE BS», quitar los alias agregados, ALTER TABLE … DROP COLUMN family_code, location,
-- ADD COLUMN nature text CHECK (nature IN ('estetico', 'estructural', 'servicio')); DROP TABLE public.repair_damage_families.
