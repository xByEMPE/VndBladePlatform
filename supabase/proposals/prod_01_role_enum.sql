-- prod_01 · BORRADOR (no aplicado) · PRODUCCIÓN (yhmhpxwnxcbpouyoxarr)
-- ADD VALUE no puede compartir transacción con código que use el valor: va solo y se confirma antes de prod_02.
-- Es aditivo e idempotente; ningún usuario ni política usa 'management' todavía, así que no cambia el comportamiento.
ALTER TYPE public.access_role_enum ADD VALUE IF NOT EXISTS 'management';
