-- Base reconstruida a partir de consulta 131.
-- SOLO para inicializar el laboratorio local vacio.
-- No aplicar en el proyecto remoto existente.
BEGIN;

CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog;
GRANT USAGE ON SCHEMA cron TO postgres;
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA cron TO postgres;

CREATE TABLE public.perfiles (
    id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    wp_usuario_id text,
    nombre text,
    apellido text,
    telefono text,
    avatar_url text,
    rol text NOT NULL DEFAULT 'cliente',
    fecha_creacion timestamptz NOT NULL DEFAULT now(),
    avatar_config jsonb DEFAULT '{"ropa":"playera1","cuerpo":"avatar1","cabello":"cabello1","colorRopa":0,"colorCuerpo":0,"colorCabello":0}'::jsonb
);

CREATE TABLE public.tickets (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tour_name text NOT NULL,
    customer_name text NOT NULL,
    status text DEFAULT 'activo' CHECK (status IN ('activo','usado','cancelado')),
    created_at timestamptz DEFAULT now()
);

-- Las migraciones posteriores establecen los permisos de los clientes
-- y el indice unico parcial de wp_usuario_id. No abrir politicas antiguas.
ALTER TABLE public.perfiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tickets ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.perfiles, public.tickets FROM PUBLIC, anon, authenticated;
GRANT ALL ON public.perfiles, public.tickets TO service_role;

COMMIT;
