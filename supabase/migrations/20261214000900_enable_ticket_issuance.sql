
BEGIN;

-- Evitar dejar ventas anteriores sin boletos.
-- Si existen, requieren una migracion de recuperacion.

DO $migration$
BEGIN

    IF EXISTS (
        SELECT 1 FROM public.confirmaciones_prueba
    ) OR EXISTS (
        SELECT 1 FROM public.boletos_tour_prueba
    ) THEN
        RAISE EXCEPTION
            'EXISTEN_VENTAS_O_BOLETOS_ANTERIORES';
    END IF;

END;
$migration$;


-- =====================================================
-- VALIDACION FINANCIERA INTERNA
-- =====================================================

CREATE FUNCTION public.pago_habilita_boletos_prueba(
    p_pedido_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$

    SELECT EXISTS (

        SELECT 1

        FROM public.pedidos o

        JOIN public.confirmaciones_prueba c
          ON c.pedido_id = o.id

        JOIN public.pagos p
          ON p.id = c.pago_id

        JOIN public.intentos_pago i
          ON i.id = p.intento_id
         AND i.pedido_id = o.id

        JOIN public.evidencias_pago_prueba e
          ON e.pago_id = p.id
         AND e.version_proveedor =
             p.fecha_actualizacion_proveedor

        WHERE o.id = p_pedido_id

          AND o.estado = 'confirmado_prueba'

          AND p.modo = 'prueba'
          AND i.modo = 'prueba'

          AND p.estado_proveedor = 'approved'
          AND p.detalle_proveedor = 'accredited'
          AND p.estado_aplicacion = 'aplicado_prueba'

          AND p.monto_observado_centavos =
              c.monto_centavos

          AND p.monto_observado_centavos =
              i.monto_esperado_centavos

          AND p.moneda_observada = 'MXN'
          AND c.moneda = 'MXN'
          AND i.moneda = 'MXN'

          AND p.id_cuenta_observada =
              i.id_cuenta_proveedor

          AND p.referencia_observada =
              i.referencia_externa

          AND p.live_mode_proveedor IS NOT NULL

          AND p.fecha_aprobacion_proveedor =
              c.fecha_aprobacion_proveedor

          AND NOT e.invalidada

          AND e.vendedor_id =
              i.id_cuenta_proveedor

          AND NOT EXISTS (
              SELECT 1
              FROM public.conflictos_pago_prueba f
              WHERE f.pago_id = p.id
                AND f.version_proveedor =
                    p.fecha_actualizacion_proveedor
          )

    );

$function$;

REVOKE ALL ON FUNCTION
public.pago_habilita_boletos_prueba(uuid)
FROM PUBLIC,anon,authenticated,service_role;


-- =====================================================
-- EMISION AUTOMATICA
-- =====================================================

CREATE FUNCTION public.emitir_boletos_tour_prueba()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$

DECLARE

    v_esperados bigint;
    v_emitidos bigint;

BEGIN

    IF TG_TABLE_SCHEMA <> 'public'
       OR TG_TABLE_NAME <> 'pedidos'
       OR TG_OP <> 'UPDATE'
    THEN

        RAISE EXCEPTION 'ORIGEN_EMISION_INVALIDO';

    END IF;

    IF OLD.estado <> 'reservado'
       OR NEW.estado <> 'confirmado_prueba'
    THEN

        RAISE EXCEPTION 'TRANSICION_EMISION_INVALIDA';

    END IF;

    IF NOT public.pago_habilita_boletos_prueba(
        NEW.id
    ) THEN

        RAISE EXCEPTION 'PAGO_NO_HABILITA_BOLETOS';

    END IF;

    SELECT coalesce(sum(cantidad),0)
    INTO v_esperados
    FROM public.pedido_items
    WHERE pedido_id = NEW.id
      AND tipo = 'tour';

    -- Los pedidos que solo contienen mercancia
    -- no necesitan boletos.

    IF v_esperados = 0 THEN

        RETURN NEW;

    END IF;

    INSERT INTO public.boletos_tour_prueba (
        pedido_item_id,
        numero
    )

    SELECT
        l.id,
        g.numero

    FROM public.pedido_items l

    CROSS JOIN LATERAL
        generate_series(
            1,l.cantidad
        ) AS g(numero)

    WHERE l.pedido_id = NEW.id
      AND l.tipo = 'tour'

    ORDER BY l.id,g.numero;

    GET DIAGNOSTICS v_emitidos = ROW_COUNT;

    IF v_emitidos <> v_esperados THEN

        RAISE EXCEPTION 'EMISION_INCOMPLETA';

    END IF;

    RETURN NEW;

END;

$function$;

REVOKE ALL ON FUNCTION
public.emitir_boletos_tour_prueba()
FROM PUBLIC,anon,authenticated,service_role;


CREATE TRIGGER lrg_emitir_boletos_confirmados

AFTER UPDATE OF estado ON public.pedidos

FOR EACH ROW

WHEN (
    OLD.estado IS DISTINCT FROM NEW.estado
    AND NEW.estado = 'confirmado_prueba'
)

EXECUTE FUNCTION
public.emitir_boletos_tour_prueba();


-- =====================================================
-- CONSULTA PRIVADA DEL CLIENTE
-- =====================================================

CREATE FUNCTION public.mis_boletos_tour_prueba(
    p_pedido_id uuid
)
RETURNS TABLE (

    boleto_id uuid,
    pedido_id uuid,
    sesion_tour_id uuid,
    numero integer,
    cantidad integer,
    nombre_es text,
    nombre_en text,
    fecha_inicio timestamptz,
    fecha_fin timestamptz,
    estado text,
    acceso_habilitado boolean,
    codigo_qr text,
    fecha_emision timestamptz,
    fecha_validacion timestamptz

)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$

    SELECT

        b.id,
        o.id,
        l.sesion_tour_id,
        b.numero,
        l.cantidad,
        l.nombre_es,
        l.nombre_en,
        s.fecha_inicio,
        s.fecha_fin,
        b.estado,

        (
            b.estado = 'activo'
            AND s.estado = 'programada'
            AND s.fecha_fin > statement_timestamp()
            AND f.habilitado
        ),

        CASE

            WHEN b.estado = 'activo'
             AND s.estado = 'programada'
             AND s.fecha_fin > statement_timestamp()
             AND f.habilitado

            THEN b.codigo_qr

            ELSE NULL

        END,

        b.fecha_emision,
        b.fecha_validacion

    FROM public.boletos_tour_prueba b

    JOIN public.pedido_items l
      ON l.id = b.pedido_item_id

    JOIN public.pedidos o
      ON o.id = l.pedido_id

    JOIN public.sesiones_tour s
      ON s.id = l.sesion_tour_id

    CROSS JOIN LATERAL (
        SELECT public.pago_habilita_boletos_prueba(
            o.id
        ) AS habilitado
    ) f

    WHERE o.id = p_pedido_id
      AND o.usuario_id = (SELECT auth.uid())
      AND o.estado = 'confirmado_prueba'
      AND l.tipo = 'tour'

    ORDER BY
        s.fecha_inicio,
        l.id,
        b.numero;

$function$;


REVOKE ALL ON FUNCTION
public.mis_boletos_tour_prueba(uuid)
FROM PUBLIC,anon,authenticated,service_role;

GRANT EXECUTE ON FUNCTION
public.mis_boletos_tour_prueba(uuid)
TO authenticated;


COMMENT ON FUNCTION
public.pago_habilita_boletos_prueba(uuid) IS
'Comprueba el ultimo estado financiero conocido del pago aplicado. No sustituye una consulta externa al proveedor.';


COMMENT ON FUNCTION
public.emitir_boletos_tour_prueba() IS
'Emite un boleto por lugar comprado dentro de la transaccion de confirmacion de venta.';


COMMENT ON FUNCTION
public.mis_boletos_tour_prueba(uuid) IS
'Devuelve exclusivamente los boletos del usuario autenticado. Oculta el QR cuando el acceso no esta habilitado.';


COMMIT;

