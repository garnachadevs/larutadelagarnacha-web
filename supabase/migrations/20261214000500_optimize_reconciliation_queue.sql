
BEGIN;

CREATE OR REPLACE FUNCTION
public.procesar_cola_conciliacion_prueba()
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
    v_inicio_revision timestamptz;
    v_ocupado boolean := false;

BEGIN

    -- Buscar candidatos sin bloquear primero la cola.

    FOR v_id IN

        SELECT intento_id
        FROM public.cola_conciliacion_prueba
        WHERE disponible_desde <= clock_timestamp()
        ORDER BY disponible_desde,intento_id
        LIMIT 32

    LOOP

        -- El subbloque permite liberar los locks
        -- adquiridos al descartar un candidato ocupado.

        BEGIN

            SELECT pedido_id INTO v_pedido_id
            FROM public.intentos_pago
            WHERE id = v_id;

            IF NOT FOUND THEN

                SELECT * INTO v_tarea
                FROM public.cola_conciliacion_prueba
                WHERE intento_id = v_id
                  AND disponible_desde <= clock_timestamp()
                FOR UPDATE SKIP LOCKED;

                IF NOT FOUND THEN

                    RAISE EXCEPTION USING
                        ERRCODE = 'PZ003',
                        MESSAGE = 'CANDIDATO_OCUPADO';

                END IF;

                -- Conservar tareas huerfanas para inspeccion.

                UPDATE public.cola_conciliacion_prueba
                SET disponible_desde =
                        clock_timestamp()
                        + interval '5 minutes',

                    intentos_fallidos =
                        least(intentos_fallidos,999999) + 1,

                    ultimo_error_sqlstate = 'P0002'

                WHERE intento_id = v_id;

                RETURN 'reintento';

            END IF;

            -- Orden de bloqueos:
            -- pedido -> intento -> cola.

            SELECT * INTO v_pedido
            FROM public.pedidos
            WHERE id = v_pedido_id
            FOR UPDATE SKIP LOCKED;

            IF NOT FOUND THEN

                RAISE EXCEPTION USING
                    ERRCODE = 'PZ003',
                    MESSAGE = 'CANDIDATO_OCUPADO';

            END IF;

            SELECT * INTO v_intento
            FROM public.intentos_pago
            WHERE id = v_id
            FOR UPDATE SKIP LOCKED;

            IF NOT FOUND THEN

                RAISE EXCEPTION USING
                    ERRCODE = 'PZ003',
                    MESSAGE = 'CANDIDATO_OCUPADO';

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

                RAISE EXCEPTION USING
                    ERRCODE = 'PZ003',
                    MESSAGE = 'CANDIDATO_OCUPADO';

            END IF;

            BEGIN

                -- Capturar el tiempo antes del detector.
                -- Evita perder la revision cuando una reserva
                -- vence durante el procesamiento.

                v_inicio_revision := clock_timestamp();

                PERFORM public.detectar_conciliacion_prueba(
                    v_id
                );

                IF v_pedido.estado = 'reservado'
                   AND v_pedido.fecha_expiracion
                       > v_inicio_revision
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

        EXCEPTION WHEN SQLSTATE 'PZ003' THEN

            v_ocupado := true;

        END;

        -- Continuar con el siguiente candidato.

    END LOOP;

    IF v_ocupado THEN
        RETURN 'ocupado';
    END IF;

    RETURN 'sin_trabajo';

END;

$function$;

REVOKE ALL ON FUNCTION
public.procesar_cola_conciliacion_prueba()
FROM PUBLIC,anon,authenticated,service_role;

COMMENT ON FUNCTION
public.procesar_cola_conciliacion_prueba() IS
'Examina hasta 32 candidatos y procesa una tarea por transaccion. Conserva la revision por vencimiento y evita candidatos bloqueados.';

COMMIT;

