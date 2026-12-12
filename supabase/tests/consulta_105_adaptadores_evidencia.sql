\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
DO $test$
DECLARE
  a uuid; v uuid; o uuid; i uuid; p uuid; ref text; id1 text; id2 text;
  m bigint; r jsonb; ver timestamptz; ver2 timestamptz; aprobado timestamptz;
  stock integer; held integer; n_pagos bigint; n_evid bigint; n_conf bigint;
  rol text; prod jsonb; addr jsonb; ev text;
BEGIN
  SELECT count(*) INTO n_pagos FROM public.pagos;
  SELECT count(*) INTO n_evid FROM public.evidencias_pago_prueba;
  SELECT count(*) INTO n_conf FROM public.confirmaciones_prueba;
  FOREACH rol IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
    IF has_function_privilege(rol,'public.registrar_pago_con_evidencia_prueba(text,text,text,bigint,text,text,text,boolean,timestamptz,timestamptz,text,text,text)','EXECUTE') IS DISTINCT FROM (rol='service_role')
      OR has_function_privilege(rol,'public.registrar_pago_observado(text,text,text,bigint,text,text,text,boolean,timestamptz,timestamptz)','EXECUTE')
      OR has_function_privilege(rol,'public.confirmar_venta_prueba_interna(uuid,timestamptz)','EXECUTE')
      OR has_table_privilege(rol,'public.evidencias_pago_prueba','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
      OR has_table_privilege(rol,'public.cuentas_pago_prueba','SELECT,INSERT,UPDATE,DELETE,TRUNCATE') THEN
      RAISE EXCEPTION '01: permisos indebidos'; END IF;
  END LOOP;
  IF NOT (SELECT prosecdef AND proconfig @> ARRAY['search_path=""'] FROM pg_proc WHERE oid='public.registrar_pago_con_evidencia_prueba(text,text,text,bigint,text,text,text,boolean,timestamptz,timestamptz,text,text,text)'::regprocedure) THEN RAISE EXCEPTION '01: seguridad del RPC'; END IF;
  IF (SELECT count(*) FROM pg_class WHERE oid IN ('public.cuentas_pago_prueba'::regclass,'public.evidencias_pago_prueba'::regclass) AND relrowsecurity)<>2 THEN RAISE EXCEPTION '01: RLS'; END IF;
  RAISE NOTICE '01 OK: evidencia privada y confirmacion bloqueada';

  -- Cuentas y pagos ficticios, solo en esta transaccion.
  UPDATE public.cuentas_pago_prueba SET vendedor_id='999999999',comprador_id='999999998' WHERE unica;
  SELECT id INTO a FROM public.perfiles x WHERE x.rol='cliente' AND NOT EXISTS
    (SELECT 1 FROM public.pedidos q WHERE q.usuario_id=x.id AND q.estado='reservado') ORDER BY id LIMIT 1;
  SELECT inv.variante_id,inv.existencias,inv.reservadas INTO v,stock,held FROM public.inventario inv
    JOIN public.variantes_producto vp ON vp.id=inv.variante_id JOIN public.productos pr ON pr.id=vp.producto_id
    WHERE inv.disponibles>=1 AND vp.activo AND pr.estado='publicado' ORDER BY inv.variante_id LIMIT 1;
  IF a IS NULL OR v IS NULL THEN RAISE EXCEPTION 'Requiere cliente sin reserva y variante disponible'; END IF;
  prod:=jsonb_build_array(jsonb_build_object('tipo','producto','id',v,'cantidad',1));
  addr:='{"destinatario":"Persona de prueba","telefono":"0000000000","codigo_postal":"06000","estado":"Ciudad de México","municipio":"Cuauhtémoc","colonia":"Centro","calle":"Calle ficticia","numero_exterior":"10","pais":"MX"}'::jsonb;
  o:=public.crear_pedido_con_entrega(a,gen_random_uuid(),prod,'domicilio',addr);
  r:=public.iniciar_intento_pago(a,o,'999999999'); i:=(r->>'id')::uuid; ref:=r->>'referencia_externa'; m:=(r->>'monto_esperado_centavos')::bigint;
  PERFORM public.registrar_preferencia_pago(i,'lista','ficticia-'||i::text);
  id1:='99'||lpad((floor(random()*1000000000000000)::bigint)::text,15,'0')||'1'; id2:=left(id1,-1)||'2';
  IF EXISTS(SELECT 1 FROM public.pagos WHERE id_pago_proveedor IN(id1,id2)) THEN RAISE EXCEPTION 'Colision ID ficticio'; END IF;
  ver:=clock_timestamp(); aprobado:=ver;
  r:=public.registrar_pago_observado(ref,id1,'999999999',m,'MXN','approved','accredited',true,ver,aprobado); p:=(r->>'id')::uuid;
  IF EXISTS(SELECT 1 FROM public.evidencias_pago_prueba WHERE pago_id=p) THEN RAISE EXCEPTION '02: evidencia inferida'; END IF;
  RAISE NOTICE '02 OK: observacion anterior no crea evidencia por si sola';

  r:=public.registrar_pago_con_evidencia_prueba(ref,id1,'999999999',m,'MXN','approved','accredited',true,ver,aprobado,'999999999','999999997','consulta');
  IF r->>'evidencia'<>'revision' OR EXISTS(SELECT 1 FROM public.evidencias_pago_prueba WHERE pago_id=p) THEN RAISE EXCEPTION '03: comprador ajeno'; END IF;
  r:=public.registrar_pago_con_evidencia_prueba(ref,id1,'999999999',m,'MXN','approved','accredited',true,ver,aprobado,NULL,'999999998','consulta');
  IF r->>'evidencia'<>'revision' THEN RAISE EXCEPTION '03: vendedor sin verificar'; END IF;
  RAISE NOTICE '03 OK: comprador ajeno y vendedor sin verificar no generan evidencia';

  EXECUTE 'SET LOCAL ROLE service_role';
  IF current_user <> 'service_role' THEN RAISE EXCEPTION '04: rol incorrecto'; END IF;
  r:=public.registrar_pago_con_evidencia_prueba(ref,id1,'999999999',m,'MXN','approved','accredited',true,ver,aprobado,'999999999','999999998','consulta');
  EXECUTE 'RESET ROLE';
  IF r->>'evidencia'<>'registrada' OR NOT EXISTS(SELECT 1 FROM public.evidencias_pago_prueba WHERE pago_id=p AND version_proveedor=ver AND NOT invalidada) THEN RAISE EXCEPTION '04: evidencia ausente'; END IF;
  RAISE NOTICE '04 OK: service_role registra evidencia autorizada de version exacta';
  r:=public.registrar_pago_con_evidencia_prueba(ref,id1,'999999999',m,'MXN','approved','accredited',true,ver,aprobado,'999999999','999999998','webhook');
  IF r->>'evidencia'<>'registrada' OR (SELECT count(*) FROM public.evidencias_pago_prueba WHERE pago_id=p)<>1 THEN RAISE EXCEPTION '05: duplicada'; END IF;
  RAISE NOTICE '05 OK: repeticion por otro canal no duplica evidencia';

  r:=public.registrar_pago_con_evidencia_prueba(ref,id1,'999999999',m,'MXN','approved','accredited',true,ver,aprobado,'999999999',NULL,'conciliacion');
  IF r->>'evidencia'<>'revision' OR NOT EXISTS(SELECT 1 FROM public.evidencias_pago_prueba WHERE pago_id=p AND version_proveedor=ver AND invalidada) THEN RAISE EXCEPTION '06: no invalida'; END IF;
  r:=public.registrar_pago_con_evidencia_prueba(ref,id1,'999999999',m,'MXN','approved','accredited',true,ver,aprobado,'999999999','999999998','consulta');
  IF r->>'evidencia'<>'revision' THEN RAISE EXCEPTION '06: revalida conflicto'; END IF;
  RAISE NOTICE '06 OK: conflicto de identidad invalida version sin reactivarla';

  ver2:=clock_timestamp();
  r:=public.registrar_pago_con_evidencia_prueba(ref,id1,'999999999',m,'MXN','approved','accredited',false,ver2,aprobado,'999999999','999999998','conciliacion');
  IF r->>'evidencia'<>'registrada' OR NOT EXISTS(SELECT 1 FROM public.evidencias_pago_prueba WHERE pago_id=p AND version_proveedor=ver2 AND NOT invalidada) THEN RAISE EXCEPTION '07: version nueva'; END IF;
  r:=public.registrar_pago_con_evidencia_prueba(ref,id1,'999999999',m,'MXN','approved','accredited',true,ver,aprobado,'999999999','999999998','consulta');
  IF r->>'evidencia'<>'version_antigua' OR (SELECT count(*) FROM public.evidencias_pago_prueba WHERE pago_id=p)<>2 THEN RAISE EXCEPTION '07: version antigua'; END IF;
  RAISE NOTICE '07 OK: nueva version y live_mode false; version antigua no modifica evidencia';
  r:=public.registrar_pago_con_evidencia_prueba(ref,id1,'999999999',m+1,'MXN','approved','accredited',false,ver2,aprobado,'999999999','999999998','webhook');
  IF r->>'resultado'<>'conflicto' OR r->>'evidencia'<>'revision' OR NOT EXISTS(SELECT 1 FROM public.evidencias_pago_prueba WHERE pago_id=p AND version_proveedor=ver2 AND invalidada) OR NOT EXISTS(SELECT 1 FROM public.pagos WHERE id=p AND monto_observado_centavos=m) THEN RAISE EXCEPTION '07b: conflicto no invalidado'; END IF;
  r:=public.registrar_pago_con_evidencia_prueba(ref,id1,'999999999',m,'MXN','approved','accredited',false,ver2,aprobado,'999999999','999999998','consulta');
  IF r->>'evidencia'<>'revision' THEN RAISE EXCEPTION '07b: conflicto revalidado'; END IF;
  RAISE NOTICE '07b OK: conflicto de datos invalida evidencia sin sobrescribir pago';

  ver2:=clock_timestamp();
  r:=public.registrar_pago_con_evidencia_prueba(ref,id1,'999999999',m,'MXN','refunded','refunded',false,ver2,aprobado,'999999999','999999998','consulta');
  IF r->>'evidencia'<>'revision' OR EXISTS(SELECT 1 FROM public.evidencias_pago_prueba e JOIN public.pagos q ON q.id=e.pago_id AND q.fecha_actualizacion_proveedor=e.version_proveedor WHERE q.id=p AND NOT e.invalidada) THEN RAISE EXCEPTION '08: evidencia vigente tras reembolso'; END IF;
  ver2:=clock_timestamp();
  r:=public.registrar_pago_con_evidencia_prueba(ref,id2,'999999999',m+1,'MXN','approved','accredited',NULL,ver2,ver2,'999999999','999999998','consulta');
  IF r->>'evidencia'<>'revision' OR EXISTS(SELECT 1 FROM public.evidencias_pago_prueba WHERE pago_id=(r->>'id')::uuid) THEN RAISE EXCEPTION '08: discrepancia'; END IF;
  RAISE NOTICE '08 OK: reembolso y discrepancias no generan evidencia vigente';

  IF NOT public.liberar_pedido_reservado(o,'cancelado') THEN RAISE EXCEPTION '09: cancelacion'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.inventario WHERE variante_id=v AND existencias=stock AND reservadas=held)
    OR (SELECT count(*) FROM public.confirmaciones_prueba)<>n_conf
    OR (SELECT count(*) FROM public.pagos)<>n_pagos+2
    OR (SELECT count(*) FROM public.evidencias_pago_prueba)<>n_evid+2
    OR EXISTS(SELECT 1 FROM public.pagos WHERE intento_id=i AND estado_aplicacion<>'sin_aplicar') THEN RAISE EXCEPTION '09: cambio indebido'; END IF;
  RAISE NOTICE '09 OK: inventario restaurado, ningun pago aplicado ni venta confirmada';
END; $test$;
SELECT '10/10 comprobaciones aprobadas; se revierten datos de prueba' AS resultado;
ROLLBACK;
