-- Entrega de toda la mercancia de un pedido en una sesion incluida y habilitada.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';
ALTER TABLE public.pedido_entregas ADD COLUMN sesion_recogida_id uuid;
-- Sustituir exclusivamente las tres restricciones de metodo de la migracion base.
DO $$
DECLARE c record; n integer := 0;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
    WHERE conrelid='public.pedido_entregas'::regclass AND contype='c'
    AND (SELECT attnum FROM pg_attribute WHERE attrelid=conrelid AND attname='metodo') = ANY(conkey)
  LOOP
    EXECUTE format('ALTER TABLE public.pedido_entregas DROP CONSTRAINT %I', c.conname);
    n := n+1;
  END LOOP;
  IF n<>3 THEN RAISE EXCEPTION 'Restricciones de entrega inesperadas: %', n; END IF;
END; $$;
ALTER TABLE public.pedido_entregas
  ADD CONSTRAINT pedido_entregas_metodo_valido CHECK (metodo IN ('domicilio','sin_envio','recogida_tour')),
  ADD CONSTRAINT pedido_entregas_destino_valido CHECK (
    (metodo='sin_envio' AND subtotal_mercancia_centavos=0 AND direccion IS NULL AND sesion_recogida_id IS NULL)
    OR (metodo='domicilio' AND subtotal_mercancia_centavos>0 AND direccion IS NOT NULL
        AND jsonb_typeof(direccion)='object' AND direccion->>'pais' IS NOT DISTINCT FROM 'MX' AND sesion_recogida_id IS NULL)
    OR (metodo='recogida_tour' AND subtotal_mercancia_centavos>0 AND direccion IS NULL AND sesion_recogida_id IS NOT NULL)
  ),
  ADD CONSTRAINT pedido_entregas_costo_valido CHECK (costo_envio_centavos=CASE
    WHEN metodo IN ('sin_envio','recogida_tour') THEN 0
    WHEN envio_gratis_habilitado AND subtotal_mercancia_centavos>umbral_aplicado_centavos THEN 0
    ELSE tarifa_aplicada_centavos END),
  ADD CONSTRAINT pedido_entregas_sesion_propia_fk FOREIGN KEY (pedido_id,sesion_recogida_id)
    REFERENCES public.pedido_items(pedido_id,sesion_tour_id) ON DELETE RESTRICT;

-- Entrada adicional: no modifica el RPC de domicilio, ni su idempotencia.
CREATE FUNCTION public.crear_pedido_con_recogida(
  p_usuario_id uuid, p_clave_idempotencia uuid, p_items jsonb, p_sesion_id uuid
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE
  v_pedido uuid; v_previo uuid; v_entrega public.pedido_entregas%ROWTYPE;
  v_config public.configuracion_envios%ROWTYPE;
  v_mercancia bigint; v_subtotal bigint; v_expira timestamptz;
BEGIN
  IF p_usuario_id IS NULL OR p_clave_idempotencia IS NULL OR p_sesion_id IS NULL THEN
    RAISE EXCEPTION 'METODO_ENTREGA_INVALIDO';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(p_usuario_id::text,0));
  SELECT id INTO v_previo FROM public.pedidos WHERE usuario_id=p_usuario_id AND clave_idempotencia=p_clave_idempotencia;
  IF FOUND THEN
    SELECT * INTO v_entrega FROM public.pedido_entregas WHERE pedido_id=v_previo;
    IF NOT FOUND THEN RAISE EXCEPTION 'PEDIDO_LEGADO'; END IF;
    IF v_entrega.metodo IS DISTINCT FROM 'recogida_tour' OR v_entrega.sesion_recogida_id IS DISTINCT FROM p_sesion_id THEN
      RAISE EXCEPTION 'CLAVE_REUTILIZADA';
    END IF;
    RETURN public.crear_pedido_reservado(p_usuario_id,p_clave_idempotencia,p_items);
  END IF;
  -- El RPC interno bloquea inventario y sesiones en el orden canonico.
  v_pedido := public.crear_pedido_reservado(p_usuario_id,p_clave_idempotencia,p_items);
  SELECT subtotal_centavos,fecha_expiracion INTO STRICT v_subtotal,v_expira FROM public.pedidos WHERE id=v_pedido FOR UPDATE;
  SELECT COALESCE(sum(subtotal_centavos),0) INTO v_mercancia FROM public.pedido_items WHERE pedido_id=v_pedido AND tipo='producto';
  IF v_mercancia<=0 THEN RAISE EXCEPTION 'METODO_ENTREGA_INVALIDO'; END IF;
  -- Solo una sesion incluida en el pedido, ya bloqueada por el RPC interno.
  IF NOT EXISTS (SELECT 1 FROM public.pedido_items WHERE pedido_id=v_pedido AND tipo='tour' AND sesion_tour_id=p_sesion_id) THEN
    RAISE EXCEPTION 'RECOGIDA_NO_DISPONIBLE';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.sesiones_tour s JOIN public.tours t ON t.id=s.tour_id
    WHERE s.id=p_sesion_id AND s.entrega_merch_habilitada AND s.estado='programada' AND t.estado='publicado'
      AND s.fecha_inicio>clock_timestamp() AND s.ventas_desde<=clock_timestamp() AND s.ventas_hasta>=v_expira) THEN
    RAISE EXCEPTION 'RECOGIDA_NO_DISPONIBLE';
  END IF;
  SELECT * INTO v_config FROM public.configuracion_envios WHERE id=1 FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'CONFIG_ENVIO_INVALIDA'; END IF;
  IF clock_timestamp()>=v_expira THEN RAISE EXCEPTION 'RESERVA_VENCIDA'; END IF;
  INSERT INTO public.pedido_entregas(pedido_id,metodo,direccion,sesion_recogida_id,subtotal_mercancia_centavos,
    subtotal_pedido_centavos,tarifa_aplicada_centavos,umbral_aplicado_centavos,envio_gratis_habilitado,costo_envio_centavos)
  VALUES(v_pedido,'recogida_tour',NULL,p_sesion_id,v_mercancia,v_subtotal,v_config.tarifa_centavos,v_config.umbral_gratis_centavos,v_config.envio_gratis_habilitado,0);
  RETURN v_pedido;
END; $$;
REVOKE ALL ON FUNCTION public.crear_pedido_con_recogida(uuid,uuid,jsonb,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.crear_pedido_con_recogida(uuid,uuid,jsonb,uuid) TO service_role;
COMMIT;
