BEGIN;

-- Estado comercial independiente del estado operativo de la sesion.
ALTER TABLE public.sesiones_tour
ADD COLUMN ventas_suspendidas boolean NOT NULL DEFAULT false;

COMMENT ON COLUMN public.sesiones_tour.ventas_suspendidas IS
'Suspension manual de nuevas reservas; no cancela la sesion, pedidos ni boletos.';

-- Solo lectura publica, sujeta a las politicas RLS existentes.
GRANT SELECT (ventas_suspendidas)
ON public.sesiones_tour
TO anon, authenticated;


-- Proteger el checkout conservando su implementacion, permisos,
-- idempotencia, bloqueos y validaciones existentes.
DO $migration$
DECLARE
    v_def text;
    v_ancla text;
BEGIN
    SELECT pg_get_functiondef(
        'public.crear_pedido_reservado(uuid,uuid,jsonb)'::regprocedure
    ) INTO v_def;

    v_ancla := 'WHERE s.id = v_linea.id AND s.estado = ''programada'' AND t.estado = ''publicado''';

    IF v_def IS NULL
       OR (
           length(v_def) - length(replace(v_def, v_ancla, ''))
       ) <> length(v_ancla)
       OR strpos(v_def, 's.ventas_suspendidas') <> 0
    THEN
        RAISE EXCEPTION 'Definicion de crear_pedido_reservado inesperada';
    END IF;

    EXECUTE replace(
        v_def,
        v_ancla,
        v_ancla || ' AND NOT s.ventas_suspendidas'
    );


    SELECT pg_get_functiondef(
        'public.crear_pedido_con_recogida(uuid,uuid,jsonb,uuid)'::regprocedure
    ) INTO v_def;

    v_ancla := 'WHERE s.id=p_sesion_id AND s.entrega_merch_habilitada AND s.estado=''programada'' AND t.estado=''publicado''';

    IF v_def IS NULL
       OR (
           length(v_def) - length(replace(v_def, v_ancla, ''))
       ) <> length(v_ancla)
       OR strpos(v_def, 's.ventas_suspendidas') <> 0
    THEN
        RAISE EXCEPTION 'Definicion de crear_pedido_con_recogida inesperada';
    END IF;

    EXECUTE replace(
        v_def,
        v_ancla,
        v_ancla || ' AND NOT s.ventas_suspendidas'
    );


    -- Incorporar el indicador al listado administrativo existente.
    -- No cambia la firma ni el formato externo de la funcion.
    SELECT pg_get_functiondef(
        'public.listar_tours_admin()'::regprocedure
    ) INTO v_def;

    v_ancla := '''estado'', s.estado';

    IF v_def IS NULL
       OR (
           length(v_def) - length(replace(v_def, v_ancla, ''))
       ) <> length(v_ancla)
       OR strpos(v_def, 's.ventas_suspendidas') <> 0
    THEN
        RAISE EXCEPTION 'Definicion de listar_tours_admin inesperada';
    END IF;

    EXECUTE replace(
        v_def,
        v_ancla,
        v_ancla || ', ''ventas_suspendidas'', s.ventas_suspendidas'
    );

END;
$migration$;


-- Cambio explicito de estado comercial, no una operacion de invertir.
-- Si ya tiene el estado solicitado, se devuelve el mismo identificador
-- sin generar una auditoria duplicada.
CREATE FUNCTION public.configurar_ventas_sesion_admin(
    p_sesion_id uuid,
    p_suspendidas boolean
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_tour_id uuid;
    v_estado_tour text;
    v_sesion public.sesiones_tour%ROWTYPE;
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING
            ERRCODE = '42501',
            MESSAGE = 'Acceso administrativo requerido';
    END IF;

    IF p_sesion_id IS NULL OR p_suspendidas IS NULL THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'Solicitud de ventas invalida';
    END IF;

    SELECT s.tour_id INTO v_tour_id
    FROM public.sesiones_tour s
    WHERE s.id = p_sesion_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'Sesion inexistente';
    END IF;

    -- Igual que en la edicion: tour primero, sesion despues.
    -- NOWAIT evita conservar un bloqueo mientras se espera otro.
    SELECT t.estado INTO v_estado_tour
    FROM public.tours t
    WHERE t.id = v_tour_id
    FOR UPDATE NOWAIT;

    IF NOT FOUND OR v_estado_tour <> 'publicado' THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'Tour no disponible para gestionar ventas';
    END IF;

    SELECT s.* INTO v_sesion
    FROM public.sesiones_tour s
    WHERE s.id = p_sesion_id
    FOR UPDATE NOWAIT;

    IF NOT FOUND
       OR v_sesion.tour_id <> v_tour_id
       OR v_sesion.estado <> 'programada'
       OR v_sesion.fecha_inicio <= clock_timestamp()
       OR v_sesion.ventas_hasta <= clock_timestamp()
    THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'Sesion no disponible para gestionar ventas';
    END IF;

    IF v_sesion.ventas_suspendidas IS NOT DISTINCT FROM p_suspendidas THEN
        RETURN p_sesion_id;
    END IF;

    -- Nunca cancelar pedidos ni modificar inventario, pagos o boletos.
    -- Reanudar no anticipa la apertura ni extiende el cierre programado.
    UPDATE public.sesiones_tour
    SET ventas_suspendidas = p_suspendidas
    WHERE id = p_sesion_id;

    INSERT INTO public.auditoria_administrativa (
        actor_id,
        accion,
        recurso,
        recurso_id
    )
    VALUES (
        auth.uid(),
        CASE WHEN p_suspendidas THEN 'suspender_ventas' ELSE 'reanudar_ventas' END,
        'sesion_tour',
        p_sesion_id
    );

    RETURN p_sesion_id;
END;
$function$;

REVOKE ALL
ON FUNCTION public.configurar_ventas_sesion_admin(uuid, boolean)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE
ON FUNCTION public.configurar_ventas_sesion_admin(uuid, boolean)
TO authenticated;

COMMENT ON FUNCTION public.configurar_ventas_sesion_admin(uuid, boolean) IS
'Pausa o reanuda nuevas reservas de una sesion sin alterar pedidos existentes.';

COMMIT;
