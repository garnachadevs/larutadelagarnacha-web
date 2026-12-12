-- Nucleo de confirmacion para pruebas SQL. NO habilitar desde la aplicacion.
-- Los seis pagos existentes carecen de evidencia persistente del comprador.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';

-- Sustituir solo los dos CHECK que dependen de estado en la tabla original.
DO $$
DECLARE c record; n integer:=0;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
    WHERE conrelid='public.pedidos'::regclass AND contype='c'
      AND (SELECT attnum FROM pg_attribute WHERE attrelid=conrelid AND attname='estado')=ANY(conkey)
  LOOP
    EXECUTE format('ALTER TABLE public.pedidos DROP CONSTRAINT %I',c.conname);
    n:=n+1;
  END LOOP;
  IF n<>2 THEN RAISE EXCEPTION 'Restricciones de estado inesperadas: %',n; END IF;
END; $$;
ALTER TABLE public.pedidos
  ADD CONSTRAINT pedidos_estado_valido CHECK (estado IN ('reservado','cancelado','expirado','confirmado_prueba')),
  ADD CONSTRAINT pedidos_cierre_valido CHECK ((estado='reservado' AND fecha_cierre IS NULL)
    OR (estado IN ('cancelado','expirado','confirmado_prueba') AND fecha_cierre IS NOT NULL));
ALTER TABLE public.pagos DROP CONSTRAINT pagos_aun_no_aplicables,
  ADD CONSTRAINT pagos_aplicacion_prueba_valida CHECK (estado_aplicacion IN ('sin_aplicar','aplicado_prueba'));
CREATE UNIQUE INDEX pagos_una_aplicacion_prueba_idx ON public.pagos(intento_id) WHERE estado_aplicacion='aplicado_prueba';

-- Constancia historica separada del estado mutable informado por el proveedor.
CREATE TABLE public.confirmaciones_prueba (
  pedido_id uuid PRIMARY KEY REFERENCES public.pedidos(id) ON DELETE RESTRICT,
  pago_id uuid NOT NULL UNIQUE REFERENCES public.pagos(id) ON DELETE RESTRICT,
  monto_centavos bigint NOT NULL CHECK (monto_centavos>0),
  moneda text NOT NULL CHECK (moneda='MXN'),
  fecha_aprobacion_proveedor timestamptz NOT NULL,
  fecha_actualizacion_proveedor timestamptz NOT NULL,
  fecha_confirmacion timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK (fecha_aprobacion_proveedor<=fecha_actualizacion_proveedor)
);
ALTER TABLE public.confirmaciones_prueba ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.confirmaciones_prueba FROM PUBLIC,anon,authenticated,service_role;

-- Solo propietario/administrador en pruebas SQL. No se verifica aqui la identidad
-- del comprador contra la API; no se permite llamar desde Next.js ni conciliacion.
-- Lock canonico: pedido -> intento -> pago -> inventario -> sesiones.
CREATE FUNCTION public.confirmar_venta_prueba_interna(p_pago_id uuid,p_version timestamptz)
RETURNS text LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE
  v_pedido public.pedidos%ROWTYPE;
  v_intento public.intentos_pago%ROWTYPE;
  v_pago public.pagos%ROWTYPE;
  v_entrega public.pedido_entregas%ROWTYPE;
  v_pedido_id uuid; v_intento_id uuid; v_confirmado uuid;
  v_linea record; v_subtotal bigint; v_mercancia bigint;
BEGIN
  IF p_pago_id IS NULL OR p_version IS NULL OR NOT isfinite(p_version) THEN RAISE EXCEPTION 'DATOS_CONFIRMACION_INVALIDOS'; END IF;
  SELECT i.pedido_id,i.id INTO v_pedido_id,v_intento_id FROM public.pagos p
    JOIN public.intentos_pago i ON i.id=p.intento_id WHERE p.id=p_pago_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'PAGO_INEXISTENTE'; END IF;
  SELECT * INTO STRICT v_pedido FROM public.pedidos WHERE id=v_pedido_id FOR UPDATE;
  SELECT * INTO STRICT v_intento FROM public.intentos_pago WHERE id=v_intento_id FOR UPDATE;
  SELECT * INTO STRICT v_pago FROM public.pagos WHERE id=p_pago_id FOR UPDATE;
  IF v_intento.pedido_id<>v_pedido.id OR v_pago.intento_id<>v_intento.id THEN RAISE EXCEPTION 'VINCULO_INCONSISTENTE'; END IF;
  SELECT pago_id INTO v_confirmado FROM public.confirmaciones_prueba WHERE pedido_id=v_pedido.id;
  IF FOUND THEN
    IF v_pedido.estado<>'confirmado_prueba' THEN RAISE EXCEPTION 'CONFIRMACION_INCONSISTENTE'; END IF;
    IF v_confirmado=p_pago_id THEN
      IF v_pago.estado_aplicacion<>'aplicado_prueba' THEN RAISE EXCEPTION 'CONFIRMACION_INCONSISTENTE'; END IF;
      RETURN 'ya_confirmado';
    END IF;
    RETURN 'revision_duplicado';
  END IF;
  IF v_pedido.estado='confirmado_prueba' OR v_pago.estado_aplicacion<>'sin_aplicar' THEN RAISE EXCEPTION 'CONFIRMACION_INCONSISTENTE'; END IF;
  IF v_pedido.estado<>'reservado' OR v_pedido.fecha_expiracion<=clock_timestamp() THEN RETURN 'revision_reserva_cerrada'; END IF;
  IF v_pago.fecha_actualizacion_proveedor IS DISTINCT FROM p_version THEN RETURN 'revision_version'; END IF;
  SELECT * INTO v_entrega FROM public.pedido_entregas WHERE pedido_id=v_pedido.id;
  IF NOT FOUND THEN RETURN 'revision_datos'; END IF;
  IF v_intento.modo<>'prueba' OR v_pago.modo<>'prueba' OR v_intento.estado_preferencia<>'lista'
    OR v_pago.estado_proveedor<>'approved' OR v_pago.detalle_proveedor IS DISTINCT FROM 'accredited'
    OR v_pago.id_cuenta_observada<>v_intento.id_cuenta_proveedor
    OR v_pago.referencia_observada<>v_intento.referencia_externa
    OR v_pago.moneda_observada<>'MXN' OR v_pago.moneda_observada<>v_intento.moneda
    OR v_pago.monto_observado_centavos<>v_intento.monto_esperado_centavos
    OR v_intento.monto_esperado_centavos<>v_entrega.total_centavos
    OR v_pago.live_mode_proveedor IS NULL OR v_pago.fecha_aprobacion_proveedor IS NULL
    OR v_pago.fecha_aprobacion_proveedor<v_intento.fecha_creacion
    OR v_pago.fecha_aprobacion_proveedor>=v_pedido.fecha_expiracion
    OR v_pago.fecha_aprobacion_proveedor>clock_timestamp()
    OR v_pago.fecha_aprobacion_proveedor>v_pago.fecha_actualizacion_proveedor
    OR v_pago.fecha_actualizacion_proveedor>clock_timestamp()
  THEN RETURN 'revision_datos'; END IF;
  -- El RPC de observacion adquiere el lock de intento antes de insertar/actualizar.
  -- Mientras mantenemos ese lock no puede aparecer otro aprobado concurrente.
  IF (SELECT count(*) FROM public.pagos WHERE intento_id=v_intento.id AND estado_proveedor='approved')<>1 THEN
    RETURN 'revision_multiple';
  END IF;
  SELECT sum(subtotal_centavos),coalesce(sum(subtotal_centavos) FILTER (WHERE tipo='producto'),0)
    INTO v_subtotal,v_mercancia FROM public.pedido_items WHERE pedido_id=v_pedido.id;
  IF v_subtotal IS DISTINCT FROM v_pedido.subtotal_centavos OR v_subtotal IS DISTINCT FROM v_entrega.subtotal_pedido_centavos
     OR v_mercancia IS DISTINCT FROM v_entrega.subtotal_mercancia_centavos THEN RAISE EXCEPTION 'INCONSISTENCIA_ITEMS'; END IF;
  FOR v_linea IN SELECT tipo,variante_id,sesion_tour_id,cantidad FROM public.pedido_items
    WHERE pedido_id=v_pedido.id ORDER BY tipo,coalesce(variante_id,sesion_tour_id)
  LOOP
    IF v_linea.tipo='producto' THEN
      UPDATE public.inventario SET existencias=existencias-v_linea.cantidad,reservadas=reservadas-v_linea.cantidad
        WHERE variante_id=v_linea.variante_id AND reservadas>=v_linea.cantidad AND existencias>=v_linea.cantidad;
    ELSE
      UPDATE public.sesiones_tour SET reservados=reservados-v_linea.cantidad,vendidos=vendidos+v_linea.cantidad
        WHERE id=v_linea.sesion_tour_id AND reservados>=v_linea.cantidad AND estado='programada'
          AND fecha_inicio>clock_timestamp()
          AND (v_entrega.sesion_recogida_id IS DISTINCT FROM id OR entrega_merch_habilitada);
    END IF;
    IF NOT FOUND THEN RAISE EXCEPTION 'INCONSISTENCIA_CONFIRMACION'; END IF;
  END LOOP;
  -- Si vencio mientras esperabamos un lock, revertir tambien las lineas anteriores.
  IF v_pedido.fecha_expiracion<=clock_timestamp() THEN RAISE EXCEPTION 'RESERVA_VENCIDA_CONFIRMACION'; END IF;
  INSERT INTO public.confirmaciones_prueba(pedido_id,pago_id,monto_centavos,moneda,fecha_aprobacion_proveedor,fecha_actualizacion_proveedor)
    VALUES(v_pedido.id,v_pago.id,v_pago.monto_observado_centavos,v_pago.moneda_observada,v_pago.fecha_aprobacion_proveedor,v_pago.fecha_actualizacion_proveedor);
  UPDATE public.pagos SET estado_aplicacion='aplicado_prueba' WHERE id=v_pago.id;
  UPDATE public.pedidos SET estado='confirmado_prueba',fecha_cierre=clock_timestamp() WHERE id=v_pedido.id;
  RETURN 'confirmado_prueba';
END; $$;
REVOKE ALL ON FUNCTION public.confirmar_venta_prueba_interna(uuid,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
