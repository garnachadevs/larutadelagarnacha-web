\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
DO $test$
DECLARE
  a uuid; v uuid; t uuid; s uuid; o uuid; i uuid; p uuid; p2 uuid;
  ref text; id1 text; id2 text; id3 text; id4 text; r jsonb; m bigint;
  stock integer; held integer; ver timestamptz; ver2 timestamptz;
  prod jsonb; tour jsonb; mix jsonb; addr jsonb; rol text;
  n_confirm bigint; n_pagos bigint; res text;
BEGIN
  SELECT count(*) INTO n_confirm FROM public.confirmaciones_prueba;
  SELECT count(*) INTO n_pagos FROM public.pagos WHERE estado_aplicacion='aplicado_prueba';
  FOREACH rol IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
    IF has_function_privilege(rol,'public.confirmar_venta_prueba_interna(uuid,timestamptz)','EXECUTE')
      OR has_table_privilege(rol,'public.confirmaciones_prueba','SELECT')
      OR has_table_privilege(rol,'public.confirmaciones_prueba','INSERT')
      OR has_table_privilege(rol,'public.confirmaciones_prueba','UPDATE')
      OR has_table_privilege(rol,'public.confirmaciones_prueba','DELETE')
      OR has_table_privilege(rol,'public.confirmaciones_prueba','TRUNCATE')
      OR has_table_privilege(rol,'public.pagos','UPDATE')
      OR has_table_privilege(rol,'public.pedidos','UPDATE') THEN RAISE EXCEPTION '01: permisos incorrectos'; END IF;
  END LOOP;
  IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='public.confirmaciones_prueba'::regclass) THEN RAISE EXCEPTION '01: RLS apagado'; END IF;
  RAISE NOTICE '01 OK: confirmacion privada, incluso service_role bloqueado';

  SELECT id INTO a FROM public.perfiles x WHERE x.rol='cliente' AND NOT EXISTS
    (SELECT 1 FROM public.pedidos q WHERE q.usuario_id=x.id AND q.estado='reservado') ORDER BY id LIMIT 1;
  SELECT inv.variante_id,inv.existencias,inv.reservadas INTO v,stock,held FROM public.inventario inv
    JOIN public.variantes_producto vp ON vp.id=inv.variante_id JOIN public.productos pr ON pr.id=vp.producto_id
    WHERE inv.disponibles>=2 AND vp.activo AND pr.estado='publicado' ORDER BY inv.variante_id LIMIT 1;
  SELECT id INTO t FROM public.tours WHERE estado='publicado' ORDER BY id LIMIT 1;
  IF a IS NULL OR v IS NULL OR t IS NULL THEN RAISE EXCEPTION 'Requiere cliente sin reserva, variante con dos unidades y tour publicado'; END IF;
  INSERT INTO public.sesiones_tour(tour_id,fecha_inicio,fecha_fin,ventas_desde,ventas_hasta,precio_centavos,capacidad,estado,entrega_merch_habilitada)
    VALUES(t,now()+interval '7 days',now()+interval '7 days 4 hours',now()-interval '1 day',now()+interval '6 days',155000,7,'programada',true) RETURNING id INTO s;
  prod:=jsonb_build_array(jsonb_build_object('tipo','producto','id',v,'cantidad',1));
  tour:=jsonb_build_array(jsonb_build_object('tipo','tour','id',s,'cantidad',1)); mix:=prod||tour;
  addr:='{"destinatario":"Persona de prueba","telefono":"0000000000","codigo_postal":"06000","estado":"Ciudad de México","municipio":"Cuauhtémoc","colonia":"Centro","calle":"Calle ficticia","numero_exterior":"10","pais":"MX"}'::jsonb;
  id1:='99'||lpad((floor(random()*1000000000000000)::bigint)::text,15,'0')||'1';
  id2:=left(id1,-1)||'2'; id3:=left(id1,-1)||'3'; id4:=left(id1,-1)||'4';
  IF EXISTS(SELECT 1 FROM public.pagos WHERE id_pago_proveedor IN(id1,id2,id3,id4)) THEN RAISE EXCEPTION 'Colision de ID ficticio'; END IF;
  o:=public.crear_pedido_con_recogida(a,gen_random_uuid(),mix,s);
  r:=public.iniciar_intento_pago(a,o,'999999999'); i:=(r->>'id')::uuid; ref:=r->>'referencia_externa'; m:=(r->>'monto_esperado_centavos')::bigint;
  PERFORM public.registrar_preferencia_pago(i,'lista','ficticia-'||i::text);
  ver:=clock_timestamp();
  r:=public.registrar_pago_observado(ref,id1,'999999999',m,'MXN','pending',NULL,true,ver,NULL); p:=(r->>'id')::uuid;
  IF public.confirmar_venta_prueba_interna(p,ver)<>'revision_datos' THEN RAISE EXCEPTION '02: acepto pendiente'; END IF;
  RAISE NOTICE '02 OK: un pago pendiente no confirma venta';
  ver:=clock_timestamp();
  PERFORM public.registrar_pago_observado(ref,id1,'999999999',m+1,'MXN','approved','accredited',true,ver,ver);
  IF public.confirmar_venta_prueba_interna(p,ver)<>'revision_datos' THEN RAISE EXCEPTION '03: acepto monto incorrecto'; END IF;
  ver:=clock_timestamp();
  PERFORM public.registrar_pago_observado(ref,id1,'999999998',m,'MXN','approved','accredited',true,ver,ver);
  IF public.confirmar_venta_prueba_interna(p,ver)<>'revision_datos' THEN RAISE EXCEPTION '03: acepto cuenta incorrecta'; END IF;
  ver:=clock_timestamp();
  PERFORM public.registrar_pago_observado(ref,id1,'999999999',m,'USD','approved','accredited',true,ver,ver);
  IF public.confirmar_venta_prueba_interna(p,ver)<>'revision_datos' THEN RAISE EXCEPTION '03: acepto moneda incorrecta'; END IF;
  RAISE NOTICE '03 OK: rechaza discrepancias de importe, cuenta y moneda';
  ver:=clock_timestamp();
  PERFORM public.registrar_pago_observado(ref,id1,'999999999',m,'MXN','approved','accredited',true,ver,ver);
  IF public.confirmar_venta_prueba_interna(p,ver-interval '1 second')<>'revision_version' THEN RAISE EXCEPTION '04: acepto version antigua'; END IF;
  RAISE NOTICE '04 OK: exige version observada vigente';
  ver2:=clock_timestamp();
  r:=public.registrar_pago_observado(ref,id2,'999999999',m,'MXN','approved','accredited',false,ver2,ver2); p2:=(r->>'id')::uuid;
  IF public.confirmar_venta_prueba_interna(p,ver)<>'revision_multiple' THEN RAISE EXCEPTION '05: acepto multiples aprobados'; END IF;
  ver2:=clock_timestamp();
  PERFORM public.registrar_pago_observado(ref,id2,'999999999',m,'MXN','rejected','cc_rejected_other_reason',false,ver2,NULL);
  RAISE NOTICE '05 OK: dos pagos aprobados requieren revision';
  -- Inyectar fallo en la segunda linea, despues de actualizar el producto.
  UPDATE public.sesiones_tour SET entrega_merch_habilitada=false WHERE id=s;
  BEGIN
    PERFORM public.confirmar_venta_prueba_interna(p,ver);
    RAISE EXCEPTION '06: acepto recogida deshabilitada';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'INCONSISTENCIA_CONFIRMACION' THEN RAISE; END IF;
  END;
  IF NOT EXISTS(SELECT 1 FROM public.inventario WHERE variante_id=v AND existencias=stock AND reservadas=held+1)
    OR NOT EXISTS(SELECT 1 FROM public.sesiones_tour WHERE id=s AND reservados=1 AND vendidos=0)
    OR NOT EXISTS(SELECT 1 FROM public.pedidos WHERE id=o AND estado='reservado')
    OR EXISTS(SELECT 1 FROM public.confirmaciones_prueba WHERE pedido_id=o) THEN RAISE EXCEPTION '06: cambio parcial'; END IF;
  UPDATE public.sesiones_tour SET entrega_merch_habilitada=true WHERE id=s;
  RAISE NOTICE '06 OK: rollback de confirmacion parcial producto/tour';

  res:=public.confirmar_venta_prueba_interna(p,ver);
  IF res<>'confirmado_prueba'
    OR NOT EXISTS(SELECT 1 FROM public.inventario WHERE variante_id=v AND existencias=stock-1 AND reservadas=held)
    OR NOT EXISTS(SELECT 1 FROM public.sesiones_tour WHERE id=s AND reservados=0 AND vendidos=1 AND disponibles=6)
    OR NOT EXISTS(SELECT 1 FROM public.pedidos WHERE id=o AND estado='confirmado_prueba' AND fecha_cierre IS NOT NULL)
    OR NOT EXISTS(SELECT 1 FROM public.pagos WHERE id=p AND estado_aplicacion='aplicado_prueba')
    OR NOT EXISTS(SELECT 1 FROM public.confirmaciones_prueba WHERE pedido_id=o AND pago_id=p AND monto_centavos=m) THEN RAISE EXCEPTION '07: confirmacion incorrecta'; END IF;
  RAISE NOTICE '07 OK: confirma pedido mixto, consume stock y convierte cupos reservados a vendidos';
  IF public.confirmar_venta_prueba_interna(p,ver)<>'ya_confirmado' THEN RAISE EXCEPTION '08: reproceso indebido'; END IF;
  IF public.liberar_pedido_reservado(o,'cancelado') THEN RAISE EXCEPTION '08: cancelacion indebida'; END IF;
  IF public.liberar_pedido_reservado(o,'expirado') THEN RAISE EXCEPTION '08: expiracion indebida'; END IF;
  ver2:=clock_timestamp();
  PERFORM public.registrar_pago_observado(ref,id2,'999999999',m,'MXN','approved','accredited',false,ver2,ver2);
  res:=public.confirmar_venta_prueba_interna(p2,ver2);
  IF res<>'revision_duplicado'
    OR NOT EXISTS(SELECT 1 FROM public.pagos WHERE id=p2 AND estado_aplicacion='sin_aplicar')
    OR NOT EXISTS(SELECT 1 FROM public.inventario WHERE variante_id=v AND existencias=stock-1 AND reservadas=held)
    OR NOT EXISTS(SELECT 1 FROM public.sesiones_tour WHERE id=s AND reservados=0 AND vendidos=1) THEN RAISE EXCEPTION '08: venta doble'; END IF;
  RAISE NOTICE '08 OK: repeticion, cancelacion, expiracion y segundo pago no descuentan otra vez';

  o:=public.crear_pedido_con_entrega(a,gen_random_uuid(),prod,'domicilio',addr);
  r:=public.iniciar_intento_pago(a,o,'999999999'); i:=(r->>'id')::uuid; ref:=r->>'referencia_externa'; m:=(r->>'monto_esperado_centavos')::bigint;
  PERFORM public.registrar_preferencia_pago(i,'lista','ficticia-'||i::text);
  PERFORM public.liberar_pedido_reservado(o,'cancelado');
  ver:=clock_timestamp(); r:=public.registrar_pago_observado(ref,id3,'999999999',m,'MXN','approved','accredited',true,ver,ver); p:=(r->>'id')::uuid;
  res:=public.confirmar_venta_prueba_interna(p,ver);
  IF res<>'revision_reserva_cerrada' OR NOT EXISTS(SELECT 1 FROM public.pedidos WHERE id=o AND estado='cancelado') THEN RAISE EXCEPTION '09: reactivo cancelado'; END IF;
  RAISE NOTICE '09 OK: pago posterior a cancelacion no reactiva reserva';
  o:=public.crear_pedido_con_entrega(a,gen_random_uuid(),prod,'domicilio',addr);
  r:=public.iniciar_intento_pago(a,o,'999999999'); i:=(r->>'id')::uuid; ref:=r->>'referencia_externa'; m:=(r->>'monto_esperado_centavos')::bigint;
  PERFORM public.registrar_preferencia_pago(i,'lista','ficticia-'||i::text);
  UPDATE public.pedidos SET fecha_creacion=clock_timestamp()-interval '11 minutes',fecha_expiracion=clock_timestamp()-interval '1 minute' WHERE id=o;
  ver:=clock_timestamp(); r:=public.registrar_pago_observado(ref,id4,'999999999',m,'MXN','approved','accredited',true,ver,ver); p:=(r->>'id')::uuid;
  IF public.confirmar_venta_prueba_interna(p,ver)<>'revision_reserva_cerrada' THEN RAISE EXCEPTION '10: confirmo vencido antes de cron'; END IF;
  IF NOT public.liberar_pedido_reservado(o,'expirado') THEN RAISE EXCEPTION '10: no libero vencido'; END IF;
  res:=public.confirmar_venta_prueba_interna(p,ver);
  IF res<>'revision_reserva_cerrada'
    OR NOT EXISTS(SELECT 1 FROM public.pedidos WHERE id=o AND estado='expirado') THEN RAISE EXCEPTION '10: reactivo vencido'; END IF;
  RAISE NOTICE '10 OK: reserva vencida antes y despues de liberar no se confirma';
  IF (SELECT count(*) FROM public.confirmaciones_prueba)<>n_confirm+1
    OR (SELECT count(*) FROM public.pagos WHERE estado_aplicacion='aplicado_prueba')<>n_pagos+1
    OR NOT EXISTS(SELECT 1 FROM public.inventario WHERE variante_id=v AND existencias=stock-1 AND reservadas=held)
    OR NOT EXISTS(SELECT 1 FROM public.sesiones_tour WHERE id=s AND vendidos=1 AND reservados=0) THEN RAISE EXCEPTION '11: invariantes incorrectas'; END IF;
  RAISE NOTICE '11 OK: una confirmacion y una sola aplicacion; integridad de stock y cupos';
END; $test$;
SELECT '11/11 comprobaciones aprobadas; se revierten datos de prueba' AS resultado;
ROLLBACK;
