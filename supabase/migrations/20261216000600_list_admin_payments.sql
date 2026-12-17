BEGIN;

-- Una fila por pago observado; si un intento no tiene observaciones, se
-- conserva una fila con pago=NULL. Los estados se consultan, no se aplican.
CREATE FUNCTION public.listar_pagos_admin(
    p_limite integer DEFAULT 25,
    p_desplazamiento integer DEFAULT 0,
    p_preferencia text DEFAULT NULL,
    p_aplicacion text DEFAULT NULL,
    p_estado_proveedor text DEFAULT NULL,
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
        RAISE EXCEPTION USING ERRCODE='42501',
            MESSAGE='Acceso administrativo requerido';
    END IF;

    IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100
       OR p_desplazamiento IS NULL OR p_desplazamiento NOT BETWEEN 0 AND 1000000
       OR (p_preferencia IS NOT NULL AND p_preferencia NOT IN ('creando','lista','incierta','fallida'))
       OR (p_aplicacion IS NOT NULL AND p_aplicacion NOT IN ('sin_observaciones','sin_aplicar','aplicado_prueba'))
       OR (p_estado_proveedor IS NOT NULL AND p_estado_proveedor !~ '^[a-z_]{1,60}$')
    THEN
        RAISE EXCEPTION USING ERRCODE='22023',
            MESSAGE='Filtros o paginacion invalidos';
    END IF;

    WITH coincidencias AS MATERIALIZED (
        SELECT i.id AS intento_id, g.id AS pago_id,
               COALESCE(g.fecha_ultima_observacion,i.fecha_actualizacion) AS fecha_orden
        FROM public.intentos_pago i
        LEFT JOIN public.pagos g ON g.intento_id=i.id AND g.modo=i.modo
        WHERE (p_pedido_id IS NULL OR i.pedido_id=p_pedido_id)
          AND (p_preferencia IS NULL OR i.estado_preferencia=p_preferencia)
          AND (p_aplicacion IS NULL OR COALESCE(g.estado_aplicacion,'sin_observaciones')=p_aplicacion)
          AND (p_estado_proveedor IS NULL OR g.estado_proveedor=p_estado_proveedor)
    ),
    pagina AS (
        SELECT c.intento_id,c.pago_id,c.fecha_orden
        FROM coincidencias c
        ORDER BY c.fecha_orden DESC,c.intento_id ASC,c.pago_id ASC NULLS LAST
        LIMIT p_limite OFFSET p_desplazamiento
    ),
    filas AS (
        SELECT c.intento_id,c.pago_id,c.fecha_orden,
            jsonb_build_object(
                'intento_id', i.id,
                'pedido_id', i.pedido_id,
                'estado_pedido', p.estado,
                'proveedor', i.proveedor,
                'modo', i.modo,
                'estado_preferencia', i.estado_preferencia,
                'monto_esperado_centavos', i.monto_esperado_centavos,
                'moneda_esperada', i.moneda,
                'fecha_creacion_intento', i.fecha_creacion,
                'fecha_actualizacion_intento', i.fecha_actualizacion,
                'pago', CASE WHEN g.id IS NULL THEN NULL ELSE jsonb_build_object(
                    'id', g.id,
                    'estado_proveedor', g.estado_proveedor,
                    'estado_aplicacion', g.estado_aplicacion,
                    'monto_observado_centavos', g.monto_observado_centavos,
                    'moneda_observada', g.moneda_observada,
                    'live_mode_proveedor', g.live_mode_proveedor,
                    'fecha_actualizacion_proveedor', g.fecha_actualizacion_proveedor,
                    'fecha_aprobacion_proveedor', g.fecha_aprobacion_proveedor,
                    'fecha_primera_observacion', g.fecha_primera_observacion,
                    'fecha_ultima_observacion', g.fecha_ultima_observacion,
                    'monto_coincide', g.monto_observado_centavos=i.monto_esperado_centavos,
                    'moneda_coincide', g.moneda_observada=i.moneda,
                    'cuenta_coincide', g.id_cuenta_observada=i.id_cuenta_proveedor,
                    'referencia_coincide', CASE WHEN i.referencia_externa IS NULL THEN NULL
                        ELSE g.referencia_observada=i.referencia_externa END,
                    'evidencia_version', CASE WHEN ev.pago_id IS NULL THEN 'ausente'
                        WHEN ev.invalidada THEN 'invalidada' ELSE 'registrada' END,
                    'conflicto_version', EXISTS (
                        SELECT 1 FROM public.conflictos_pago_prueba co
                        WHERE co.pago_id=g.id AND co.version_proveedor=g.fecha_actualizacion_proveedor
                    ),
                    'evidencia_anterior', EXISTS (
                        SELECT 1 FROM public.evidencias_pago_prueba ea
                        WHERE ea.pago_id=g.id AND ea.version_proveedor<g.fecha_actualizacion_proveedor
                    ),
                    'conflicto_anterior', EXISTS (
                        SELECT 1 FROM public.conflictos_pago_prueba ca
                        WHERE ca.pago_id=g.id AND ca.version_proveedor<g.fecha_actualizacion_proveedor
                    )
                ) END
            ) AS resumen
        FROM pagina c
        JOIN public.intentos_pago i ON i.id=c.intento_id
        JOIN public.pedidos p ON p.id=i.pedido_id
        LEFT JOIN public.pagos g ON g.id=c.pago_id AND g.intento_id=i.id AND g.modo=i.modo
        LEFT JOIN public.evidencias_pago_prueba ev ON ev.pago_id=g.id
            AND ev.version_proveedor=g.fecha_actualizacion_proveedor
    )
    SELECT jsonb_build_object(
        'total',(SELECT count(*) FROM coincidencias),
        'limite',p_limite,
        'desplazamiento',p_desplazamiento,
        'registros',COALESCE(
            (SELECT jsonb_agg(f.resumen ORDER BY f.fecha_orden DESC,f.intento_id ASC,f.pago_id ASC NULLS LAST)
             FROM filas f),'[]'::jsonb)
    )
    INTO STRICT v_resultado;

    RETURN v_resultado;
END;
$function$;

REVOKE ALL ON FUNCTION public.listar_pagos_admin(integer,integer,text,text,text,uuid)
FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.listar_pagos_admin(integer,integer,text,text,text,uuid)
TO authenticated;

COMMENT ON FUNCTION public.listar_pagos_admin(integer,integer,text,text,text,uuid) IS
'Consulta administrativa de intentos y observaciones de pago de prueba. Sin modificar estados, sumar ingresos ni exponer cuentas, referencias, identificadores externos o evidencias personales.';

COMMIT;
