BEGIN;

CREATE FUNCTION public.publicar_sesion_admin(
    p_sesion_id uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$

DECLARE

    v_tour_id uuid;
    v_estado_tour text;
    v_sesion public.sesiones_tour%ROWTYPE;

BEGIN

    IF public.es_administrador_panel() IS DISTINCT FROM true THEN

        RAISE EXCEPTION
            USING ERRCODE = '42501',
            MESSAGE = 'Acceso administrativo requerido';

    END IF;


    SELECT s.tour_id
    INTO v_tour_id
    FROM public.sesiones_tour s
    WHERE s.id = p_sesion_id;

    IF NOT FOUND THEN

        RAISE EXCEPTION
            USING ERRCODE = '22023',
            MESSAGE = 'Sesion inexistente';

    END IF;


    -- Bloquear primero el tour.

    SELECT t.estado
    INTO v_estado_tour
    FROM public.tours t
    WHERE t.id = v_tour_id
    FOR UPDATE;

    IF NOT FOUND
       OR v_estado_tour NOT IN ('borrador', 'publicado')
    THEN

        RAISE EXCEPTION
            USING ERRCODE = '22023',
            MESSAGE = 'Tour no disponible para publicacion';

    END IF;


    -- Bloquear y verificar la sesion.

    SELECT s.*
    INTO v_sesion
    FROM public.sesiones_tour s
    WHERE s.id = p_sesion_id
    FOR UPDATE;

    IF NOT FOUND
       OR v_sesion.tour_id <> v_tour_id
       OR v_sesion.estado <> 'borrador'
       OR v_sesion.fecha_inicio <= clock_timestamp()
       OR v_sesion.ventas_hasta <= clock_timestamp()
       OR v_sesion.precio_centavos <= 0
       OR v_sesion.capacidad <= 0
       OR v_sesion.reservados <> 0
       OR v_sesion.vendidos <> 0
    THEN

        RAISE EXCEPTION
            USING ERRCODE = '22023',
            MESSAGE = 'Sesion no disponible para publicacion';

    END IF;


    -- Publicar el tour cuando sea necesario.

    IF v_estado_tour = 'borrador' THEN

        UPDATE public.tours
        SET estado = 'publicado'
        WHERE id = v_tour_id;

        INSERT INTO public.auditoria_administrativa (
            actor_id,
            accion,
            recurso,
            recurso_id
        )
        VALUES (
            auth.uid(),
            'publicar_tour',
            'tour',
            v_tour_id
        );

    END IF;


    -- Programar exclusivamente la sesion seleccionada.

    UPDATE public.sesiones_tour
    SET estado = 'programada'
    WHERE id = p_sesion_id;


    INSERT INTO public.auditoria_administrativa (
        actor_id,
        accion,
        recurso,
        recurso_id
    )
    VALUES (
        auth.uid(),
        'publicar_sesion',
        'sesion_tour',
        p_sesion_id
    );

    RETURN p_sesion_id;

END;

$function$;


REVOKE ALL ON FUNCTION public.publicar_sesion_admin(uuid)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.publicar_sesion_admin(uuid)
TO authenticated;


COMMENT ON FUNCTION public.publicar_sesion_admin(uuid) IS
'Publica una sesion valida y su tour de forma atomica cuando es necesario.';

COMMIT;
