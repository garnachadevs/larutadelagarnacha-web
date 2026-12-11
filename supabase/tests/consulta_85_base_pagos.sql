\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';
DO $test$
DECLARE
    a uuid; v uuid; p uuid; p2 uuid; intent uuid; intent2 uuid; total bigint;
    antes_reservadas integer; antes_existencias integer;
    carrito jsonb; direccion jsonb;
    tabla text; rol text; permiso text;
BEGIN
    -- Pruebas de privilegios efectivos, incluso si se heredan de otro rol.
    FOREACH tabla IN ARRAY ARRAY['public.intentos_pago','public.pagos'] LOOP
        IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid=tabla::regclass) THEN
            RAISE EXCEPTION '01: RLS deshabilitado en %', tabla;
        END IF;
        FOREACH rol IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
            FOREACH permiso IN ARRAY ARRAY['INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER'] LOOP
                IF has_table_privilege(rol,tabla,permiso) THEN
                    RAISE EXCEPTION '01: permiso inesperado %, %, %',rol,tabla,permiso;
                END IF;
            END LOOP;
        END LOOP;
        IF has_table_privilege('anon',tabla,'SELECT') OR has_table_privilege('authenticated',tabla,'SELECT')
            OR NOT has_table_privilege('service_role',tabla,'SELECT') THEN
            RAISE EXCEPTION '01: permisos SELECT incorrectos';
        END IF;
        IF EXISTS (SELECT 1 FROM pg_policy WHERE polrelid=tabla::regclass) THEN
            RAISE EXCEPTION '01: politica inesperada';
        END IF;
    END LOOP;
    RAISE NOTICE '01 OK: RLS y permisos privados; backend solo lectura';

    SELECT id INTO a FROM public.perfiles x WHERE x.rol='cliente' AND NOT EXISTS
        (SELECT 1 FROM public.pedidos o WHERE o.usuario_id=x.id AND o.estado='reservado') ORDER BY id LIMIT 1;
    SELECT i.variante_id,i.reservadas,i.existencias INTO v,antes_reservadas,antes_existencias
        FROM public.inventario i JOIN public.variantes_producto vp ON vp.id=i.variante_id
        JOIN public.productos pr ON pr.id=vp.producto_id
        WHERE i.disponibles>=1 AND vp.activo AND pr.estado='publicado' ORDER BY i.variante_id LIMIT 1 FOR UPDATE OF i;
    IF a IS NULL OR v IS NULL THEN RAISE EXCEPTION 'Se requiere un perfil cliente sin reserva activa y una variante disponible'; END IF;
    carrito:=jsonb_build_array(jsonb_build_object('tipo','producto','id',v,'cantidad',1));
    direccion:='{"destinatario":"Persona de prueba","telefono":"0000000000","codigo_postal":"06000","estado":"Ciudad de México","municipio":"Cuauhtémoc","colonia":"Centro","calle":"Calle ficticia","numero_exterior":"10","pais":"MX"}'::jsonb;
    p:=public.crear_pedido_con_entrega(a,gen_random_uuid(),carrito,'domicilio',direccion);
    SELECT total_centavos INTO STRICT total FROM public.pedido_entregas WHERE pedido_id=p;
    BEGIN
        INSERT INTO public.intentos_pago(pedido_id,monto_esperado_centavos,id_cuenta_proveedor)
            VALUES(p,total+1,'999999999');
        RAISE EXCEPTION '02: acepto total incorrecto';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    INSERT INTO public.intentos_pago(pedido_id,monto_esperado_centavos,id_cuenta_proveedor)
        VALUES(p,total,'999999999') RETURNING id INTO intent;
    IF NOT EXISTS (SELECT 1 FROM public.intentos_pago WHERE id=intent AND referencia_externa='lrg-pay-'||intent::text
        AND estado_preferencia='creando' AND modo='prueba') THEN RAISE EXCEPTION '02: referencia o modo incorrectos'; END IF;
    RAISE NOTICE '02 OK: monto vinculado al total definitivo y referencia distinta de demo';

    BEGIN
        INSERT INTO public.intentos_pago(pedido_id,monto_esperado_centavos,id_cuenta_proveedor) VALUES(p,total,'999999999');
        RAISE EXCEPTION '03: acepto dos preferencias locales para un pedido';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    BEGIN
        UPDATE public.intentos_pago SET modo='produccion' WHERE id=intent;
        RAISE EXCEPTION '03: acepto produccion';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    BEGIN
        UPDATE public.intentos_pago SET estado_preferencia='lista' WHERE id=intent;
        RAISE EXCEPTION '03: acepto preferencia lista sin ID';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    UPDATE public.intentos_pago SET estado_preferencia='lista',id_preferencia='ficticia-'||intent::text WHERE id=intent;
    RAISE NOTICE '03 OK: una preferencia por pedido, solo prueba, ID requerido';

    INSERT INTO public.pagos(intento_id,id_pago_proveedor,id_cuenta_observada,referencia_observada,
        monto_observado_centavos,moneda_observada,estado_proveedor,fecha_actualizacion_proveedor)
        VALUES(intent,'999999999999991','999999999','lrg-pay-'||intent::text,total,'MXN','rejected',now());
    INSERT INTO public.pagos(intento_id,id_pago_proveedor,id_cuenta_observada,referencia_observada,
        monto_observado_centavos,moneda_observada,estado_proveedor,fecha_actualizacion_proveedor,fecha_aprobacion_proveedor)
        VALUES(intent,'999999999999992','999999999','lrg-pay-'||intent::text,total,'MXN','approved',now(),now());
    IF (SELECT count(*) FROM public.pagos WHERE intento_id=intent)<>2 THEN RAISE EXCEPTION '04: pagos faltantes'; END IF;
    RAISE NOTICE '04 OK: una preferencia admite varios resultados de pago';

    INSERT INTO public.pagos(intento_id,id_pago_proveedor,id_cuenta_observada,referencia_observada,
        monto_observado_centavos,moneda_observada,estado_proveedor,fecha_actualizacion_proveedor)
        VALUES(intent,'999999999999993','999999999','lrg-pay-'||intent::text,total+1,'MXN','approved',now());
    IF NOT EXISTS (SELECT 1 FROM public.pagos WHERE intento_id=intent AND monto_observado_centavos=total+1
        AND estado_aplicacion='sin_aplicar') THEN RAISE EXCEPTION '05: se perdio discrepancia'; END IF;
    BEGIN
        UPDATE public.pagos SET estado_aplicacion='aplicado' WHERE intento_id=intent;
        RAISE EXCEPTION '05: permitio aplicar pago';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    IF (SELECT estado FROM public.pedidos WHERE id=p)<>'reservado' OR
       (SELECT reservadas FROM public.inventario WHERE variante_id=v)<>antes_reservadas+1 OR
       (SELECT existencias FROM public.inventario WHERE variante_id=v)<>antes_existencias THEN
        RAISE EXCEPTION '05: registro de pago cambio inventario o pedido';
    END IF;
    RAISE NOTICE '05 OK: discrepancias registrables, ningun pago confirma venta';

    IF NOT public.liberar_pedido_reservado(p,'cancelado') THEN RAISE EXCEPTION '06: no cancelo'; END IF;
    p2:=public.crear_pedido_con_entrega(a,gen_random_uuid(),carrito,'domicilio',direccion);
    SELECT total_centavos INTO STRICT total FROM public.pedido_entregas WHERE pedido_id=p2;
    INSERT INTO public.intentos_pago(pedido_id,monto_esperado_centavos,id_cuenta_proveedor)
        VALUES(p2,total,'999999999') RETURNING id INTO intent2;
    BEGIN
        INSERT INTO public.pagos(intento_id,id_pago_proveedor,id_cuenta_observada,referencia_observada,
            monto_observado_centavos,moneda_observada,estado_proveedor,fecha_actualizacion_proveedor)
            VALUES(intent2,'999999999999992','999999999','lrg-pay-'||intent2::text,total,'MXN','approved',now());
        RAISE EXCEPTION '06: acepto pago repetido en otro pedido';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    RAISE NOTICE '06 OK: ID externo no se puede repetir en otro pedido';
    BEGIN
        INSERT INTO public.pagos(intento_id,modo,id_pago_proveedor,id_cuenta_observada,referencia_observada,
            monto_observado_centavos,moneda_observada,estado_proveedor,fecha_actualizacion_proveedor)
            VALUES(intent2,'produccion','999999999999994','999999999','lrg-pay-'||intent2::text,total,'MXN','approved',now());
        RAISE EXCEPTION '07: acepto cruce de ambientes';
    EXCEPTION WHEN foreign_key_violation THEN NULL;
    END;
    RAISE NOTICE '07 OK: modo del pago vinculado al modo de la preferencia';
    IF NOT public.liberar_pedido_reservado(p2,'cancelado') THEN RAISE EXCEPTION '08: no cancelo'; END IF;
    IF (SELECT reservadas FROM public.inventario WHERE variante_id=v)<>antes_reservadas OR
       (SELECT existencias FROM public.inventario WHERE variante_id=v)<>antes_existencias OR
       (SELECT count(*) FROM public.pagos WHERE intento_id=intent)<>3 THEN
        RAISE EXCEPTION '08: inventario o registro historico inconsistente';
    END IF;
    RAISE NOTICE '08 OK: cancelacion conserva registro y restaura reservas';
END; $test$;
SELECT '8/8 comprobaciones aprobadas; se revierten datos de prueba' AS resultado;
ROLLBACK;
