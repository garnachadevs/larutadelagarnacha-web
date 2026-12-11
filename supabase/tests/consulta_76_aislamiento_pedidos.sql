-- Ejecutar con psql como postgres, solo en desarrollo y sin compradores activos.
-- No requiere pgTAP, nuevas tablas permanentes ni cambios de permisos.
-- Usa dos perfiles existentes sin reserva activa y una variante publicada.
-- Todo se revierte al terminar (o al cerrar psql por un error).
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '30s';

DO $test$
DECLARE
  a uuid; b uuid; v uuid; pa uuid; pb uuid;
  antes integer; items jsonb;
  r text; t text; f text;
BEGIN
  IF NOT (SELECT count(*) = 2 AND bool_and(relrowsecurity)
          FROM pg_class WHERE oid IN ('public.pedidos'::regclass, 'public.pedido_items'::regclass)) THEN
    RAISE EXCEPTION '01: RLS no habilitado en ambas tablas';
  END IF;
  RAISE NOTICE '01 OK: RLS habilitado en ambas tablas';
  FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
    FOREACH t IN ARRAY ARRAY['public.pedidos','public.pedido_items'] LOOP
      IF has_any_column_privilege(r,t,'INSERT') OR has_any_column_privilege(r,t,'UPDATE')
        OR has_table_privilege(r,t,'DELETE') OR has_table_privilege(r,t,'TRUNCATE') THEN
        RAISE EXCEPTION '02: permiso de escritura inesperado: % / %',r,t;
      END IF;
      IF r = 'anon' THEN
        IF has_any_column_privilege(r,t,'SELECT') THEN RAISE EXCEPTION '02: lectura anonima permitida'; END IF;
      ELSE
        IF NOT has_table_privilege(r,t,'SELECT') THEN RAISE EXCEPTION '02: falta lectura: % / %',r,t; END IF;
      END IF;
    END LOOP;
    FOREACH f IN ARRAY ARRAY['public.crear_pedido_reservado(uuid,uuid,jsonb)', 'public.liberar_pedido_reservado(uuid,text)', 'public.crear_pedido_con_entrega(uuid,uuid,jsonb,text,jsonb)'] LOOP
      IF has_function_privilege(r,f,'EXECUTE') IS DISTINCT FROM (r = 'service_role' AND f <> 'public.crear_pedido_reservado(uuid,uuid,jsonb)') THEN
        RAISE EXCEPTION '03: permiso RPC inesperado: % / %',r,f;
      END IF;
    END LOOP;
    IF has_function_privilege(r,'public.expirar_pedidos_vencidos()','EXECUTE') THEN
      RAISE EXCEPTION '03: acceso indebido a expiracion: %',r;
    END IF;
  END LOOP;
  RAISE NOTICE '02 OK: permisos efectivos de tablas correctos';
  RAISE NOTICE '03 OK: permisos efectivos de RPC correctos';
  SELECT p.id INTO a FROM public.perfiles p WHERE p.rol='cliente'
    AND NOT EXISTS (SELECT 1 FROM public.pedidos o WHERE o.usuario_id=p.id AND o.estado='reservado') ORDER BY p.id LIMIT 1;
  SELECT p.id INTO b FROM public.perfiles p WHERE p.rol='cliente' AND p.id<>a
    AND NOT EXISTS (SELECT 1 FROM public.pedidos o WHERE o.usuario_id=p.id AND o.estado='reservado') ORDER BY p.id LIMIT 1;
  IF a IS NULL OR b IS NULL THEN RAISE EXCEPTION 'Se requieren dos perfiles cliente sin reserva activa'; END IF;
  SELECT i.variante_id,i.reservadas INTO v,antes FROM public.inventario i
    JOIN public.variantes_producto vp ON vp.id=i.variante_id
    JOIN public.productos p ON p.id=vp.producto_id
    WHERE i.disponibles>=2 AND vp.activo AND p.estado='publicado'
    ORDER BY i.variante_id LIMIT 1 FOR UPDATE OF i;
  IF v IS NULL THEN RAISE EXCEPTION 'Se requiere una variante publicada con dos unidades disponibles'; END IF;
  items := jsonb_build_array(jsonb_build_object('tipo','producto','id',v,'cantidad',1));
  pa := public.crear_pedido_reservado(a,gen_random_uuid(),items);
  pb := public.crear_pedido_reservado(b,gen_random_uuid(),items);
  IF pa=pb OR (SELECT count(*) FROM public.pedidos WHERE id IN (pa,pb) AND estado='reservado')<>2
    OR (SELECT count(*) FROM public.pedido_items WHERE pedido_id IN (pa,pb))<>2 THEN
    RAISE EXCEPTION 'No se pudieron preparar las reservas de prueba';
  END IF;
  PERFORM set_config('lrg_test.a',a::text,true);
  PERFORM set_config('lrg_test.b',b::text,true);
  PERFORM set_config('lrg_test.pa',pa::text,true);
  PERFORM set_config('lrg_test.pb',pb::text,true);
  PERFORM set_config('lrg_test.v',v::text,true);
  PERFORM set_config('lrg_test.antes',antes::text,true);
END;
$test$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE a uuid:=current_setting('lrg_test.a')::uuid; b uuid:=current_setting('lrg_test.b')::uuid;
  pa uuid:=current_setting('lrg_test.pa')::uuid; pb uuid:=current_setting('lrg_test.pb')::uuid;
  v uuid:=current_setting('lrg_test.v')::uuid;
  cmd text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',a::text,true);
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated')::text,true);
  IF current_user <> 'authenticated' OR auth.uid() IS DISTINCT FROM a THEN RAISE EXCEPTION 'Identidad A incorrecta'; END IF;
  IF (SELECT count(*) FROM public.pedidos WHERE id=pa)<>1 OR (SELECT count(*) FROM public.pedido_items WHERE pedido_id=pa)<>1 THEN
    RAISE EXCEPTION '04: A no puede leer su pedido y articulo'; END IF;
  RAISE NOTICE '04 OK: A lee su pedido y articulo';
  IF EXISTS(SELECT 1 FROM public.pedidos WHERE id=pb OR usuario_id<>a)
    OR EXISTS(SELECT 1 FROM public.pedido_items WHERE pedido_id=pb)
    OR EXISTS(SELECT 1 FROM public.pedido_items i WHERE NOT EXISTS(SELECT 1 FROM public.pedidos p WHERE p.id=i.pedido_id AND p.usuario_id=a)) THEN
    RAISE EXCEPTION '05: A puede leer datos ajenos'; END IF;
  RAISE NOTICE '05 OK: A no lee pedidos ni articulos ajenos';
  -- Las siguientes sentencias deben fallar por privilegios, no por validacion de datos.
  FOREACH cmd IN ARRAY ARRAY[
    format('UPDATE public.pedidos SET estado=estado WHERE id=%L',pa),
    format('UPDATE public.pedidos SET subtotal_centavos=0 WHERE id=%L',pb),
    format('DELETE FROM public.pedidos WHERE id=%L',pb),
    format('INSERT INTO public.pedidos(usuario_id,clave_idempotencia,solicitud,fecha_expiracion) VALUES (%L,gen_random_uuid(),%L,clock_timestamp()+interval ''10 minutes'')',b,'[]'),
    format('UPDATE public.pedido_items SET cantidad=1 WHERE pedido_id=%L',pa),
    format('DELETE FROM public.pedido_items WHERE pedido_id=%L',pb),
    'INSERT INTO public.pedido_items(pedido_id,tipo,cantidad,precio_unitario_centavos,nombre_es) SELECT pedido_id,tipo,cantidad,precio_unitario_centavos,nombre_es FROM public.pedido_items WHERE false'
  ] LOOP
    BEGIN EXECUTE cmd; RAISE EXCEPTION '06: escritura permitida';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  END LOOP;
  RAISE NOTICE '06 OK: escrituras directas rechazadas';
  FOREACH cmd IN ARRAY ARRAY[
    format('SELECT public.crear_pedido_reservado(%L,gen_random_uuid(),%L::jsonb)',b,jsonb_build_array(jsonb_build_object('tipo','producto','id',v,'cantidad',1))::text),
    format('SELECT public.liberar_pedido_reservado(%L,%L)',pb,'cancelado'),
    format('SELECT public.liberar_pedido_reservado(%L,%L)',pa,'cancelado'),
    'SELECT public.expirar_pedidos_vencidos()'
  ] LOOP
    BEGIN EXECUTE cmd; RAISE EXCEPTION '07: RPC privilegiado permitido';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  END LOOP;
  RAISE NOTICE '07 OK: RPC directos de creacion, cancelacion y Cron rechazados';
  PERFORM set_config('request.jwt.claim.sub',b::text,true);
  PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',b,'role','authenticated')::text,true);
  IF auth.uid() IS DISTINCT FROM b THEN RAISE EXCEPTION 'Identidad B incorrecta'; END IF;
  IF (SELECT count(*) FROM public.pedidos WHERE id=pb)<>1 OR (SELECT count(*) FROM public.pedido_items WHERE pedido_id=pb)<>1 THEN
    RAISE EXCEPTION '08: B no puede leer su pedido y articulo'; END IF;
  RAISE NOTICE '08 OK: B lee su pedido y articulo';
  IF EXISTS(SELECT 1 FROM public.pedidos WHERE id=pa OR usuario_id<>b)
    OR EXISTS(SELECT 1 FROM public.pedido_items WHERE pedido_id=pa)
    OR EXISTS(SELECT 1 FROM public.pedido_items i WHERE NOT EXISTS(SELECT 1 FROM public.pedidos p WHERE p.id=i.pedido_id AND p.usuario_id=b)) THEN
    RAISE EXCEPTION '09: B puede leer datos ajenos'; END IF;
  RAISE NOTICE '09 OK: B no lee pedidos ni articulos ajenos';
  PERFORM set_config('request.jwt.claim.sub','',true);
  PERFORM set_config('request.jwt.claims','{}',true);
  IF auth.uid() IS NOT NULL OR EXISTS(SELECT 1 FROM public.pedidos) OR EXISTS(SELECT 1 FROM public.pedido_items) THEN
    RAISE EXCEPTION '10: lectura sin identidad'; END IF;
  RAISE NOTICE '10 OK: rol authenticated sin identidad no ve filas';
END;
$test$;

RESET ROLE;
SET LOCAL ROLE anon;
DO $test$
DECLARE cmd text; pa uuid:=current_setting('lrg_test.pa')::uuid;
BEGIN
  IF current_user <> 'anon' THEN RAISE EXCEPTION 'Rol anon incorrecto'; END IF;
  FOREACH cmd IN ARRAY ARRAY['SELECT * FROM public.pedidos','SELECT * FROM public.pedido_items',
    format('SELECT public.liberar_pedido_reservado(%L,%L)',pa,'cancelado'),
    'SELECT public.crear_pedido_reservado(NULL::uuid,NULL::uuid,NULL::jsonb)',
    'SELECT public.expirar_pedidos_vencidos()'] LOOP
    BEGIN EXECUTE cmd; RAISE EXCEPTION '11: acceso anonimo permitido';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  END LOOP;
  RAISE NOTICE '11 OK: lecturas y RPC anonimos rechazados';
END;
$test$;

RESET ROLE;
DO $test$
DECLARE pa uuid:=current_setting('lrg_test.pa')::uuid; pb uuid:=current_setting('lrg_test.pb')::uuid;
  v uuid:=current_setting('lrg_test.v')::uuid; antes integer:=current_setting('lrg_test.antes')::integer;
BEGIN
  IF (SELECT count(*) FROM public.pedidos WHERE id IN (pa,pb) AND estado='reservado')<>2
    OR (SELECT count(*) FROM public.pedido_items WHERE pedido_id IN (pa,pb) AND cantidad=1)<>2
    OR NOT EXISTS(SELECT 1 FROM public.inventario WHERE variante_id=v AND reservadas=antes+2) THEN
    RAISE EXCEPTION '12: los intentos alteraron las reservas'; END IF;
  RAISE NOTICE '12 OK: reservas e inventario intactos';
END;
$test$;
SELECT '12/12 comprobaciones aprobadas; se revierten los datos de prueba' AS resultado;
ROLLBACK;
