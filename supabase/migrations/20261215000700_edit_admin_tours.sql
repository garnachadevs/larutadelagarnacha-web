BEGIN;

-- ============================================
-- CONSULTAR INFORMACION EDITABLE DE UN TOUR
-- ============================================

CREATE FUNCTION public.obtener_tour_admin(
    p_tour_id uuid
)
RETURNS TABLE (
    id uuid,
    slug text,
    nombre_es text,
    nombre_en text,
    descripcion_es text,
    descripcion_en text,
    zona text,
    paradas integer,
    estado text,
    version text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$

BEGIN

    IF public.es_administrador_panel() IS DISTINCT FROM true THEN

        RAISE EXCEPTION
            USING ERRCODE = '42501',
            MESSAGE = 'Acceso administrativo requerido';

    END IF;

    RETURN QUERY

    SELECT
        t.id,
        t.slug,
        t.nombre_es,
        t.nombre_en,
        t.descripcion_es,
        t.descripcion_en,
        t.zona,
        t.paradas,
        t.estado,

        md5(
            jsonb_build_array(
                t.slug,
                t.nombre_es,
                t.nombre_en,
                t.descripcion_es,
                t.descripcion_en,
                t.zona,
                t.paradas,
                t.estado
            )::text
        )

    FROM public.tours t
    WHERE t.id = p_tour_id;

END;

$function$;


-- ============================================
-- EDITAR TOUR
-- ============================================

CREATE FUNCTION public.editar_tour_admin(
    p_tour_id uuid,
    p_slug text,
    p_nombre_es text,
    p_nombre_en text,
    p_descripcion_es text,
    p_descripcion_en text,
    p_zona text,
    p_paradas integer,
    p_version text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$

DECLARE

    v_tour public.tours%ROWTYPE;

    v_version text;

    v_slug text :=
        NULLIF(btrim(p_slug), '');

    v_nombre_es text :=
        NULLIF(btrim(p_nombre_es), '');

    v_nombre_en text :=
        NULLIF(btrim(p_nombre_en), '');

    v_descripcion_es text :=
        NULLIF(btrim(p_descripcion_es), '');

    v_descripcion_en text :=
        NULLIF(btrim(p_descripcion_en), '');

    v_zona text :=
        NULLIF(btrim(p_zona), '');

BEGIN

    -- 1. Verificar permisos.

    IF public.es_administrador_panel() IS DISTINCT FROM true THEN

        RAISE EXCEPTION
            USING ERRCODE = '42501',
            MESSAGE = 'Acceso administrativo requerido';

    END IF;


    -- 2. Validar los datos recibidos.

    IF p_tour_id IS NULL
       OR v_slug IS NULL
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
       OR p_version IS NULL
       OR p_version !~ '^[0-9a-f]{32}$'
    THEN

        RAISE EXCEPTION
            USING ERRCODE = '22023',
            MESSAGE = 'Datos del tour invalidos';

    END IF;


    -- 3. Bloquear el tour durante la modificacion.

    SELECT t.*
    INTO v_tour
    FROM public.tours t
    WHERE t.id = p_tour_id
    FOR UPDATE;

    IF NOT FOUND THEN

        RAISE EXCEPTION
            USING ERRCODE = '22023',
            MESSAGE = 'Tour inexistente';

    END IF;


    -- 4. Impedir cambios en tours archivados.

    IF v_tour.estado NOT IN ('borrador', 'publicado') THEN

        RAISE EXCEPTION
            USING ERRCODE = '22023',
            MESSAGE = 'Tour no disponible para edicion';

    END IF;


    -- 5. Detectar modificaciones simultaneas.

    v_version := md5(
        jsonb_build_array(
            v_tour.slug,
            v_tour.nombre_es,
            v_tour.nombre_en,
            v_tour.descripcion_es,
            v_tour.descripcion_en,
            v_tour.zona,
            v_tour.paradas,
            v_tour.estado
        )::text
    );

    IF v_version IS DISTINCT FROM p_version THEN

        RAISE EXCEPTION
            USING ERRCODE = '40001',
            MESSAGE = 'El tour fue modificado por otra operacion';

    END IF;


    -- 6. Proteger las condiciones publicadas.

    IF v_tour.estado = 'publicado'
       AND (
           v_tour.slug IS DISTINCT FROM v_slug
           OR v_tour.zona IS DISTINCT FROM v_zona
           OR v_tour.paradas IS DISTINCT FROM p_paradas
       )
    THEN

        RAISE EXCEPTION
            USING ERRCODE = '22023',
            MESSAGE = 'No se pueden modificar condiciones publicadas';

    END IF;


    -- 7. Evitar registros de auditoria innecesarios.

    IF ROW(
        v_tour.slug,
        v_tour.nombre_es,
        v_tour.nombre_en,
        v_tour.descripcion_es,
        v_tour.descripcion_en,
        v_tour.zona,
        v_tour.paradas
    ) IS NOT DISTINCT FROM ROW(
        v_slug,
        v_nombre_es,
        v_nombre_en,
        v_descripcion_es,
        v_descripcion_en,
        v_zona,
        p_paradas
    )
    THEN

        RETURN p_tour_id;

    END IF;


    -- 8. Actualizar exclusivamente los campos permitidos.

    UPDATE public.tours
    SET
        slug = v_slug,
        nombre_es = v_nombre_es,
        nombre_en = v_nombre_en,
        descripcion_es = v_descripcion_es,
        descripcion_en = v_descripcion_en,
        zona = v_zona,
        paradas = p_paradas
    WHERE id = p_tour_id;


    -- 9. Registrar la operacion administrativa.

    INSERT INTO public.auditoria_administrativa (
        actor_id,
        accion,
        recurso,
        recurso_id
    )
    VALUES (
        auth.uid(),
        'editar_tour',
        'tour',
        p_tour_id
    );

    RETURN p_tour_id;

END;

$function$;


-- ============================================
-- PERMISOS
-- ============================================

REVOKE ALL ON FUNCTION public.obtener_tour_admin(uuid)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.obtener_tour_admin(uuid)
TO authenticated;


REVOKE ALL ON FUNCTION public.editar_tour_admin(
    uuid, text, text, text, text, text, text, integer, text
)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.editar_tour_admin(
    uuid, text, text, text, text, text, text, integer, text
)
TO authenticated;


COMMENT ON FUNCTION public.obtener_tour_admin(uuid) IS
'Consulta protegida de informacion editable de un tour.';

COMMENT ON FUNCTION public.editar_tour_admin(
    uuid, text, text, text, text, text, text, integer, text
) IS
'Edicion administrativa con validacion, control de concurrencia y auditoria.';

COMMIT;
