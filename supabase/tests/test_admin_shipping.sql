\set ON_ERROR_STOP on
\if :{?qa_admin_id}
\else
  \echo ERROR: Ejecutar mediante scripts/qa-admin-mfa-recovery.mjs --regression
  \quit 1
\endif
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
-- Identidad temporal creada por el runner; nunca seleccionar el administrador real.
SELECT u.id AS admin_id, s.id AS qa_admin_session
FROM auth.users u
JOIN public.administradores_panel a ON a.usuario_id=u.id AND a.activo
JOIN auth.sessions s ON s.user_id=u.id AND s.aal='aal2'
JOIN auth.mfa_factors f ON f.id=s.factor_id AND f.user_id=u.id
JOIN public.administradores_factores_mfa m ON m.factor_id=f.id AND m.usuario_id=u.id
WHERE u.id=:'qa_admin_id'::uuid
  AND u.email LIKE 'mfa-recovery-qa-%@example.com'
  AND f.factor_type='totp' AND f.status='verified' AND m.fecha_revocacion IS NULL
  AND (s.not_after IS NULL OR s.not_after>statement_timestamp())
ORDER BY s.updated_at DESC NULLS LAST,s.id LIMIT 1
\gset
-- Fixture de envio nuevo. No se toca el seguimiento ya entregado.
SELECT gen_random_uuid() AS pedido_id, gen_random_uuid() AS producto_id,
       gen_random_uuid() AS variante_id
\gset
INSERT INTO public.productos(id,slug,nombre_es,categoria,estado)
VALUES (:'producto_id','qa-envio-'||:'producto_id','Producto QA envio','merch','publicado');
INSERT INTO public.variantes_producto(id,producto_id,sku,talla,color,precio_centavos,activo)
VALUES (:'variante_id',:'producto_id','QA-ENV-'||:'variante_id','M','Negro',35000,true);
-- Confirmacion sintetica solo para comprobar el estado de envio; no hay cobro
-- ni actualizacion de reservas. Todo se revierte en la misma transaccion.
INSERT INTO public.pedidos(id,usuario_id,clave_idempotencia,solicitud,estado,
  subtotal_centavos,fecha_expiracion,fecha_cierre)
VALUES (:'pedido_id',:'admin_id',gen_random_uuid(),
  jsonb_build_array(jsonb_build_object('tipo','producto','id',:'variante_id','cantidad',1)),
  'confirmado_prueba',35000,clock_timestamp()+interval '10 minutes',clock_timestamp());
INSERT INTO public.pedido_items(pedido_id,tipo,variante_id,cantidad,precio_unitario_centavos,
  nombre_es,sku,talla,color)
VALUES (:'pedido_id','producto',:'variante_id',1,35000,'Producto QA envio',
  'QA-ENV-'||:'variante_id','M','Negro');
INSERT INTO public.pedido_entregas(pedido_id,metodo,direccion,
  subtotal_mercancia_centavos,subtotal_pedido_centavos,tarifa_aplicada_centavos,
  umbral_aplicado_centavos,envio_gratis_habilitado,costo_envio_centavos)
VALUES (:'pedido_id','domicilio','{"pais":"MX","calle":"QA ficticia"}'::jsonb,
  35000,35000,18000,100000,true,18000);
SELECT set_config('lrg.shipping_test_id',:'pedido_id',true) AS ignored
\gset
SELECT md5(jsonb_build_array((SELECT to_jsonb(p) FROM public.pedidos p WHERE p.id=:'pedido_id'::uuid),
 (SELECT to_jsonb(e) FROM public.pedido_entregas e WHERE e.pedido_id=:'pedido_id'::uuid))::text) AS before_digest
\gset
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text,true) AS ignored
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
