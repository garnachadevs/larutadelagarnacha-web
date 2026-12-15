
BEGIN;

CREATE TABLE public.conflictos_pago_prueba (
    pago_id uuid NOT NULL
        REFERENCES public.pagos(id)
        ON DELETE RESTRICT,

    version_proveedor timestamptz NOT NULL
        CHECK (isfinite(version_proveedor)),

    fecha_deteccion timestamptz NOT NULL
        DEFAULT clock_timestamp(),

    PRIMARY KEY (pago_id, version_proveedor)
);

ALTER TABLE public.conflictos_pago_prueba
    ENABLE ROW LEVEL SECURITY;

REVOKE ALL
ON TABLE public.conflictos_pago_prueba
FROM PUBLIC, anon, authenticated, service_role;

COMMENT ON TABLE public.conflictos_pago_prueba IS
    'Versiones de pagos de prueba con observaciones contradictorias. No constituyen evidencias de pago.';

CREATE OR REPLACE FUNCTION
public.registrar_pago_con_evidencia_prueba(
    p_referencia text,
    p_id_pago text,
    p_cuenta text,
    p_monto bigint,
    p_moneda text,
    p_estado text,
    p_detalle text,
    p_live_mode boolean,
    p_actualizado timestamptz,
    p_aprobado timestamptz,
    p_vendedor_verificado text,
    p_comprador_observado text,
    p_origen text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$

DECLARE
    v_config public.cuentas_pago_prueba%ROWTYPE;
    v_intento public.intentos_pago%ROWTYPE;
    v_pago public.pagos%ROWTYPE;
    v_registro jsonb;
    v_valida boolean;
    v_invalidada boolean;

BEGIN

    IF p_origen IS NULL
       OR p_origen NOT IN (
           'consulta','webhook','conciliacion'
       )
       OR (
           p_vendedor_verificado IS NOT NULL
           AND p_vendedor_verificado !~ '^[0-9]{1,30}$'
       )
       OR (
           p_comprador_observado IS NOT NULL
           AND p_comprador_observado !~ '^[0-9]{1,30}$'
       )
    THEN
        RAISE EXCEPTION 'EVIDENCIA_INVALIDA';
    END IF;

    SELECT * INTO STRICT v_config
    FROM public.cuentas_pago_prueba
    WHERE unica
    FOR SHARE;

    -- Mantener el bloqueo del intento fuera del
    -- subbloque que captura las contradicciones.

    PERFORM 1
    FROM public.intentos_pago
    WHERE referencia_externa = p_referencia
    FOR UPDATE;

    BEGIN

        v_registro := public.registrar_pago_observado(
            p_referencia,
            p_id_pago,
            p_cuenta,
            p_monto,
            p_moneda,
            p_estado,
            p_detalle,
            p_live_mode,
            p_actualizado,
            p_aprobado
        );

    EXCEPTION WHEN raise_exception THEN

        IF SQLERRM <> 'OBSERVACION_CONFLICTIVA' THEN
            RAISE;
        END IF;

        SELECT * INTO STRICT v_intento
        FROM public.intentos_pago
        WHERE referencia_externa = p_referencia
        FOR UPDATE;

        SELECT * INTO STRICT v_pago
        FROM public.pagos
        WHERE modo = v_intento.modo
          AND id_pago_proveedor = p_id_pago
          AND intento_id = v_intento.id
        FOR UPDATE;

        -- Conservar el conflicto aunque no exista
        -- una evidencia financiera previa.

        INSERT INTO public.conflictos_pago_prueba (
            pago_id,
            version_proveedor
        )
        VALUES (
            v_pago.id,
            p_actualizado
        )
        ON CONFLICT (
            pago_id,
            version_proveedor
        ) DO NOTHING;

        -- Invalidar cualquier evidencia existente
        -- para exactamente esa version.

        UPDATE public.evidencias_pago_prueba
        SET invalidada = true
        WHERE pago_id = v_pago.id
          AND version_proveedor = p_actualizado;

        RETURN jsonb_build_object(
            'id', v_pago.id,
            'resultado', 'conflicto',
            'estado_proveedor', v_pago.estado_proveedor,
            'estado_aplicacion', v_pago.estado_aplicacion,
            'importe_coincide',
                v_pago.monto_observado_centavos =
                v_intento.monto_esperado_centavos,
            'moneda_coincide',
                v_pago.moneda_observada = v_intento.moneda,
            'cuenta_coincide',
                v_pago.id_cuenta_observada =
                v_intento.id_cuenta_proveedor,
            'evidencia', 'revision'
        );

    END;

    IF v_registro->>'resultado' = 'antiguo' THEN
        RETURN v_registro ||
            jsonb_build_object(
                'evidencia','version_antigua'
            );
    END IF;

    SELECT * INTO STRICT v_pago
    FROM public.pagos
    WHERE id = (v_registro->>'id')::uuid;

    SELECT * INTO STRICT v_intento
    FROM public.intentos_pago
    WHERE id = v_pago.intento_id;

    -- Una version contradictoria nunca puede
    -- generar posteriormente una evidencia valida.

    IF EXISTS (
        SELECT 1
        FROM public.conflictos_pago_prueba
        WHERE pago_id = v_pago.id
          AND version_proveedor = p_actualizado
    ) THEN

        UPDATE public.evidencias_pago_prueba
        SET invalidada = true
        WHERE pago_id = v_pago.id
          AND version_proveedor = p_actualizado;

        RETURN v_registro ||
            jsonb_build_object('evidencia','revision');

    END IF;

    -- Conservar las validaciones financieras originales.

    v_valida := coalesce(

        v_intento.modo = 'prueba'
        AND v_pago.modo = 'prueba'

        AND v_intento.estado_preferencia = 'lista'

        AND p_vendedor_verificado = v_config.vendedor_id
        AND p_comprador_observado = v_config.comprador_id

        AND v_pago.id_cuenta_observada =
            v_config.vendedor_id

        AND v_intento.id_cuenta_proveedor =
            v_config.vendedor_id

        AND v_pago.referencia_observada =
            v_intento.referencia_externa

        AND v_pago.monto_observado_centavos =
            v_intento.monto_esperado_centavos

        AND v_pago.moneda_observada = 'MXN'
        AND v_intento.moneda = 'MXN'

        AND v_pago.estado_proveedor = 'approved'
        AND v_pago.detalle_proveedor = 'accredited'

        AND v_pago.live_mode_proveedor IS NOT NULL

        AND v_pago.fecha_actualizacion_proveedor =
            p_actualizado

        AND v_pago.fecha_aprobacion_proveedor >=
            v_intento.fecha_creacion

        AND v_pago.fecha_aprobacion_proveedor <=
            p_actualizado

        AND p_actualizado <= clock_timestamp(),

        false
    );

    IF NOT v_valida THEN

        UPDATE public.evidencias_pago_prueba
        SET invalidada = true
        WHERE pago_id = v_pago.id
          AND version_proveedor = p_actualizado;

        RETURN v_registro ||
            jsonb_build_object('evidencia','revision');

    END IF;

    INSERT INTO public.evidencias_pago_prueba (
        pago_id,
        version_proveedor,
        vendedor_id,
        comprador_id,
        origen
    )
    VALUES (
        v_pago.id,
        p_actualizado,
        v_config.vendedor_id,
        v_config.comprador_id,
        p_origen
    )
    ON CONFLICT (
        pago_id,
        version_proveedor
    ) DO UPDATE
    SET fecha_verificacion = clock_timestamp(),
        origen = EXCLUDED.origen,
        invalidada =
            public.evidencias_pago_prueba.invalidada

            OR public.evidencias_pago_prueba.vendedor_id
                <> EXCLUDED.vendedor_id

            OR public.evidencias_pago_prueba.comprador_id
                <> EXCLUDED.comprador_id

    RETURNING invalidada INTO v_invalidada;

    RETURN v_registro ||
        jsonb_build_object(
            'evidencia',
            CASE
                WHEN v_invalidada THEN 'revision'
                ELSE 'registrada'
            END
        );

END;

$function$;

ALTER FUNCTION public.registrar_pago_con_evidencia_prueba(
    text,text,text,bigint,text,text,text,boolean,
    timestamptz,timestamptz,text,text,text
) OWNER TO postgres;

REVOKE ALL ON FUNCTION
public.registrar_pago_con_evidencia_prueba(
    text,text,text,bigint,text,text,text,boolean,
    timestamptz,timestamptz,text,text,text
)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
public.registrar_pago_con_evidencia_prueba(
    text,text,text,bigint,text,text,text,boolean,
    timestamptz,timestamptz,text,text,text
)
TO service_role;

COMMIT;

