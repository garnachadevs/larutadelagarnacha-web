BEGIN;

CREATE TABLE public.administradores_panel (

    usuario_id uuid PRIMARY KEY
        REFERENCES public.perfiles(id)
        ON DELETE RESTRICT,

    activo boolean NOT NULL DEFAULT true,

    fecha_asignacion timestamptz NOT NULL
        DEFAULT clock_timestamp()

);

ALTER TABLE public.administradores_panel
ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.administradores_panel
FROM PUBLIC, anon, authenticated, service_role;


CREATE FUNCTION public.es_administrador_panel()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$

    SELECT EXISTS (
        SELECT 1
        FROM public.administradores_panel a
        WHERE a.usuario_id = auth.uid()
          AND a.activo = true
    );

$function$;


REVOKE ALL ON FUNCTION public.es_administrador_panel()
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.es_administrador_panel()
TO authenticated;


COMMENT ON TABLE public.administradores_panel IS
'Autorizaciones independientes para el panel administrativo.';

COMMENT ON FUNCTION public.es_administrador_panel() IS
'Comprueba exclusivamente la autorizacion del usuario autenticado.';

COMMIT;
