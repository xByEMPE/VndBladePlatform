-- Pruebas de supabase/proposals/app_03_catalogo_de_danos.sql. Todo se revierte (ROLLBACK).
-- En seco (antes de aplicar):
--   (sed 's/^COMMIT;$/-- (en seco)/' supabase/proposals/app_03_catalogo_de_danos.sql; sed '' docker/local-db/tests/53_app_03_catalogo_de_danos.sql) \
--     | docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f -
-- Ya aplicada (por stdin; en Git Bash /tmp/… se convierte en ruta de Windows):
--   docker exec -i avances-norm-db psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < docker/local-db/tests/53_app_03_catalogo_de_danos.sql
-- JOSE = técnico · KEVIN cambia de rol (lo asigna TI)

BEGIN;

CREATE FUNCTION pg_temp.como_kevin(p_rol text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-00000000d001","email":"dev.local@vindgroup.test","role":"authenticated"}', true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  PERFORM public.set_user_role_key('02943747-e646-4f85-9513-79b789b53c7b', p_rol);
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', '{"sub":"02943747-e646-4f85-9513-79b789b53c7b","email":"kevin.eduardo@bo.vindgroup.com.mx","role":"authenticated"}', true);
END $$;

-- T1 el catálogo del Excel: 6 familias y 48 tipos con familia y lugar ------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT array_agg(code ORDER BY sort_order) FROM public.repair_damage_families)
       = ARRAY['grietas', 'impactos', 'erosion_superficie', 'bordes_punta_raiz', 'laminado_conchas_uniones', 'accesorios_proteccion'],
         'T1 las familias no son las del Excel';
  ASSERT (SELECT count(*) FROM public.repair_damage_types WHERE is_active AND family_code IS NOT NULL AND location IS NOT NULL) = 48,
         'T1 no hay 48 tipos activos completos';
  ASSERT (SELECT family_code = 'impactos' AND location = 'externo' FROM public.repair_damage_types WHERE name = 'IMPACTO DE AVES'),
         'T1 IMPACTO DE AVES (nuevo) no quedó en Impactos, externo';
  ASSERT (SELECT id = '4155e6a0-760b-9a5e-ad6a-305466abcaa6' AND location = 'interno' FROM public.repair_damage_types WHERE name = 'GRIETAS EN EL PVC DEL BA'),
         'T1 un tipo que ya existía cambió de id o de lugar';
  ASSERT (SELECT location = 'ambos' FROM public.repair_damage_types WHERE name = 'BORDE ABIERTO (BA / BS)'), 'T1 «Interno y externo» no quedó como ambos';
  ASSERT NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'repair_damage_types' AND column_name = 'nature'),
         'T1 sigue la columna nature';
END $$;

-- T2 renombres, alias e historia --------------------------------------------------------------------------------------------
DO $$ BEGIN
  ASSERT (SELECT t.id = '0b4c3419-346b-ed03-b705-84682ebb91a1' FROM public.repair_damage_types t WHERE t.name = 'GRIETAS EN CONCHA'),
         'T2 GRIETAS EN CONCHA no es el mismo tipo que GRIETAS EN EL CONCHA';
  ASSERT (SELECT count(*) FROM public.repair_damages WHERE damage_type_id = '0b4c3419-346b-ed03-b705-84682ebb91a1') = 61,
         'T2 GRIETAS EN CONCHA perdió daños';
  ASSERT (SELECT t.name FROM public.repair_damage_type_aliases a JOIN public.repair_damage_types t ON t.id = a.damage_type_id
           WHERE a.alias = 'GRIETAS EN EL CONCHA') = 'GRIETAS EN CONCHA', 'T2 el nombre anterior no quedó como alias';
  ASSERT (SELECT t.name FROM public.repair_damage_type_aliases a JOIN public.repair_damage_types t ON t.id = a.damage_type_id
           WHERE a.alias = 'PITTING EN BA') = 'PICADURAS / PITTING (conchas, BA, BS)', 'T2 PITTING EN BA no apunta al tipo nuevo';
  ASSERT NOT EXISTS (SELECT 1 FROM public.repair_damage_types WHERE name = 'GRIETAS EN LA UNON ADHESIVA DE BS'), 'T2 sigue el duplicado UNON';
  ASSERT (SELECT NOT t.is_active AND count(d.id) = 86 FROM public.repair_damage_types t LEFT JOIN public.repair_damages d ON d.damage_type_id = t.id
           WHERE t.name = 'SUCIEDAD' GROUP BY t.is_active), 'T2 SUCIEDAD debía quedar inactivo con sus 86 daños';
  ASSERT (SELECT count(*) FROM public.repair_damage_types WHERE NOT is_active) = 7, 'T2 no son 7 los tipos inactivos';
END $$;

-- T3 un tipo activo siempre tiene familia y lugar ---------------------------------------------------------------------------
DO $$ BEGIN
  BEGIN UPDATE public.repair_damage_types SET is_active = true WHERE name = 'SUCIEDAD';
    ASSERT false, 'T3 se activó un tipo sin familia';
  EXCEPTION WHEN check_violation THEN NULL; END;
  BEGIN UPDATE public.repair_damage_types SET location = 'arriba' WHERE name = 'GRIETAS';
    ASSERT false, 'T3 aceptó un lugar fuera de interno, externo o ambos';
  EXCEPTION WHEN check_violation THEN NULL; END;
END $$;

-- T4 todo el personal lee el catálogo; lo configuran el coordinador de palas y TI (repairs:configure) --------------------------
SELECT set_config('request.jwt.claims', '{"sub":"c0738b61-0f7f-45a7-b57f-d643bfa2fd64","email":"jose.santiago@vindgroup.com.mx","role":"authenticated"}', true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM public.repair_damage_families) = 6, 'T4 el técnico no lee las familias';
  ASSERT (SELECT count(*) FROM public.repair_damage_types WHERE is_active) = 48, 'T4 el técnico no lee los 48 tipos';
  BEGIN INSERT INTO public.repair_damage_families (code, name, sort_order) VALUES ('prueba', 'Prueba', 9);
    ASSERT false, 'T4 el técnico dio de alta una familia';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
DO $$
DECLARE n int;
BEGIN
  PERFORM pg_temp.como_kevin('coord_palas');
  EXECUTE 'SET LOCAL ROLE authenticated';
  INSERT INTO public.repair_damage_families (code, name, sort_order) VALUES ('prueba', 'Prueba', 9);
  GET DIAGNOSTICS n = ROW_COUNT;
  EXECUTE 'RESET ROLE';
  ASSERT n = 1, 'T4 el coordinador de palas no pudo dar de alta una familia';
END $$;

SELECT 'OK: todas las pruebas de app_03 (catálogo de daños) pasaron' AS resultado;

ROLLBACK;
