BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
DO $test$
DECLARE
 a uuid; v uuid; o uuid; i uuid; p uuid; ref text; r jsonb; m bigint; ver timestamptz;
 stock integer; held integer; prod jsonb; addr jsonb; pid text; rol text; res text; n bigint;
BEGIN
 SELECT count(*) INTO n FROM public.confirmaciones_prueba;
 FOREACH rol IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
  IF has_function_privilege(rol,'public.confirmar_venta_autorizada_prueba(uuid,uuid,timestamptz)','EXECUTE') IS DISTINCT FROM (rol='service_role')
   OR has_function_privilege(rol,'public.confirmar_venta_con_evidencia_prueba(uuid,timestamptz)','EXECUTE')
   OR has_function_privilege(rol,'public.confirmar_venta_prueba_interna(uuid,timestamptz)','EXECUTE')
   OR has_table_privilege(rol,'public.autorizaciones_confirmacion_prueba','INSERT,UPDATE,DELETE,SELECT') THEN RAISE EXCEPTION '01: permisos'; END IF;
 END LOOP;
 RAISE NOTICE '01 OK: solo RPC limitado accesible al servidor';
 UPDATE public.cuentas_pago_prueba SET vendedor_id='999999999',comprador_id='999999998' WHERE unica;
 SELECT id INTO a FROM public.perfiles x WHERE x.rol='cliente' AND NOT EXISTS(SELECT 1 FROM public.pedidos q WHERE q.usuario_id=x.id AND q.estado='reservado') ORDER BY id LIMIT 1;
 SELECT inv.variante_id,inv.existencias,inv.reservadas INTO v,stock,held FROM public.inventario inv JOIN public.variantes_producto vp ON vp.id=inv.variante_id JOIN public.productos pr ON pr.id=vp.producto_id WHERE inv.disponibles>=2 AND vp.activo AND pr.estado='publicado' ORDER BY inv.variante_id LIMIT 1;
 IF a IS NULL OR v IS NULL THEN RAISE EXCEPTION 'Requiere cliente sin reserva y variante disponible'; END IF;
 prod:=jsonb_build_array(jsonb_build_object('tipo','producto','id',v,'cantidad',1));
 addr:='{"destinatario":"Persona de prueba","telefono":"0000000000","codigo_postal":"06000","estado":"Ciudad de México","municipio":"Cuauhtémoc","colonia":"Centro","calle":"Calle ficticia","numero_exterior":"10","pais":"MX"}'::jsonb;
 o:=public.crear_pedido_con_entrega(a,gen_random_uuid(),prod,'domicilio',addr);
 r:=public.iniciar_intento_pago(a,o,'999999999'); i:=(r->>'id')::uuid; ref:=r->>'referencia_externa'; m:=(r->>'monto_esperado_centavos')::bigint;
 PERFORM public.registrar_preferencia_pago(i,'lista','ficticia-'||i::text);
 pid:='99'||lpad((floor(random()*1000000000000000)::bigint)::text,15,'0')||'1';
 ver:=clock_timestamp();
 r:=public.registrar_pago_con_evidencia_prueba(ref,pid,'999999999',m,'MXN','approved','accredited',true,ver,ver,'999999999','999999998','conciliacion'); p:=(r->>'id')::uuid;
 IF r->>'evidencia'<>'registrada' THEN RAISE EXCEPTION 'fixture sin evidencia'; END IF;
 EXECUTE 'SET LOCAL ROLE service_role';
 res:=public.confirmar_venta_autorizada_prueba(o,p,ver);
 EXECUTE 'RESET ROLE';
 IF res<>'revision_no_autorizado' THEN RAISE EXCEPTION '02: autorizacion omitida'; END IF;
 RAISE NOTICE '02 OK: pedido no autorizado rechazado';
 INSERT INTO public.autorizaciones_confirmacion_prueba(pedido_id) VALUES(o);
 EXECUTE 'SET LOCAL ROLE service_role';
 res:=public.confirmar_venta_autorizada_prueba(o,gen_random_uuid(),ver);
 EXECUTE 'RESET ROLE';
 IF res<>'revision_no_autorizado' THEN RAISE EXCEPTION '03: pago incorrecto'; END IF;
 RAISE NOTICE '03 OK: pago ajeno rechazado';
 EXECUTE 'SET LOCAL ROLE service_role';
 res:=public.confirmar_venta_autorizada_prueba(o,p,ver-interval '1 second');
 EXECUTE 'RESET ROLE';
 IF res<>'revision_version' THEN RAISE EXCEPTION '04: version incorrecta'; END IF;
 RAISE NOTICE '04 OK: version incorrecta rechazada';
 EXECUTE 'SET LOCAL ROLE service_role';
 res:=public.confirmar_venta_autorizada_prueba(o,p,ver);
 EXECUTE 'RESET ROLE';
 IF res<>'confirmado_prueba' OR NOT EXISTS(SELECT 1 FROM public.inventario WHERE variante_id=v AND existencias=stock-1 AND reservadas=held) THEN RAISE EXCEPTION '05: confirmacion incorrecta'; END IF;
 RAISE NOTICE '05 OK: servidor confirma pedido autorizado';
 EXECUTE 'SET LOCAL ROLE service_role';
 res:=public.confirmar_venta_autorizada_prueba(o,p,ver);
 EXECUTE 'RESET ROLE';
 IF res<>'ya_confirmado' OR (SELECT count(*) FROM public.confirmaciones_prueba)<>n+1 OR NOT EXISTS(SELECT 1 FROM public.inventario WHERE variante_id=v AND existencias=stock-1 AND reservadas=held) THEN RAISE EXCEPTION '06: replay'; END IF;
 RAISE NOTICE '06 OK: repeticion no consume inventario';
 DELETE FROM public.autorizaciones_confirmacion_prueba WHERE pedido_id=o;
 EXECUTE 'SET LOCAL ROLE service_role';
 res:=public.confirmar_venta_autorizada_prueba(o,p,ver);
 EXECUTE 'RESET ROLE';
 IF res<>'revision_no_autorizado' THEN RAISE EXCEPTION '07: revocacion'; END IF;
 RAISE NOTICE '07 OK: revocacion bloquea nuevas llamadas';
END; $test$;
SELECT '7/7 comprobaciones aprobadas; se revierten datos de prueba' AS resultado;
ROLLBACK;
