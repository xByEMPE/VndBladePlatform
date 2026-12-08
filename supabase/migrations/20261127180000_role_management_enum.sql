-- RBAC 1/2: valor 'management' en access_role_enum (sustituye al rol 'admin'; ver supabase/proposals/rbac_02).
--
-- ALTER TYPE ... ADD VALUE no puede compartir transacción con código que use el valor nuevo, por eso va
-- SOLO en este archivo (mismo patrón que 20261124000000_role_dev_enum.sql). Es idempotente.
-- El valor 'admin' NO se elimina aquí: Postgres no permite quitar un valor de un enum; se hará en una propuesta
-- posterior (rbac_03) cuando ninguna política ni función lo referencie.
ALTER TYPE public.access_role_enum ADD VALUE IF NOT EXISTS 'management';
