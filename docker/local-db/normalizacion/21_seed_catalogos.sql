-- =====================================================================================
-- 21 · Valores de catálogo (Normalización.xlsx, hoja «Catálogos»: secciones A0, A1, A2, B, C1–C3, D, F, G)
--      + empresas del grupo (decisión D5) + mapas «valor capturado → canónico» para 40_backfill / Fase C.
-- Pendientes que NO se llenan (no se inventan reglas):
--   · repair_damage_types.nature (punto 2, Ingeniería) → NULL
--   · Unidireccional 120 / 600 g/m² (punto 4) → solo 1200
--   · employer_registrations (punto 6) → vacía; el mapa de grafías sí se guarda
-- Idempotente: ON CONFLICT DO NOTHING / UPDATE con valores fijos.
-- =====================================================================================
\set ON_ERROR_STOP 1
BEGIN;
SET LOCAL search_path = public;

-- A0 · repair_processes: EN (eliminar núcleo) antes que RN (reemplazar) — confirmado por Ingeniería; sin hueco en el orden
UPDATE public.repair_processes p SET name = v.name, sort_order = v.so
FROM (VALUES
  (1, 'Evaluación Previa De La Reparación', 1), (2, 'Eliminación Del Gel Coat', 2), (3, 'Eliminación De Laminado', 3),
  (4, 'Reemplazo De Núcleo', 5), (5, 'Eliminación Del Núcleo', 4), (6, 'Laminación De Fibra De Vidrio', 6),
  (7, 'Laminación De Fibra De Vidrio Y Núcleo', 7), (8, 'Curado De Laminación', 8), (9, 'Curado Adhesivo', 9),
  (10, 'Aplicación De Relleno', 10), (11, 'Aplicación De Sellador De Borde', 11), (12, 'Aplicación De Pintura', 12)
) AS v(id, name, so)
WHERE p.id = v.id;
ALTER TABLE public.repair_processes ALTER COLUMN sort_order SET NOT NULL;
DO $$ BEGIN ALTER TABLE public.repair_processes ADD CONSTRAINT repair_processes_sort_order_key UNIQUE (sort_order);
EXCEPTION WHEN duplicate_table OR duplicate_object THEN NULL; END $$;

-- A · repair_locations: sort_order NOT NULL (UNIQUE (zone, side) ya en 20)
ALTER TABLE public.repair_locations ALTER COLUMN sort_order SET NOT NULL;

-- A1 · repair_photo_types: applies_to + orden (previas primero) + id 11 «Bote: lote y caducidad»
UPDATE public.repair_photo_types p SET applies_to = 'reparacion', sort_order = v.so
FROM (VALUES (5, 1), (6, 2), (7, 3), (8, 4), (9, 5), (10, 6), (1, 7), (2, 8), (3, 9), (4, 10)) AS v(id, so)
WHERE p.id = v.id;
INSERT INTO public.repair_photo_types (id, name, is_pre_assessment, applies_to, sort_order)
VALUES (11, 'Bote: lote y caducidad', false, 'material', 11) ON CONFLICT (id) DO NOTHING;
ALTER TABLE public.repair_photo_types ALTER COLUMN applies_to SET NOT NULL, ALTER COLUMN sort_order SET NOT NULL;
DO $$ BEGIN ALTER TABLE public.repair_photo_types ADD CONSTRAINT repair_photo_types_sort_order_key UNIQUE (sort_order);
EXCEPTION WHEN duplicate_table OR duplicate_object THEN NULL; END $$;

-- A2 · repair_damage_types: 9 tipos nuevos que salen de repair_type (nature PENDIENTE → NULL).
--      La fusión UNON → UNIÓN mueve daños: va en 40_backfill_reparaciones.sql
INSERT INTO public.repair_damage_types (name, is_active)
SELECT v.name, true FROM (VALUES
  ('BORDE ABIERTO (BA / BS)'), ('DAÑO EN GEL COAT'), ('DAÑO EN PUNTA (TIP)'), ('DAÑO ESTÉTICO (sin especificar)'),
  ('GOLPE / IMPACTO MECÁNICO'), ('IMPACTO DE BALA'), ('INSPECCIÓN / SERVICIO'),
  ('REEMPLAZO DE COMPONENTE (vórtex / receptor)'), ('REPARACIÓN DE PUNTA (TIP)')) AS v(name)
ON CONFLICT (name) DO NOTHING;

-- B · repair_damage_type_aliases (texto histórico de repair_type → tipo). Los 7 de revisión manual NO entran.
INSERT INTO public.repair_damage_type_aliases (alias, damage_type_id)
SELECT v.alias, t.id
FROM (VALUES
  ('IMPACTO DE BALA', 'IMPACTO DE BALA'), ('IMPACTO DE RAYO', 'IMPACTO DE RAYO'), ('EROSION', 'EROSIÓN DE BORDE DE ATAQUE'),
  ('DAÑOS ESTETICOS', 'DAÑO ESTÉTICO (sin especificar)'), ('GRIETA', 'GRIETAS'), ('DAÑO POR IMPACTO DE BALA', 'IMPACTO DE BALA'),
  ('CINTA 3M', 'DAÑOS EN CINTA DE PROTECCION DE BA'), ('GRIETA ESTRUCTURAL', 'GRIETAS'), ('GELCOAT', 'DAÑO EN GEL COAT'),
  ('BORDE DE SALIDA ABIERTO', 'BORDE ABIERTO (BA / BS)'), ('DAÑO EN GEL COAT', 'DAÑO EN GEL COAT'),
  ('EROCION', 'EROSIÓN DE BORDE DE ATAQUE'), ('EROSION EN BORDE DE ATAQUE', 'EROSIÓN DE BORDE DE ATAQUE'),
  ('GRIETA DE UNION', 'GRIETAS EN LA UNIÓN ADHESIVA DE BS'), ('GRIETA EN GEL COAT', 'DAÑO EN GEL COAT'),
  ('INPACTO DE BALA', 'IMPACTO DE BALA'), ('CINTA 3 M', 'DAÑOS EN CINTA DE PROTECCION DE BA'),
  ('GRIETA EN CONCHA', 'GRIETAS EN EL CONCHA'), ('ROTURAS DE TELAS DE BS', 'ROTURAS DE TELAS DE BS'),
  ('REPARACION ESTETICA', 'DAÑO ESTÉTICO (sin especificar)'), ('VIDA Y SERVICIO', 'INSPECCIÓN / SERVICIO'), ('CRACK', 'GRIETAS'),
  ('BORDE ABIERTO', 'BORDE ABIERTO (BA / BS)'), ('DAÑO ESTETICO', 'DAÑO ESTÉTICO (sin especificar)'),
  ('DAÑOS ESTETICOS EN GEL COAT', 'DAÑO EN GEL COAT'), ('DAÑO EN EL LAMINADO', 'DAÑOS EN LAMINADOS DE CONCHAS'),
  ('GRIETA EN CONCHAS', 'GRIETAS EN EL CONCHA'), ('IMPACTO RAYO', 'IMPACTO DE RAYO'), ('BROKEN TRAILING EDGE', 'BORDE ABIERTO (BA / BS)'),
  ('GRITAS', 'GRIETAS'), ('STRUCTURAL CRACKS', 'GRIETAS'), ('DAÑO ESTRUCTURAL (ESTETICO)', 'DAÑO ESTÉTICO (sin especificar)'),
  ('ABERTURA DE BORDE DE SALIDA', 'BORDE ABIERTO (BA / BS)'), ('DAÑO POR IMPACTO DE RAYO', 'IMPACTO DE RAYO'),
  ('PUNTA DESPRENDIDA', 'DAÑO EN PUNTA (TIP)'), ('EROCION BORDE DE ATAQUE', 'EROSIÓN DE BORDE DE ATAQUE'),
  ('EROSION EN TIP', 'EROSIÓN DE BORDE DE ATAQUE'), ('BORDE ABIERTO / CRACK TE', 'GRIETAS'), ('IMPACTO DE REYO', 'IMPACTO DE RAYO'),
  ('INSPECCION', 'INSPECCIÓN / SERVICIO'), ('IMPACO DE RAYO', 'IMPACTO DE RAYO'), ('DAÑO EN EL GEL COAT', 'DAÑO EN GEL COAT'),
  ('REPARACION POR IMPACTO DE BALA', 'IMPACTO DE BALA'), ('ABERTURA DE TIP/BA/BS', 'DAÑO EN PUNTA (TIP)'),
  ('BALIZADO DE PALA', 'BALIZADO DE PALAS'), ('IMPACTO DE RAYO CON DAÑO EN EL LAMINADO', 'IMPACTO DE RAYO'),
  ('DDAÑO EN CAPA SUPERFICIAL', 'DAÑO ESTÉTICO (sin especificar)'), ('EROSION CON FIBRA DESGASTADA', 'EROSIÓN DE BORDE DE ATAQUE'),
  ('BA Y BS ABIERTO', 'BORDE ABIERTO (BA / BS)'), ('GRIETA TRANSVERSAL', 'GRIETAS'), ('IMPACTO DE BALO', 'IMPACTO DE BALA'),
  ('BORDE SALIDA ABIERTO', 'BORDE ABIERTO (BA / BS)'), ('ESTETICO', 'DAÑO ESTÉTICO (sin especificar)'),
  ('TE CRACK', 'GRIETAS EN LA UNIÓN ADHESIVA DE BS'), ('GOLPE EN LW', 'GOLPE / IMPACTO MECÁNICO'),
  ('METAL TIP- GLUE', 'REPARACIÓN DE PUNTA (TIP)'), ('INSPECCION EXTERNA DE PALAS', 'INSPECCIÓN / SERVICIO'),
  ('DELAMINACION', 'DELAMINACIONES EN CONCHA'), ('STRUCTURAL CRACK', 'GRIETAS'), ('CRACK EN PUNTA', 'DAÑO EN PUNTA (TIP)'),
  ('ROTURA DE TELAS DE BS', 'ROTURAS DE TELAS DE BS'), ('REEMPLAZO DE VORTEX', 'REEMPLAZO DE COMPONENTE (vórtex / receptor)'),
  ('DAÑO SUPERFICIAL', 'DAÑO ESTÉTICO (sin especificar)'), ('BURBUJA EN PINTURA', 'AMPOLLAS EN EL COAT'),
  ('DAÑO POR IMPACTO DE PALA', 'GOLPE / IMPACTO MECÁNICO'), ('ABERTURA DE BORDE', 'BORDE ABIERTO (BA / BS)'),
  ('COLOCACION DE RECEPTO', 'REEMPLAZO DE COMPONENTE (vórtex / receptor)'), ('EROSION EN LE', 'EROSIÓN DE BORDE DE ATAQUE'),
  ('INJERTO EN PUNTA', 'REPARACIÓN DE PUNTA (TIP)'), ('GRIETA POR IMPACTO DE RAYO', 'IMPACTO DE RAYO'),
  -- tipo duplicado del catálogo (UNON) → se fusiona en UNIÓN
  ('GRIETAS EN LA UNON ADHESIVA DE BS', 'GRIETAS EN LA UNIÓN ADHESIVA DE BS')
) AS v(alias, type_name)
JOIN public.repair_damage_types t ON t.name = v.type_name
ON CONFLICT (alias) DO NOTHING;
DO $$ BEGIN
  -- sección B: 77 textos − 7 de revisión manual = 70 alias, + el nombre duplicado UNON = 71
  IF (SELECT count(*) FROM public.repair_damage_type_aliases) <> 71 THEN
    RAISE EXCEPTION 'repair_damage_type_aliases: se esperaban 71 alias, hay % (algún tipo destino no existe)', (SELECT count(*) FROM public.repair_damage_type_aliases);
  END IF;
END $$;

-- C · parámetros, roles de material y su validez por proceso
INSERT INTO public.repair_parameters (parameter_code, unit, value_type, description) VALUES
  ('profundidad', 'mm', 'numeric', 'Profundidad del daño medida en la evaluación previa (proceso 1).'),
  ('cw_max', 'mm', 'numeric', 'Extensión máxima de la reparación en dirección de la cuerda (chordwise).'),
  ('sw_max', 'mm', 'numeric', 'Extensión máxima de la reparación en dirección de la envergadura (spanwise).'),
  ('nucleo_cw', 'mm', 'numeric', 'Dimensión del núcleo reemplazado en cuerda.'),
  ('nucleo_sw', 'mm', 'numeric', 'Dimensión del núcleo reemplazado en envergadura.'),
  ('espesor_nucleo', 'mm', 'numeric', 'Espesor del núcleo.'),
  ('numero_capas', 'capas', 'integer', 'Número de capas de tela laminadas. El texto adicional (tipo de tela) va en value_text.'),
  ('descripcion_capas', NULL, 'text', 'Secuencia de telas laminadas (''TX-BX-BX''). Solo texto.'),
  ('vacio', 'inHg', 'numeric', 'Presión de vacío durante el curado (valor negativo).'),
  ('temp_curado', '°C', 'numeric', 'Temperatura de curado.'),
  ('temp_inicio_curado', '°C', 'numeric', 'Temperatura al inicio del curado.'),
  ('temp_media_curado', '°C', 'numeric', 'Temperatura media del curado.'),
  ('temp_fin_curado', '°C', 'numeric', 'Temperatura al final del curado.'),
  ('extraccion_max_cw', 'mm', 'numeric', 'Extracción máxima en cuerda (antes repair_process_runs.extraction_max_cw).'),
  ('extraccion_min_sw', 'mm', 'numeric', 'Extracción mínima en envergadura (antes extraction_min_sw).')
ON CONFLICT (parameter_code) DO NOTHING;

INSERT INTO public.repair_process_parameters (process_id, parameter_code)
SELECT p, c FROM (VALUES
  (1, 'extraccion_max_cw'), (1, 'extraccion_min_sw'), (1, 'profundidad'),
  (2, 'extraccion_max_cw'), (2, 'extraccion_min_sw'), (3, 'extraccion_max_cw'), (3, 'extraccion_min_sw'),
  (4, 'cw_max'), (4, 'espesor_nucleo'), (4, 'extraccion_max_cw'), (4, 'extraccion_min_sw'), (4, 'sw_max'),
  (5, 'extraccion_max_cw'), (5, 'extraccion_min_sw'),
  (6, 'cw_max'), (6, 'descripcion_capas'), (6, 'extraccion_max_cw'), (6, 'extraccion_min_sw'), (6, 'numero_capas'), (6, 'sw_max'),
  (6, 'temp_fin_curado'), (6, 'temp_inicio_curado'), (6, 'temp_media_curado'),
  (7, 'cw_max'), (7, 'descripcion_capas'), (7, 'extraccion_max_cw'), (7, 'extraccion_min_sw'), (7, 'nucleo_cw'), (7, 'nucleo_sw'),
  (7, 'numero_capas'), (7, 'sw_max'), (7, 'temp_fin_curado'), (7, 'temp_inicio_curado'), (7, 'temp_media_curado'),
  (8, 'extraccion_max_cw'), (8, 'extraccion_min_sw'), (8, 'temp_curado'), (8, 'vacio'),
  (9, 'extraccion_max_cw'), (9, 'extraccion_min_sw'), (9, 'temp_curado'),
  (10, 'extraccion_max_cw'), (10, 'extraccion_min_sw'), (10, 'temp_curado'),
  (11, 'extraccion_max_cw'), (11, 'extraccion_min_sw'), (11, 'temp_curado'),
  (12, 'extraccion_max_cw'), (12, 'extraccion_min_sw'), (12, 'temp_curado')) AS v(p, c)
ON CONFLICT DO NOTHING;

INSERT INTO public.material_roles (code, description) VALUES
  ('resina', 'Resina (componente A)'), ('endurecedor', 'Endurecedor / catalizador (componente B)'),
  ('nucleo', 'Núcleo (PVC, balsa…)'), ('fibra', 'Tela de fibra de vidrio'), ('laminado', 'Método/material de laminado'),
  ('adhesivo', 'Adhesivo estructural'), ('relleno', 'Masilla / relleno'), ('sellador', 'Sellador de borde'),
  ('pintura', 'Pintura / recubrimiento'), ('consumible', 'Consumible sin rol específico')
ON CONFLICT (code) DO NOTHING;

INSERT INTO public.repair_process_material_roles (process_id, material_role) VALUES
  (4, 'resina'), (4, 'endurecedor'), (4, 'nucleo'), (6, 'resina'), (6, 'endurecedor'), (6, 'fibra'),
  (7, 'resina'), (7, 'endurecedor'), (7, 'nucleo'), (7, 'fibra'), (8, 'resina'), (8, 'laminado'),
  (9, 'adhesivo'), (10, 'relleno'), (11, 'sellador'), (12, 'pintura')
ON CONFLICT DO NOTHING;

-- D · marcas (1FN: 'Sherwin, Williams' es UNA marca) y gramajes de telas
INSERT INTO public.brands (id, name) VALUES
  (1, '3M'), (2, 'Araldite'), (3, 'Bergolin'), (4, 'Crystic'), (5, 'Gurit'), (6, 'Hexion'), (7, 'Mankiewichz'),
  (8, 'Scott Bader'), (9, 'Sherwin-Williams'), (10, 'Sika')
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.material_fabric_weights (material_id, weight_gsm)
SELECT m.id, v.w FROM (VALUES ('Triaxial', 1200), ('Triaxial', 900), ('Biaxial', 450), ('Biaxial', 600),
                              ('Unidireccional', 1200)) AS v(name, w)   -- 120/600 pendientes (punto 4); 015/001 descartados
JOIN public.materials m ON m.category = 'fabric' AND m.name = v.name
ON CONFLICT DO NOTHING;

-- F · catálogos de dominio (llave code)
INSERT INTO public.access_methods (code, name) VALUES
  ('cuerdas', 'Cuerdas'), ('grua', 'Grúa'), ('piso', 'Piso'), ('interno', 'Interno'), ('canastilla', 'Canastilla')
ON CONFLICT (code) DO NOTHING;
INSERT INTO public.marital_statuses (code, name) VALUES
  ('soltero', 'Soltero(a)'), ('casado', 'Casado(a)'), ('union_libre', 'Unión libre'), ('divorciado', 'Divorciado(a)'), ('viudo', 'Viudo(a)')
ON CONFLICT (code) DO NOTHING;
INSERT INTO public.education_levels (code, name) VALUES
  ('primaria', 'Primaria'), ('secundaria', 'Secundaria'), ('media_superior', 'Media superior'), ('tecnico', 'Técnico'),
  ('licenciatura', 'Licenciatura / Ingeniería'), ('maestria', 'Maestría')
ON CONFLICT (code) DO NOTHING;
INSERT INTO public.shift_types (code, name) VALUES
  ('mixto', 'Mixto'), ('discontinuo', 'Discontinuo'), ('matutino', 'Matutino'), ('diurno', 'Diurno'), ('nocturno', 'Nocturno')
ON CONFLICT (code) DO NOTHING;
INSERT INTO public.contract_types (code, name) VALUES
  ('determinado', 'Tiempo determinado'), ('indeterminado', 'Tiempo indeterminado'), ('obra_determinada', 'Obra determinada'),
  ('temporal', 'Temporal')
ON CONFLICT (code) DO NOTHING;
INSERT INTO public.relationships (code, name) VALUES
  ('conyuge', 'Cónyuge'), ('madre', 'Madre'), ('padre', 'Padre'), ('hermano', 'Hermano(a)'), ('pareja', 'Pareja'),
  ('hijo', 'Hijo(a)'), ('abuelo', 'Abuelo(a)'), ('tio', 'Tío(a)'), ('otro', 'Otro')
ON CONFLICT (code) DO NOTHING;
INSERT INTO public.departments (code, name) VALUES      -- agrupaciones a validar con RH (Hoja 5 F)
  ('operaciones', 'Operaciones'), ('finanzas', 'Finanzas'), ('qhse', 'QHSE'), ('mantenimiento', 'Mantenimiento'),
  ('academico', 'Académico'), ('comercial', 'Comercial'), ('administracion', 'Administración'),
  ('recursos_humanos', 'Recursos Humanos'), ('direccion', 'Dirección'), ('legal', 'Legal'), ('compras', 'Compras'),
  ('almacen', 'Almacén'), ('velador', 'Velador'), ('limpieza', 'Limpieza'), ('certificaciones', 'Certificaciones'),
  ('reparacion_de_palas', 'Reparación de palas')
ON CONFLICT (code) DO NOTHING;
-- specialties: se llena en 40_backfill_rrhh.sql desde los valores reales normalizados (Hoja 5 F)

-- D5 · empresas del grupo (VISUS no se crea)
INSERT INTO public.companies (name, roles) VALUES
  ('VND GROUP', ARRAY['group']), ('ZONA EPI', ARRAY['group']), ('SALVACON', ARRAY['group'])
ON CONFLICT (name) DO NOTHING;

-- Mapas «valor capturado → canónico» (Hoja 5 F). canonical NULL = no es dato válido; el original queda en legacy_archive.
INSERT INTO legacy_archive.value_map (domain, raw_key, canonical, note)
SELECT v.d, legacy_archive.norm_key(v.r), v.c, v.n FROM (VALUES
  ('marital_status', 'SOLTERO', 'soltero', NULL), ('marital_status', 'SOLTERA', 'soltero', NULL),
  ('marital_status', 'CASADO', 'casado', NULL), ('marital_status', 'CASASDO', 'casado', NULL), ('marital_status', 'CASADA', 'casado', NULL),
  ('marital_status', 'UNION LIBRE', 'union_libre', NULL),
  ('education_level', 'LICENCIATURA', 'licenciatura', NULL), ('education_level', 'LICENCIATRA', 'licenciatura', NULL),
  ('education_level', 'SUPERIOR', 'licenciatura', NULL), ('education_level', 'INGENIERIA', 'licenciatura', 'ingeniería'),
  ('education_level', 'INGENIERO', 'licenciatura', 'ingeniería'), ('education_level', 'BACHILLERATO', 'media_superior', NULL),
  ('education_level', 'PREPARATORIA', 'media_superior', NULL), ('education_level', 'MEDIA SUPERIOR', 'media_superior', NULL),
  ('education_level', 'SECUNDARIA', 'secundaria', NULL), ('education_level', 'PRIMARIA', 'primaria', NULL),
  ('education_level', 'TECNICO', 'tecnico', NULL), ('education_level', 'MAESTRIA', 'maestria', NULL),
  ('education_level', 'PSICOLOGIA', NULL, 'es carrera → degree_name'), ('education_level', 'ARQUITECTURA Y URBANISMO', NULL, 'es carrera → degree_name'),
  ('education_level', 'TITULO', NULL, 'es carrera → degree_name'), ('education_level', '/', NULL, NULL), ('education_level', '----------', NULL, NULL),
  ('shift_type', 'MIXTO', 'mixto', NULL), ('shift_type', 'DISCONTINUO', 'discontinuo', NULL), ('shift_type', 'MATUTINO', 'matutino', NULL),
  ('shift_type', 'DIURNO', 'diurno', NULL), ('shift_type', 'DIURNOS', 'diurno', NULL), ('shift_type', 'NOCTURNO', 'nocturno', NULL),
  ('shift_type', 'PENDIENTE', NULL, NULL),
  ('contract_type', 'DETERMINADO', 'determinado', NULL), ('contract_type', 'DEPERMINADO', 'determinado', NULL),
  ('contract_type', 'INDETERMINADO', 'indeterminado', NULL), ('contract_type', 'OBRA', 'obra_determinada', NULL),
  ('contract_type', 'POR OBRA', 'obra_determinada', NULL), ('contract_type', 'POR OBRA DETERMINADA', 'obra_determinada', NULL),
  ('contract_type', 'POR PROYECTO', 'obra_determinada', NULL), ('contract_type', 'TEMPORAL', 'temporal', NULL),
  ('relationship', 'ESPOSA', 'conyuge', NULL), ('relationship', 'ESPOSO', 'conyuge', NULL), ('relationship', 'CONYUGE', 'conyuge', NULL),
  ('relationship', 'CONYUGUE', 'conyuge', NULL), ('relationship', 'CONCUBINA', 'conyuge', NULL), ('relationship', 'MADRE', 'madre', NULL),
  ('relationship', 'PADRE', 'padre', NULL), ('relationship', 'PAPA', 'padre', NULL), ('relationship', 'HERMANA', 'hermano', NULL),
  ('relationship', 'HERMANO', 'hermano', NULL), ('relationship', 'HERMANOS', 'hermano', NULL), ('relationship', 'PAREJA', 'pareja', NULL),
  ('relationship', 'HIJA', 'hijo', NULL), ('relationship', 'HIJO', 'hijo', NULL), ('relationship', 'ABUELA', 'abuelo', NULL),
  ('relationship', 'ABUELO', 'abuelo', NULL), ('relationship', 'TIO', 'tio', NULL), ('relationship', 'TIA', 'tio', NULL),
  ('relationship', 'VECINO', 'otro', NULL),
  ('department', 'OPERATIVO', 'operaciones', NULL), ('department', 'FINANZAS', 'finanzas', NULL), ('department', 'CONTABILIDAD', 'finanzas', NULL),
  ('department', 'CONTABLE FINANCIERO', 'finanzas', NULL), ('department', 'QHSE', 'qhse', NULL), ('department', 'HSE', 'qhse', NULL),
  ('department', 'MANTENIMIENTO', 'mantenimiento', NULL), ('department', 'ACADEMICO', 'academico', NULL),
  ('department', 'COMERCIAL', 'comercial', NULL), ('department', 'VENTAS', 'comercial', NULL),
  ('department', 'ADMINISTRATIVO', 'administracion', NULL), ('department', 'ADMINISTRATIVO-OPERATIVO', 'administracion', NULL),
  ('department', 'RECURSOS HUMANOS', 'recursos_humanos', NULL), ('department', 'DIRECCION', 'direccion', NULL),
  ('department', 'DIRECCION OPERATIVA', 'direccion', NULL), ('department', 'LEGAL', 'legal', NULL), ('department', 'COMPRAS', 'compras', NULL),
  ('department', 'ALMACEN', 'almacen', NULL), ('department', 'VELADOR', 'velador', NULL), ('department', 'LIMPIEZA', 'limpieza', NULL),
  ('department', 'CERTIFICACIONES', 'certificaciones', NULL), ('department', 'REPARACION DE PALAS', 'reparacion_de_palas', NULL),
  ('access_method', 'CUERDAS', 'cuerdas', NULL), ('access_method', 'GRUA', 'grua', NULL), ('access_method', 'PISO', 'piso', NULL),
  ('access_method', 'EN PISO', 'piso', NULL), ('access_method', 'SE TIENE CONTEMPLADO', 'piso', NULL),
  ('access_method', 'EN PISO / SE TIENE CONTEMPLADO', 'piso', 'las dos grafías de la Hoja 5 en un mismo valor'),
  ('access_method', 'INTERNO', 'interno', NULL), ('access_method', 'INTERNA', 'interno', NULL), ('access_method', 'CANASTILLA', 'canastilla', NULL),
  ('access_method', 'SEGUN SE INDIQUE', NULL, 'no es método'), ('access_method', 'MANTENIMIENTO', NULL, 'no es método'),
  ('contractor', 'VIND GROUP', 'VND GROUP', NULL), ('contractor', 'VINDGROUP', 'VND GROUP', NULL), ('contractor', 'VND GROUP', 'VND GROUP', NULL),
  ('contractor', 'VISUS', NULL, 'D5: VISUS no se crea'),
  ('job_company', 'SALVACON', 'SALVACON', 'D5: empresa aparte de INPROCA SALVACON'), ('job_company', 'VND GROUP', 'VND GROUP', NULL),
  ('job_company', 'ZONA EPI', 'ZONA EPI', NULL), ('job_company', 'VISUS', NULL, 'D5: VISUS no se crea'),
  ('staff_category', 'OPERATIVO', 'O', NULL), ('staff_category', 'OPERATIVA', 'O', NULL), ('staff_category', 'OPER.', 'O', NULL),
  ('staff_category', 'OPERTIVO', 'O', NULL), ('staff_category', 'O', 'O', NULL), ('staff_category', 'ADMINISTRATIVO', 'A', NULL),
  ('staff_category', 'ADM.', 'A', NULL), ('staff_category', 'A', 'A', NULL), ('staff_category', 'MIXTO', 'M', NULL),
  ('staff_category', 'ADM. / OPER.', 'M', NULL), ('staff_category', 'ADMON-OPERATIVO', 'M', NULL),
  ('staff_category', 'OPERATIVO-ADMINISTRATIVO', 'M', NULL), ('staff_category', 'M', 'M', NULL),
  ('risk_class', 'V', 'V', NULL), ('risk_class', 'CLASE V', 'V', NULL), ('risk_class', 'CLASE III', 'III', NULL),
  ('risk_class', 'III', 'III', NULL), ('risk_class', 'II', 'II', NULL), ('risk_class', '1', 'I', 'revisar'),
  ('blood_type', 'O+', 'O+', NULL), ('blood_type', 'O +', 'O+', NULL), ('blood_type', '0+', 'O+', NULL), ('blood_type', 'O POSITIVO', 'O+', NULL),
  ('blood_type', 'ORH+', 'O+', NULL), ('blood_type', 'O*', 'O+', NULL), ('blood_type', 'A+', 'A+', NULL), ('blood_type', 'A POSITIVO', 'A+', NULL),
  ('blood_type', 'ARH+', 'A+', NULL), ('blood_type', 'A*', 'A+', NULL), ('blood_type', 'B+', 'B+', NULL), ('blood_type', 'B POSITIVO', 'B+', NULL),
  ('blood_type', 'AB+', 'AB+', NULL), ('blood_type', 'O-', 'O-', NULL), ('blood_type', 'O NEGATIVO', 'O-', NULL),
  ('blood_type', 'O', NULL, 'sin Rh: revisar'), ('blood_type', '/', NULL, NULL),
  ('wind_farm', 'OAXACA 2', 'OAXACA II', 'D3'), ('wind_farm', 'OAXACA 3', 'OAXACA III', 'D3'),
  ('edge_side', 'BORDE DE ATAQUE', 'LE', NULL), ('edge_side', 'BORDE DE SALIDA', 'TE', NULL),
  ('shell_side', 'CONCHA SUCCION', 'LW', NULL), ('shell_side', 'CONCHA PRESION', 'WW', NULL),
  ('employer_registration', 'D6316045105', 'D6316045105', NULL), ('employer_registration', 'D62-11086-10-5', 'D6211086105', NULL),
  ('employer_registration', 'D6211086105', 'D6211086105', NULL), ('employer_registration', 'D63-15513-10-3', 'D6315513103', NULL),
  ('employer_registration', 'D6315513103', 'D6315513103', NULL), ('employer_registration', 'D6315367104', 'D6315367104', NULL),
  ('employer_registration', 'D63-15513-10-5', 'D6315513105', 'PENDIENTE punto 6: ¿error de D6315513103?')
) AS v(d, r, c, n)
ON CONFLICT (domain, raw_key) DO NOTHING;

COMMIT;
NOTIFY pgrst, 'reload schema';
