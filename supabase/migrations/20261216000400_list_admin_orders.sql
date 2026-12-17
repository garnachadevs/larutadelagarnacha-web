BEGIN;

-- Consulta administrativa de solo lectura. No se confunde el estado de
-- reserva con el estado del proveedor de pagos ni se exponen datos de envio.
CREATE FUNCTION public.listar_pedidos_admin(
    p_limite integer DEFAULT 25,
    p_desplazamiento integer DEFAULT 0,
    p_estado text DEFAULT NULL,
    p_tipo text DEFAULT NULL,
    p_metodo text DEFAULT NULL,
    p_pedido_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_resultado jsonb;
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE = '42501',
            MESSAGE = 'Acceso administrativo requerido';
    END IF;

    IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100
       OR p_desplazamiento IS NULL OR p_desplazamiento NOT BETWEEN 0 AND 1000000
       OR (p_estado IS NOT NULL AND p_estado NOT IN (
           'reservado', 'cancelado', 'expirado', 'confirmado_prueba'))
       OR (p_tipo IS NOT NULL AND p_tipo NOT IN (
           'producto', 'tour', 'mixto', 'sin_items'))
       OR (p_metodo IS NOT NULL AND p_metodo NOT IN (
           'domicilio', 'sin_envio', 'recogida_tour', 'sin_registro'))
    THEN
        RAISE EXCEPTION USING ERRCODE = '22023',
            MESSAGE = 'Filtros o paginacion invalidos';
    END IF;

    -- La misma instantanea produce el total y la pagina; el conteo sigue
    -- disponible aun cuando el resultado de la pagina este vacio.
    WITH coincidencias AS MATERIALIZED (
        SELECT p.id, p.fecha_creacion
        FROM public.pedidos p
        LEFT JOIN public.pedido_entregas e ON e.pedido_id = p.id
        WHERE (p_pedido_id IS NULL OR p.id = p_pedido_id)
          AND (p_estado IS NULL OR p.estado = p_estado)
          AND (p_metodo IS NULL OR COALESCE(e.metodo, 'sin_registro') = p_metodo)
          AND (
              p_tipo IS NULL
              OR (
                  (p_tipo IN ('producto', 'mixto')) =
                  (EXISTS (SELECT 1 FROM public.pedido_items i
                           WHERE i.pedido_id = p.id AND i.tipo = 'producto'))
                  AND
                  (p_tipo IN ('tour', 'mixto')) =
                  (EXISTS (SELECT 1 FROM public.pedido_items i
                           WHERE i.pedido_id = p.id AND i.tipo = 'tour'))
              )
          )
    ),
    pagina AS (
        SELECT c.id, c.fecha_creacion
        FROM coincidencias c
        ORDER BY c.fecha_creacion DESC, c.id ASC
        LIMIT p_limite OFFSET p_desplazamiento
    ),
    filas AS (
        SELECT p.id, p.fecha_creacion,
            jsonb_build_object(
                'id', p.id,
                'estado', p.estado,
                'moneda', p.moneda,
                'fecha_creacion', p.fecha_creacion,
                'fecha_expiracion', p.fecha_expiracion,
                'fecha_cierre', p.fecha_cierre,
                'reserva_vencida_sin_liberar',
                    p.estado = 'reservado' AND p.fecha_expiracion <= statement_timestamp(),
                'tipo', CASE
                    WHEN i.productos > 0 AND i.lugares > 0 THEN 'mixto'
                    WHEN i.productos > 0 THEN 'producto'
                    WHEN i.lugares > 0 THEN 'tour'
                    ELSE 'sin_items'
                END,
                'lineas', i.lineas,
                'unidades_producto', i.productos,
                'lugares_tour', i.lugares,
                'metodo_entrega', COALESCE(e.metodo, 'sin_registro'),
                'subtotal_centavos', p.subtotal_centavos,
                'costo_envio_centavos', e.costo_envio_centavos,
                'total_centavos', e.total_centavos
            ) AS resumen
        FROM pagina c
        JOIN public.pedidos p ON p.id = c.id
        LEFT JOIN public.pedido_entregas e ON e.pedido_id = p.id
        CROSS JOIN LATERAL (
            SELECT count(*) AS lineas,
                   COALESCE(sum(pi.cantidad) FILTER (WHERE pi.tipo = 'producto'), 0) AS productos,
                   COALESCE(sum(pi.cantidad) FILTER (WHERE pi.tipo = 'tour'), 0) AS lugares
            FROM public.pedido_items pi
            WHERE pi.pedido_id = p.id
        ) i
    )
    SELECT jsonb_build_object(
        'total', (SELECT count(*) FROM coincidencias),
        'limite', p_limite,
        'desplazamiento', p_desplazamiento,
        'pedidos', COALESCE(
            (SELECT jsonb_agg(f.resumen ORDER BY f.fecha_creacion DESC, f.id ASC)
             FROM filas f), '[]'::jsonb)
    )
    INTO STRICT v_resultado;

    RETURN v_resultado;
END;
$function$;

REVOKE ALL ON FUNCTION public.listar_pedidos_admin(integer, integer, text, text, text, uuid)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.listar_pedidos_admin(integer, integer, text, text, text, uuid)
TO authenticated;

COMMENT ON FUNCTION public.listar_pedidos_admin(integer, integer, text, text, text, uuid) IS
'Listado administrativo de pedidos de solo lectura; sin datos personales, referencias de pago, direcciones ni codigos QR. Total de entrega historico, nulo si no registrado.';

COMMIT;
