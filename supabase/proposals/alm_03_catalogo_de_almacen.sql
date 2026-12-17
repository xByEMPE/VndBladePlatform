-- alm_03_catalogo_de_almacen.sql  (APLICADO en avances-norm-db 2026-12-17; pruebas 18 a 52 en verde)
-- Catálogo de Almacén como maestro (RN-ALM-02): se carga la hoja CATALOGO del Excel «PROYECTO ALMACEN 2027» tal como viene
-- (decisión del usuario, 17-dic: «usaremos lo que viene en el Excel»).
-- SOLO Docker (ensayo en avances-norm-db). Nunca se aplica en Supabase nube.
--
-- Qué cambia:
--   • 71 materiales nuevos con código de Almacén, grupo, unidad de control, presentación comercial y aplicación (notas).
--     Los códigos se guardan como vienen; la regla del código ahora acepta «QUÍ», cinco dígitos y «MAT-001».
--   • Gramajes de tela: solo los del Excel (UD 1200, Biaxial 600 y Triaxial 900 g/m²).
--   • Los 73 materiales de la app (sin código ni unidad) se quedan con su historia (72 tienen registros de reparación):
--       – 27 con pareja clara o probable apuntan a su material del catálogo (merged_into_id) y dejan de ofrecerse;
--       – las 4 fusiones previas (BIAX, HARDBACK, TRIAX, UNIDIRECCIONAL) apuntan directo al material final;
--       – los otros 17 consumibles, sustancias y telas dejan de ofrecerse sin pareja: 13 no tienen equivalente o en el
--         Excel son varios productos (p. ej. KIT RESINA, Pintura poliuretano) y 4 son dudosos (FILLER (7800 U 800),
--         TUBO DE VACIO, GUANTES NITRILO, DISCOS DE BELCRO PARA RADIAL); ligarlos después es un UPDATE;
--       – las 25 herramientas no están en el Excel y se quedan como están.
--   • La app de campo baja solo materiales con código y unidad (RN-APP-05): desde aquí, los 71 del catálogo.
--
-- Pruebas: docker/local-db/tests/52_alm_03_catalogo_de_almacen.sql

BEGIN;

-- 1) Códigos de Almacén tal como vienen («MAT-QUÍ-0009», «MAT-CON-01232», «MAT-001», «HER-MAN-0183») -----------------------
ALTER TABLE public.materials DROP CONSTRAINT materials_code_check;
ALTER TABLE public.materials ADD CONSTRAINT materials_code_check
  CHECK (code ~ '^[A-Z]{3}-([A-ZÁÉÍÓÚ]{3}-)?[0-9]{3,5}$');

-- 2) Catálogo de Almacén: los 71 materiales de la hoja CATALOGO --------------------------------------------------------
INSERT INTO public.materials (code, name, category, group_code, unit, commercial_presentation, description) VALUES
  ('MAT-CON-0013', 'Tela Unidireccional (UD) 1200g/m²', 'fabric', 'fibras_refuerzos', 'm', 'Rollo 0.3m/ 0.6m (25m/1.25m)', 'Refuerzo longitudinal de viga principal'),
  ('MAT-QUÍ-0010', 'Tela Biaxial (+/-45°) 600g/m²', 'fabric', 'fibras_refuerzos', 'm', 'Rollo 25m/1.25m', 'Parches estructurales y laminado'),
  ('MAT-QUÍ-0009', 'Tela Triaxial 900g/m²', 'fabric', 'fibras_refuerzos', 'm', 'Rollo 25 m/1.25m', 'Laminaciones pesadas estructurales'),
  ('MAT-CON-0052', 'Hardbarck', 'fabric', 'fibras_refuerzos', 'm', 'Lamina 1 m/1.25m', 'Base de venta en laminación'),
  ('MAT-CON-0053', 'Nucleo de PVC', 'consumable', 'fibras_refuerzos', 'm', 'Placas de 1m y Pieza 30 cm', 'Nucleos de palas y componentes de góndola (estructural)'),
  ('MAT-CON-0251', 'Nucleo de Madera de balsa', 'consumable', 'fibras_refuerzos', 'm', 'Placas de 1.20 x 0.60m', 'Nucleo de pala (estructural)'),
  ('MAT-CON-0067', 'Plástico de Vació (Bagging Film)', 'consumable', 'consumibles_vacio', 'm', 'Rollo 100/1.55 m Y 60/1.20m', 'Bolsa para compactación por vacío'),
  ('MAT-QUÍ-0013', 'Peel ply', 'consumable', 'consumibles_vacio', 'm', 'Tubo 100/0.55m', 'Tela Desmoldante para Infusión/Laminado'),
  ('MAT-QUÍ-0012', 'Microperforado', 'consumable', 'consumibles_vacio', 'm', 'Rollo de 0.36/100 m', 'Capa de desmoldeo y textura de pegado'),
  ('MAT-QUÍ-0011', 'Absorbedor', 'consumable', 'consumibles_vacio', 'm', 'Tela por metro', 'Tela de impreganción de quimicos en el laminado'),
  ('MAT-CON-0076', 'Cromato (Tacky Tape)', 'consumable', 'consumibles_vacio', 'rollos', 'Rollo de 31cmx127cm/7.62m', 'Hermeticidad de bolsa de vacío'),
  ('MAT-CON-0057', 'Sonda de vacío', 'consumable', 'consumibles_vacio', 'm', 'Sonda de 1/4" x 1m', 'Tubo para realizar vacío'),
  ('MAT-CON-0055', 'T de vacío', 'consumable', 'consumibles_vacio', 'pza', 'T de 1/4"', 'Bifurcación para varios tubos de vacío'),
  ('MAT-CON-0088', 'Rodillo de Felpa', 'consumable', 'consumibles_vacio', 'pza', 'rodillo de 4" x pza', 'Distrubuye la resina durante la laminación'),
  ('MAT-QUÍ-0043', 'SikaForce 818 L07 496G (Adhesivo estructural)', 'substance', 'adhesivos_estructurales', 'pza', 'Cartucho bicomponente 400ml/496g', 'Pegado y sellado de conchas y flaps'),
  ('MAT-QUÍ-0031', 'Sika Force 818 L07 240G (Adhesivo estructural)', 'substance', 'adhesivos_estructurales', 'pza', 'Tubos de 195 ml/240g', 'Pegado y sellado de conchas y flaps'),
  ('MAT-QUÍ-0046', 'Sika Force 818 L07 1Kg (Adhesivo estructural)', 'substance', 'adhesivos_estructurales', 'kg', 'Botes de 1Kg', 'Pegado y sellado de conchas y flaps'),
  ('MAT-QUÍ-0047', 'Catalizador de sika 818 L07 (450G)', 'substance', 'adhesivos_estructurales', 'kg', 'Botes de 0.450 kg', 'Catalizador proporción según FT'),
  ('MAT-QUÍ-0045', 'SIKA 800 Red (Filler)', 'substance', 'masillas_acabados', 'pza', 'Juego Parte A+B', 'Relleno aerodinámico de superficie'),
  ('MAT-QUÍ-0016', 'Araldite 2021', 'substance', 'masillas_acabados', 'pza', 'Tubos de 50 ml', 'Adhesivo de secado rapido'),
  ('MAT-QUÍ-0014', 'Mixer SIKA (vde/Bl)', 'consumable', 'masillas_acabados', 'pza', 'Tubos blancos/verdes', 'Aplicador para adhesivo y Filler'),
  ('MAT-CON-0030', 'Mixer araldite', 'consumable', 'masillas_acabados', 'pza', 'Tubos blancos mini', 'Aplicador para araldite 2021'),
  ('MAT-QUÍ-0001', 'Kit Resina - Catalizador para Resina Epóxica Slow+C8 para Laminación (Parte A y B)', 'substance', 'resinas_infusion', 'kg', 'Resina Ampreg 30 (1 Kg) yCatalizador 260 gr', 'Matriz epóxica para laminado húmedo con su catalizador'),
  ('MAT-QUÍ-0023', 'Kit Resina - Catalizador para Resina Epóxica Estándar para Laminación (Parte A y B)', 'substance', 'resinas_infusion', 'kg', 'Resina Ampreg 30 (1 Kg) yCatalizador 260 gr', 'Matriz epóxica para laminado húmedo con su catalizador'),
  ('MAT-QUÍ-0026', 'Kit Resina - Catalizador para Resina Epóxica Fast para Laminación (Parte A y B)', 'substance', 'resinas_infusion', 'kg', 'Resina Ampreg 30 (1 Kg) yCatalizador 260 gr', 'Matriz epóxica para laminado húmedo con su catalizador'),
  ('MAT-QUÍ-0002', 'Topcoat Poliuretano RAL 2009 (Pintura naranja trafico)', 'substance', 'pinturas_topcoats', 'kg', 'Cubeta 12KG/ 9.2L', 'Protección UV y acabado final'),
  ('MAT-QUÍ-0030', 'Topcoat Poliuretano RAL 3020 (Pintura rojo trafico)', 'substance', 'pinturas_topcoats', 'kg', 'Cubeta 12KG/ 9.2L', 'Protección UV y acabado final'),
  ('MAT-QUÍ-0022', 'Topcoat Poliuretano RAL 7035 (Pintura gris claro)', 'substance', 'pinturas_topcoats', 'kg', 'Cubeta 12KG/ 9.2L', 'Protección UV y acabado final'),
  ('MAT-QUÍ-0028', 'Topcoat Poliuretano RAL 9018 (Pintura Blanco Papiro)', 'substance', 'pinturas_topcoats', 'kg', 'Cubeta 12KG/ 9.2L', 'Protección UV y acabado final'),
  ('MAT-QUÍ-0256', 'Topcoat Poliuretano RAL 9010 (Pintura Blanco Puro)', 'substance', 'pinturas_topcoats', 'kg', 'Cubeta 12KG/ 9.2L', 'Protección UV y acabado final'),
  ('MAT-QUÍ-0021', 'Catalizador de Pintura P/12kg', 'substance', 'pinturas_topcoats', 'kg', 'Bote 3KG/ 2L', 'Catalizador proporción según FT'),
  ('MAT-CON-0128', 'Rodillo de Espuma 4"', 'consumable', 'pinturas_topcoats', 'pza', 'Individual/Pares', 'utilizado en en acabado final (pintura)'),
  ('MAT-CON-0056', 'Alcohol Isopropílico (Limpieza)', 'substance', 'solventes_limpiadores', 'lts', 'Garrafa 20L', 'Desengrasado previo y limpieza de útiles'),
  ('MAT-QUÍ-0020', 'Thinner', 'substance', 'solventes_limpiadores', 'kg', 'Garrafa 10 Kg', 'Dilución y limpieza de equipos de pintura'),
  ('MAT-CON-0035', 'Disco de desbaste sin Velcro', 'consumable', 'abrasivos', 'pza', '4 1/2" x pza', 'Para lijas sin velcro'),
  ('MAT-CON-0044', 'Disco de goma con Velcro', 'consumable', 'abrasivos', 'pza', '4 1/2" x pza', 'Para lijas con velcro'),
  ('MAT-CON-0266', 'Discos de Lija Grano 24 / (Desbaste)', 'consumable', 'abrasivos', 'pza', 'Caja 50 pzas de 5"', 'Para desbaste'),
  ('HER-MAN-0183', 'Discos de Lija Grano 36 / (Desbaste)', 'consumable', 'abrasivos', 'pza', 'Cajas de 5 pzas de 5"', 'Para desbaste'),
  ('MAT-CON-0239', 'Discos de Lija Grano 60 / (Acabado)', 'consumable', 'abrasivos', 'pza', 'Caja 50 pzas de 5"', 'Matizado y preparación para pintura'),
  ('MAT-001', 'Discos de Lija Grano 80 / (Acabado)', 'consumable', 'abrasivos', 'pza', 'Caja 50 pzas de 5"', 'Matizado y preparación para pintura'),
  ('MAT-CON-0240', 'Discos de Lija Grano 120 / 240 (Acabado)', 'consumable', 'abrasivos', 'pza', 'Caja 50 pzas de 5"', 'Matizado y preparación para pintura'),
  ('MAT-CON-0043', 'Respaldo de Disco Rosca Standard Trupper', 'consumable', 'abrasivos', 'pza', 'Respaldo de disco Rosca Standart', NULL),
  ('MAT-CON-0017', 'Cinta 3M (152mm/33m)', 'consumable', 'fibras_refuerzos', 'pza', 'Cinta 152 mm/33 m', 'Protección de borde de ataque'),
  ('MAT-CON-0018', 'Cinta 3M (254mm/33m)', 'consumable', 'fibras_refuerzos', 'pza', 'Cinta 254 mm/33 m', 'Protección de borde de ataque'),
  ('MAT-CON-0066', 'Cinta Azul', 'consumable', 'consumibles', 'pza', 'Rollo 50 mm/66 m', 'Consumible para laminación y multiusos'),
  ('MAT-CON-0084', 'Cinta Masking', 'consumable', 'consumibles', 'pza', 'Rollo 50m/48mm', 'Consumible para laminación y multiusos'),
  ('MAT-CON-0105', 'Brochas 2"', 'consumable', 'consumibles', 'pza', 'Brochas de 2"', 'Utilizado en la aplicación y distribución de los quimicos'),
  ('MAT-CON-0069', 'Lainas', 'consumable', 'consumibles', 'pza', 'Lamina de 4"', 'Distribuye la masilla del relleno aerodinamico'),
  ('MAT-CON-0184', 'Cubetas', 'consumable', 'consumibles', 'pza', 'Cubetas de 33 onzas', 'Mezcla, Dosificación o preparacion de resinas, masillas o quimicos'),
  ('MAT-CON-0096', 'Papel Azul', 'consumable', 'consumibles', 'pza', 'Caja de 12 pzas/ 55 toallas x rollo', 'Limpieza de superficies, remoción de residuos o solventes'),
  ('MAT-CON-0042', 'Palitos Mezcladores', 'consumable', 'consumibles', 'pza', 'Piezas de indivuales de 30 cm', 'Mezclado manual de resinas, endurecedores o pasta'),
  ('MAT-CON-0277', 'Guantes de nitrilo M/G', 'consumable', 'consumibles', 'caja', 'Cajas de 50 pares', 'Protección de manos al manipular quimicos, resinas o solventes'),
  ('MAT-002', 'Guantes de nitrilo XL', 'consumable', 'consumibles', 'caja', 'Cajas de 50 pares', 'Protección de manos al manipular quimicos, resinas o solventes'),
  ('MAT-CON-0177', 'Overol (Tybek) XL', 'consumable', 'consumibles', 'pza', 'Cajas de 25 a 50 pzas', 'Protección corporal contra polvos de lijado, fibras o salpicaduras'),
  ('MAT-CON-0049', 'Rotuladores (Plumones)', 'consumable', 'consumibles', 'pza', 'Marcadores por pza/paq.', 'Marcado de zona de daño, cortes, mediciones o etiquetas'),
  ('MAT-CON-0050', 'Bolsa de basura', 'consumable', 'consumibles', 'pza', 'Rollo de 25pzas', 'Recolección y confinamiento de residuos y desechos de trabajo'),
  ('HER-MAN-0066', 'Maneral para rodillo', 'consumable', 'consumibles', 'pza', 'Rodillo de 4"', 'Soporte para rodillo de aplicación de recubrimiento o laminación'),
  ('MAT-CON-0270', 'Mangas pasteleras', 'consumable', 'consumibles', 'pza', 'Por pieza de 45.7cm', 'Aplicación controlada o inyección de masilla /resina en grietas o bordes'),
  ('MAT-CON-0008', 'Cinchos', 'consumable', 'consumibles', 'pza', 'Paquetes de 55cm, 30cm y 15cm', 'Sujeción, amarre provisional o fijación de cables, mangueras o bolsas'),
  ('MAT-CON-01232', 'Charola', 'consumable', 'consumibles', 'pza', 'Charola para derrame de quimicos', 'Contención secundaria ante posibles derrames de liquidos o químicos'),
  ('HER-MAN-0423', 'Lona', 'consumable', 'consumibles', 'pza', 'Lona 6x6', 'Protección de area de trabajo, cobertura contra intemperie o resguardo de materiales'),
  ('MAT-003', 'Resina Epoxica Ampreg 30 - GRANEL', 'substance', 'resinas_infusion', 'kg', 'Bote de Resina', 'Matriz epóxica para laminado húmedo con su catalizador'),
  ('MAT-004', 'Catalizador para Resina Epóxica Slow+C8 - GRANEL', 'substance', 'resinas_infusion', 'kg', 'Bote de Catalizador', 'Matriz epóxica para laminado húmedo con su catalizador'),
  ('MAT-005', 'Catalizador para Resina Epóxica Estándar - GRANEL', 'substance', 'resinas_infusion', 'kg', 'Bote de Catalizador', 'Matriz epóxica para laminado húmedo con su catalizador'),
  ('MAT-006', 'Catalizador para Resina Epóxica Fast - GRANEL', 'substance', 'resinas_infusion', 'kg', 'Bote de Catalizador', 'Matriz epóxica para laminado húmedo con su catalizador'),
  ('MAT-CON-0264', 'Sika 818 L07 Galón (Adhesivo estructural) sin cat. - GRANEL', 'substance', 'adhesivos_estructurales', 'kg', 'Cubetas de 5 Galones /18.9 L', 'Pegado y sellado de conchas y flaps'),
  ('MAT-CON-0265', 'Catalizador 818 L07 GRANEL', 'substance', 'adhesivos_estructurales', 'kg', 'Cubetas de 5 Galones /18.9 L', 'Catalizador proporción según FT'),
  ('MAT-QUÍ-0024', 'SIKA Filler Grey (Gris) GRANEL', 'substance', 'masillas_acabados', 'kg', 'Lata de 6Kg', 'Relleno aerodinámico de superficie'),
  ('MAT-QUÍ-0048', 'Catalizador p/Filler Grey', 'substance', 'masillas_acabados', 'kg', 'Lata de 1 Kg', 'Endurecedor del Filler'),
  ('MAT-QUÍ-0027', 'Topcoat RAL 7035, 3.785L - GRANEL(Pintura gris claro)', 'substance', 'pinturas_topcoats', 'kg', 'Latas de 1 U.S.gal (3.785L)', 'Protección UV y acabado final'),
  ('MAT-007', 'Catalizador de RAL 7035, 3.785L - GRANEL', 'substance', 'pinturas_topcoats', 'kg', 'Latas de 1 U.S.gal (3.785L)', 'Catalizador proporción según FT');

-- 3) Gramajes: solo los del Excel ------------------------------------------------------------------------------------
INSERT INTO public.material_fabric_weights (material_id, weight_gsm)
SELECT m.id, v.gsm FROM (VALUES ('MAT-CON-0013', 1200), ('MAT-QUÍ-0010', 600), ('MAT-QUÍ-0009', 900)) v(code, gsm)
  JOIN public.materials m ON m.code = v.code;

-- 4) Materiales de la app (sin código) ---------------------------------------------------------------------------------
-- 4a) Los que tienen pareja apuntan a su material del catálogo y dejan de ofrecerse; su historia no cambia.
UPDATE public.materials m SET merged_into_id = n.id, is_active = false
  FROM (VALUES
  ('ABSORVEDOR', 'MAT-QUÍ-0011'),
  ('ALCOHOL ISPROPILICO', 'MAT-CON-0056'),
  ('ARALDITTE 2021', 'MAT-QUÍ-0016'),
  ('CINCHOS NAILON', 'MAT-CON-0008'),
  ('CINTA AZUL', 'MAT-CON-0066'),
  ('CINTA MASKI', 'MAT-CON-0084'),
  ('CROMATO', 'MAT-CON-0076'),
  ('LAINAS', 'MAT-CON-0069'),
  ('MICROPERFORADO', 'MAT-QUÍ-0012'),
  ('MIXER ARALDITTE', 'MAT-CON-0030'),
  ('MIXER SIKA', 'MAT-QUÍ-0014'),
  ('PALOS MEZCLA', 'MAT-CON-0042'),
  ('PEEL PLY', 'MAT-QUÍ-0013'),
  ('PLASTICO VACIO', 'MAT-CON-0067'),
  ('RODILLOS ESPUMA 4"', 'MAT-CON-0128'),
  ('TINNER', 'MAT-QUÍ-0020'),
  ('Biaxial', 'MAT-QUÍ-0010'),
  ('Hardback', 'MAT-CON-0052'),
  ('Triaxial', 'MAT-QUÍ-0009'),
  ('Unidireccional', 'MAT-CON-0013'),
  -- probables
  ('BROCHAS', 'MAT-CON-0105'),
  ('CUBETAS 1/2l', 'MAT-CON-0184'),
  ('LIJAS DE 120', 'MAT-CON-0240'),
  ('LIJAS DE 60GR', 'MAT-CON-0239'),
  ('OVEROL DESECHABEL', 'MAT-CON-0177'),
  ('PAPEL', 'MAT-CON-0096'),
  ('PAQUETE ROTULADORES', 'MAT-CON-0049')
  ) v(nombre, code)
  JOIN public.materials n ON n.code = v.code
 WHERE m.name = v.nombre AND m.code IS NULL;
-- 4b) Los ya fusionados (BIAX, HARDBACK, TRIAX, UNIDIRECCIONAL) apuntan directo al material final.
UPDATE public.materials m SET merged_into_id = t.merged_into_id, is_active = false
  FROM public.materials t WHERE m.merged_into_id = t.id AND t.merged_into_id IS NOT NULL;
-- 4c) Los demás consumibles, sustancias y telas de la app sin pareja dejan de ofrecerse. Las herramientas no están en el
--     Excel y se quedan como están (pendiente: su catálogo con código y unidad).
UPDATE public.materials SET is_active = false WHERE code IS NULL AND category <> 'tool' AND is_active;

-- 5) Seguro -----------------------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.materials WHERE code IS NOT NULL) = 71, 'alm_03: no quedaron 71 materiales con código';
  ASSERT NOT EXISTS (SELECT 1 FROM public.materials WHERE code IS NOT NULL AND (unit IS NULL OR group_code IS NULL)),
         'alm_03: un material del catálogo sin unidad o sin grupo';
  ASSERT (SELECT count(*) FROM public.materials WHERE code IS NULL AND merged_into_id IS NOT NULL) = 31,
         'alm_03: no se ligaron todas las parejas';
  ASSERT NOT EXISTS (SELECT 1 FROM public.materials m JOIN public.materials t ON t.id = m.merged_into_id WHERE t.merged_into_id IS NOT NULL),
         'alm_03: quedó una cadena de fusiones';
  ASSERT NOT EXISTS (SELECT 1 FROM public.materials WHERE is_active AND merged_into_id IS NULL AND code IS NULL AND category <> 'tool'),
         'alm_03: se sigue ofreciendo un material de la app sin código';
END $$;

COMMIT;

-- Reversa (solo Docker): devolver la regla del código, borrar los 71 materiales con código (y sus gramajes), y volver a
-- activar los de la app: UPDATE public.materials SET merged_into_id = NULL, is_active = true WHERE code IS NULL; luego
-- restaurar las 4 fusiones previas (BIAX→Biaxial, HARDBACK→Hardback, TRIAX→Triaxial, UNIDIRECCIONAL→Unidireccional).
