BEGIN;


-- Registro de operaciones administrativas.

CREATE TABLE public.auditoria_administrativa (

    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

    actor_id uuid NOT NULL,

    accion text NOT NULL,

    recurso text NOT NULL,

    recurso_id uuid NOT NULL,

    fecha timestamptz NOT NULL
        DEFAULT clock_timestamp()

);

CREATE INDEX auditoria_administrativa_recurso_idx
ON public.auditoria_administrativa (
    recurso,
    recurso_id,
    fecha
);

ALTER TABLE public.auditoria_administrativa
ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.auditoria_administrativa
FROM PUBLIC, anon, authenticated, service_role;


-- Creacion protegida de tours.

CREATE FUNCTION public.crear_tour_admin(

    p_slug text,
    p_nombre_es text,
    p_nombre_en text,
    p_descripcion_es text,
    p_descripcion_en text,
    p_zona text,
    p_paradas integer

)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$

DECLARE

    v_id uuid;

    v_slug text := NULLIF(btrim(p_slug), '');

    v_nombre_es text := NULLIF(btrim(p_nombre_es), '');

    v_nombre_en text := NULLIF(btrim(p_nombre_en), '');

    v_descripcion_es text :=
        NULLIF(btrim(p_descripcion_es), '');

    v_descripcion_en text :=
        NULLIF(btrim(p_descripcion_en), '');

    v_zona text := NULLIF(btrim(p_zona), '');

BEGIN

    IF public.es_administrador_panel() IS DISTINCT FROM true THEN

        RAISE EXCEPTION
            USING ERRCODE = '42501',
            MESSAGE = 'Acceso administrativo requerido';

    END IF;


    IF v_slug IS NULL
       OR char_length(v_slug) > 100
       OR v_slug !~ '^[a-z0-9]+(-[a-z0-9]+)*$'
       OR v_nombre_es IS NULL
       OR char_length(v_nombre_es) > 160
       OR COALESCE(char_length(v_nombre_en), 0) > 160
       OR COALESCE(char_length(v_descripcion_es), 0) > 5000
       OR COALESCE(char_length(v_descripcion_en), 0) > 5000
       OR v_zona IS NULL
       OR char_length(v_zona) > 120
       OR p_paradas IS NULL
       OR p_paradas < 0
    THEN

        RAISE EXCEPTION
            USING ERRCODE = '22023',
            MESSAGE = 'Datos del tour invalidos';

    END IF;


    INSERT INTO public.tours (

        slug,
        nombre_es,
        nombre_en,
        descripcion_es,
        descripcion_en,
        zona,
        paradas,
        estado

    )
    VALUES (

        v_slug,
        v_nombre_es,
        v_nombre_en,
        v_descripcion_es,
        v_descripcion_en,
        v_zona,
        p_paradas,
        'borrador'

    )
    RETURNING id INTO v_id;


    INSERT INTO public.auditoria_administrativa (

        actor_id,
        accion,
        recurso,
        recurso_id

    )
    VALUES (

        auth.uid(),
        'crear_tour',
        'tour',
        v_id

    );

    RETURN v_id;

END;

$function$;


REVOKE ALL ON FUNCTION public.crear_tour_admin(
    text, text, text, text, text, text, integer
)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.crear_tour_admin(
    text, text, text, text, text, text, integer
)
TO authenticated;


COMMENT ON TABLE public.auditoria_administrativa IS
'Historial protegido de operaciones administrativas.';

COMMENT ON FUNCTION public.crear_tour_admin(
    text, text, text, text, text, text, integer
) IS
'Crea tours en borrador y registra al administrador responsable.';

COMMIT;
