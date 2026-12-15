
BEGIN;

CREATE TABLE public.solicitudes_devolucion_prueba (

    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

    pago_id uuid NOT NULL UNIQUE
        REFERENCES public.pagos(id)
        ON DELETE RESTRICT,

    caso_id uuid NOT NULL UNIQUE
        REFERENCES public.casos_conciliacion(id)
        ON DELETE RESTRICT,

    version_proveedor timestamptz NOT NULL
        CHECK (isfinite(version_proveedor)),

    monto_centavos bigint NOT NULL
        CHECK (monto_centavos > 0),

    moneda text NOT NULL
        CHECK (moneda = 'MXN'),

    estado text NOT NULL DEFAULT 'pendiente'
        CHECK (
            estado IN (
                'pendiente',
                'aprobada_interna',
                'rechazada'
            )
        ),

    nota_solicitud text NOT NULL
        CHECK (
            char_length(btrim(nota_solicitud))
            BETWEEN 1 AND 1000
        ),

    solicitado_por text NOT NULL,

    fecha_solicitud timestamptz NOT NULL
        DEFAULT clock_timestamp(),

    nota_decision text
        CHECK (
            char_length(btrim(nota_decision))
            BETWEEN 1 AND 1000
        ),

    decidido_por text,

    fecha_decision timestamptz,

    CHECK (
        (
            estado = 'pendiente'
            AND nota_decision IS NULL
            AND decidido_por IS NULL
            AND fecha_decision IS NULL
        )
        OR
        (
            estado IN (
                'aprobada_interna',
                'rechazada'
            )
            AND nota_decision IS NOT NULL
            AND decidido_por IS NOT NULL
            AND fecha_decision IS NOT NULL
            AND fecha_decision >= fecha_solicitud
        )
    )

);

CREATE INDEX solicitudes_devolucion_pendientes_idx
ON public.solicitudes_devolucion_prueba(
    fecha_solicitud,id
)
WHERE estado = 'pendiente';

ALTER TABLE public.solicitudes_devolucion_prueba
ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE
public.solicitudes_devolucion_prueba
FROM PUBLIC,anon,authenticated,service_role;


-- =====================================================
-- GESTION ADMINISTRATIVA DE SOLICITUDES
-- No realiza llamadas a Mercado Pago.
-- =====================================================

CREATE FUNCTION public.gestionar_solicitud_devolucion_prueba(
    p_caso_id uuid,
    p_accion text,
    p_nota text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$

DECLARE

    v_config public.cuentas_pago_prueba%ROWTYPE;
    v_pedido public.pedidos%ROWTYPE;
    v_intento public.intentos_pago%ROWTYPE;
    v_pago public.pagos%ROWTYPE;
    v_caso public.casos_conciliacion%ROWTYPE;
    v_evidencia public.evidencias_pago_prueba%ROWTYPE;

    v_solicitud
        public.solicitudes_devolucion_prueba%ROWTYPE;

    v_pago_id uuid;
    v_intento_id uuid;
    v_pedido_id uuid;

    v_existe boolean;
    v_ahora timestamptz;

BEGIN

    IF p_caso_id IS NULL
       OR p_accion IS NULL
       OR p_accion NOT IN (
           'solicitar',
           'autorizar',
           'rechazar'
       )
       OR p_nota IS NULL
       OR char_length(btrim(p_nota))
           NOT BETWEEN 1 AND 1000
       OR p_nota !~ '[^[:space:]]'
       OR p_nota ~ '[[:cntrl:]]'
    THEN

        RAISE EXCEPTION 'DATOS_DEVOLUCION_INVALIDOS';

    END IF;

    -- Respetar el orden de bloqueos financieros.

    SELECT * INTO STRICT v_config
    FROM public.cuentas_pago_prueba
    WHERE unica
    FOR SHARE;

    SELECT c.pago_id,p.intento_id,i.pedido_id
    INTO STRICT v_pago_id,v_intento_id,v_pedido_id
    FROM public.casos_conciliacion c
    JOIN public.pagos p
      ON p.id = c.pago_id
    JOIN public.intentos_pago i
      ON i.id = p.intento_id
    WHERE c.id = p_caso_id;

    SELECT * INTO STRICT v_pedido
    FROM public.pedidos
    WHERE id = v_pedido_id
    FOR UPDATE;

    SELECT * INTO STRICT v_intento
    FROM public.intentos_pago
    WHERE id = v_intento_id
    FOR UPDATE;

    SELECT * INTO STRICT v_pago
    FROM public.pagos
    WHERE id = v_pago_id
    FOR UPDATE;

    SELECT * INTO STRICT v_caso
    FROM public.casos_conciliacion
    WHERE id = p_caso_id
    FOR UPDATE;

    IF v_caso.pago_id <> v_pago.id
       OR v_pago.intento_id <> v_intento.id
       OR v_intento.pedido_id <> v_pedido.id
    THEN

        RAISE EXCEPTION 'VINCULO_INCONSISTENTE';

    END IF;

    SELECT * INTO v_solicitud
    FROM public.solicitudes_devolucion_prueba
    WHERE pago_id = v_pago.id
    FOR UPDATE;

    v_existe := FOUND;

    IF v_existe
       AND v_solicitud.caso_id <> p_caso_id
    THEN

        RAISE EXCEPTION 'PAGO_CON_SOLICITUD_EXISTENTE';

    END IF;

    -- Solicitudes repetidas no generan otra devolucion.

    IF p_accion = 'solicitar' AND v_existe THEN

        RETURN jsonb_build_object(
            'id',v_solicitud.id,
            'estado',v_solicitud.estado,
            'resultado','existente'
        );

    END IF;

    IF p_accion <> 'solicitar' AND NOT v_existe THEN

        RAISE EXCEPTION 'SOLICITUD_INEXISTENTE';

    END IF;

    IF v_existe AND (

        (
            p_accion = 'autorizar'
            AND v_solicitud.estado = 'aprobada_interna'
        )

        OR

        (
            p_accion = 'rechazar'
            AND v_solicitud.estado = 'rechazada'
        )

    ) THEN

        RETURN jsonb_build_object(
            'id',v_solicitud.id,
            'estado',v_solicitud.estado,
            'resultado','existente'
        );

    END IF;

    IF v_existe
       AND v_solicitud.estado <> 'pendiente'
    THEN

        RAISE EXCEPTION 'SOLICITUD_YA_DECIDIDA';

    END IF;

    -- Rechazar una solicitud no exige evidencia vigente.

    IF p_accion = 'rechazar' THEN

        UPDATE public.solicitudes_devolucion_prueba
        SET estado = 'rechazada',
            nota_decision = btrim(p_nota),
            decidido_por = session_user::text,
            fecha_decision = clock_timestamp()
        WHERE id = v_solicitud.id;

        RETURN jsonb_build_object(
            'id',v_solicitud.id,
            'estado','rechazada',
            'resultado','actualizado'
        );

    END IF;

    -- =================================================
    -- VALIDAR ELEGIBILIDAD FINANCIERA
    -- =================================================

    IF v_caso.motivo NOT IN (
        'reserva_cerrada',
        'pago_adicional'
    )
       OR v_caso.estado NOT IN (
           'pendiente',
           'en_revision',
           'reabierto'
       )
    THEN

        RAISE EXCEPTION 'CASO_NO_ELEGIBLE';

    END IF;

    IF p_accion = 'autorizar'
       AND v_caso.estado <> 'en_revision'
    THEN

        RAISE EXCEPTION 'CASO_REQUIERE_REVISION';

    END IF;

    IF v_caso.version_proveedor
        IS DISTINCT FROM
        v_pago.fecha_actualizacion_proveedor
    THEN

        RAISE EXCEPTION 'VERSION_PAGO_MODIFICADA';

    END IF;

    IF v_existe AND (
        v_solicitud.version_proveedor
            IS DISTINCT FROM
                v_pago.fecha_actualizacion_proveedor
        OR v_solicitud.monto_centavos
            <> v_pago.monto_observado_centavos
        OR v_solicitud.moneda
            <> v_pago.moneda_observada
    ) THEN

        RAISE EXCEPTION 'SOLICITUD_DESACTUALIZADA';

    END IF;

    IF v_caso.motivo = 'reserva_cerrada'
       AND v_pedido.estado NOT IN (
           'cancelado','expirado'
       )
    THEN

        RAISE EXCEPTION 'RESERVA_NO_CERRADA';

    END IF;

    IF v_caso.motivo = 'pago_adicional'
       AND (
           v_pedido.estado <> 'confirmado_prueba'
           OR NOT EXISTS (
               SELECT 1
               FROM public.confirmaciones_prueba
               WHERE pedido_id = v_pedido.id
                 AND pago_id <> v_pago.id
           )
       )
    THEN

        RAISE EXCEPTION 'PAGO_ADICIONAL_NO_VERIFICADO';

    END IF;

    v_ahora := clock_timestamp();

    IF NOT coalesce(

        v_pago.modo = 'prueba'
        AND v_intento.modo = 'prueba'

        AND v_pago.estado_proveedor = 'approved'
        AND v_pago.detalle_proveedor = 'accredited'
        AND v_pago.estado_aplicacion = 'sin_aplicar'

        AND v_intento.estado_preferencia = 'lista'

        AND v_pago.monto_observado_centavos > 0
        AND v_pago.monto_observado_centavos =
            v_intento.monto_esperado_centavos

        AND v_pago.moneda_observada = 'MXN'
        AND v_intento.moneda = 'MXN'

        AND v_pago.id_cuenta_observada =
            v_config.vendedor_id

        AND v_intento.id_cuenta_proveedor =
            v_config.vendedor_id

        AND v_pago.referencia_observada =
            v_intento.referencia_externa

        AND v_pago.live_mode_proveedor IS NOT NULL

        AND v_pago.fecha_aprobacion_proveedor >=
            v_intento.fecha_creacion

        AND v_pago.fecha_aprobacion_proveedor <=
            v_pago.fecha_actualizacion_proveedor

        AND v_pago.fecha_actualizacion_proveedor <=
            v_ahora,

        false

    ) THEN

        RAISE EXCEPTION 'PAGO_NO_ELEGIBLE_DEVOLUCION';

    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.confirmaciones_prueba
        WHERE pago_id = v_pago.id
    ) THEN

        RAISE EXCEPTION 'PAGO_APLICADO_A_VENTA';

    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.conflictos_pago_prueba
        WHERE pago_id = v_pago.id
          AND version_proveedor =
              v_pago.fecha_actualizacion_proveedor
    ) THEN

        RAISE EXCEPTION 'PAGO_CONFLICTIVO';

    END IF;

    SELECT * INTO v_evidencia
    FROM public.evidencias_pago_prueba
    WHERE pago_id = v_pago.id
      AND version_proveedor =
          v_pago.fecha_actualizacion_proveedor
    FOR UPDATE;

    IF NOT FOUND THEN

        RAISE EXCEPTION 'EVIDENCIA_DEVOLUCION_FALTANTE';

    END IF;

    v_ahora := clock_timestamp();

    IF v_evidencia.invalidada
       OR v_evidencia.vendedor_id <>
          v_config.vendedor_id
       OR v_evidencia.comprador_id <>
          v_config.comprador_id
       OR NOT isfinite(v_evidencia.fecha_verificacion)
       OR v_evidencia.fecha_verificacion > v_ahora
       OR v_evidencia.fecha_verificacion <
          v_ahora - interval '2 minutes'
    THEN

        RAISE EXCEPTION 'EVIDENCIA_DEVOLUCION_INVALIDA';

    END IF;

    -- =================================================
    -- REGISTRAR O AUTORIZAR INTERNAMENTE
    -- =================================================

    IF p_accion = 'solicitar' THEN

        INSERT INTO public.solicitudes_devolucion_prueba (
            pago_id,
            caso_id,
            version_proveedor,
            monto_centavos,
            moneda,
            nota_solicitud,
            solicitado_por
        )
        VALUES (
            v_pago.id,
            v_caso.id,
            v_pago.fecha_actualizacion_proveedor,
            v_pago.monto_observado_centavos,
            v_pago.moneda_observada,
            btrim(p_nota),
            session_user::text
        )
        RETURNING * INTO v_solicitud;

        RETURN jsonb_build_object(
            'id',v_solicitud.id,
            'estado','pendiente',
            'resultado','nuevo'
        );

    END IF;

    UPDATE public.solicitudes_devolucion_prueba
    SET estado = 'aprobada_interna',
        nota_decision = btrim(p_nota),
        decidido_por = session_user::text,
        fecha_decision = clock_timestamp()
    WHERE id = v_solicitud.id;

    RETURN jsonb_build_object(
        'id',v_solicitud.id,
        'estado','aprobada_interna',
        'resultado','actualizado'
    );

END;

$function$;

REVOKE ALL ON FUNCTION
public.gestionar_solicitud_devolucion_prueba(uuid,text,text)
FROM PUBLIC,anon,authenticated,service_role;

COMMENT ON TABLE
public.solicitudes_devolucion_prueba IS
'Solicitudes internas de devolucion total de pagos de prueba no aplicados. No registra devoluciones ejecutadas.';

COMMENT ON FUNCTION
public.gestionar_solicitud_devolucion_prueba(uuid,text,text) IS
'Gestion administrativa interna. No autoriza por si sola una llamada externa ni modifica ventas, pagos o inventario.';

COMMIT;

