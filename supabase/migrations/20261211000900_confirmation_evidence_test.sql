-- Puente privado entre evidencia y confirmacion. No activa ventas desde el backend.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
CREATE FUNCTION public.confirmar_venta_con_evidencia_prueba(p_pago_id uuid,p_version timestamptz)
RETURNS text LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE
  v_config public.cuentas_pago_prueba%ROWTYPE;
  v_pedido public.pedidos%ROWTYPE;
  v_intento public.intentos_pago%ROWTYPE;
  v_pago public.pagos%ROWTYPE;
  v_evidencia public.evidencias_pago_prueba%ROWTYPE;
  v_pedido_id uuid; v_intento_id uuid;
BEGIN
  IF p_pago_id IS NULL OR p_version IS NULL OR NOT isfinite(p_version) THEN
    RAISE EXCEPTION 'DATOS_CONFIRMACION_INVALIDOS';
  END IF;
  -- Configuracion -> pedido -> intento -> pago -> evidencia -> stock/sesiones.
  -- No llamar despues de registrar la evidencia en la misma transaccion:
  -- ese RPC ya adquiere locks de intento/pago y no debe invertir el orden.
  SELECT * INTO STRICT v_config FROM public.cuentas_pago_prueba WHERE unica FOR SHARE;
  SELECT i.pedido_id,i.id INTO v_pedido_id,v_intento_id FROM public.pagos p
    JOIN public.intentos_pago i ON i.id=p.intento_id WHERE p.id=p_pago_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'PAGO_INEXISTENTE'; END IF;
  SELECT * INTO STRICT v_pedido FROM public.pedidos WHERE id=v_pedido_id FOR UPDATE;
  SELECT * INTO STRICT v_intento FROM public.intentos_pago WHERE id=v_intento_id FOR UPDATE;
  SELECT * INTO STRICT v_pago FROM public.pagos WHERE id=p_pago_id FOR UPDATE;
  IF v_intento.pedido_id<>v_pedido.id OR v_pago.intento_id<>v_intento.id THEN
    RAISE EXCEPTION 'VINCULO_INCONSISTENTE';
  END IF;
  IF v_intento.modo<>'prueba' OR v_pago.modo<>'prueba' THEN RETURN 'revision_datos'; END IF;
  IF v_pago.fecha_actualizacion_proveedor IS DISTINCT FROM p_version THEN RETURN 'revision_version'; END IF;
  SELECT * INTO v_evidencia FROM public.evidencias_pago_prueba
    WHERE pago_id=p_pago_id AND version_proveedor=p_version FOR UPDATE;
  IF NOT FOUND THEN RETURN 'revision_evidencia'; END IF;
  -- Ventana conservadora de frescura de la ultima consulta, no de la fecha de pago.
  IF v_evidencia.invalidada OR v_evidencia.vendedor_id<>v_config.vendedor_id
    OR v_evidencia.comprador_id<>v_config.comprador_id
    OR v_pago.id_cuenta_observada<>v_config.vendedor_id
    OR v_intento.id_cuenta_proveedor<>v_config.vendedor_id
    OR NOT isfinite(v_evidencia.fecha_verificacion)
    OR v_evidencia.fecha_verificacion>clock_timestamp()
    OR v_evidencia.fecha_verificacion<clock_timestamp()-interval '2 minutes'
  THEN RETURN 'revision_evidencia'; END IF;
  IF v_pago.estado_proveedor<>'approved' OR v_pago.detalle_proveedor IS DISTINCT FROM 'accredited' THEN
    RETURN 'revision_datos';
  END IF;
  -- El nucleo vuelve a verificar reserva, importes, moneda, fechas, duplicados,
  -- integridad de items e inventario. No se concede acceso directo al nucleo.
  RETURN public.confirmar_venta_prueba_interna(p_pago_id,p_version);
END; $$;
REVOKE ALL ON FUNCTION public.confirmar_venta_con_evidencia_prueba(uuid,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.confirmar_venta_prueba_interna(uuid,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
