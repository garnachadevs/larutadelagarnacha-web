-- Desarrollo exclusivamente. Ejecutar como propietario mediante lrgdb.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';
DO $test$
DECLARE a uuid; v uuid; antes integer; precio integer;
BEGIN
  IF has_function_privilege('service_role','public.crear_pedido_reservado(uuid,uuid,jsonb)','EXECUTE')
    OR NOT has_function_privilege('service_role','public.crear_pedido_con_entrega(uuid,uuid,jsonb,text,jsonb)','EXECUTE')
    OR has_function_privilege('anon','public.crear_pedido_con_entrega(uuid,uuid,jsonb,text,jsonb)','EXECUTE')
    OR has_function_privilege('authenticated','public.crear_pedido_con_entrega(uuid,uuid,jsonb,text,jsonb)','EXECUTE') THEN
    RAISE EXCEPTION '01: permisos incorrectos';
  END IF;
  RAISE NOTICE '01 OK: entrada nueva exclusiva de service_role; anterior bloqueada';
  SELECT p.id INTO a FROM public.perfiles p WHERE p.rol='cliente'
    AND NOT EXISTS (SELECT 1 FROM public.pedidos o WHERE o.usuario_id=p.id AND o.estado='reservado') ORDER BY p.id LIMIT 1;
  SELECT i.variante_id,i.reservadas,vp.precio_centavos INTO v,antes,precio
    FROM public.inventario i JOIN public.variantes_producto vp ON vp.id=i.variante_id
    JOIN public.productos p ON p.id=vp.producto_id
    WHERE i.disponibles>=1 AND vp.activo AND p.estado='publicado' AND vp.precio_centavos=42000
    ORDER BY i.variante_id LIMIT 1 FOR UPDATE OF i;
  IF a IS NULL OR v IS NULL THEN RAISE EXCEPTION 'Se necesita un cliente libre y una variante de $420 disponible'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.configuracion_envios WHERE id=1 AND tarifa_centavos=18000 AND umbral_gratis_centavos=100000 AND envio_gratis_habilitado) THEN RAISE EXCEPTION 'La configuracion inicial no coincide'; END IF;
  PERFORM set_config('lrg_test.a',a::text,true);
  PERFORM set_config('lrg_test.v',v::text,true);
  PERFORM set_config('lrg_test.antes',antes::text,true);
END;
$test$;
SET LOCAL ROLE service_role;
DO $test$
DECLARE a uuid:=current_setting('lrg_test.a')::uuid; v uuid:=current_setting('lrg_test.v')::uuid;
  p uuid; k uuid:=gen_random_uuid(); items jsonb;
  addr jsonb:='{"destinatario":"Persona de prueba","telefono":"0000000000","codigo_postal":"06000","estado":"Ciudad de México","municipio":"Cuauhtémoc","colonia":"Centro","calle":"Calle ficticia","numero_exterior":"10","pais":"MX"}';
BEGIN
  items:=jsonb_build_array(jsonb_build_object('tipo','producto','id',v,'cantidad',1));
  BEGIN
    PERFORM public.crear_pedido_reservado(a,gen_random_uuid(),items);
    RAISE EXCEPTION '02: RPC antiguo permitido';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  RAISE NOTICE '02 OK: intento real de usar RPC anterior rechazado';
  p:=public.crear_pedido_con_entrega(a,k,items,'domicilio',addr);
  IF NOT EXISTS (SELECT 1 FROM public.pedido_entregas WHERE pedido_id=p AND subtotal_pedido_centavos=42000 AND costo_envio_centavos=18000 AND total_centavos=60000) THEN RAISE EXCEPTION '03: total incorrecto'; END IF;
  RAISE NOTICE '03 OK: service_role crea pedido de $600 con envio';
  IF public.crear_pedido_con_entrega(a,k,items,'domicilio',addr) IS DISTINCT FROM p THEN RAISE EXCEPTION '04: idempotencia'; END IF;
  RAISE NOTICE '04 OK: reintento conserva la reserva';
  IF NOT public.liberar_pedido_reservado(p,'cancelado') THEN RAISE EXCEPTION '05: no pudo cancelar'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.pedido_entregas WHERE pedido_id=p AND total_centavos=60000) THEN RAISE EXCEPTION '05: perdio snapshot'; END IF;
  RAISE NOTICE '05 OK: cancelacion conserva el total historico';
  PERFORM set_config('lrg_test.p',p::text,true);
END;
$test$;
RESET ROLE;
DO $test$
BEGIN
  IF (SELECT reservadas FROM public.inventario WHERE variante_id=current_setting('lrg_test.v')::uuid) IS DISTINCT FROM current_setting('lrg_test.antes')::integer
     OR NOT EXISTS(SELECT 1 FROM public.pedidos WHERE id=current_setting('lrg_test.p')::uuid AND estado='cancelado') THEN RAISE EXCEPTION '06: reserva no restaurada'; END IF;
  RAISE NOTICE '06 OK: inventario restaurado';
END;
$test$;
SELECT '6/6 comprobaciones aprobadas; se revierten los datos de prueba' AS resultado;
ROLLBACK;
