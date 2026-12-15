
BEGIN;

-- =====================================================
-- CASOS DE CONCILIACION FINANCIERA
-- =====================================================

CREATE TABLE public.casos_conciliacion (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

    pago_id uuid NOT NULL
        REFERENCES public.pagos(id)
        ON DELETE RESTRICT,

    version_proveedor timestamptz NOT NULL
        CHECK (isfinite(version_proveedor)),

    motivo text NOT NULL CHECK (
        motivo IN (
            'conflicto_version',
            'evidencia_invalidada',
            'evidencia_faltante',
            'importe_incorrecto',
            'moneda_incorrecta',
            'cuenta_incorrecta',
            'datos_pago_invalidos',
            'reserva_cerrada',
            'pago_adicional',
            'pagos_multiples',
            'otro_pago_no_terminal',
            'reembolso_observado',
            'contracargo_observado',
            'estado_posterior_no_aprobado'
        )
    ),

    estado text NOT NULL DEFAULT 'pendiente'
        CHECK (
            estado IN (
                'pendiente',
                'en_revision',
                'resuelto',
                'reabierto'
            )
        ),

    contexto jsonb NOT NULL
        CHECK (jsonb_typeof(contexto) = 'object'),

    fecha_deteccion timestamptz NOT NULL
        DEFAULT clock_timestamp(),

    fecha_actualizacion timestamptz NOT NULL
        DEFAULT clock_timestamp(),

    UNIQUE (pago_id,motivo,version_proveedor)
);

CREATE INDEX casos_conciliacion_pendientes_idx
ON public.casos_conciliacion(fecha_deteccion,id)
WHERE estado <> 'resuelto';

ALTER TABLE public.casos_conciliacion
ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.casos_conciliacion
FROM PUBLIC,anon,authenticated,service_role;


-- =====================================================
-- HISTORIAL DE CONCILIACION
-- =====================================================

CREATE TABLE public.eventos_conciliacion (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

    caso_id uuid NOT NULL
        REFERENCES public.casos_conciliacion(id)
        ON DELETE RESTRICT,

    accion text NOT NULL
        CHECK (
            accion IN ('detectado','cambio_estado')
        ),

    estado_anterior text CHECK (
        estado_anterior IN (
            'pendiente',
            'en_revision',
            'resuelto',
            'reabierto'
        )
    ),

    estado_nuevo text NOT NULL CHECK (
        estado_nuevo IN (
            'pendiente',
            'en_revision',
            'resuelto',
            'reabierto'
        )
    ),

    actor text NOT NULL
        CHECK (
            char_length(actor) BETWEEN 1 AND 128
        ),

    nota text NOT NULL
        CHECK (
            char_length(btrim(nota)) BETWEEN 1 AND 1000
        ),

    fecha_creacion timestamptz NOT NULL
        DEFAULT clock_timestamp(),

    CHECK (
        (
            accion = 'detectado'
            AND estado_anterior IS NULL
            AND estado_nuevo = 'pendiente'
        )
        OR
        (
            accion = 'cambio_estado'
            AND estado_anterior IS NOT NULL
            AND estado_anterior <> estado_nuevo
        )
    )
);

CREATE INDEX eventos_conciliacion_caso_idx
ON public.eventos_conciliacion(
    caso_id,fecha_creacion,id
);

ALTER TABLE public.eventos_conciliacion
ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.eventos_conciliacion
FROM PUBLIC,anon,authenticated,service_role;


-- =====================================================
-- DETECTOR DE INCIDENCIAS
-- Ejecutar en una transaccion independiente.
-- Orden de bloqueos: pedido -> intento.
-- No modifica las operaciones comerciales.
-- =====================================================

CREATE FUNCTION public.detectar_conciliacion_prueba(
    p_intento_id uuid
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$

DECLARE

    v_pedido_id uuid;
    v_pedido public.pedidos%ROWTYPE;
    v_intento public.intentos_pago%ROWTYPE;
    v_ahora timestamptz;
    v_total integer;

BEGIN

    IF p_intento_id IS NULL THEN
        RAISE EXCEPTION 'INTENTO_INVALIDO';
    END IF;

    SELECT pedido_id INTO v_pedido_id
    FROM public.intentos_pago
    WHERE id = p_intento_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'INTENTO_INEXISTENTE';
    END IF;

    SELECT * INTO STRICT v_pedido
    FROM public.pedidos
    WHERE id = v_pedido_id
    FOR UPDATE;

    SELECT * INTO STRICT v_intento
    FROM public.intentos_pago
    WHERE id = p_intento_id
    FOR UPDATE;

    IF v_intento.pedido_id <> v_pedido.id
       OR v_intento.modo <> 'prueba'
    THEN
        RAISE EXCEPTION 'INTENTO_INVALIDO';
    END IF;

    v_ahora := clock_timestamp();

    WITH base AS (

        SELECT
            p.*,
            e.pago_id AS evidencia_id,

            c.pago_id AS pago_confirmado,

            (
                SELECT count(*)
                FROM public.pagos otro
                WHERE otro.intento_id = p_intento_id
                  AND otro.estado_proveedor = 'approved'
            ) AS aprobados,

            EXISTS (
                SELECT 1 FROM public.pagos otro
                WHERE otro.intento_id = p_intento_id
                  AND otro.id <> p.id
                  AND otro.estado_proveedor
                      NOT IN ('rejected','cancelled')
            ) AS otro_no_terminal,

            jsonb_build_object(
                'estado_proveedor',
                    p.estado_proveedor,
                'estado_aplicacion',
                    p.estado_aplicacion,
                'monto_observado_centavos',
                    p.monto_observado_centavos,
                'monto_esperado_centavos',
                    v_intento.monto_esperado_centavos,
                'moneda_observada',
                    p.moneda_observada,
                'estado_pedido',
                    v_pedido.estado,
                'fecha_expiracion',
                    v_pedido.fecha_expiracion,
                'fecha_aprobacion_proveedor',
                    p.fecha_aprobacion_proveedor
            ) AS contexto_caso

        FROM public.pagos p

        LEFT JOIN public.evidencias_pago_prueba e
          ON e.pago_id = p.id
         AND e.version_proveedor =
             p.fecha_actualizacion_proveedor

        LEFT JOIN public.confirmaciones_prueba c
          ON c.pedido_id = v_pedido.id

        WHERE p.intento_id = p_intento_id
          AND p.modo = 'prueba'

    ),

    candidatos AS (

        SELECT
            b.id AS pago_id,
            b.fecha_actualizacion_proveedor
                AS version_proveedor,
            m.motivo,
            b.contexto_caso AS contexto

        FROM base b

        CROSS JOIN LATERAL (

            VALUES

            (
                'evidencia_faltante',
                b.estado_proveedor = 'approved'
                AND b.evidencia_id IS NULL
            ),

            (
                'importe_incorrecto',
                b.estado_proveedor = 'approved'
                AND b.monto_observado_centavos
                    <> v_intento.monto_esperado_centavos
            ),

            (
                'moneda_incorrecta',
                b.estado_proveedor = 'approved'
                AND b.moneda_observada
                    <> v_intento.moneda
            ),

            (
                'cuenta_incorrecta',
                b.estado_proveedor = 'approved'
                AND b.id_cuenta_observada
                    <> v_intento.id_cuenta_proveedor
            ),

            (
                'datos_pago_invalidos',
                b.estado_proveedor = 'approved'
                AND (
                    v_intento.estado_preferencia <> 'lista'
                    OR b.detalle_proveedor
                        IS DISTINCT FROM 'accredited'
                    OR b.live_mode_proveedor IS NULL
                    OR b.referencia_observada
                        <> v_intento.referencia_externa
                    OR b.fecha_aprobacion_proveedor IS NULL
                    OR b.fecha_aprobacion_proveedor
                        < v_intento.fecha_creacion
                    OR b.fecha_aprobacion_proveedor
                        > b.fecha_actualizacion_proveedor
                    OR b.fecha_actualizacion_proveedor
                        > v_ahora
                )
            ),

            (
                'reserva_cerrada',
                b.estado_proveedor = 'approved'
                AND b.estado_aplicacion = 'sin_aplicar'
                AND (
                    v_pedido.estado IN (
                        'expirado','cancelado'
                    )
                    OR (
                        v_pedido.estado = 'reservado'
                        AND (
                            v_pedido.fecha_expiracion <= v_ahora
                            OR b.fecha_aprobacion_proveedor
                                >= v_pedido.fecha_expiracion
                        )
                    )
                )
            ),

            (
                'pago_adicional',
                b.estado_proveedor = 'approved'
                AND b.pago_confirmado IS NOT NULL
                AND b.pago_confirmado <> b.id
            ),

            (
                'pagos_multiples',
                b.estado_proveedor = 'approved'
                AND b.pago_confirmado IS NULL
                AND b.aprobados > 1
            ),

            (
                'otro_pago_no_terminal',
                b.estado_proveedor = 'approved'
                AND b.pago_confirmado IS NULL
                AND b.aprobados = 1
                AND b.otro_no_terminal
            ),

            (
                'reembolso_observado',
                b.estado_proveedor = 'refunded'
            ),

            (
                'contracargo_observado',
                b.estado_proveedor = 'charged_back'
            ),

            (
                'estado_posterior_no_aprobado',
                b.estado_aplicacion = 'aplicado_prueba'
                AND b.estado_proveedor NOT IN (
                    'approved','refunded','charged_back'
                )
            )

        ) AS m(motivo,detectado)

        WHERE m.detectado IS TRUE

        UNION ALL

        -- Conservar conflictos de versiones historicas.

        SELECT
            c.pago_id,
            c.version_proveedor,
            'conflicto_version',
            jsonb_build_object(
                'fecha_conflicto',
                c.fecha_deteccion
            )

        FROM public.conflictos_pago_prueba c
        JOIN base b ON b.id = c.pago_id

        UNION ALL

        -- Conservar evidencias invalidadas historicas.

        SELECT
            e.pago_id,
            e.version_proveedor,
            'evidencia_invalidada',
            jsonb_build_object(
                'invalidada',true,
                'origen',e.origen,
                'fecha_verificacion',
                    e.fecha_verificacion
            )

        FROM public.evidencias_pago_prueba e
        JOIN base b ON b.id = e.pago_id

        WHERE e.invalidada

    ),

    nuevos AS (

        INSERT INTO public.casos_conciliacion (
            pago_id,
            version_proveedor,
            motivo,
            contexto
        )

        SELECT
            pago_id,
            version_proveedor,
            motivo,
            contexto
        FROM candidatos

        ORDER BY pago_id,motivo,version_proveedor

        ON CONFLICT (
            pago_id,motivo,version_proveedor
        ) DO NOTHING

        RETURNING id

    )

    INSERT INTO public.eventos_conciliacion (
        caso_id,
        accion,
        estado_anterior,
        estado_nuevo,
        actor,
        nota
    )

    SELECT
        id,
        'detectado',
        NULL,
        'pendiente',
        'detector',
        'Incidencia financiera detectada'
    FROM nuevos;

    GET DIAGNOSTICS v_total = ROW_COUNT;

    RETURN v_total;

END;

$function$;

REVOKE ALL ON FUNCTION
public.detectar_conciliacion_prueba(uuid)
FROM PUBLIC,anon,authenticated,service_role;

GRANT EXECUTE ON FUNCTION
public.detectar_conciliacion_prueba(uuid)
TO service_role;


-- =====================================================
-- ADMINISTRACION DE INCIDENCIAS
-- Exclusivamente administracion de base de datos.
-- No ejecuta devoluciones ni modifica pagos.
-- =====================================================

CREATE FUNCTION public.cambiar_estado_conciliacion(
    p_caso_id uuid,
    p_estado text,
    p_nota text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$

DECLARE
    v_estado text;

BEGIN

    IF p_caso_id IS NULL
       OR p_estado IS NULL
       OR p_estado NOT IN (
           'en_revision',
           'resuelto',
           'reabierto'
       )
       OR p_nota IS NULL
       OR char_length(btrim(p_nota))
           NOT BETWEEN 1 AND 1000
    THEN
        RAISE EXCEPTION 'DATOS_CONCILIACION_INVALIDOS';
    END IF;

    SELECT estado INTO v_estado
    FROM public.casos_conciliacion
    WHERE id = p_caso_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'CASO_INEXISTENTE';
    END IF;

    IF v_estado = p_estado THEN
        RETURN false;
    END IF;

    IF NOT (
        (
            v_estado IN ('pendiente','reabierto')
            AND p_estado = 'en_revision'
        )
        OR (
            v_estado = 'en_revision'
            AND p_estado = 'resuelto'
        )
        OR (
            v_estado = 'resuelto'
            AND p_estado = 'reabierto'
        )
    ) THEN
        RAISE EXCEPTION 'TRANSICION_CONCILIACION_INVALIDA';
    END IF;

    UPDATE public.casos_conciliacion
    SET estado = p_estado,
        fecha_actualizacion = clock_timestamp()
    WHERE id = p_caso_id;

    INSERT INTO public.eventos_conciliacion (
        caso_id,
        accion,
        estado_anterior,
        estado_nuevo,
        actor,
        nota
    )
    VALUES (
        p_caso_id,
        'cambio_estado',
        v_estado,
        p_estado,
        session_user::text,
        btrim(p_nota)
    );

    RETURN true;

END;

$function$;

REVOKE ALL ON FUNCTION
public.cambiar_estado_conciliacion(uuid,text,text)
FROM PUBLIC,anon,authenticated,service_role;


COMMENT ON TABLE public.casos_conciliacion IS
'Incidencias financieras por pago, motivo y version. No representa una devolucion ejecutada.';

COMMENT ON TABLE public.eventos_conciliacion IS
'Historial de deteccion y cambios administrativos de conciliacion.';

COMMENT ON FUNCTION
public.detectar_conciliacion_prueba(uuid) IS
'Detectar incidencias en una transaccion separada del registro y confirmacion de pagos.';

COMMIT;

