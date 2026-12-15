
BEGIN;

CREATE TABLE public.cola_conciliacion_prueba (

    intento_id uuid PRIMARY KEY,

    disponible_desde timestamptz NOT NULL
        DEFAULT clock_timestamp(),

    fecha_ultima_solicitud timestamptz NOT NULL
        DEFAULT clock_timestamp(),

    intentos_fallidos integer NOT NULL DEFAULT 0
        CHECK (intentos_fallidos >= 0),

    ultimo_error_sqlstate text
        CHECK (
            ultimo_error_sqlstate ~ '^[0-9A-Z]{5}$'
        )

);

CREATE INDEX cola_conciliacion_disponible_idx
ON public.cola_conciliacion_prueba(
    disponible_desde,intento_id
);

ALTER TABLE public.cola_conciliacion_prueba
ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.cola_conciliacion_prueba
FROM PUBLIC,anon,authenticated,service_role;


-- =====================================================
-- REGISTRAR TAREA PENDIENTE
-- =====================================================

CREATE FUNCTION public.encolar_conciliacion_prueba(
    p_intento_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$

BEGIN

    IF p_intento_id IS NULL THEN
        RAISE EXCEPTION 'INTENTO_INVALIDO';
    END IF;

    INSERT INTO public.cola_conciliacion_prueba AS q (
        intento_id,
        disponible_desde,
        fecha_ultima_solicitud
    )
    VALUES (
        p_intento_id,
        clock_timestamp(),
        clock_timestamp()
    )
    ON CONFLICT (intento_id)
    DO UPDATE SET

        disponible_desde = least(
            q.disponible_desde,
            EXCLUDED.disponible_desde
        ),

        fecha_ultima_solicitud =
            EXCLUDED.fecha_ultima_solicitud;

END;

$function$;

REVOKE ALL ON FUNCTION
public.encolar_conciliacion_prueba(uuid)
FROM PUBLIC,anon,authenticated,service_role;


-- =====================================================
-- TRIGGER INTERNO
-- Solamente registra trabajo pendiente.
-- No ejecuta el detector ni confirma ventas.
-- =====================================================

CREATE FUNCTION public.trigger_encolar_conciliacion_prueba()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$

DECLARE
    v_intento uuid;

BEGIN

    IF TG_TABLE_SCHEMA <> 'public' THEN

        RAISE EXCEPTION 'ORIGEN_INVALIDO';

    ELSIF TG_TABLE_NAME = 'pagos' THEN

        v_intento := NEW.intento_id;

    ELSIF TG_TABLE_NAME IN (
        'evidencias_pago_prueba',
        'conflictos_pago_prueba'
    ) THEN

        SELECT intento_id INTO STRICT v_intento
        FROM public.pagos
        WHERE id = NEW.pago_id;

    ELSIF TG_TABLE_NAME = 'pedidos' THEN

        SELECT id INTO v_intento
        FROM public.intentos_pago
        WHERE pedido_id = NEW.id;

    ELSE

        RAISE EXCEPTION 'ORIGEN_INVALIDO';

    END IF;

    IF v_intento IS NOT NULL THEN

        PERFORM public.encolar_conciliacion_prueba(
            v_intento
        );

    END IF;

    RETURN NEW;

END;

$function$;

REVOKE ALL ON FUNCTION
public.trigger_encolar_conciliacion_prueba()
FROM PUBLIC,anon,authenticated,service_role;


-- =====================================================
-- CAMBIOS FINANCIEROS RELEVANTES
-- =====================================================

CREATE TRIGGER lrg_conciliacion_pago_insertado
AFTER INSERT ON public.pagos
FOR EACH ROW
EXECUTE FUNCTION
public.trigger_encolar_conciliacion_prueba();


CREATE TRIGGER lrg_conciliacion_pago_actualizado
AFTER UPDATE ON public.pagos
FOR EACH ROW
WHEN (
    OLD.fecha_actualizacion_proveedor
        IS DISTINCT FROM NEW.fecha_actualizacion_proveedor
    OR OLD.estado_aplicacion
        IS DISTINCT FROM NEW.estado_aplicacion
)
EXECUTE FUNCTION
public.trigger_encolar_conciliacion_prueba();


CREATE TRIGGER lrg_conciliacion_evidencia_insertada
AFTER INSERT ON public.evidencias_pago_prueba
FOR EACH ROW
EXECUTE FUNCTION
public.trigger_encolar_conciliacion_prueba();


CREATE TRIGGER lrg_conciliacion_evidencia_invalidada
AFTER UPDATE ON public.evidencias_pago_prueba
FOR EACH ROW
WHEN (
    OLD.invalidada IS DISTINCT FROM NEW.invalidada
)
EXECUTE FUNCTION
public.trigger_encolar_conciliacion_prueba();


CREATE TRIGGER lrg_conciliacion_conflicto
AFTER INSERT ON public.conflictos_pago_prueba
FOR EACH ROW
EXECUTE FUNCTION
public.trigger_encolar_conciliacion_prueba();


CREATE TRIGGER lrg_conciliacion_pedido
AFTER UPDATE ON public.pedidos
FOR EACH ROW
WHEN (
    OLD.estado IS DISTINCT FROM NEW.estado
)
EXECUTE FUNCTION
public.trigger_encolar_conciliacion_prueba();


-- =====================================================
-- PROCESADOR
-- Una tarea por transaccion.
-- Orden: pedido -> intento -> cola.
-- =====================================================

CREATE FUNCTION public.procesar_cola_conciliacion_prueba()
RETURNS text
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$

DECLARE

    v_id uuid;
    v_pedido_id uuid;
    v_pedido public.pedidos%ROWTYPE;
    v_intento public.intentos_pago%ROWTYPE;
    v_tarea public.cola_conciliacion_prueba%ROWTYPE;

    v_codigo text;

BEGIN

    -- Seleccionar una tarea sin bloquear primero la cola.

    SELECT intento_id INTO v_id
    FROM public.cola_conciliacion_prueba
    WHERE disponible_desde <= clock_timestamp()
    ORDER BY disponible_desde,intento_id
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN 'sin_trabajo';
    END IF;

    SELECT pedido_id INTO v_pedido_id
    FROM public.intentos_pago
    WHERE id = v_id;

    IF NOT FOUND THEN

        -- No eliminar automaticamente tareas huerfanas.
        -- Posponer y conservar el error para inspeccion.

        UPDATE public.cola_conciliacion_prueba
        SET disponible_desde =
                clock_timestamp() + interval '5 minutes',
            intentos_fallidos =
                least(intentos_fallidos,999999) + 1,
            ultimo_error_sqlstate = 'P0002'
        WHERE intento_id = v_id;

        RETURN 'reintento';

    END IF;

    -- Respetar el orden de bloqueos comerciales existente.

    SELECT * INTO v_pedido
    FROM public.pedidos
    WHERE id = v_pedido_id
    FOR UPDATE SKIP LOCKED;

    IF NOT FOUND THEN
        RETURN 'ocupado';
    END IF;

    SELECT * INTO v_intento
    FROM public.intentos_pago
    WHERE id = v_id
    FOR UPDATE SKIP LOCKED;

    IF NOT FOUND THEN
        RETURN 'ocupado';
    END IF;

    IF v_intento.pedido_id <> v_pedido.id
       OR v_intento.modo <> 'prueba'
    THEN
        RAISE EXCEPTION 'INTENTO_INVALIDO';
    END IF;

    SELECT * INTO v_tarea
    FROM public.cola_conciliacion_prueba
    WHERE intento_id = v_id
      AND disponible_desde <= clock_timestamp()
    FOR UPDATE SKIP LOCKED;

    IF NOT FOUND THEN
        RETURN 'sin_trabajo';
    END IF;

    BEGIN

        PERFORM public.detectar_conciliacion_prueba(
            v_id
        );

        -- Una reserva vigente con pago aprobado necesita
        -- otra revision cuando alcance su vencimiento.

        IF v_pedido.estado = 'reservado'
           AND v_pedido.fecha_expiracion > clock_timestamp()
           AND EXISTS (
               SELECT 1
               FROM public.pagos
               WHERE intento_id = v_id
                 AND estado_proveedor = 'approved'
                 AND estado_aplicacion = 'sin_aplicar'
           )
        THEN

            UPDATE public.cola_conciliacion_prueba
            SET disponible_desde =
                    v_pedido.fecha_expiracion,
                intentos_fallidos = 0,
                ultimo_error_sqlstate = NULL
            WHERE intento_id = v_id;

            RETURN 'reprogramado';

        END IF;

        DELETE FROM public.cola_conciliacion_prueba
        WHERE intento_id = v_id;

        RETURN 'procesado';

    EXCEPTION WHEN OTHERS THEN

        GET STACKED DIAGNOSTICS
            v_codigo = RETURNED_SQLSTATE;

        UPDATE public.cola_conciliacion_prueba
        SET intentos_fallidos =
                least(intentos_fallidos,999999) + 1,

            disponible_desde =
                clock_timestamp()
                + make_interval(
                    secs => 30 * least(
                        intentos_fallidos + 1,
                        10
                    )
                ),

            ultimo_error_sqlstate = v_codigo

        WHERE intento_id = v_id;

        RETURN 'reintento';

    END;

END;

$function$;

REVOKE ALL ON FUNCTION
public.procesar_cola_conciliacion_prueba()
FROM PUBLIC,anon,authenticated,service_role;


-- =====================================================
-- INCORPORAR INTENTOS DE PAGO EXISTENTES
-- =====================================================

INSERT INTO public.cola_conciliacion_prueba (
    intento_id
)
SELECT i.id
FROM public.intentos_pago i
WHERE i.modo = 'prueba'
  AND EXISTS (
      SELECT 1
      FROM public.pagos p
      WHERE p.intento_id = i.id
  )
ON CONFLICT (intento_id) DO NOTHING;


COMMENT ON TABLE public.cola_conciliacion_prueba IS
'Cola interna de conciliacion. Sin FK para evitar bloqueos inversos desde triggers financieros.';

COMMENT ON FUNCTION
public.procesar_cola_conciliacion_prueba() IS
'Procesa una tarea por transaccion independiente. No confirma ventas ni ejecuta devoluciones.';

COMMIT;

