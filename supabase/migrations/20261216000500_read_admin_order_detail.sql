BEGIN;

-- Consulta de una sola orden. Las partidas se leen desde la instantanea
-- historica del pedido, nunca desde precios, nombres o sesiones vigentes.
CREATE FUNCTION public.obtener_pedido_admin(p_pedido_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_resumen jsonb;
    v_partidas jsonb;
    v_entrega jsonb;
    v_subtotal_partidas numeric;
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501',
            MESSAGE='Acceso administrativo requerido';
    END IF;

    IF p_pedido_id IS NULL THEN
        RAISE EXCEPTION USING ERRCODE='22023',
            MESSAGE='Identificador de pedido requerido';
    END IF;

    -- Reutilizar el contrato administrativo ya validado para el resumen.
    -- Las lecturas STABLE usan la instantanea del mismo comando.
    v_resumen := public.listar_pedidos_admin(
        1,0,NULL,NULL,NULL,p_pedido_id
    )->'pedidos'->0;

    IF v_resumen IS NULL THEN
        RETURN NULL;
    END IF;

    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'id', i.id,
            'tipo', i.tipo,
            'nombre_es', i.nombre_es,
            'nombre_en', i.nombre_en,
            'sku', i.sku,
            'talla', i.talla,
            'color', i.color,
            'cantidad', i.cantidad,
            'precio_unitario_centavos', i.precio_unitario_centavos,
            'subtotal_centavos', i.subtotal_centavos,
            'fecha_inicio_tour', i.fecha_inicio_tour,
            'fecha_fin_tour', i.fecha_fin_tour,
            'recogida_en_esta_sesion', i.tipo='tour' AND EXISTS (
                SELECT 1 FROM public.pedido_entregas e
                WHERE e.pedido_id=i.pedido_id
                  AND e.metodo='recogida_tour'
                  AND e.sesion_recogida_id=i.sesion_tour_id
            )
        ) ORDER BY i.tipo,i.id
    ),'[]'::jsonb),
    CASE WHEN count(*)>0 AND count(*)=count(i.subtotal_centavos)
        THEN sum(i.subtotal_centavos) ELSE NULL END
    INTO v_partidas,v_subtotal_partidas
    FROM public.pedido_items i
    WHERE i.pedido_id=p_pedido_id;

    -- Los importes proceden de la entrega historica. Sin registro significa
    -- desconocido: no se consulta la configuracion de envio actual.
    SELECT jsonb_build_object(
        'metodo', e.metodo,
        'subtotal_mercancia_centavos', e.subtotal_mercancia_centavos,
        'subtotal_pedido_centavos', e.subtotal_pedido_centavos,
        'tarifa_aplicada_centavos', e.tarifa_aplicada_centavos,
        'umbral_aplicado_centavos', e.umbral_aplicado_centavos,
        'envio_gratis_habilitado', e.envio_gratis_habilitado,
        'costo_envio_centavos', e.costo_envio_centavos,
        'total_centavos', e.total_centavos,
        'fecha_creacion', e.fecha_creacion
    )
    INTO v_entrega
    FROM public.pedido_entregas e
    WHERE e.pedido_id=p_pedido_id;

    RETURN jsonb_build_object(
        'pedido', v_resumen,
        'partidas', v_partidas,
        'entrega', v_entrega,
        'subtotal_partidas_centavos', v_subtotal_partidas,
        'subtotal_coincide', CASE WHEN v_subtotal_partidas IS NULL
            THEN NULL ELSE v_subtotal_partidas=(v_resumen->>'subtotal_centavos')::numeric END
    );
END;
$function$;

REVOKE ALL ON FUNCTION public.obtener_pedido_admin(uuid)
FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.obtener_pedido_admin(uuid)
TO authenticated;

COMMENT ON FUNCTION public.obtener_pedido_admin(uuid) IS
'Detalle administrativo de solo lectura con partidas e importes historicos. Devuelve NULL si no existe. No devuelve direcciones, datos de clientes, datos de pagos ni codigos QR.';

COMMIT;
