-- Fase 4: pedidos y reservas. Ejecutar una vez, en desarrollo.
-- No procesa pagos, no emite boletos y no calcula envios.
BEGIN;

CREATE TABLE public.pedidos (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    usuario_id uuid NOT NULL REFERENCES public.perfiles(id) ON DELETE RESTRICT,
    clave_idempotencia uuid NOT NULL,
    solicitud jsonb NOT NULL CHECK (jsonb_typeof(solicitud) = 'array'),
    estado text NOT NULL DEFAULT 'reservado'
        CHECK (estado IN ('reservado', 'cancelado', 'expirado')),
    moneda text NOT NULL DEFAULT 'MXN' CHECK (moneda = 'MXN'),
    subtotal_centavos bigint NOT NULL DEFAULT 0 CHECK (subtotal_centavos >= 0),
    fecha_creacion timestamptz NOT NULL DEFAULT clock_timestamp(),
    fecha_expiracion timestamptz NOT NULL,
    fecha_cierre timestamptz,
    UNIQUE (usuario_id, clave_idempotencia),
    CHECK (fecha_expiracion > fecha_creacion),
    CHECK ((estado = 'reservado' AND fecha_cierre IS NULL)
        OR (estado IN ('cancelado', 'expirado') AND fecha_cierre IS NOT NULL))
);

CREATE UNIQUE INDEX pedidos_una_reserva_por_usuario_idx
    ON public.pedidos(usuario_id) WHERE estado = 'reservado';
CREATE INDEX pedidos_usuario_fecha_idx
    ON public.pedidos(usuario_id, fecha_creacion DESC);
CREATE INDEX pedidos_expiracion_idx
    ON public.pedidos(fecha_expiracion) WHERE estado = 'reservado';

CREATE TABLE public.pedido_items (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    pedido_id uuid NOT NULL REFERENCES public.pedidos(id) ON DELETE RESTRICT,
    tipo text NOT NULL CHECK (tipo IN ('producto', 'tour')),
    variante_id uuid REFERENCES public.variantes_producto(id) ON DELETE RESTRICT,
    sesion_tour_id uuid REFERENCES public.sesiones_tour(id) ON DELETE RESTRICT,
    cantidad integer NOT NULL CHECK (cantidad > 0),
    precio_unitario_centavos integer NOT NULL CHECK (precio_unitario_centavos > 0),
    subtotal_centavos bigint GENERATED ALWAYS AS
        (cantidad::bigint * precio_unitario_centavos) STORED,
    nombre_es text NOT NULL,
    nombre_en text,
    sku text,
    talla text,
    color text,
    fecha_inicio_tour timestamptz,
    fecha_fin_tour timestamptz,
    CHECK (
        (tipo = 'producto' AND variante_id IS NOT NULL AND sesion_tour_id IS NULL
         AND sku IS NOT NULL AND talla IS NOT NULL AND color IS NOT NULL
         AND fecha_inicio_tour IS NULL AND fecha_fin_tour IS NULL AND cantidad <= 10)
        OR
        (tipo = 'tour' AND variante_id IS NULL AND sesion_tour_id IS NOT NULL
         AND sku IS NULL AND talla IS NULL AND color IS NULL
         AND fecha_inicio_tour IS NOT NULL AND fecha_fin_tour IS NOT NULL
         AND fecha_fin_tour > fecha_inicio_tour AND cantidad <= 7)
    ),
    UNIQUE (pedido_id, variante_id),
    UNIQUE (pedido_id, sesion_tour_id)
);
CREATE INDEX pedido_items_pedido_idx ON public.pedido_items(pedido_id);
CREATE INDEX pedido_items_variante_idx ON public.pedido_items(variante_id);
CREATE INDEX pedido_items_sesion_idx ON public.pedido_items(sesion_tour_id);

ALTER TABLE public.pedidos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pedido_items ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pedidos, public.pedido_items FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.pedidos, public.pedido_items TO authenticated, service_role;

CREATE POLICY pedidos_lectura_propia ON public.pedidos
    FOR SELECT TO authenticated USING (usuario_id = (SELECT auth.uid()));
CREATE POLICY pedido_items_lectura_propia ON public.pedido_items
    FOR SELECT TO authenticated USING (EXISTS (
        SELECT 1 FROM public.pedidos p
        WHERE p.id = pedido_items.pedido_id AND p.usuario_id = (SELECT auth.uid())
    ));

-- Entrada: [{"tipo":"producto","id":"UUID de variante","cantidad":2},
--           {"tipo":"tour","id":"UUID de sesion","cantidad":1}]
-- Solo un backend de confianza puede invocar la funcion. El usuario_id se
-- debe obtener de la sesion autenticada, nunca del cuerpo de una peticion.
CREATE FUNCTION public.crear_pedido_reservado(
    p_usuario_id uuid, p_clave_idempotencia uuid, p_items jsonb
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_elem jsonb;
    v_items jsonb := '[]'::jsonb;
    v_tipo text;
    v_id uuid;
    v_cantidad integer;
    v_total_unidades integer := 0;
    v_linea record;
    v_datos record;
    v_previo record;
    v_pedido uuid;
    v_inicio timestamptz;
    v_expira timestamptz;
BEGIN
    IF p_usuario_id IS NULL OR p_clave_idempotencia IS NULL THEN
        RAISE EXCEPTION 'DATOS_INVALIDOS';
    END IF;
    IF p_items IS NULL OR jsonb_typeof(p_items) IS DISTINCT FROM 'array' THEN
        RAISE EXCEPTION 'CARRITO_INVALIDO';
    END IF;
    IF jsonb_array_length(p_items) NOT BETWEEN 1 AND 20 THEN
        RAISE EXCEPTION 'CARRITO_INVALIDO';
    END IF;
    FOR v_elem IN SELECT value FROM jsonb_array_elements(p_items) LOOP
        IF jsonb_typeof(v_elem) IS DISTINCT FROM 'object' THEN
            RAISE EXCEPTION 'ITEM_INVALIDO';
        END IF;
        IF (v_elem - ARRAY['tipo','id','cantidad']) <> '{}'::jsonb
            OR jsonb_typeof(v_elem->'tipo') IS DISTINCT FROM 'string'
            OR jsonb_typeof(v_elem->'id') IS DISTINCT FROM 'string'
            OR jsonb_typeof(v_elem->'cantidad') IS DISTINCT FROM 'number'
            OR (v_elem->>'tipo') NOT IN ('producto','tour')
            OR (v_elem->>'id') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
            OR (v_elem->>'cantidad') !~ '^[1-9][0-9]?$' THEN
            RAISE EXCEPTION 'ITEM_INVALIDO';
        END IF;
        v_tipo := v_elem->>'tipo';
        v_id := (v_elem->>'id')::uuid;
        v_cantidad := (v_elem->>'cantidad')::integer;
        IF v_cantidad > (CASE WHEN v_tipo = 'tour' THEN 7 ELSE 10 END) THEN
            RAISE EXCEPTION 'CANTIDAD_INVALIDA';
        END IF;
        IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_items) AS e(item)
                   WHERE e.item->>'tipo' = v_tipo AND e.item->>'id' = v_id::text) THEN
            RAISE EXCEPTION 'ITEM_DUPLICADO';
        END IF;
        v_total_unidades := v_total_unidades + v_cantidad;
        IF v_total_unidades > 20 THEN RAISE EXCEPTION 'CANTIDAD_TOTAL_INVALIDA'; END IF;
        v_items := v_items || jsonb_build_array(jsonb_build_object(
            'tipo', v_tipo, 'id', v_id::text, 'cantidad', v_cantidad));
    END LOOP;
    SELECT jsonb_agg(e.item ORDER BY e.item->>'tipo', e.item->>'id')
        INTO v_items FROM jsonb_array_elements(v_items) AS e(item);

    -- Serializar intentos de la misma cuenta y comprobar idempotencia.
    PERFORM pg_advisory_xact_lock(hashtextextended(p_usuario_id::text, 0));
    IF NOT EXISTS (SELECT 1 FROM public.perfiles WHERE id = p_usuario_id) THEN
        RAISE EXCEPTION 'USUARIO_INVALIDO';
    END IF;
    SELECT id, solicitud INTO v_previo FROM public.pedidos
        WHERE usuario_id = p_usuario_id AND clave_idempotencia = p_clave_idempotencia;
    IF FOUND THEN
        IF v_previo.solicitud <> v_items THEN RAISE EXCEPTION 'CLAVE_REUTILIZADA'; END IF;
        RETURN v_previo.id;
    END IF;
    IF EXISTS (SELECT 1 FROM public.pedidos WHERE usuario_id = p_usuario_id AND estado = 'reservado') THEN
        RAISE EXCEPTION 'RESERVA_ACTIVA_EXISTENTE';
    END IF;

    v_inicio := clock_timestamp();
    v_expira := v_inicio + interval '10 minutes';
    INSERT INTO public.pedidos(usuario_id, clave_idempotencia, solicitud, fecha_creacion, fecha_expiracion)
        VALUES (p_usuario_id, p_clave_idempotencia, v_items, v_inicio, v_expira)
        RETURNING id INTO v_pedido;

    -- Orden de bloqueos fijo: primero productos, luego tours, por UUID.
    -- Si falla cualquier linea, se revierte la llamada completa.
    FOR v_linea IN SELECT x.tipo, x.id, x.cantidad
        FROM jsonb_to_recordset(v_items) AS x(tipo text, id uuid, cantidad integer)
        ORDER BY x.tipo, x.id
    LOOP
        IF v_linea.tipo = 'producto' THEN
            SELECT i.disponibles, v.precio_centavos, v.sku, v.talla, v.color,
                   p.nombre_es, p.nombre_en
            INTO v_datos
            FROM public.inventario i
            JOIN public.variantes_producto v ON v.id = i.variante_id
            JOIN public.productos p ON p.id = v.producto_id
            WHERE i.variante_id = v_linea.id AND v.activo AND p.estado = 'publicado'
            FOR UPDATE OF i FOR SHARE OF v, p;
            IF NOT FOUND THEN RAISE EXCEPTION 'PRODUCTO_NO_DISPONIBLE'; END IF;
            IF v_datos.disponibles < v_linea.cantidad THEN RAISE EXCEPTION 'INVENTARIO_INSUFICIENTE'; END IF;
            UPDATE public.inventario SET reservadas = reservadas + v_linea.cantidad
                WHERE variante_id = v_linea.id;
            INSERT INTO public.pedido_items(pedido_id,tipo,variante_id,cantidad,
                precio_unitario_centavos,nombre_es,nombre_en,sku,talla,color)
            VALUES (v_pedido,'producto',v_linea.id,v_linea.cantidad,
                v_datos.precio_centavos,v_datos.nombre_es,v_datos.nombre_en,
                v_datos.sku,v_datos.talla,v_datos.color);
        ELSE
            SELECT s.disponibles,s.precio_centavos,s.fecha_inicio,s.fecha_fin,
                   s.ventas_desde,s.ventas_hasta,t.nombre_es,t.nombre_en
            INTO v_datos
            FROM public.sesiones_tour s JOIN public.tours t ON t.id = s.tour_id
            WHERE s.id = v_linea.id AND s.estado = 'programada' AND t.estado = 'publicado'
            FOR UPDATE OF s FOR SHARE OF t;
            IF NOT FOUND THEN RAISE EXCEPTION 'TOUR_NO_DISPONIBLE'; END IF;
            IF v_datos.ventas_desde > clock_timestamp()
                OR v_datos.ventas_hasta < v_expira OR v_datos.fecha_inicio <= clock_timestamp()
                OR v_datos.ventas_hasta <= clock_timestamp() THEN
                RAISE EXCEPTION 'TOUR_FUERA_DE_VENTA';
            END IF;
            IF v_datos.disponibles < v_linea.cantidad THEN RAISE EXCEPTION 'LUGARES_INSUFICIENTES'; END IF;
            UPDATE public.sesiones_tour SET reservados = reservados + v_linea.cantidad
                WHERE id = v_linea.id;
            INSERT INTO public.pedido_items(pedido_id,tipo,sesion_tour_id,cantidad,
                precio_unitario_centavos,nombre_es,nombre_en,fecha_inicio_tour,fecha_fin_tour)
            VALUES (v_pedido,'tour',v_linea.id,v_linea.cantidad,
                v_datos.precio_centavos,v_datos.nombre_es,v_datos.nombre_en,
                v_datos.fecha_inicio,v_datos.fecha_fin);
        END IF;
    END LOOP;
    IF clock_timestamp() >= v_expira THEN RAISE EXCEPTION 'RESERVA_VENCIDA'; END IF;
    UPDATE public.pedidos SET subtotal_centavos = (
        SELECT sum(subtotal_centavos) FROM public.pedido_items WHERE pedido_id = v_pedido
    ) WHERE id = v_pedido;
    RETURN v_pedido;
END;
$$;

-- Cierre de una reserva por cancelacion o expiracion. No es un reembolso.
-- La segunda llamada no libera cantidades dos veces.
CREATE FUNCTION public.liberar_pedido_reservado(p_pedido_id uuid, p_motivo text)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
    v_pedido record;
    v_linea record;
    v_estado text;
BEGIN
    IF p_motivo IS NULL OR p_motivo NOT IN ('cancelado','expirado') THEN
        RAISE EXCEPTION 'MOTIVO_INVALIDO';
    END IF;
    SELECT estado, fecha_expiracion INTO v_pedido FROM public.pedidos
        WHERE id = p_pedido_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'PEDIDO_INEXISTENTE'; END IF;
    IF v_pedido.estado <> 'reservado' THEN RETURN false; END IF;
    IF p_motivo = 'expirado' AND v_pedido.fecha_expiracion > clock_timestamp() THEN
        RETURN false;
    END IF;
    v_estado := CASE WHEN v_pedido.fecha_expiracion <= clock_timestamp() THEN 'expirado' ELSE 'cancelado' END;
    FOR v_linea IN SELECT tipo,variante_id,sesion_tour_id,cantidad
        FROM public.pedido_items WHERE pedido_id = p_pedido_id
        ORDER BY tipo, coalesce(variante_id,sesion_tour_id)
    LOOP
        IF v_linea.tipo = 'producto' THEN
            UPDATE public.inventario SET reservadas = reservadas - v_linea.cantidad
                WHERE variante_id = v_linea.variante_id AND reservadas >= v_linea.cantidad;
        ELSE
            UPDATE public.sesiones_tour SET reservados = reservados - v_linea.cantidad
                WHERE id = v_linea.sesion_tour_id AND reservados >= v_linea.cantidad;
        END IF;
        IF NOT FOUND THEN RAISE EXCEPTION 'INCONSISTENCIA_RESERVA'; END IF;
    END LOOP;
    UPDATE public.pedidos SET estado = v_estado, fecha_cierre = clock_timestamp()
        WHERE id = p_pedido_id;
    RETURN true;
END;
$$;

REVOKE ALL ON FUNCTION public.crear_pedido_reservado(uuid,uuid,jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.liberar_pedido_reservado(uuid,text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.crear_pedido_reservado(uuid,uuid,jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION public.liberar_pedido_reservado(uuid,text) TO service_role;
COMMIT;
