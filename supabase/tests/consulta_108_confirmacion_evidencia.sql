\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
DO $test$
DECLARE
  a uuid; v uuid; o uuid; i uuid; p uuid; p2 uuid; t uuid; s uuid;
  ref text; id1 text; id2 text; id3 text; r jsonb; m bigint;
  stock integer; held integer; ver timestamptz; ver2 timestamptz; approved_at timestamptz;
  mix jsonb; prod jsonb; addr jsonb; rol text; res text;
  n_conf bigint; n_aplicados bigint;
BEGIN
  SELECT count(*) INTO n_conf FROM public.confirmaciones_prueba;
  SELECT count(*) INTO n_aplicados FROM public.pagos WHERE estado_aplicacion='aplicado_prueba';
  FOREACH rol IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
    IF has_function_privilege(rol,'public.confirmar_venta_con_evidencia_prueba(uuid,timestamptz)','EXECUTE')
      OR has_function_privilege(rol,'public.confirmar_venta_prueba_interna(uuid,timestamptz)','EXECUTE') THEN RAISE EXCEPTION '01: permisos indebidos'; END IF;
  END LOOP;
  RAISE NOTICE '01 OK: ambas funciones privadas';
  UPDATE public.cuentas_pago_prueba SET vendedor_id='999999999',comprador_id='999999998' WHERE unica;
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
  mix:=prod||jsonb_build_array(jsonb_build_object('tipo','tour','id',s,'cantidad',1));
  addr:='{"destinatario":"Persona de prueba","telefono":"0000000000","codigo_postal":"06000","estado":"Ciudad de México","municipio":"Cuauhtémoc","colonia":"Centro","calle":"Calle ficticia","numero_exterior":"10","pais":"MX"}'::jsonb;
  id1:='99'||lpad((floor(random()*1000000000000000)::bigint)::text,15,'0')||'1'; id2:=left(id1,-1)||'2'; id3:=left(id1,-1)||'3';
  IF EXISTS(SELECT 1 FROM public.pagos WHERE id_pago_proveedor IN(id1,id2,id3)) THEN RAISE EXCEPTION 'Colision ID ficticio'; END IF;
  o:=public.crear_pedido_con_recogida(a,gen_random_uuid(),mix,s);
  r:=public.iniciar_intento_pago(a,o,'999999999'); i:=(r->>'id')::uuid; ref:=r->>'referencia_externa'; m:=(r->>'monto_esperado_centavos')::bigint;
  PERFORM public.registrar_preferencia_pago(i,'lista','ficticia-'||i::text);
  ver:=clock_timestamp(); approved_at:=ver;
  r:=public.registrar_pago_observado(ref,id1,'999999999',m,'MXN','approved','accredited',true,ver,approved_at); p:=(r->>'id')::uuid;
  IF public.confirmar_venta_con_evidencia_prueba(p,ver)<>'revision_evidencia' THEN RAISE EXCEPTION '02: acepto sin evidencia'; END IF;
  RAISE NOTICE '02 OK: aprobado sin evidencia no confirma';
  r:=public.registrar_pago_con_evidencia_prueba(ref,id1,'999999999',m,'MXN','approved','accredited',true,ver,approved_at,'999999999','999999997','consulta');
  IF r->>'evidencia'<>'revision' OR public.confirmar_venta_con_evidencia_prueba(p,ver)<>'revision_evidencia' THEN RAISE EXCEPTION '03: comprador ajeno'; END IF;
  RAISE NOTICE '03 OK: comprador no autorizado bloqueado';
  r:=public.registrar_pago_con_evidencia_prueba(ref,id1,'999999999',m,'MXN','approved','accredited',true,ver,approved_at,'999999999','999999998','conciliacion');
  IF r->>'evidencia'<>'registrada' THEN RAISE EXCEPTION '04: falta evidencia'; END IF;
  UPDATE public.evidencias_pago_prueba SET fecha_verificacion=clock_timestamp()-interval '3 minutes' WHERE pago_id=p AND version_proveedor=ver;
  IF public.confirmar_venta_con_evidencia_prueba(p,ver)<>'revision_evidencia' THEN RAISE EXCEPTION '04: evidencia vencida'; END IF;
  PERFORM public.registrar_pago_con_evidencia_prueba(ref,id1,'999999999',m,'MXN','approved','accredited',true,ver,approved_at,'999999999','999999998','conciliacion');
  UPDATE public.cuentas_pago_prueba SET comprador_id='999999997' WHERE unica;
  IF public.confirmar_venta_con_evidencia_prueba(p,ver)<>'revision_evidencia' THEN RAISE EXCEPTION '04: configuracion cambiada'; END IF;
  UPDATE public.cuentas_pago_prueba SET comprador_id='999999998' WHERE unica;
  RAISE NOTICE '04 OK: exige evidencia reciente y cuentas vigentes';
  PERFORM public.registrar_pago_con_evidencia_prueba(ref,id1,'999999999',m,'MXN','approved','accredited',true,ver,approved_at,'999999999',NULL,'webhook');
  IF public.confirmar_venta_con_evidencia_prueba(p,ver)<>'revision_evidencia' THEN RAISE EXCEPTION '05: evidencia invalidada'; END IF;
  ver2:=clock_timestamp();
  r:=public.registrar_pago_con_evidencia_prueba(ref,id1,'999999999',m,'MXN','approved','accredited',true,ver2,approved_at,'999999999','999999998','consulta');
  IF r->>'evidencia'<>'registrada' OR public.confirmar_venta_con_evidencia_prueba(p,ver)<>'revision_version' THEN RAISE EXCEPTION '05: version incorrecta'; END IF;
  ver:=ver2;
  RAISE NOTICE '05 OK: evidencia invalidada y version antigua bloqueadas';
  ver2:=clock_timestamp();
  r:=public.registrar_pago_con_evidencia_prueba(ref,id2,'999999999',m,'MXN','approved','accredited',true,ver2,ver2,'999999999','999999998','conciliacion'); p2:=(r->>'id')::uuid;
  IF public.confirmar_venta_con_evidencia_prueba(p,ver)<>'revision_multiple' THEN RAISE EXCEPTION '06: multiples aprobados'; END IF;
  ver2:=clock_timestamp();
  PERFORM public.registrar_pago_con_evidencia_prueba(ref,id2,'999999999',m,'MXN','rejected','cc_rejected_other_reason',true,ver2,NULL,'999999999','999999998','conciliacion');
  RAISE NOTICE '06 OK: multiples pagos aprobados conocidos bloquean confirmacion';
  UPDATE public.sesiones_tour SET entrega_merch_habilitada=false WHERE id=s;
  BEGIN
    PERFORM public.confirmar_venta_con_evidencia_prueba(p,ver);
    RAISE EXCEPTION '07: acepto recogida deshabilitada';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'INCONSISTENCIA_CONFIRMACION' THEN RAISE; END IF; END;
  IF NOT EXISTS(SELECT 1 FROM public.inventario WHERE variante_id=v AND existencias=stock AND reservadas=held+1)
    OR EXISTS(SELECT 1 FROM public.confirmaciones_prueba WHERE pedido_id=o) THEN RAISE EXCEPTION '07: cambio parcial'; END IF;
  UPDATE public.sesiones_tour SET entrega_merch_habilitada=true WHERE id=s;
  RAISE NOTICE '07 OK: fallo de tour revierte descuento de producto';
  res:=public.confirmar_venta_con_evidencia_prueba(p,ver);
  IF res<>'confirmado_prueba' OR NOT EXISTS(SELECT 1 FROM public.pedidos WHERE id=o AND estado='confirmado_prueba')
    OR NOT EXISTS(SELECT 1 FROM public.pagos WHERE id=p AND estado_aplicacion='aplicado_prueba')
    OR NOT EXISTS(SELECT 1 FROM public.confirmaciones_prueba WHERE pedido_id=o AND pago_id=p AND fecha_actualizacion_proveedor=ver)
    OR NOT EXISTS(SELECT 1 FROM public.inventario WHERE variante_id=v AND existencias=stock-1 AND reservadas=held)
    OR NOT EXISTS(SELECT 1 FROM public.sesiones_tour WHERE id=s AND reservados=0 AND vendidos=1) THEN RAISE EXCEPTION '08: confirmacion incorrecta'; END IF;
  RAISE NOTICE '08 OK: evidencia vigente confirma pedido mixto';
  IF public.confirmar_venta_con_evidencia_prueba(p,ver)<>'ya_confirmado' OR public.liberar_pedido_reservado(o,'expirado') THEN RAISE EXCEPTION '09: repeticion o expiracion indebida'; END IF;
  ver2:=clock_timestamp();
  r:=public.registrar_pago_con_evidencia_prueba(ref,id1,'999999999',m,'MXN','refunded','refunded',true,ver2,approved_at,'999999999','999999998','consulta');
  IF public.confirmar_venta_con_evidencia_prueba(p,ver2)<>'revision_evidencia' OR NOT EXISTS(SELECT 1 FROM public.pagos WHERE id=p AND estado_aplicacion='aplicado_prueba' AND estado_proveedor='refunded') THEN RAISE EXCEPTION '09: reembolso inconsistente'; END IF;
  RAISE NOTICE '09 OK: replay idempotente; reembolso conserva historial sin nuevo descuento';
  o:=public.crear_pedido_con_entrega(a,gen_random_uuid(),prod,'domicilio',addr);
  r:=public.iniciar_intento_pago(a,o,'999999999'); i:=(r->>'id')::uuid; ref:=r->>'referencia_externa'; m:=(r->>'monto_esperado_centavos')::bigint;
  PERFORM public.registrar_preferencia_pago(i,'lista','ficticia-'||i::text);
  UPDATE public.pedidos SET fecha_creacion=clock_timestamp()-interval '11 minutes',fecha_expiracion=clock_timestamp()-interval '1 minute' WHERE id=o;
  ver:=clock_timestamp();
  r:=public.registrar_pago_con_evidencia_prueba(ref,id3,'999999999',m,'MXN','approved','accredited',true,ver,ver,'999999999','999999998','conciliacion'); p:=(r->>'id')::uuid;
  IF r->>'evidencia'<>'registrada' OR public.confirmar_venta_con_evidencia_prueba(p,ver)<>'revision_reserva_cerrada' THEN RAISE EXCEPTION '10: acepto reserva vencida'; END IF;
  IF NOT public.liberar_pedido_reservado(o,'expirado') OR public.confirmar_venta_con_evidencia_prueba(p,ver)<>'revision_reserva_cerrada' THEN RAISE EXCEPTION '10: reactivo reserva'; END IF;
  IF (SELECT count(*) FROM public.confirmaciones_prueba)<>n_conf+1 OR (SELECT count(*) FROM public.pagos WHERE estado_aplicacion='aplicado_prueba')<>n_aplicados+1
    OR NOT EXISTS(SELECT 1 FROM public.inventario WHERE variante_id=v AND existencias=stock-1 AND reservadas=held)
    OR NOT EXISTS(SELECT 1 FROM public.sesiones_tour WHERE id=s AND reservados=0 AND vendidos=1) THEN RAISE EXCEPTION '10: invariantes'; END IF;
  RAISE NOTICE '10 OK: pago tardio conservado sin reactivar reserva ni descontar stock';
END; $test$;
SELECT '10/10 comprobaciones aprobadas; se revierten datos de prueba' AS resultado;
ROLLBACK;
