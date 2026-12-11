\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
DO $test$
DECLARE
  a uuid; v uuid; t uuid; s uuid; s2 uuid; s3 uuid; p uuid; k uuid;
  stock_antes integer; prod jsonb; tour jsonb; mix jsonb; mix2 jsonb; addr jsonb;
  e public.pedido_entregas%ROWTYPE;
BEGIN
  IF has_function_privilege('anon','public.crear_pedido_con_recogida(uuid,uuid,jsonb,uuid)','EXECUTE')
    OR has_function_privilege('authenticated','public.crear_pedido_con_recogida(uuid,uuid,jsonb,uuid)','EXECUTE')
    OR NOT has_function_privilege('service_role','public.crear_pedido_con_recogida(uuid,uuid,jsonb,uuid)','EXECUTE') THEN
    RAISE EXCEPTION '01: permisos incorrectos';
  END IF;
  RAISE NOTICE '01 OK: RPC exclusivo del servidor';
  SELECT id INTO a FROM public.perfiles x WHERE rol='cliente' AND NOT EXISTS
    (SELECT 1 FROM public.pedidos o WHERE o.usuario_id=x.id AND o.estado='reservado') ORDER BY id LIMIT 1;
  SELECT i.variante_id,i.reservadas INTO v,stock_antes FROM public.inventario i
    JOIN public.variantes_producto vp ON vp.id=i.variante_id JOIN public.productos pr ON pr.id=vp.producto_id
    WHERE i.disponibles>=1 AND vp.activo AND vp.precio_centavos=42000 AND pr.estado='publicado'
    ORDER BY i.variante_id LIMIT 1 FOR UPDATE OF i;
  SELECT id INTO t FROM public.tours WHERE estado='publicado' ORDER BY id LIMIT 1;
  IF a IS NULL OR v IS NULL OR t IS NULL THEN RAISE EXCEPTION 'Se necesita un cliente sin reserva activa, variante de $420 y tour publicado'; END IF;
  INSERT INTO public.sesiones_tour(tour_id,fecha_inicio,fecha_fin,ventas_desde,ventas_hasta,precio_centavos,capacidad,estado,entrega_merch_habilitada)
    VALUES(t,now()+interval '7 days',now()+interval '7 days 4 hours',now()-interval '1 day',now()+interval '6 days',155000,7,'programada',true) RETURNING id INTO s;
  INSERT INTO public.sesiones_tour(tour_id,fecha_inicio,fecha_fin,ventas_desde,ventas_hasta,precio_centavos,capacidad,estado,entrega_merch_habilitada)
    VALUES(t,now()+interval '8 days',now()+interval '8 days 4 hours',now()-interval '1 day',now()+interval '7 days',155000,7,'programada',false) RETURNING id INTO s2;
  INSERT INTO public.sesiones_tour(tour_id,fecha_inicio,fecha_fin,ventas_desde,ventas_hasta,precio_centavos,capacidad,estado,entrega_merch_habilitada)
    VALUES(t,now()+interval '9 days',now()+interval '9 days 4 hours',now()-interval '1 day',now()+interval '8 days',155000,7,'programada',true) RETURNING id INTO s3;
  prod:=jsonb_build_array(jsonb_build_object('tipo','producto','id',v,'cantidad',1));
  tour:=jsonb_build_array(jsonb_build_object('tipo','tour','id',s,'cantidad',1));
  mix:=prod||tour;
  mix2:=prod||jsonb_build_array(jsonb_build_object('tipo','tour','id',s2,'cantidad',1));
  addr:='{"destinatario":"Persona de prueba","telefono":"0000000000","codigo_postal":"06000","estado":"Ciudad de México","municipio":"Cuauhtémoc","colonia":"Centro","calle":"Calle ficticia","numero_exterior":"10","pais":"MX"}'::jsonb;
  BEGIN
    PERFORM public.crear_pedido_con_recogida(a,gen_random_uuid(),prod,s);
    RAISE EXCEPTION '02: acepto recogida sin tour';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RECOGIDA_NO_DISPONIBLE' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.crear_pedido_con_recogida(a,gen_random_uuid(),tour,s);
    RAISE EXCEPTION '02: acepto recogida sin mercancia';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'METODO_ENTREGA_INVALIDO' THEN RAISE; END IF;
  END;
  RAISE NOTICE '02 OK: exige mercancia y tour';
  BEGIN
    PERFORM public.crear_pedido_con_recogida(a,gen_random_uuid(),mix,s3);
    RAISE EXCEPTION '03: acepto sesion ajena al pedido';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RECOGIDA_NO_DISPONIBLE' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.crear_pedido_con_recogida(a,gen_random_uuid(),mix2,s2);
    RAISE EXCEPTION '03: acepto sesion deshabilitada';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RECOGIDA_NO_DISPONIBLE' THEN RAISE; END IF;
  END;
  IF (SELECT reservadas FROM public.inventario WHERE variante_id=v)<>stock_antes OR EXISTS(SELECT 1 FROM public.sesiones_tour WHERE id IN(s,s2,s3) AND reservados<>0) THEN RAISE EXCEPTION '03: reserva parcial'; END IF;
  RAISE NOTICE '03 OK: rechaza sesiones no incluidas o deshabilitadas y revierte reservas';
  k:=gen_random_uuid(); p:=public.crear_pedido_con_recogida(a,k,mix,s);
  SELECT * INTO STRICT e FROM public.pedido_entregas WHERE pedido_id=p;
  IF e.metodo<>'recogida_tour' OR e.sesion_recogida_id IS DISTINCT FROM s OR e.direccion IS NOT NULL OR e.costo_envio_centavos<>0 OR e.total_centavos<>197000 THEN RAISE EXCEPTION '04: total o destino incorrecto'; END IF;
  RAISE NOTICE '04 OK: recogida $1970, sin direccion y sin envio';
  IF public.crear_pedido_con_recogida(a,k,tour||prod,s) IS DISTINCT FROM p OR (SELECT reservadas FROM public.inventario WHERE variante_id=v)<>stock_antes+1 OR (SELECT reservados FROM public.sesiones_tour WHERE id=s)<>1 THEN RAISE EXCEPTION '05: idempotencia'; END IF;
  BEGIN
    PERFORM public.crear_pedido_con_recogida(a,k,mix,s3);
    RAISE EXCEPTION '05: acepto cambio de sesion';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'CLAVE_REUTILIZADA' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.crear_pedido_con_entrega(a,k,mix,'domicilio',addr);
    RAISE EXCEPTION '05: acepto cambio de metodo';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'CLAVE_REUTILIZADA' THEN RAISE; END IF;
  END;
  RAISE NOTICE '05 OK: idempotencia incluye sesion y metodo';
  IF NOT public.liberar_pedido_reservado(p,'cancelado') THEN RAISE EXCEPTION '06: no cancelo'; END IF;
  IF (SELECT reservadas FROM public.inventario WHERE variante_id=v)<>stock_antes OR (SELECT reservados FROM public.sesiones_tour WHERE id=s)<>0 THEN RAISE EXCEPTION '06: no restauro'; END IF;
  RAISE NOTICE '06 OK: cancelacion restaura stock y cupos';
  p:=public.crear_pedido_con_entrega(a,gen_random_uuid(),mix,'domicilio',addr);
  SELECT * INTO STRICT e FROM public.pedido_entregas WHERE pedido_id=p;
  IF e.metodo<>'domicilio' OR e.sesion_recogida_id IS NOT NULL OR e.total_centavos<>215000 THEN RAISE EXCEPTION '07: cambio envio domicilio'; END IF;
  IF NOT public.liberar_pedido_reservado(p,'cancelado') THEN RAISE EXCEPTION '07: no cancelo'; END IF;
  RAISE NOTICE '07 OK: domicilio conserva $2150';
  p:=public.crear_pedido_con_recogida(a,gen_random_uuid(),mix||jsonb_build_array(jsonb_build_object('tipo','tour','id',s3,'cantidad',1)),s3);
  SELECT * INTO STRICT e FROM public.pedido_entregas WHERE pedido_id=p;
  IF e.sesion_recogida_id IS DISTINCT FROM s3 OR e.total_centavos<>352000 THEN RAISE EXCEPTION '08: varios tours'; END IF;
  IF NOT public.liberar_pedido_reservado(p,'cancelado') THEN RAISE EXCEPTION '08: no cancelo'; END IF;
  RAISE NOTICE '08 OK: seleccion de una sesion entre varios tours';
END; $test$;
SELECT '8/8 comprobaciones aprobadas; se revierten datos de prueba' AS resultado;
ROLLBACK;
