-- Fase 5: base de envios nacionales, sin activar el checkout nuevo.
-- Ejecutar una sola vez en desarrollo, como propietario postgres.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE TABLE public.configuracion_envios (
    id smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1),
    tarifa_centavos integer NOT NULL CHECK (tarifa_centavos >= 0),
    umbral_gratis_centavos integer NOT NULL CHECK (umbral_gratis_centavos >= 0),
    envio_gratis_habilitado boolean NOT NULL DEFAULT true,
    proveedor text NOT NULL DEFAULT 'skydropx' CHECK (proveedor = 'skydropx'),
    generacion_guias text NOT NULL DEFAULT 'manual' CHECK (generacion_guias = 'manual')
);
INSERT INTO public.configuracion_envios(id,tarifa_centavos,umbral_gratis_centavos)
VALUES (1,18000,100000);

ALTER TABLE public.configuracion_envios ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.configuracion_envios FROM PUBLIC, anon, authenticated, service_role;
-- El servidor podra leer la regla para mostrar una estimacion, nunca modificarla.
GRANT SELECT ON public.configuracion_envios TO service_role;

-- Snapshot inmutable del metodo, direccion y montos de un pedido nuevo.
-- Los pedidos historicos de demostracion no se modifican ni se completan a posteriori.
CREATE TABLE public.pedido_entregas (
    pedido_id uuid PRIMARY KEY REFERENCES public.pedidos(id) ON DELETE RESTRICT,
    metodo text NOT NULL CHECK (metodo IN ('domicilio','sin_envio')),
    direccion jsonb,
    subtotal_mercancia_centavos bigint NOT NULL CHECK (subtotal_mercancia_centavos >= 0),
    subtotal_pedido_centavos bigint NOT NULL CHECK (subtotal_pedido_centavos > 0),
    tarifa_aplicada_centavos integer NOT NULL CHECK (tarifa_aplicada_centavos >= 0),
    umbral_aplicado_centavos integer NOT NULL CHECK (umbral_aplicado_centavos >= 0),
    envio_gratis_habilitado boolean NOT NULL,
    costo_envio_centavos bigint NOT NULL CHECK (costo_envio_centavos >= 0),
    total_centavos bigint GENERATED ALWAYS AS (subtotal_pedido_centavos + costo_envio_centavos) STORED,
    fecha_creacion timestamptz NOT NULL DEFAULT clock_timestamp(),
    CHECK (subtotal_mercancia_centavos <= subtotal_pedido_centavos),
    CHECK (
        (metodo = 'sin_envio' AND subtotal_mercancia_centavos = 0 AND direccion IS NULL)
        OR (metodo = 'domicilio' AND subtotal_mercancia_centavos > 0
            AND direccion IS NOT NULL AND jsonb_typeof(direccion) = 'object'
            AND direccion->>'pais' IS NOT DISTINCT FROM 'MX')
    ),
    CHECK (costo_envio_centavos = CASE
        WHEN metodo = 'sin_envio' THEN 0
        WHEN envio_gratis_habilitado AND subtotal_mercancia_centavos > umbral_aplicado_centavos THEN 0
        ELSE tarifa_aplicada_centavos END)
);
ALTER TABLE public.pedido_entregas ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pedido_entregas FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.pedido_entregas TO authenticated, service_role;
CREATE POLICY pedido_entregas_lectura_propia ON public.pedido_entregas
    FOR SELECT TO authenticated USING (EXISTS (
        SELECT 1 FROM public.pedidos p WHERE p.id = pedido_entregas.pedido_id
          AND p.usuario_id = (SELECT auth.uid())
    ));

-- Funcion interna pura: el umbral se supera estrictamente, no se iguala.
CREATE FUNCTION public.calcular_envio_centavos(
    p_mercancia bigint, p_tarifa integer, p_umbral integer, p_gratis boolean
) RETURNS bigint LANGUAGE plpgsql IMMUTABLE SET search_path = '' AS $$
BEGIN
    IF p_mercancia IS NULL OR p_mercancia < 0 OR p_tarifa IS NULL OR p_tarifa < 0
       OR p_umbral IS NULL OR p_umbral < 0 OR p_gratis IS NULL THEN
        RAISE EXCEPTION 'CONFIG_ENVIO_INVALIDA';
    END IF;
    RETURN CASE WHEN p_mercancia = 0 OR (p_gratis AND p_mercancia > p_umbral)
        THEN 0 ELSE p_tarifa END;
END;
$$;
REVOKE ALL ON FUNCTION public.calcular_envio_centavos(bigint,integer,integer,boolean)
    FROM PUBLIC, anon, authenticated, service_role;

-- Solo campos permitidos, cadenas acotadas, sin datos de tarjeta ni correo.
-- Validacion estructural, no verifica que la direccion exista o tenga cobertura.
CREATE FUNCTION public.normalizar_direccion_envio(p_direccion jsonb)
RETURNS jsonb LANGUAGE plpgsql IMMUTABLE SET search_path = '' AS $$
DECLARE
    v_clave text;
    v_valor text;
    v_direccion jsonb := '{}'::jsonb;
    v_limite integer;
BEGIN
    IF p_direccion IS NULL OR jsonb_typeof(p_direccion) IS DISTINCT FROM 'object' THEN
        RAISE EXCEPTION 'DIRECCION_INVALIDA';
    END IF;
    IF (p_direccion - ARRAY['destinatario','telefono','codigo_postal','estado','municipio',
        'colonia','calle','numero_exterior','numero_interior','referencias','pais']) <> '{}'::jsonb THEN
        RAISE EXCEPTION 'DIRECCION_INVALIDA';
    END IF;
    FOREACH v_clave IN ARRAY ARRAY['destinatario','telefono','codigo_postal','estado','municipio',
        'colonia','calle','numero_exterior','numero_interior','referencias','pais'] LOOP
        IF NOT (p_direccion ? v_clave) AND v_clave IN ('numero_interior','referencias') THEN CONTINUE; END IF;
        IF jsonb_typeof(p_direccion->v_clave) IS DISTINCT FROM 'string' THEN
            RAISE EXCEPTION 'DIRECCION_INVALIDA';
        END IF;
        v_valor := btrim(p_direccion->>v_clave);
        v_limite := CASE v_clave WHEN 'referencias' THEN 250 WHEN 'numero_exterior' THEN 30
            WHEN 'numero_interior' THEN 30 WHEN 'telefono' THEN 10 WHEN 'codigo_postal' THEN 5
            WHEN 'pais' THEN 2 ELSE 120 END;
        IF char_length(v_valor) > v_limite OR v_valor ~ '[[:cntrl:]]' THEN
            RAISE EXCEPTION 'DIRECCION_INVALIDA';
        END IF;
        IF v_valor = '' THEN
            IF v_clave IN ('numero_interior','referencias') THEN CONTINUE; END IF;
            RAISE EXCEPTION 'DIRECCION_INVALIDA';
        END IF;
        v_direccion := v_direccion || jsonb_build_object(v_clave,v_valor);
    END LOOP;
    IF v_direccion->>'pais' IS DISTINCT FROM 'MX' OR (v_direccion->>'telefono') !~ '^[0-9]{10}$'
       OR (v_direccion->>'codigo_postal') !~ '^[0-9]{5}$' THEN
        RAISE EXCEPTION 'DIRECCION_INVALIDA';
    END IF;
    RETURN v_direccion;
END;
$$;
REVOKE ALL ON FUNCTION public.normalizar_direccion_envio(jsonb) FROM PUBLIC, anon, authenticated, service_role;

-- Nueva entrada transaccional. NO se concede EXECUTE a service_role todavia:
-- el checkout de demo actual solo conoce el subtotal. Habilitar junto a la
-- actualizacion completa de Next.js y del calculo de Mercado Pago.
CREATE FUNCTION public.crear_pedido_con_entrega(
    p_usuario_id uuid, p_clave_idempotencia uuid, p_items jsonb,
    p_metodo text, p_direccion jsonb
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    v_pedido uuid;
    v_previo uuid;
    v_direccion jsonb;
    v_entrega public.pedido_entregas%ROWTYPE;
    v_config public.configuracion_envios%ROWTYPE;
    v_mercancia bigint;
    v_subtotal bigint;
    v_expira timestamptz;
    v_costo bigint;
BEGIN
    IF p_usuario_id IS NULL OR p_clave_idempotencia IS NULL THEN RAISE EXCEPTION 'DATOS_INVALIDOS'; END IF;
    IF p_metodo = 'domicilio' THEN
        v_direccion := public.normalizar_direccion_envio(p_direccion);
    ELSIF p_metodo = 'sin_envio' THEN
        IF p_direccion IS NOT NULL THEN RAISE EXCEPTION 'DIRECCION_NO_APLICA'; END IF;
    ELSE
        RAISE EXCEPTION 'METODO_ENTREGA_INVALIDO';
    END IF;
    -- Mismo bloqueo por usuario que el RPC existente, incluidos intentos simultaneos.
    PERFORM pg_advisory_xact_lock(hashtextextended(p_usuario_id::text,0));
    SELECT id INTO v_previo FROM public.pedidos
      WHERE usuario_id = p_usuario_id AND clave_idempotencia = p_clave_idempotencia;
    IF FOUND THEN
        SELECT * INTO v_entrega FROM public.pedido_entregas WHERE pedido_id = v_previo;
        IF NOT FOUND THEN RAISE EXCEPTION 'PEDIDO_LEGADO'; END IF;
        IF v_entrega.metodo IS DISTINCT FROM p_metodo OR v_entrega.direccion IS DISTINCT FROM v_direccion THEN
            RAISE EXCEPTION 'CLAVE_REUTILIZADA';
        END IF;
        -- El RPC original verifica que la seleccion normalizada sea identica.
        RETURN public.crear_pedido_reservado(p_usuario_id,p_clave_idempotencia,p_items);
    END IF;
    v_pedido := public.crear_pedido_reservado(p_usuario_id,p_clave_idempotencia,p_items);
    SELECT subtotal_centavos,fecha_expiracion INTO STRICT v_subtotal,v_expira
        FROM public.pedidos WHERE id = v_pedido FOR UPDATE;
    SELECT COALESCE(sum(subtotal_centavos),0) INTO v_mercancia
        FROM public.pedido_items WHERE pedido_id = v_pedido AND tipo = 'producto';
    IF (v_mercancia > 0 AND p_metodo <> 'domicilio') OR (v_mercancia = 0 AND p_metodo <> 'sin_envio') THEN
        RAISE EXCEPTION 'METODO_ENTREGA_INVALIDO';
    END IF;
    SELECT * INTO v_config FROM public.configuracion_envios WHERE id = 1 FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'CONFIG_ENVIO_INVALIDA'; END IF;
    v_costo := public.calcular_envio_centavos(v_mercancia,v_config.tarifa_centavos,
        v_config.umbral_gratis_centavos,v_config.envio_gratis_habilitado);
    IF clock_timestamp() >= v_expira THEN RAISE EXCEPTION 'RESERVA_VENCIDA'; END IF;
    INSERT INTO public.pedido_entregas(pedido_id,metodo,direccion,subtotal_mercancia_centavos,
        subtotal_pedido_centavos,tarifa_aplicada_centavos,umbral_aplicado_centavos,
        envio_gratis_habilitado,costo_envio_centavos)
    VALUES (v_pedido,p_metodo,v_direccion,v_mercancia,v_subtotal,v_config.tarifa_centavos,
        v_config.umbral_gratis_centavos,v_config.envio_gratis_habilitado,v_costo);
    RETURN v_pedido;
END;
$$;
REVOKE ALL ON FUNCTION public.crear_pedido_con_entrega(uuid,uuid,jsonb,text,jsonb)
    FROM PUBLIC, anon, authenticated, service_role;
COMMIT;
