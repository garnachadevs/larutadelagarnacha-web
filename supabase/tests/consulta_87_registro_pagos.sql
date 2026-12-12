\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
DO $test$
DECLARE
    a uuid; v uuid; p uuid; p2 uuid; i uuid; i2 uuid; total bigint;
    stock integer; reservadas_antes integer; carrito jsonb; direccion jsonb;
    r jsonb; ref text; ref2 text; momento timestamptz:=clock_timestamp();
    pago1 text; pago2 text; pago3 text; f text; rol text; tabla text;
BEGIN
    FOREACH f IN ARRAY ARRAY['public.iniciar_intento_pago(uuid,uuid,text)',
        'public.registrar_preferencia_pago(uuid,text,text)',
        'public.registrar_pago_observado(text,text,text,bigint,text,text,text,boolean,timestamptz,timestamptz)'] LOOP
        IF has_function_privilege('service_role',f,'EXECUTE') IS DISTINCT FROM (f NOT LIKE 'public.registrar_pago_observado(%') OR has_function_privilege('anon',f,'EXECUTE')
           OR has_function_privilege('authenticated',f,'EXECUTE') THEN RAISE EXCEPTION '01: permisos RPC incorrectos'; END IF;
        IF NOT (SELECT prosecdef FROM pg_proc WHERE oid=f::regprocedure) THEN RAISE EXCEPTION '01: funcion no privilegiada'; END IF;
    END LOOP;
    FOREACH tabla IN ARRAY ARRAY['public.intentos_pago','public.pagos'] LOOP
        FOREACH rol IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
            IF has_table_privilege(rol,tabla,'INSERT') OR has_table_privilege(rol,tabla,'UPDATE')
               OR has_table_privilege(rol,tabla,'DELETE') OR has_table_privilege(rol,tabla,'TRUNCATE') THEN
                RAISE EXCEPTION '01: escritura directa permitida'; END IF;
        END LOOP;
        IF has_table_privilege('anon',tabla,'SELECT') OR has_table_privilege('authenticated',tabla,'SELECT')
           OR NOT has_table_privilege('service_role',tabla,'SELECT') THEN RAISE EXCEPTION '01: lectura incorrecta'; END IF;
    END LOOP;
    RAISE NOTICE '01 OK: RPC privados y sin escrituras directas';

    SELECT id INTO a FROM public.perfiles x WHERE x.rol='cliente' AND NOT EXISTS
        (SELECT 1 FROM public.pedidos o WHERE o.usuario_id=x.id AND o.estado='reservado') ORDER BY id LIMIT 1;
    SELECT iv.variante_id,iv.existencias,iv.reservadas INTO v,stock,reservadas_antes
        FROM public.inventario iv JOIN public.variantes_producto vp ON vp.id=iv.variante_id
        JOIN public.productos pr ON pr.id=vp.producto_id
        WHERE iv.disponibles>=1 AND vp.activo AND pr.estado='publicado' ORDER BY iv.variante_id LIMIT 1;
    IF a IS NULL OR v IS NULL THEN RAISE EXCEPTION 'Se requiere un perfil cliente sin reserva activa y una variante disponible'; END IF;
    carrito:=jsonb_build_array(jsonb_build_object('tipo','producto','id',v,'cantidad',1));
    direccion:='{"destinatario":"Persona de prueba","telefono":"0000000000","codigo_postal":"06000","estado":"Ciudad de México","municipio":"Cuauhtémoc","colonia":"Centro","calle":"Calle ficticia","numero_exterior":"10","pais":"MX"}'::jsonb;
    p:=public.crear_pedido_con_entrega(a,gen_random_uuid(),carrito,'domicilio',direccion);
    SELECT total_centavos INTO STRICT total FROM public.pedido_entregas WHERE pedido_id=p;
    -- Identificadores numericos ficticios, separados de los pagos reales.
    pago1:='99'||lpad((floor(random()*1000000000000000)::bigint)::text,15,'0')||'1';
    pago2:=left(pago1,-1)||'2'; pago3:=left(pago1,-1)||'3';
    IF EXISTS(SELECT 1 FROM public.pagos WHERE id_pago_proveedor IN (pago1,pago2,pago3)) THEN RAISE EXCEPTION 'Colision de identificadores ficticios; repetir prueba'; END IF;
    BEGIN
        PERFORM public.iniciar_intento_pago(gen_random_uuid(),p,'999999999');
        RAISE EXCEPTION '02: permitio pedido ajeno';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'PEDIDO_NO_DISPONIBLE' THEN RAISE; END IF;
    END;
    r:=public.iniciar_intento_pago(a,p,'999999999'); i:=(r->>'id')::uuid; ref:=r->>'referencia_externa';
    IF (r->>'crear')::boolean IS DISTINCT FROM true OR (r->>'monto_esperado_centavos')::bigint IS DISTINCT FROM total
       OR ref IS DISTINCT FROM 'lrg-pay-'||i::text THEN RAISE EXCEPTION '02: intento incorrecto'; END IF;
    RAISE NOTICE '02 OK: propietario y monto autoritativo';

    r:=public.iniciar_intento_pago(a,p,'999999999');
    IF (r->>'crear')::boolean IS DISTINCT FROM false OR (r->>'id')::uuid IS DISTINCT FROM i THEN RAISE EXCEPTION '03: duplico intento'; END IF;
    BEGIN
        PERFORM public.iniciar_intento_pago(a,p,'999999998'); RAISE EXCEPTION '03: cambio cuenta';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'CUENTA_PAGO_DISTINTA' THEN RAISE; END IF;
    END;
    RAISE NOTICE '03 OK: idempotencia de inicio y cuenta fija';

    PERFORM public.registrar_preferencia_pago(i,'incierta',NULL);
    r:=public.iniciar_intento_pago(a,p,'999999999');
    IF r->>'estado_preferencia' IS DISTINCT FROM 'incierta' OR (r->>'crear')::boolean IS DISTINCT FROM false THEN RAISE EXCEPTION '04: reintento ambiguo'; END IF;
    PERFORM public.registrar_preferencia_pago(i,'lista','ficticia-'||i::text);
    PERFORM public.registrar_preferencia_pago(i,'lista','ficticia-'||i::text);
    BEGIN
        PERFORM public.registrar_preferencia_pago(i,'lista','otra-'||i::text); RAISE EXCEPTION '04: reemplazo preferencia';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'TRANSICION_PREFERENCIA_INVALIDA' THEN RAISE; END IF;
    END;
    RAISE NOTICE '04 OK: incertidumbre bloquea recreacion y permite recuperar una preferencia';

    r:=public.registrar_pago_observado(ref,pago1,'999999999',total,'MXN','pending',NULL,false,momento,NULL);
    IF r->>'resultado' IS DISTINCT FROM 'nuevo' THEN RAISE EXCEPTION '05: registro inicial'; END IF;
    r:=public.registrar_pago_observado(ref,pago1,'999999999',total,'MXN','approved',NULL,false,momento+interval '1 second',momento);
    IF r->>'resultado' IS DISTINCT FROM 'actualizado' OR r->>'estado_aplicacion' IS DISTINCT FROM 'sin_aplicar' THEN RAISE EXCEPTION '05: actualizacion'; END IF;
    r:=public.registrar_pago_observado(ref,pago1,'999999999',total,'MXN','approved',NULL,false,momento+interval '1 second',momento);
    IF r->>'resultado' IS DISTINCT FROM 'duplicado' OR (SELECT count(*) FROM public.pagos WHERE intento_id=i)<>1 THEN RAISE EXCEPTION '05: duplicado'; END IF;
    RAISE NOTICE '05 OK: registro, actualizacion y repeticion idempotente';

    r:=public.registrar_pago_observado(ref,pago1,'999999999',total,'MXN','pending',NULL,false,momento,NULL);
    IF r->>'resultado' IS DISTINCT FROM 'antiguo' OR r->>'estado_proveedor' IS DISTINCT FROM 'approved' THEN RAISE EXCEPTION '06: retroceso'; END IF;
    BEGIN
        PERFORM public.registrar_pago_observado(ref,pago1,'999999999',total,'MXN','rejected',NULL,false,momento+interval '1 second',NULL);
        RAISE EXCEPTION '06: conflicto aceptado';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'OBSERVACION_CONFLICTIVA' THEN RAISE; END IF;
    END;
    RAISE NOTICE '06 OK: respuestas antiguas o conflictivas no sobrescriben el pago';

    r:=public.registrar_pago_observado(ref,pago2,'999999998',total+1,'USD','approved',NULL,true,momento,momento);
    IF (r->>'importe_coincide')::boolean IS DISTINCT FROM false OR (r->>'moneda_coincide')::boolean IS DISTINCT FROM false
       OR (r->>'cuenta_coincide')::boolean IS DISTINCT FROM false OR r->>'estado_aplicacion' IS DISTINCT FROM 'sin_aplicar' THEN RAISE EXCEPTION '07: discrepancias'; END IF;
    BEGIN
        PERFORM public.registrar_pago_observado('lrg-pay-'||gen_random_uuid()::text,pago3,'999999999',total,'MXN','approved',NULL,false,momento,momento);
        RAISE EXCEPTION '07: referencia desconocida aceptada';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'REFERENCIA_DESCONOCIDA' THEN RAISE; END IF;
    END;
    IF (SELECT estado FROM public.pedidos WHERE id=p)<>'reservado' OR (SELECT existencias FROM public.inventario WHERE variante_id=v)<>stock
       OR (SELECT reservadas FROM public.inventario WHERE variante_id=v)<>reservadas_antes+1 THEN RAISE EXCEPTION '07: cambio de venta o reserva'; END IF;
    RAISE NOTICE '07 OK: discrepancias registradas sin confirmar venta';

    IF NOT public.liberar_pedido_reservado(p,'cancelado') THEN RAISE EXCEPTION '08: no cancelo'; END IF;
    BEGIN
        PERFORM public.iniciar_intento_pago(a,p,'999999999'); RAISE EXCEPTION '08: inicio tras cancelacion';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'RESERVA_NO_VIGENTE' THEN RAISE; END IF;
    END;
    r:=public.registrar_pago_observado(ref,pago3,'999999999',total,'MXN','approved',NULL,false,momento+interval '2 seconds',momento);
    IF r->>'estado_aplicacion' IS DISTINCT FROM 'sin_aplicar' OR (SELECT estado FROM public.pedidos WHERE id=p)<>'cancelado' THEN RAISE EXCEPTION '08: pago tardio aplicado'; END IF;
    RAISE NOTICE '08 OK: pago tardio conservado sin reactivar pedido';

    p2:=public.crear_pedido_con_entrega(a,gen_random_uuid(),carrito,'domicilio',direccion);
    r:=public.iniciar_intento_pago(a,p2,'999999999'); i2:=(r->>'id')::uuid; ref2:=r->>'referencia_externa';
    BEGIN
        PERFORM public.registrar_pago_observado(ref2,pago1,'999999999',total,'MXN','approved',NULL,false,momento+interval '3 seconds',momento);
        RAISE EXCEPTION '09: reasigno pago';
    EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'PAGO_VINCULADO_A_OTRO_INTENTO' THEN RAISE; END IF;
    END;
    PERFORM public.registrar_preferencia_pago(i2,'fallida',NULL);
    r:=public.iniciar_intento_pago(a,p2,'999999999');
    IF (r->>'crear')::boolean IS DISTINCT FROM false OR r->>'estado_preferencia' IS DISTINCT FROM 'fallida' THEN RAISE EXCEPTION '09: recreacion indebida'; END IF;
    RAISE NOTICE '09 OK: un pago no cambia de pedido y una preferencia fallida no se recrea';

    IF NOT public.liberar_pedido_reservado(p2,'cancelado') THEN RAISE EXCEPTION '10: no cancelo'; END IF;
    IF (SELECT existencias FROM public.inventario WHERE variante_id=v)<>stock OR (SELECT reservadas FROM public.inventario WHERE variante_id=v)<>reservadas_antes
       OR (SELECT count(*) FROM public.pagos WHERE intento_id=i AND estado_aplicacion='sin_aplicar')<>3
       OR EXISTS(SELECT 1 FROM public.pagos WHERE intento_id=i2) THEN RAISE EXCEPTION '10: integridad final'; END IF;
    RAISE NOTICE '10 OK: inventario intacto y registros de pago preservados';
END; $test$;
SELECT '10/10 comprobaciones aprobadas; se revierten datos de prueba' AS resultado;
ROLLBACK;
