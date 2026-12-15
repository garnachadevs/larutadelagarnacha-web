
BEGIN;

-- =====================================================
-- CONSULTA DE SESIONES ASIGNADAS AL COLABORADOR
-- No devuelve credenciales QR ni datos de compradores.
-- =====================================================

CREATE FUNCTION public.mis_sesiones_acceso_tour()
RETURNS TABLE (
    sesion_tour_id uuid,
    nombre_tour text,
    fecha_inicio timestamptz,
    fecha_fin timestamptz,
    estado text,
    ventana_abierta boolean,
    boletos_emitidos bigint,
    asistentes_registrados bigint
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$

    SELECT
        s.id,
        t.nombre_es,
        s.fecha_inicio,
        s.fecha_fin,
        s.estado,

        (
            s.estado = 'programada'
            AND statement_timestamp() >=
                s.fecha_inicio - interval '60 minutes'
            AND statement_timestamp() < s.fecha_fin
        ),

        conteo.emitidos,
        conteo.usados

    FROM public.asignaciones_acceso_tour a

    JOIN public.sesiones_tour s
      ON s.id = a.sesion_tour_id

    JOIN public.tours t
      ON t.id = s.tour_id

    CROSS JOIN LATERAL (

        SELECT
            count(*) AS emitidos,
            count(*) FILTER (
                WHERE b.estado = 'usado'
            ) AS usados

        FROM public.pedido_items l

        JOIN public.boletos_tour_prueba b
          ON b.pedido_item_id = l.id

        WHERE l.sesion_tour_id = s.id
          AND l.tipo = 'tour'

    ) conteo

    WHERE a.colaborador_id = (SELECT auth.uid())
      AND a.activo

    ORDER BY s.fecha_inicio,s.id;

$function$;

REVOKE ALL ON FUNCTION
public.mis_sesiones_acceso_tour()
FROM PUBLIC,anon,authenticated,service_role;

GRANT EXECUTE ON FUNCTION
public.mis_sesiones_acceso_tour()
TO authenticated;


-- =====================================================
-- VALIDACION TRANSACCIONAL DE BOLETOS
-- =====================================================

CREATE FUNCTION public.validar_boleto_tour_prueba(
    p_sesion_tour_id uuid,
    p_codigo_qr text
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$

DECLARE

    v_colaborador uuid;

    v_boleto_id uuid;
    v_item_id uuid;
    v_pedido_id uuid;
    v_intento_id uuid;
    v_pago_id uuid;

    v_boleto public.boletos_tour_prueba%ROWTYPE;
    v_sesion public.sesiones_tour%ROWTYPE;
    v_pedido public.pedidos%ROWTYPE;

    v_ahora timestamptz;

BEGIN

    v_colaborador := auth.uid();

    IF v_colaborador IS NULL
       OR p_sesion_tour_id IS NULL
    THEN

        RETURN jsonb_build_object(
            'resultado','sin_autorizacion'
        );

    END IF;

    -- Verificar permisos antes de buscar el codigo.

    IF NOT EXISTS (
        SELECT 1
        FROM public.asignaciones_acceso_tour
        WHERE sesion_tour_id = p_sesion_tour_id
          AND colaborador_id = v_colaborador
          AND activo
    ) THEN

        RETURN jsonb_build_object(
            'resultado','sin_autorizacion'
        );

    END IF;

    -- Validar formato exacto del codigo.

    IF p_codigo_qr IS NULL
       OR char_length(p_codigo_qr) <> 64
       OR p_codigo_qr !~ '^[0-9a-f]{64}$'
    THEN

        RETURN jsonb_build_object(
            'resultado','codigo_invalido'
        );

    END IF;

    -- Buscar exclusivamente dentro de la sesion asignada.
    -- No revelar informacion de boletos de otros tours.

    SELECT
        b.id,
        l.id,
        l.pedido_id
    INTO
        v_boleto_id,
        v_item_id,
        v_pedido_id

    FROM public.boletos_tour_prueba b

    JOIN public.pedido_items l
      ON l.id = b.pedido_item_id

    WHERE b.codigo_qr = p_codigo_qr
      AND l.tipo = 'tour'
      AND l.sesion_tour_id = p_sesion_tour_id;

    IF NOT FOUND THEN

        RETURN jsonb_build_object(
            'resultado','codigo_invalido'
        );

    END IF;

    -- Mantener el orden de bloqueos financieros:
    -- pedido -> intento -> pago -> sesion -> asignacion
    -- -> boleto.

    SELECT * INTO STRICT v_pedido
    FROM public.pedidos
    WHERE id = v_pedido_id
    FOR UPDATE;

    SELECT i.id,c.pago_id
    INTO v_intento_id,v_pago_id

    FROM public.confirmaciones_prueba c

    JOIN public.pagos p
      ON p.id = c.pago_id

    JOIN public.intentos_pago i
      ON i.id = p.intento_id
     AND i.pedido_id = c.pedido_id

    WHERE c.pedido_id = v_pedido.id;

    IF NOT FOUND THEN

        RETURN jsonb_build_object(
            'resultado','acceso_suspendido'
        );

    END IF;

    PERFORM 1
    FROM public.intentos_pago
    WHERE id = v_intento_id
      AND pedido_id = v_pedido.id
    FOR UPDATE;

    IF NOT FOUND THEN

        RETURN jsonb_build_object(
            'resultado','acceso_suspendido'
        );

    END IF;

    PERFORM 1
    FROM public.pagos
    WHERE id = v_pago_id
      AND intento_id = v_intento_id
    FOR UPDATE;

    IF NOT FOUND THEN

        RETURN jsonb_build_object(
            'resultado','acceso_suspendido'
        );

    END IF;

    SELECT * INTO STRICT v_sesion
    FROM public.sesiones_tour
    WHERE id = p_sesion_tour_id
    FOR SHARE;

    -- Volver a comprobar la autorizacion bajo bloqueo.
    -- Impide utilizar permisos revocados concurrentemente.

    PERFORM 1
    FROM public.asignaciones_acceso_tour
    WHERE sesion_tour_id = p_sesion_tour_id
      AND colaborador_id = v_colaborador
      AND activo
    FOR SHARE;

    IF NOT FOUND THEN

        RETURN jsonb_build_object(
            'resultado','sin_autorizacion'
        );

    END IF;

    -- Bloquear el boleto antes de modificarlo.

    SELECT * INTO v_boleto
    FROM public.boletos_tour_prueba
    WHERE id = v_boleto_id
      AND pedido_item_id = v_item_id
      AND codigo_qr = p_codigo_qr
    FOR UPDATE;

    IF NOT FOUND THEN

        RETURN jsonb_build_object(
            'resultado','codigo_invalido'
        );

    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.pedido_items
        WHERE id = v_item_id
          AND pedido_id = v_pedido.id
          AND sesion_tour_id = p_sesion_tour_id
          AND tipo = 'tour'
          AND cantidad >= v_boleto.numero
    ) THEN

        RETURN jsonb_build_object(
            'resultado','codigo_invalido'
        );

    END IF;

    IF v_boleto.estado = 'usado' THEN

        RETURN jsonb_build_object(
            'resultado','ya_utilizado',
            'boleto_id',v_boleto.id,
            'fecha_validacion',
                v_boleto.fecha_validacion
        );

    END IF;

    IF v_boleto.estado <> 'activo'
       OR v_sesion.estado <> 'programada'
       OR v_pedido.estado <> 'confirmado_prueba'
    THEN

        RETURN jsonb_build_object(
            'resultado','acceso_suspendido'
        );

    END IF;

    -- Revisar el ultimo estado financiero conocido.
    -- Los locks anteriores impiden que cambie durante
    -- el registro de acceso.

    IF NOT public.pago_habilita_boletos_prueba(
        v_pedido.id
    ) THEN

        RETURN jsonb_build_object(
            'resultado','acceso_suspendido'
        );

    END IF;

    v_ahora := clock_timestamp();

    IF v_ahora <
        v_sesion.fecha_inicio - interval '60 minutes'
       OR v_ahora >= v_sesion.fecha_fin
    THEN

        RETURN jsonb_build_object(
            'resultado','fuera_de_horario'
        );

    END IF;

    -- Registrar un unico acceso.

    UPDATE public.boletos_tour_prueba
    SET
        estado = 'usado',
        fecha_validacion = v_ahora,
        validado_por = v_colaborador
    WHERE id = v_boleto.id
      AND estado = 'activo';

    IF NOT FOUND THEN

        RAISE EXCEPTION 'INCONSISTENCIA_VALIDACION';

    END IF;

    RETURN jsonb_build_object(
        'resultado','acceso_autorizado',
        'boleto_id',v_boleto.id,
        'numero',v_boleto.numero,
        'sesion_tour_id',p_sesion_tour_id,
        'fecha_validacion',v_ahora
    );

END;

$function$;

REVOKE ALL ON FUNCTION
public.validar_boleto_tour_prueba(uuid,text)
FROM PUBLIC,anon,authenticated,service_role;

GRANT EXECUTE ON FUNCTION
public.validar_boleto_tour_prueba(uuid,text)
TO authenticated;


COMMENT ON FUNCTION
public.mis_sesiones_acceso_tour() IS
'Consulta privada de sesiones asignadas y conteos de asistencia sin revelar credenciales QR.';

COMMENT ON FUNCTION
public.validar_boleto_tour_prueba(uuid,text) IS
'Validacion de acceso de un solo uso mediante identidad autenticada, asignacion, estado financiero y bloqueos transaccionales.';

COMMIT;

