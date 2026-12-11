-- Solo desarrollo, como postgres. Todos los datos se revierten.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';
DO $test$
DECLARE
    a uuid; b uuid; v uuid; t uuid; s uuid; k uuid; p uuid; q uuid; legacy uuid;
    antes integer; n bigint; addr jsonb; prod jsonb; tour jsonb; mix jsonb;
    e public.pedido_entregas%ROWTYPE;
    r text; f text;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM public.configuracion_envios WHERE id=1 AND tarifa_centavos=18000
        AND umbral_gratis_centavos=100000 AND envio_gratis_habilitado) THEN
        RAISE EXCEPTION 'Configuracion inicial no coincide';
    END IF;
    IF public.calcular_envio_centavos(0,18000,100000,true) <> 0
        OR public.calcular_envio_centavos(99999,18000,100000,true) <> 18000
        OR public.calcular_envio_centavos(100000,18000,100000,true) <> 18000
        OR public.calcular_envio_centavos(100001,18000,100000,true) <> 0
        OR public.calcular_envio_centavos(126000,18000,100000,false) <> 18000 THEN
        RAISE EXCEPTION '01: limites de tarifa incorrectos';
    END IF;
    RAISE NOTICE '01 OK: cero, inferior, igual, superior y promocion desactivada';
    SELECT id INTO a FROM public.perfiles x WHERE rol='cliente' AND NOT EXISTS
      (SELECT 1 FROM public.pedidos o WHERE o.usuario_id=x.id AND o.estado='reservado') ORDER BY id LIMIT 1;
    SELECT id INTO b FROM public.perfiles x WHERE rol='cliente' AND id<>a AND NOT EXISTS
      (SELECT 1 FROM public.pedidos o WHERE o.usuario_id=x.id AND o.estado='reservado') ORDER BY id LIMIT 1;
    SELECT i.variante_id,i.reservadas INTO v,antes FROM public.inventario i
      JOIN public.variantes_producto vp ON vp.id=i.variante_id JOIN public.productos pr ON pr.id=vp.producto_id
      WHERE i.disponibles>=3 AND vp.activo AND vp.precio_centavos=42000 AND pr.estado='publicado'
      ORDER BY i.variante_id LIMIT 1 FOR UPDATE OF i;
    SELECT id INTO t FROM public.tours WHERE estado='publicado' ORDER BY id LIMIT 1;
    IF a IS NULL OR b IS NULL OR v IS NULL OR t IS NULL THEN
        RAISE EXCEPTION 'Se necesitan dos clientes sin reserva activa, una variante de $420 con 3 unidades y un tour publicado';
    END IF;
    -- Sesion ficticia futura para que las pruebas no dependan de fechas antiguas.
    INSERT INTO public.sesiones_tour(tour_id,fecha_inicio,fecha_fin,ventas_desde,ventas_hasta,
      precio_centavos,capacidad,estado,entrega_merch_habilitada)
    VALUES (t,now()+interval '7 days',now()+interval '7 days 4 hours',now()-interval '1 day',
      now()+interval '6 days',155000,7,'programada',false) RETURNING id INTO s;
    addr := '{"destinatario":"Persona de prueba","telefono":"0000000000","codigo_postal":"06000","estado":"Ciudad de México","municipio":"Cuauhtémoc","colonia":"Centro","calle":"Calle ficticia","numero_exterior":"10","pais":"MX"}'::jsonb;
    prod := jsonb_build_array(jsonb_build_object('tipo','producto','id',v,'cantidad',1));
    tour := jsonb_build_array(jsonb_build_object('tipo','tour','id',s,'cantidad',1));
    mix := prod || tour;
    BEGIN
        PERFORM public.crear_pedido_con_entrega(a,gen_random_uuid(),prod,'domicilio',addr || '{"codigo_postal":"ABC"}'::jsonb);
        RAISE EXCEPTION '02: no rechazo CP invalido';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'DIRECCION_INVALIDA' THEN RAISE; END IF;
    END;
    BEGIN
        PERFORM public.crear_pedido_con_entrega(a,gen_random_uuid(),prod,'domicilio',addr || '{"costo_envio_centavos":0}'::jsonb);
        RAISE EXCEPTION '02: acepto precio externo';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'DIRECCION_INVALIDA' THEN RAISE; END IF;
    END;
    RAISE NOTICE '02 OK: direccion invalida y campo de costo externo rechazados';
    BEGIN
        PERFORM public.crear_pedido_con_entrega(a,gen_random_uuid(),prod,'sin_envio',NULL);
        RAISE EXCEPTION '03: permitio mercancia sin envio';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'METODO_ENTREGA_INVALIDO' THEN RAISE; END IF;
    END;
    IF (SELECT reservadas FROM public.inventario WHERE variante_id=v) <> antes
       OR EXISTS(SELECT 1 FROM public.pedidos WHERE usuario_id=a AND estado='reservado') THEN
        RAISE EXCEPTION '03: reserva parcial tras rechazo';
    END IF;
    RAISE NOTICE '03 OK: no evade envio; rollback de reserva fallida';
    k := gen_random_uuid();
    p := public.crear_pedido_con_entrega(a,k,mix,'domicilio',addr);
    SELECT * INTO STRICT e FROM public.pedido_entregas WHERE pedido_id=p;
    IF e.subtotal_mercancia_centavos<>42000 OR e.subtotal_pedido_centavos<>197000
        OR e.costo_envio_centavos<>18000 OR e.total_centavos<>215000 OR e.direccion<>addr THEN
        RAISE EXCEPTION '04: total mixto incorrecto';
    END IF;
    RAISE NOTICE '04 OK: mixto $420 + $1550 + $180 = $2150';
    IF public.crear_pedido_con_entrega(a,k,tour||prod,'domicilio',addr) IS DISTINCT FROM p
      OR (SELECT reservadas FROM public.inventario WHERE variante_id=v)<>antes+1
      OR (SELECT reservados FROM public.sesiones_tour WHERE id=s)<>1 THEN
        RAISE EXCEPTION '05: reintento duplico reserva';
    END IF;
    BEGIN
        PERFORM public.crear_pedido_con_entrega(a,k,mix,'domicilio',addr || '{"numero_exterior":"11"}'::jsonb);
        RAISE EXCEPTION '05: permitio cambio de direccion';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'CLAVE_REUTILIZADA' THEN RAISE; END IF;
    END;
    RAISE NOTICE '05 OK: idempotencia incluye direccion y seleccion';
    UPDATE public.configuracion_envios SET tarifa_centavos=19000 WHERE id=1;
    IF (SELECT total_centavos FROM public.pedido_entregas WHERE pedido_id=p)<>215000 THEN
        RAISE EXCEPTION '06: cambio el total historico';
    END IF;
    IF public.crear_pedido_con_entrega(a,k,mix,'domicilio',addr) IS DISTINCT FROM p THEN
        RAISE EXCEPTION '06: reintento cambio el pedido';
    END IF;
    RAISE NOTICE '06 OK: conserva total ante cambio de tarifa';
    UPDATE public.configuracion_envios SET tarifa_centavos=18000 WHERE id=1;
    IF NOT public.liberar_pedido_reservado(p,'cancelado') THEN RAISE EXCEPTION 'No pudo cancelar'; END IF;
    q := public.crear_pedido_con_entrega(a,gen_random_uuid(),jsonb_build_array(jsonb_build_object('tipo','producto','id',v,'cantidad',3)),'domicilio',addr);
    SELECT * INTO STRICT e FROM public.pedido_entregas WHERE pedido_id=q;
    IF e.total_centavos<>126000 OR e.costo_envio_centavos<>0 THEN RAISE EXCEPTION '07: envio gratis incorrecto'; END IF;
    RAISE NOTICE '07 OK: tres playeras $1260, envio gratis';
    IF NOT public.liberar_pedido_reservado(q,'cancelado') THEN RAISE EXCEPTION 'No pudo cancelar'; END IF;
    q := public.crear_pedido_con_entrega(b,gen_random_uuid(),tour,'sin_envio',NULL);
    SELECT * INTO STRICT e FROM public.pedido_entregas WHERE pedido_id=q;
    IF e.total_centavos<>155000 OR e.costo_envio_centavos<>0 OR e.direccion IS NOT NULL THEN RAISE EXCEPTION '08: tour solo incorrecto'; END IF;
    RAISE NOTICE '08 OK: tour sin direccion ni envio';
    IF NOT public.liberar_pedido_reservado(q,'cancelado') THEN RAISE EXCEPTION 'No pudo cancelar'; END IF;
    k := gen_random_uuid();
    legacy := public.crear_pedido_reservado(b,k,prod);
    BEGIN
        PERFORM public.crear_pedido_con_entrega(b,k,prod,'domicilio',addr);
        RAISE EXCEPTION '09: convirtio un pedido legado';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'PEDIDO_LEGADO' THEN RAISE; END IF;
    END;
    IF NOT public.liberar_pedido_reservado(legacy,'cancelado') THEN RAISE EXCEPTION 'No pudo cancelar'; END IF;
    IF EXISTS(SELECT 1 FROM public.pedido_entregas WHERE pedido_id=legacy) THEN RAISE EXCEPTION '09: altero pedido legado'; END IF;
    RAISE NOTICE '09 OK: pedidos de demo anteriores no se convierten';
    FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
        FOREACH f IN ARRAY ARRAY['public.crear_pedido_con_entrega(uuid,uuid,jsonb,text,jsonb)',
          'public.calcular_envio_centavos(bigint,integer,integer,boolean)','public.normalizar_direccion_envio(jsonb)'] LOOP
            IF has_function_privilege(r,f,'EXECUTE') IS DISTINCT FROM (r='service_role' AND f='public.crear_pedido_con_entrega(uuid,uuid,jsonb,text,jsonb)') THEN RAISE EXCEPTION '10: RPC no protegido: %',r; END IF;
        END LOOP;
        IF has_any_column_privilege(r,'public.pedido_entregas','INSERT') OR has_any_column_privilege(r,'public.pedido_entregas','UPDATE')
           OR has_table_privilege(r,'public.pedido_entregas','DELETE') OR has_table_privilege(r,'public.pedido_entregas','TRUNCATE')
           OR has_any_column_privilege(r,'public.configuracion_envios','INSERT') OR has_any_column_privilege(r,'public.configuracion_envios','UPDATE')
           OR has_table_privilege(r,'public.configuracion_envios','DELETE') OR has_table_privilege(r,'public.configuracion_envios','TRUNCATE') THEN
           RAISE EXCEPTION '10: escritura no protegida: %',r;
        END IF;
    END LOOP;
    IF has_any_column_privilege('anon','public.pedido_entregas','SELECT')
       OR has_any_column_privilege('authenticated','public.configuracion_envios','SELECT')
       OR has_any_column_privilege('anon','public.configuracion_envios','SELECT') THEN RAISE EXCEPTION '10: lectura indebida'; END IF;
    RAISE NOTICE '10 OK: RPC nuevo exclusivo del servidor y tablas sin escrituras directas';
    IF (SELECT reservadas FROM public.inventario WHERE variante_id=v)<>antes
       OR (SELECT reservados FROM public.sesiones_tour WHERE id=s)<>0 THEN RAISE EXCEPTION '11: stock no restaurado'; END IF;
    RAISE NOTICE '11 OK: stock y cupos restaurados';
    PERFORM set_config('lrg_test.a',a::text,true);
    PERFORM set_config('lrg_test.b',b::text,true);
    PERFORM set_config('lrg_test.p',p::text,true);
    PERFORM set_config('lrg_test.q',q::text,true);
END;
$test$;
SET LOCAL ROLE authenticated;
DO $test$
DECLARE a uuid:=current_setting('lrg_test.a')::uuid; b uuid:=current_setting('lrg_test.b')::uuid;
 p uuid:=current_setting('lrg_test.p')::uuid; q uuid:=current_setting('lrg_test.q')::uuid;
BEGIN
    PERFORM set_config('request.jwt.claim.sub',a::text,true);
    PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
    IF auth.uid() IS DISTINCT FROM a OR NOT EXISTS(SELECT 1 FROM public.pedido_entregas WHERE pedido_id=p)
       OR EXISTS(SELECT 1 FROM public.pedido_entregas WHERE pedido_id=q) THEN RAISE EXCEPTION '12: aislamiento A'; END IF;
    PERFORM set_config('request.jwt.claim.sub',b::text,true);
    PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',b,'role','authenticated')::text,true);
    IF auth.uid() IS DISTINCT FROM b OR NOT EXISTS(SELECT 1 FROM public.pedido_entregas WHERE pedido_id=q)
       OR EXISTS(SELECT 1 FROM public.pedido_entregas WHERE pedido_id=p) THEN RAISE EXCEPTION '12: aislamiento B'; END IF;
    RAISE NOTICE '12 OK: cada cliente solo lee su propia entrega';
END;
$test$;
RESET ROLE;
SELECT '12/12 comprobaciones aprobadas; todos los datos de prueba se revierten' AS resultado;
ROLLBACK;
