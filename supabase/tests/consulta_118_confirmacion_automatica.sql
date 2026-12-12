BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
DO $test$
DECLARE
 a uuid; v uuid; o uuid; i uuid; p uuid; ref text; r jsonb; m bigint; ver timestamptz;
 stock integer; held integer; prod jsonb; addr jsonb; pid text; rol text; res text; n bigint; inicio timestamptz; gate jsonb;
BEGIN
 SELECT count(*) INTO n FROM public.confirmaciones_prueba;
 FOREACH rol IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
  IF has_function_privilege(rol,'public.confirmar_venta_automatica_prueba(uuid,timestamptz)','EXECUTE') IS DISTINCT FROM (rol='service_role')
   OR has_function_privilege(rol,'public.ventana_confirmacion_automatica_prueba()','EXECUTE') IS DISTINCT FROM (rol='service_role')
   OR has_function_privilege(rol,'public.confirmar_venta_con_evidencia_prueba(uuid,timestamptz)','EXECUTE')
   OR has_function_privilege(rol,'public.confirmar_venta_prueba_interna(uuid,timestamptz)','EXECUTE')
   OR has_table_privilege(rol,'public.config_confirmacion_automatica_prueba','INSERT,UPDATE,DELETE,SELECT,TRUNCATE') THEN RAISE EXCEPTION '01: permisos'; END IF;
 END LOOP;
 IF NOT EXISTS(SELECT 1 FROM public.config_confirmacion_automatica_prueba WHERE unica AND desde IS NULL AND hasta IS NULL) THEN RAISE EXCEPTION '01: desactivar ventana antes de probar'; END IF;
 RAISE NOTICE '01 OK: ventana privada y desactivada';
 inicio:=clock_timestamp();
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
 gate:=public.ventana_confirmacion_automatica_prueba();
 res:=public.confirmar_venta_automatica_prueba(p,ver);
 EXECUTE 'RESET ROLE';
 IF gate IS DISTINCT FROM 'null'::jsonb OR res<>'revision_no_autorizado' THEN RAISE EXCEPTION '02: ventana cerrada'; END IF;
 RAISE NOTICE '02 OK: sin ventana no confirma';
 UPDATE public.config_confirmacion_automatica_prueba SET desde=clock_timestamp(),hasta=clock_timestamp()+interval '10 minutes' WHERE unica;
 EXECUTE 'SET LOCAL ROLE service_role';
 res:=public.confirmar_venta_automatica_prueba(p,ver);
 EXECUTE 'RESET ROLE';
 IF res<>'revision_no_autorizado' THEN RAISE EXCEPTION '03: pedido anterior'; END IF;
 RAISE NOTICE '03 OK: pedido anterior a ventana bloqueado';
 UPDATE public.config_confirmacion_automatica_prueba SET desde=inicio,hasta=inicio+interval '10 minutes' WHERE unica;
 EXECUTE 'SET LOCAL ROLE service_role';
 gate:=public.ventana_confirmacion_automatica_prueba();
 res:=public.confirmar_venta_automatica_prueba(p,ver-interval '1 second');
 EXECUTE 'RESET ROLE';
 IF gate->>'desde' IS NULL OR res<>'revision_version' THEN RAISE EXCEPTION '04: version incorrecta'; END IF;
 RAISE NOTICE '04 OK: exige version exacta aun con ventana activa';
 -- Un segundo pago pendiente conocido debe impedir cualquier descuento.
 PERFORM public.registrar_pago_con_evidencia_prueba(ref,pid||'2','999999999',m,'MXN','pending','pending_waiting_payment',true,clock_timestamp(),NULL,'999999999','999999998','conciliacion');
 EXECUTE 'SET LOCAL ROLE service_role';
 res:=public.confirmar_venta_automatica_prueba(p,ver);
 EXECUTE 'RESET ROLE';
 IF res<>'revision_multiple' OR (SELECT count(*) FROM public.confirmaciones_prueba)<>n OR NOT EXISTS(SELECT 1 FROM public.inventario WHERE variante_id=v AND existencias=stock AND reservadas=held+1) THEN RAISE EXCEPTION '05: pago pendiente adicional'; END IF;
 RAISE NOTICE '05 OK: otro pago pendiente impide confirmar y revierte inventario';
 PERFORM public.registrar_pago_con_evidencia_prueba(ref,pid||'2','999999999',m,'MXN','rejected','cc_rejected_other_reason',true,clock_timestamp()+interval '1 microsecond',NULL,'999999999','999999998','conciliacion');
 EXECUTE 'SET LOCAL ROLE service_role';
 res:=public.confirmar_venta_automatica_prueba(p,ver);
 EXECUTE 'RESET ROLE';
 IF res<>'confirmado_prueba' OR NOT EXISTS(SELECT 1 FROM public.inventario WHERE variante_id=v AND existencias=stock-1 AND reservadas=held) THEN RAISE EXCEPTION '06: confirmacion incorrecta'; END IF;
 RAISE NOTICE '06 OK: confirma sin autorizacion individual';
 EXECUTE 'SET LOCAL ROLE service_role';
 res:=public.confirmar_venta_automatica_prueba(p,ver);
 EXECUTE 'RESET ROLE';
 IF res<>'ya_confirmado' OR (SELECT count(*) FROM public.confirmaciones_prueba)<>n+1 OR NOT EXISTS(SELECT 1 FROM public.inventario WHERE variante_id=v AND existencias=stock-1 AND reservadas=held) THEN RAISE EXCEPTION '07: replay'; END IF;
 RAISE NOTICE '07 OK: repeticion no descuenta otra vez';
 UPDATE public.config_confirmacion_automatica_prueba SET desde=clock_timestamp()-interval '20 minutes',hasta=clock_timestamp()-interval '10 minutes' WHERE unica;
 EXECUTE 'SET LOCAL ROLE service_role';
 res:=public.confirmar_venta_automatica_prueba(p,ver);
 gate:=public.ventana_confirmacion_automatica_prueba();
 EXECUTE 'RESET ROLE';
 IF res<>'revision_no_autorizado' OR gate IS DISTINCT FROM 'null'::jsonb THEN RAISE EXCEPTION '08: vencimiento'; END IF;
 RAISE NOTICE '08 OK: ventana vencida bloqueada';
 UPDATE public.config_confirmacion_automatica_prueba SET desde=NULL,hasta=NULL WHERE unica;
 EXECUTE 'SET LOCAL ROLE service_role';
 res:=public.confirmar_venta_automatica_prueba(p,ver);
 EXECUTE 'RESET ROLE';
 IF res<>'revision_no_autorizado' THEN RAISE EXCEPTION '09: revocacion'; END IF;
 RAISE NOTICE '09 OK: cierre administrativo bloquea llamadas';
END; $test$;
SELECT '9/9 comprobaciones aprobadas; se revierten datos de prueba' AS resultado;
ROLLBACK;
