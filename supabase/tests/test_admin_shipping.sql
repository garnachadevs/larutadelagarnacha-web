\set ON_ERROR_STOP on
BEGIN ISOLATION LEVEL READ COMMITTED;
SET LOCAL statement_timeout='30s';
DO $$
BEGIN
 IF has_function_privilege('anon','public.guardar_envio_admin(uuid,text,text,text,bigint)','EXECUTE')
 OR has_function_privilege('service_role','public.guardar_envio_admin(uuid,text,text,text,bigint)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.guardar_envio_admin(uuid,text,text,text,bigint)','EXECUTE')
 OR has_table_privilege('authenticated','public.seguimiento_envios_admin','SELECT')
 OR has_table_privilege('authenticated','public.historial_envios_admin','SELECT') THEN
 RAISE EXCEPTION 'FALLO: Permisos'; END IF;
 RAISE NOTICE 'OK: Permisos restringidos';
END;
$$;
SELECT u.id AS admin_id FROM auth.users u JOIN public.administradores_panel a ON a.usuario_id=u.id
WHERE u.email='garnachadevs1@gmail.com' AND a.activo
\gset
SELECT p.id AS pedido_id FROM public.pedidos p JOIN public.pedido_entregas e ON e.pedido_id=p.id
WHERE p.estado='confirmado_prueba' AND e.metodo='domicilio'
AND NOT EXISTS (SELECT 1 FROM public.seguimiento_envios_admin s WHERE s.pedido_id=p.id)
ORDER BY p.id LIMIT 1
\gset
SELECT set_config('lrg.shipping_test_id',:'pedido_id',true) AS ignored
\gset
SELECT md5(jsonb_build_array((SELECT to_jsonb(p) FROM public.pedidos p WHERE p.id=:'pedido_id'::uuid),
 (SELECT to_jsonb(e) FROM public.pedido_entregas e WHERE e.pedido_id=:'pedido_id'::uuid))::text) AS before_digest
\gset
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated')::text,true) AS ignored
\gset
SELECT set_config('request.jwt.claim.sub',:'admin_id',true) AS ignored
\gset
DO $$
DECLARE p uuid:=current_setting('lrg.shipping_test_id')::uuid; r jsonb;
BEGIN
 r:=public.obtener_envio_admin(p);
 IF r->'seguimiento' IS DISTINCT FROM 'null'::jsonb THEN RAISE EXCEPTION 'FALLO: Estado inicial'; END IF;
 BEGIN PERFORM public.guardar_envio_admin(p,'enviado','QA','QA',0); RAISE EXCEPTION 'FALLO: Salto permitido';
 EXCEPTION WHEN check_violation THEN NULL; END;
 r:=public.guardar_envio_admin(p,'preparacion',NULL,NULL,0);
 IF r->'seguimiento'->>'version' <> '1' THEN RAISE EXCEPTION 'FALLO: Version inicial'; END IF;
 BEGIN PERFORM public.guardar_envio_admin(p,'preparacion',NULL,NULL,0); RAISE EXCEPTION 'FALLO: Version obsoleta';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 BEGIN PERFORM public.guardar_envio_admin(p,'enviado',NULL,NULL,1); RAISE EXCEPTION 'FALLO: Guia omitida';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 r:=public.guardar_envio_admin(p,'enviado','QA paqueteria','QA-123',1);
 IF r->'seguimiento'->>'version' <> '2' THEN RAISE EXCEPTION 'FALLO: Envio'; END IF;
 r:=public.guardar_envio_admin(p,'enviado','QA paqueteria','QA-123',2);
 IF r->'seguimiento'->>'version' <> '2' OR jsonb_array_length(r->'historial') <> 2 THEN RAISE EXCEPTION 'FALLO: Reintento'; END IF;
 r:=public.guardar_envio_admin(p,'entregado','QA paqueteria','QA-123',2);
 IF r->'seguimiento'->>'version' <> '3' OR jsonb_array_length(r->'historial') <> 3 THEN RAISE EXCEPTION 'FALLO: Entrega'; END IF;
 BEGIN PERFORM public.guardar_envio_admin(p,'entregado','QA','otra',3); RAISE EXCEPTION 'FALLO: Edicion posterior';
 EXCEPTION WHEN check_violation THEN NULL; END;
 RAISE NOTICE 'OK: Transiciones, version, guia, reintento e historial';
END;
$$;
RESET ROLE;
SELECT (md5(jsonb_build_array((SELECT to_jsonb(p) FROM public.pedidos p WHERE p.id=:'pedido_id'::uuid),
 (SELECT to_jsonb(e) FROM public.pedido_entregas e WHERE e.pedido_id=:'pedido_id'::uuid))::text)=:'before_digest') AS sin_cambios
\gset
\if :sin_cambios
\echo OK: Pedido y entrega conservados
\else
DO $$ BEGIN RAISE EXCEPTION 'FALLO: Datos originales modificados'; END $$;
\endif
ROLLBACK;
\echo OK: PRUEBAS DE SEGUIMIENTO MANUAL SUPERADAS
