BEGIN;

CREATE FUNCTION public.listar_tours_admin()
RETURNS TABLE (

    id uuid,
    slug text,
    nombre_es text,
    nombre_en text,
    zona text,
    paradas integer,
    estado text,
    sesiones jsonb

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
        t.zona,
        t.paradas,
        t.estado,

        COALESCE(

            (
                SELECT jsonb_agg(

                    jsonb_build_object(
                        'id', s.id,
                        'fecha_inicio', s.fecha_inicio,
                        'fecha_fin', s.fecha_fin,
                        'ventas_desde', s.ventas_desde,
                        'ventas_hasta', s.ventas_hasta,
                        'precio_centavos', s.precio_centavos,
                        'capacidad', s.capacidad,
                        'reservados', s.reservados,
                        'vendidos', s.vendidos,
                        'disponibles', s.disponibles,
                        'entrega_merch_habilitada',
                            s.entrega_merch_habilitada,
                        'estado', s.estado
                    )

                    ORDER BY s.fecha_inicio, s.id

                )
                FROM public.sesiones_tour s
                WHERE s.tour_id = t.id
            ),

            '[]'::jsonb

        )

    FROM public.tours t
    ORDER BY t.fecha_creacion DESC, t.id;

END;

$function$;


REVOKE ALL ON FUNCTION public.listar_tours_admin()
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.listar_tours_admin()
TO authenticated;


COMMENT ON FUNCTION public.listar_tours_admin() IS
'Consulta protegida de tours y sesiones para administradores activos.';

COMMIT;
