-- Solo ambiente de prueba. No llama a Mercado Pago ni aplica pagos a pedidos.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- El servidor obtiene p_usuario_id de una sesion validada y la cuenta de su
-- configuracion privada. Solo el proceso que recibe crear=true puede llamar
-- a la API de preferencias. No reintentar automaticamente una creacion ambigua.
CREATE FUNCTION public.iniciar_intento_pago(p_usuario_id uuid, p_pedido_id uuid, p_cuenta text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
    v_pedido public.pedidos%ROWTYPE;
    v_intento public.intentos_pago%ROWTYPE;
    v_total bigint;
    v_crear boolean := false;
BEGIN
    IF p_usuario_id IS NULL OR p_pedido_id IS NULL OR p_cuenta IS NULL OR p_cuenta !~ '^[0-9]{1,30}$' THEN
        RAISE EXCEPTION 'DATOS_PAGO_INVALIDOS';
    END IF;
    SELECT * INTO v_pedido FROM public.pedidos WHERE id=p_pedido_id AND usuario_id=p_usuario_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'PEDIDO_NO_DISPONIBLE'; END IF;
    IF v_pedido.estado <> 'reservado' OR v_pedido.fecha_expiracion <= clock_timestamp() THEN
        RAISE EXCEPTION 'RESERVA_NO_VIGENTE';
    END IF;
    SELECT total_centavos INTO v_total FROM public.pedido_entregas WHERE pedido_id=p_pedido_id;
    IF NOT FOUND OR v_total IS NULL OR v_total<=0 THEN RAISE EXCEPTION 'PEDIDO_SIN_TOTAL'; END IF;
    SELECT * INTO v_intento FROM public.intentos_pago WHERE pedido_id=p_pedido_id FOR UPDATE;
    IF FOUND THEN
        IF v_intento.id_cuenta_proveedor <> p_cuenta THEN RAISE EXCEPTION 'CUENTA_PAGO_DISTINTA'; END IF;
    ELSE
        INSERT INTO public.intentos_pago(pedido_id,monto_esperado_centavos,id_cuenta_proveedor)
        VALUES(p_pedido_id,v_total,p_cuenta) RETURNING * INTO v_intento;
        v_crear := true;
    END IF;
    RETURN jsonb_build_object('id',v_intento.id,'referencia_externa',v_intento.referencia_externa,
        'monto_esperado_centavos',v_intento.monto_esperado_centavos,'moneda',v_intento.moneda,
        'estado_preferencia',v_intento.estado_preferencia,'id_preferencia',v_intento.id_preferencia,
        'fecha_expiracion',v_pedido.fecha_expiracion,'crear',v_crear);
END; $$;

-- Registrar el resultado de crear la preferencia. Una respuesta incierta no
-- autoriza generar otra. Solo una recuperacion verificada puede pasar a lista.
-- Se conserva la respuesta aun si el pedido expiro durante la llamada externa.
CREATE FUNCTION public.registrar_preferencia_pago(p_intento_id uuid, p_estado text, p_preferencia text)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v public.intentos_pago%ROWTYPE;
BEGIN
    IF p_intento_id IS NULL OR p_estado IS NULL OR p_estado NOT IN ('lista','incierta','fallida')
       OR (p_estado='lista' AND (p_preferencia IS NULL OR char_length(p_preferencia) NOT BETWEEN 1 AND 200 OR p_preferencia<>btrim(p_preferencia)))
       OR (p_estado<>'lista' AND p_preferencia IS NOT NULL) THEN
        RAISE EXCEPTION 'PREFERENCIA_INVALIDA';
    END IF;
    SELECT * INTO v FROM public.intentos_pago WHERE id=p_intento_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'INTENTO_INEXISTENTE'; END IF;
    IF v.estado_preferencia=p_estado AND v.id_preferencia IS NOT DISTINCT FROM p_preferencia THEN
        RETURN v.estado_preferencia;
    END IF;
    IF NOT (v.estado_preferencia='creando' OR (v.estado_preferencia='incierta' AND p_estado='lista')) THEN
        RAISE EXCEPTION 'TRANSICION_PREFERENCIA_INVALIDA';
    END IF;
    UPDATE public.intentos_pago SET estado_preferencia=p_estado,id_preferencia=p_preferencia,
        fecha_actualizacion=clock_timestamp() WHERE id=v.id;
    RETURN p_estado;
END; $$;

-- Entrada exclusiva del servidor tras consultar la API del proveedor con su
-- token de prueba. No aceptar datos del navegador ni el payload del webhook
-- como evidencia. El servidor valida ambiente, cuenta y correlacion externa;
-- aqui conservamos discrepancias de importe, moneda y cuenta para conciliacion.
-- Nunca confirma un pedido; estado_aplicacion conserva sin_aplicar.
CREATE FUNCTION public.registrar_pago_observado(
    p_referencia text,p_id_pago text,p_cuenta text,p_monto bigint,p_moneda text,
    p_estado text,p_detalle text,p_live_mode boolean,p_actualizado timestamptz,p_aprobado timestamptz
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
    v_intento public.intentos_pago%ROWTYPE;
    v_pago public.pagos%ROWTYPE;
    v_resultado text;
BEGIN
    IF p_referencia IS NULL OR char_length(p_referencia)>200 OR p_id_pago IS NULL OR p_id_pago !~ '^[0-9]{1,30}$'
       OR p_cuenta IS NULL OR p_cuenta !~ '^[0-9]{1,30}$' OR p_monto IS NULL OR p_monto<0
       OR p_moneda IS NULL OR p_moneda !~ '^[A-Z]{3}$' OR p_estado IS NULL OR p_estado !~ '^[a-z_]{1,60}$'
       OR char_length(p_detalle)>120 OR p_actualizado IS NULL OR NOT isfinite(p_actualizado)
       OR (p_aprobado IS NOT NULL AND NOT isfinite(p_aprobado)) THEN
        RAISE EXCEPTION 'OBSERVACION_INVALIDA';
    END IF;
    SELECT * INTO v_intento FROM public.intentos_pago WHERE referencia_externa=p_referencia FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'REFERENCIA_DESCONOCIDA'; END IF;
    INSERT INTO public.pagos(intento_id,modo,id_pago_proveedor,id_cuenta_observada,referencia_observada,
        monto_observado_centavos,moneda_observada,estado_proveedor,detalle_proveedor,live_mode_proveedor,
        fecha_actualizacion_proveedor,fecha_aprobacion_proveedor)
    VALUES(v_intento.id,v_intento.modo,p_id_pago,p_cuenta,p_referencia,p_monto,p_moneda,p_estado,p_detalle,
        p_live_mode,p_actualizado,p_aprobado)
    ON CONFLICT (modo,id_pago_proveedor) DO NOTHING RETURNING * INTO v_pago;
    IF FOUND THEN
        v_resultado := 'nuevo';
    ELSE
        SELECT * INTO STRICT v_pago FROM public.pagos WHERE modo=v_intento.modo AND id_pago_proveedor=p_id_pago FOR UPDATE;
        IF v_pago.intento_id<>v_intento.id THEN RAISE EXCEPTION 'PAGO_VINCULADO_A_OTRO_INTENTO'; END IF;
        IF p_actualizado<v_pago.fecha_actualizacion_proveedor THEN
            v_resultado := 'antiguo';
        ELSIF p_actualizado=v_pago.fecha_actualizacion_proveedor THEN
            IF ROW(p_cuenta,p_referencia,p_monto,p_moneda,p_estado,p_detalle,p_live_mode,p_aprobado)
               IS DISTINCT FROM ROW(v_pago.id_cuenta_observada,v_pago.referencia_observada,v_pago.monto_observado_centavos,
                   v_pago.moneda_observada,v_pago.estado_proveedor,v_pago.detalle_proveedor,v_pago.live_mode_proveedor,v_pago.fecha_aprobacion_proveedor) THEN
                RAISE EXCEPTION 'OBSERVACION_CONFLICTIVA';
            END IF;
            UPDATE public.pagos SET fecha_ultima_observacion=clock_timestamp() WHERE id=v_pago.id;
            v_resultado := 'duplicado';
        ELSE
            UPDATE public.pagos SET id_cuenta_observada=p_cuenta,referencia_observada=p_referencia,
                monto_observado_centavos=p_monto,moneda_observada=p_moneda,estado_proveedor=p_estado,
                detalle_proveedor=p_detalle,live_mode_proveedor=p_live_mode,fecha_actualizacion_proveedor=p_actualizado,
                fecha_aprobacion_proveedor=p_aprobado,fecha_ultima_observacion=clock_timestamp()
            WHERE id=v_pago.id RETURNING * INTO v_pago;
            v_resultado := 'actualizado';
        END IF;
    END IF;
    RETURN jsonb_build_object('id',v_pago.id,'resultado',v_resultado,'estado_proveedor',v_pago.estado_proveedor,
        'estado_aplicacion',v_pago.estado_aplicacion,
        'importe_coincide',v_pago.monto_observado_centavos=v_intento.monto_esperado_centavos,
        'moneda_coincide',v_pago.moneda_observada=v_intento.moneda,
        'cuenta_coincide',v_pago.id_cuenta_observada=v_intento.id_cuenta_proveedor);
END; $$;

REVOKE ALL ON FUNCTION public.iniciar_intento_pago(uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.registrar_preferencia_pago(uuid,text,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.registrar_pago_observado(text,text,text,bigint,text,text,text,boolean,timestamptz,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
-- Aun no se conecta a Next.js. Los RPC son accesibles solo al backend privado.
GRANT EXECUTE ON FUNCTION public.iniciar_intento_pago(uuid,uuid,text) TO service_role;
GRANT EXECUTE ON FUNCTION public.registrar_preferencia_pago(uuid,text,text) TO service_role;
GRANT EXECUTE ON FUNCTION public.registrar_pago_observado(text,text,text,bigint,text,text,text,boolean,timestamptz,timestamptz) TO service_role;
COMMIT;
