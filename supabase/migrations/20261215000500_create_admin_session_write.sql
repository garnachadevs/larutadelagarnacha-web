BEGIN;

CREATE FUNCTION public.crear_sesion_tour_admin(

    p_tour_id uuid,
    p_inicio_local timestamp without time zone,
    p_fin_local timestamp without time zone,
    p_ventas_desde_local timestamp without time zone,
    p_ventas_hasta_local timestamp without time zone,
    p_precio_centavos integer,
    p_capacidad integer,
    p_entrega_merch_habilitada boolean

)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$

DECLARE

    v_id uuid;
    v_estado_tour text;

    v_inicio timestamptz :=
        p_inicio_local AT TIME ZONE 'America/Mexico_City';

    v_fin timestamptz :=
        p_fin_local AT TIME ZONE 'America/Mexico_City';

    v_ventas_desde timestamptz :=
        p_ventas_desde_local AT TIME ZONE 'America/Mexico_City';

    v_ventas_hasta timestamptz :=
        p_ventas_hasta_local AT TIME ZONE 'America/Mexico_City';

BEGIN

    IF public.es_administrador_panel() IS DISTINCT FROM true THEN

        RAISE EXCEPTION
            USING ERRCODE = '42501',
            MESSAGE = 'Acceso administrativo requerido';

    END IF;


    IF p_tour_id IS NULL
       OR v_inicio IS NULL
       OR v_fin IS NULL
       OR v_ventas_desde IS NULL
       OR v_ventas_hasta IS NULL
       OR NOT isfinite(v_inicio)
       OR NOT isfinite(v_fin)
       OR NOT isfinite(v_ventas_desde)
       OR NOT isfinite(v_ventas_hasta)
       OR v_inicio <= clock_timestamp()
       OR v_fin <= v_inicio
       OR v_ventas_desde >= v_ventas_hasta
       OR v_ventas_hasta > v_inicio
       OR v_ventas_hasta <= clock_timestamp()
       OR p_precio_centavos IS NULL
       OR p_precio_centavos <= 0
       OR p_capacidad IS NULL
       OR p_capacidad <= 0
       OR p_entrega_merch_habilitada IS NULL
    THEN

        RAISE EXCEPTION
            USING ERRCODE = '22023',
            MESSAGE = 'Datos de sesion invalidos';

    END IF;


    SELECT t.estado
    INTO v_estado_tour
    FROM public.tours t
    WHERE t.id = p_tour_id
    FOR UPDATE;

    IF NOT FOUND OR v_estado_tour = 'archivado' THEN

        RAISE EXCEPTION
            USING ERRCODE = '22023',
            MESSAGE = 'Tour no disponible para crear sesiones';

    END IF;


    IF EXISTS (

        SELECT 1
        FROM public.sesiones_tour s
        WHERE s.tour_id = p_tour_id
          AND s.fecha_inicio = v_inicio
          AND s.estado IN ('borrador', 'programada')

    ) THEN

        RAISE EXCEPTION
            USING ERRCODE = '23505',
            MESSAGE = 'Ya existe una sesion con ese inicio';

    END IF;


    INSERT INTO public.sesiones_tour (

        tour_id,
        fecha_inicio,
        fecha_fin,
        ventas_desde,
        ventas_hasta,
        precio_centavos,
        capacidad,
        reservados,
        vendidos,
        entrega_merch_habilitada,
        estado

    )
    VALUES (

        p_tour_id,
        v_inicio,
        v_fin,
        v_ventas_desde,
        v_ventas_hasta,
        p_precio_centavos,
        p_capacidad,
        0,
        0,
        p_entrega_merch_habilitada,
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
        'crear_sesion',
        'sesion_tour',
        v_id

    );

    RETURN v_id;

END;

$function$;


REVOKE ALL ON FUNCTION public.crear_sesion_tour_admin(
    uuid,
    timestamp without time zone,
    timestamp without time zone,
    timestamp without time zone,
    timestamp without time zone,
    integer,
    integer,
    boolean
)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.crear_sesion_tour_admin(
    uuid,
    timestamp without time zone,
    timestamp without time zone,
    timestamp without time zone,
    timestamp without time zone,
    integer,
    integer,
    boolean
)
TO authenticated;


COMMENT ON FUNCTION public.crear_sesion_tour_admin(
    uuid,
    timestamp without time zone,
    timestamp without time zone,
    timestamp without time zone,
    timestamp without time zone,
    integer,
    integer,
    boolean
) IS
'Crea sesiones en borrador con horario de Ciudad de Mexico y registro de auditoria.';

COMMIT;
