
BEGIN;

CREATE FUNCTION public.obtener_resumen_admin()
RETURNS TABLE (

    productos bigint,
    tours bigint,
    sesiones bigint,
    pedidos_confirmados_prueba bigint,
    boletos_emitidos bigint,
    asistencias bigint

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

        (
            SELECT count(*)
            FROM public.productos
        ),

        (
            SELECT count(*)
            FROM public.tours
        ),

        (
            SELECT count(*)
            FROM public.sesiones_tour
        ),

        (
            SELECT count(*)
            FROM public.pedidos p
            WHERE p.estado = 'confirmado_prueba'
        ),

        (
            SELECT count(*)
            FROM public.boletos_tour_prueba
        ),

        (
            SELECT count(*)
            FROM public.boletos_tour_prueba b
            WHERE b.estado = 'usado'
        );

END;

$function$;


REVOKE ALL ON FUNCTION public.obtener_resumen_admin()
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.obtener_resumen_admin()
TO authenticated;


COMMENT ON FUNCTION public.obtener_resumen_admin() IS
'Resumen comercial de prueba accesible exclusivamente por administradores activos.';

COMMIT;
