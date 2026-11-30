
BEGIN;

-- 1. Proteger la funcion de creacion de perfiles.

CREATE OR REPLACE FUNCTION public.manejar_nuevo_usuario()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
    INSERT INTO public.perfiles (
        id,
        rol
    )
    VALUES (
        NEW.id,
        'cliente'
    );

    RETURN NEW;
END;
$function$;


-- 2. Restringir la ejecucion de la funcion.

REVOKE ALL PRIVILEGES
ON FUNCTION public.manejar_nuevo_usuario()
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE
ON FUNCTION public.manejar_nuevo_usuario()
TO supabase_auth_admin;


-- 3. Establecer un avatar compatible con Next.js.

ALTER TABLE public.perfiles
ALTER COLUMN avatar_config
SET DEFAULT '{
    "cuerpo": "avatar1",
    "cabello": "cabello1",
    "ropa": "playera1",
    "colorCuerpo": 0,
    "colorCabello": 0,
    "colorRopa": 0
}'::jsonb;

COMMIT;
