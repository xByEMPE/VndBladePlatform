-- API LOCAL (PostgREST): rol de conexión y usuario de pruebas. SOLO base local. Idempotente.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticator') THEN
    CREATE ROLE authenticator LOGIN NOINHERIT PASSWORD 'postgres';
  END IF;
END $$;
GRANT anon, authenticated, service_role TO authenticator;
GRANT USAGE ON SCHEMA public TO anon, authenticated, service_role;

-- Usuario local con rol dev (ve todos los registros del Centro Administrativo). Contraseña: LOCAL_DEV_PASSWORD del gateway.
INSERT INTO auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
VALUES ('00000000-0000-0000-0000-000000000000', '00000000-0000-4000-8000-00000000d001', 'authenticated', 'authenticated',
        'dev.local@vindgroup.test', now(), '{"provider":"email"}', '{"full_name":"Dev Local"}', now(), now())
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.user_profiles (id, email, full_name, role, is_active)
VALUES ('00000000-0000-4000-8000-00000000d001', 'dev.local@vindgroup.test', 'Dev Local', 'dev', true)
ON CONFLICT (id) DO UPDATE SET role = 'dev', is_active = true;
