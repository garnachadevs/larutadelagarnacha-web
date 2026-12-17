BEGIN;

-- Permite consultar referencias historicas de recogida sin escanear entregas.
CREATE INDEX pedido_entregas_sesion_recogida_idx
ON public.pedido_entregas (sesion_recogida_id)
WHERE sesion_recogida_id IS NOT NULL;

CREATE FUNCTION public.obtener_sesion_admin(p_sesion_id uuid)
RETURNS TABLE (
    id uuid,
    tour_id uuid,
    slug_tour text,
    nombre_es text,
    nombre_en text,
    inicio_local timestamp without time zone,
    fin_local timestamp without time zone,
    ventas_desde_local timestamp without time zone,
    ventas_hasta_local timestamp without time zone,
    precio_centavos integer,
    capacidad integer,
    reservados integer,
    vendidos integer,
    disponibles integer,
    entrega_merch_habilitada boolean,
    estado text,
    estado_tour text,
    tiene_compromisos boolean,
    editable boolean,
    version text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN

    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING
            ERRCODE = '42501',
            MESSAGE = 'Acceso administrativo requerido';
    END IF;

    RETURN QUERY
    WITH datos AS (
        SELECT
            s.*,
            t.slug AS tour_slug,
            t.nombre_es AS tour_nombre_es,
            t.nombre_en AS tour_nombre_en,
            t.estado AS tour_estado,
            (
                s.reservados > 0
                OR s.vendidos > 0
                OR EXISTS (
                    SELECT 1
                    FROM public.pedido_items i
                    WHERE i.sesion_tour_id = s.id
                )
                OR EXISTS (
                    SELECT 1
                    FROM public.pedido_entregas e
                    WHERE e.sesion_recogida_id = s.id
                )
            ) AS comprometida
        FROM public.sesiones_tour s
        JOIN public.tours t ON t.id = s.tour_id
        WHERE s.id = p_sesion_id
    )
    SELECT
        d.id,
        d.tour_id,
        d.tour_slug,
        d.tour_nombre_es,
        d.tour_nombre_en,
        d.fecha_inicio AT TIME ZONE 'America/Mexico_City',
        d.fecha_fin AT TIME ZONE 'America/Mexico_City',
        d.ventas_desde AT TIME ZONE 'America/Mexico_City',
        d.ventas_hasta AT TIME ZONE 'America/Mexico_City',
        d.precio_centavos,
        d.capacidad,
        d.reservados,
        d.vendidos,
        d.disponibles,
        d.entrega_merch_habilitada,
        d.estado,
        d.tour_estado,
        d.comprometida,
        (
            d.tour_estado IN ('borrador', 'publicado')
            AND d.estado IN ('borrador', 'programada')
            AND (d.estado <> 'programada' OR d.tour_estado = 'publicado')
            AND d.fecha_inicio > statement_timestamp()
        ),
        md5(
            jsonb_build_array(
                d.tour_id,
                d.fecha_inicio AT TIME ZONE 'UTC',
                d.fecha_fin AT TIME ZONE 'UTC',
                d.ventas_desde AT TIME ZONE 'UTC',
                d.ventas_hasta AT TIME ZONE 'UTC',
                d.precio_centavos,
                d.capacidad,
                d.reservados,
                d.vendidos,
                d.entrega_merch_habilitada,
                d.estado,
                d.tour_estado,
                d.comprometida
            )::text
        )
    FROM datos d;

END;
$function$;


-- Parametros nulos de horario, precio y recogida conservan el valor exacto
-- existente. La capacidad y la version son obligatorias.
CREATE FUNCTION public.editar_sesion_admin(
    p_sesion_id uuid,
    p_inicio_local timestamp without time zone,
    p_fin_local timestamp without time zone,
    p_ventas_desde_local timestamp without time zone,
    p_ventas_hasta_local timestamp without time zone,
    p_precio_centavos integer,
    p_capacidad integer,
    p_entrega_merch_habilitada boolean,
    p_version text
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
    v_actual record;
    v_inicio timestamptz;
    v_fin timestamptz;
    v_ventas_desde timestamptz;
    v_ventas_hasta timestamptz;
    v_precio integer;
    v_recogida boolean;
    v_cambio_condiciones boolean;
    v_ahora timestamptz;

BEGIN

    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING
            ERRCODE = '42501',
            MESSAGE = 'Acceso administrativo requerido';
    END IF;

    IF p_sesion_id IS NULL
       OR p_capacidad IS NULL
       OR p_capacidad <= 0
       OR p_version IS NULL
       OR p_version !~ '^[0-9a-f]{32}$'
    THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'Datos de sesion invalidos';
    END IF;

    -- Mismo orden administrativo que crear/publicar: tour, luego sesion.
    -- NOWAIT evita esperar mientras se conserva un bloqueo que pudiera
    -- necesitar una reserva concurrente. El cliente debe recargar/reintentar.
    SELECT s.tour_id INTO v_tour_id
    FROM public.sesiones_tour s
    WHERE s.id = p_sesion_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'Sesion inexistente';
    END IF;

    SELECT t.estado INTO v_estado_tour
    FROM public.tours t
    WHERE t.id = v_tour_id
    FOR UPDATE NOWAIT;

    IF NOT FOUND OR v_estado_tour NOT IN ('borrador', 'publicado') THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'Tour no disponible para edicion';
    END IF;

    SELECT s.* INTO v_sesion
    FROM public.sesiones_tour s
    WHERE s.id = p_sesion_id
    FOR UPDATE NOWAIT;

    IF NOT FOUND OR v_sesion.tour_id <> v_tour_id
       OR v_sesion.estado NOT IN ('borrador', 'programada')
       OR (v_sesion.estado = 'programada' AND v_estado_tour <> 'publicado')
       OR v_sesion.fecha_inicio <= clock_timestamp()
    THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'Sesion no disponible para edicion';
    END IF;

    -- Leer version, contadores y referencias despues de obtener los bloqueos.
    SELECT * INTO STRICT v_actual
    FROM public.obtener_sesion_admin(p_sesion_id);

    IF v_actual.version IS DISTINCT FROM p_version THEN
        RAISE EXCEPTION USING
            ERRCODE = '40001',
            MESSAGE = 'La sesion cambio desde que se abrio el formulario';
    END IF;

    v_inicio := COALESCE(
        p_inicio_local AT TIME ZONE 'America/Mexico_City',
        v_sesion.fecha_inicio
    );

    v_fin := COALESCE(
        p_fin_local AT TIME ZONE 'America/Mexico_City',
        v_sesion.fecha_fin
    );

    v_ventas_desde := COALESCE(
        p_ventas_desde_local AT TIME ZONE 'America/Mexico_City',
        v_sesion.ventas_desde
    );

    v_ventas_hasta := COALESCE(
        p_ventas_hasta_local AT TIME ZONE 'America/Mexico_City',
        v_sesion.ventas_hasta
    );

    v_precio := COALESCE(p_precio_centavos, v_sesion.precio_centavos);
    v_recogida := COALESCE(p_entrega_merch_habilitada, v_sesion.entrega_merch_habilitada);

    -- Impide fechas infinitas o locales que no sobrevivan la conversion.
    v_ahora := clock_timestamp();

    IF NOT isfinite(v_inicio)
       OR NOT isfinite(v_fin)
       OR NOT isfinite(v_ventas_desde)
       OR NOT isfinite(v_ventas_hasta)
       OR v_sesion.fecha_inicio <= v_ahora
       OR v_inicio <= v_ahora
       OR v_fin <= v_inicio
       OR v_ventas_desde >= v_ventas_hasta
       OR v_ventas_hasta > v_inicio
       OR v_precio <= 0
       OR p_capacidad::bigint < v_sesion.reservados::bigint + v_sesion.vendidos
       OR (p_inicio_local IS NOT NULL AND
           (v_inicio AT TIME ZONE 'America/Mexico_City') IS DISTINCT FROM p_inicio_local)
       OR (p_fin_local IS NOT NULL AND
           (v_fin AT TIME ZONE 'America/Mexico_City') IS DISTINCT FROM p_fin_local)
       OR (p_ventas_desde_local IS NOT NULL AND
           (v_ventas_desde AT TIME ZONE 'America/Mexico_City') IS DISTINCT FROM p_ventas_desde_local)
       OR (p_ventas_hasta_local IS NOT NULL AND
           (v_ventas_hasta AT TIME ZONE 'America/Mexico_City') IS DISTINCT FROM p_ventas_hasta_local)
    THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'Fechas, precio o capacidad invalidos';
    END IF;

    v_cambio_condiciones := (
        v_inicio IS DISTINCT FROM v_sesion.fecha_inicio
        OR v_fin IS DISTINCT FROM v_sesion.fecha_fin
        OR v_ventas_desde IS DISTINCT FROM v_sesion.ventas_desde
        OR v_ventas_hasta IS DISTINCT FROM v_sesion.ventas_hasta
        OR v_precio IS DISTINCT FROM v_sesion.precio_centavos
        OR v_recogida IS DISTINCT FROM v_sesion.entrega_merch_habilitada
    );

    -- Incluso pedidos cancelados constituyen historial: no se reescriben.
    IF v_actual.tiene_compromisos
       AND (v_cambio_condiciones OR p_capacidad < v_sesion.capacidad)
    THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'Sesion comprometida: solo se permite aumentar capacidad';
    END IF;

    -- Un cambio de condiciones requiere un cierre de ventas futuro.
    -- Aumentar capacidad no reabre las ventas por si solo.
    IF v_cambio_condiciones AND v_ventas_hasta <= clock_timestamp() THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'El cierre de ventas debe ser futuro';
    END IF;

    IF v_inicio IS DISTINCT FROM v_sesion.fecha_inicio
       AND EXISTS (
           SELECT 1
           FROM public.sesiones_tour s
           WHERE s.tour_id = v_tour_id
             AND s.id <> p_sesion_id
             AND s.fecha_inicio = v_inicio
             AND s.estado IN ('borrador', 'programada')
       )
    THEN
        RAISE EXCEPTION USING
            ERRCODE = '23505',
            MESSAGE = 'Ya existe una sesion con ese inicio';
    END IF;

    IF NOT v_cambio_condiciones AND p_capacidad = v_sesion.capacidad THEN
        RETURN p_sesion_id;
    END IF;

    -- Nunca actualizar estado, contadores ni datos de pedidos.
    UPDATE public.sesiones_tour
    SET
        fecha_inicio = v_inicio,
        fecha_fin = v_fin,
        ventas_desde = v_ventas_desde,
        ventas_hasta = v_ventas_hasta,
        precio_centavos = v_precio,
        capacidad = p_capacidad,
        entrega_merch_habilitada = v_recogida
    WHERE id = p_sesion_id;

    INSERT INTO public.auditoria_administrativa (
        actor_id, accion, recurso, recurso_id
    )
    VALUES (
        auth.uid(), 'editar_sesion', 'sesion_tour', p_sesion_id
    );

    RETURN p_sesion_id;

END;
$function$;

REVOKE ALL ON FUNCTION public.obtener_sesion_admin(uuid)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.obtener_sesion_admin(uuid)
TO authenticated;

REVOKE ALL ON FUNCTION public.editar_sesion_admin(
    uuid, timestamp without time zone, timestamp without time zone,
    timestamp without time zone, timestamp without time zone,
    integer, integer, boolean, text
)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.editar_sesion_admin(
    uuid, timestamp without time zone, timestamp without time zone,
    timestamp without time zone, timestamp without time zone,
    integer, integer, boolean, text
)
TO authenticated;

COMMENT ON FUNCTION public.obtener_sesion_admin(uuid) IS
'Consulta administrativa de sesion, compromisos y version para edicion.';

COMMENT ON FUNCTION public.editar_sesion_admin(
    uuid, timestamp without time zone, timestamp without time zone,
    timestamp without time zone, timestamp without time zone,
    integer, integer, boolean, text
) IS
'Edicion controlada de sesiones con proteccion de pedidos, capacidad y auditoria.';

COMMIT;
