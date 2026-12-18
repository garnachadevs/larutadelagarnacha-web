\set ON_ERROR_STOP on
\if :{?qa_admin_id}
\else
  \echo ERROR: Ejecutar mediante scripts/qa-admin-mfa-recovery.mjs --regression
  \quit 1
\endif

BEGIN ISOLATION LEVEL READ COMMITTED;
SET LOCAL statement_timeout = '40s';
SET LOCAL lock_timeout = '5s';

-- Todos los fixtures son temporales y las pruebas no llaman al proveedor.
-- Se conserva la huella completa de los registros relevantes.
SELECT md5(jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.productos x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.variantes_producto x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.variante_id) FROM public.inventario x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.tours x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.sesiones_tour x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.pedidos x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.pedido_items x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.pedido_id) FROM public.pedido_entregas x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.intentos_pago x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.pagos x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.boletos_tour_prueba x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.auditoria_administrativa x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.usuario_id) FROM public.administradores_panel x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.pago_id, x.version_proveedor) FROM public.conflictos_pago_prueba x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.pago_id, x.version_proveedor) FROM public.evidencias_pago_prueba x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.configuracion_envios x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.perfiles x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.unica) FROM public.cuentas_pago_prueba x)
)::text) AS huella_original
\gset

-- Identidades QA existentes. Se requiere un cliente sin reserva abierta.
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

SELECT p.id AS cliente_id
FROM public.perfiles p
WHERE NOT EXISTS (
    SELECT 1 FROM public.administradores_panel a WHERE a.usuario_id=p.id AND a.activo
) AND NOT EXISTS (
    SELECT 1 FROM public.pedidos q WHERE q.usuario_id=p.id AND q.estado='reservado'
)
ORDER BY p.id LIMIT 1
\gset

DO $test$
DECLARE f text := 'public.listar_pagos_admin(integer,integer,text,text,text,uuid)';
BEGIN
    IF has_function_privilege('anon', f, 'EXECUTE')
       OR has_function_privilege('service_role', f, 'EXECUTE')
       OR NOT has_function_privilege('authenticated', f, 'EXECUTE')
       OR NOT EXISTS (
           SELECT 1 FROM pg_proc p WHERE p.oid=f::regprocedure
             AND p.prosecdef AND p.provolatile='s'
       )
    THEN RAISE EXCEPTION 'FALLO: Permisos o modo de consulta'; END IF;
    IF EXISTS (
        SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
        WHERE n.nspname='public'
          AND c.relname IN ('pedidos','pedido_items','pedido_entregas','intentos_pago','pagos','boletos_tour_prueba')
          AND NOT c.relrowsecurity
    ) THEN RAISE EXCEPTION 'FALLO: RLS desactivado'; END IF;
    RAISE NOTICE 'OK: RPC restringida, estable y RLS conservado';
END;
$test$;

-- Crear un producto publicado y su variante para usar el checkout real.
SELECT gen_random_uuid() AS producto_id, gen_random_uuid() AS variante_id
\gset
INSERT INTO public.productos(id,slug,nombre_es,nombre_en,categoria,estado)
VALUES (:'producto_id', 'qa-pedidos-'||:'producto_id', 'Producto QA pedidos', 'QA order product','merch','publicado');
INSERT INTO public.variantes_producto(id,producto_id,sku,talla,color,precio_centavos,activo)
VALUES (:'variante_id',:'producto_id','QA-ORD-'||:'variante_id','M','Negro',35000,true);
INSERT INTO public.inventario(variante_id,existencias,reservadas)
VALUES (:'variante_id',20,0)
ON CONFLICT (variante_id) DO UPDATE SET existencias=20,reservadas=0;

-- Un pedido sin intento: nunca debe aparecer como si tuviera un pago.
SELECT public.crear_pedido_reservado(
    :'cliente_id'::uuid,gen_random_uuid(),
    jsonb_build_array(jsonb_build_object('tipo','producto','id',:'variante_id','cantidad',1))
) AS sin_intento
\gset
SELECT public.liberar_pedido_reservado(:'sin_intento'::uuid,'cancelado') AS liberado
\gset
\if :liberado
\else
DO $test$ BEGIN RAISE EXCEPTION 'FALLO: Liberar pedido QA sin intento'; END; $test$;
\endif

-- Pedido cerrado con tres observaciones sinteticas (sin cliente/proveedor real).
SELECT public.crear_pedido_reservado(
    :'cliente_id'::uuid,gen_random_uuid(),
    jsonb_build_array(jsonb_build_object('tipo','producto','id',:'variante_id','cantidad',1))
) AS observado
\gset
INSERT INTO public.pedido_entregas(
    pedido_id,metodo,direccion,subtotal_mercancia_centavos,subtotal_pedido_centavos,
    tarifa_aplicada_centavos,umbral_aplicado_centavos,envio_gratis_habilitado,costo_envio_centavos
) VALUES (
    :'observado','domicilio','{"pais":"MX","nombre":"QA-DIRECCION-NO-EXPONER","calle":"Ficticia"}'::jsonb,
    35000,35000,18000,100000,true,18000
);
SELECT public.liberar_pedido_reservado(:'observado'::uuid,'cancelado') AS observado_liberado
\gset
\if :observado_liberado
\else
DO $test$ BEGIN RAISE EXCEPTION 'FALLO: Liberar pedido QA observado'; END; $test$;
\endif

-- Pedido reservado con intento, pero sin ningun pago observado.
SELECT public.crear_pedido_reservado(
    :'cliente_id'::uuid,gen_random_uuid(),
    jsonb_build_array(jsonb_build_object('tipo','producto','id',:'variante_id','cantidad',2))
) AS sin_observaciones
\gset
INSERT INTO public.pedido_entregas(
    pedido_id,metodo,direccion,subtotal_mercancia_centavos,subtotal_pedido_centavos,
    tarifa_aplicada_centavos,umbral_aplicado_centavos,envio_gratis_habilitado,costo_envio_centavos
) VALUES (
    :'sin_observaciones','domicilio','{"pais":"MX","nombre":"QA-DIRECCION-NO-EXPONER","calle":"Ficticia"}'::jsonb,
    70000,70000,18000,100000,true,18000
);

SELECT gen_random_uuid() AS intento_a,gen_random_uuid() AS intento_b,
       gen_random_uuid() AS pago_a,gen_random_uuid() AS pago_b,gen_random_uuid() AS pago_c,
       date_trunc('second',clock_timestamp())-interval '1 minute' AS version_obs
\gset

-- Las filas de abajo son fixtures privados y sinteticos. No se registra
-- evidencia como si viniera de Mercado Pago, ni se invoca el procesador.
INSERT INTO public.intentos_pago(
    id,pedido_id,monto_esperado_centavos,moneda,proveedor,modo,
    id_cuenta_proveedor,id_preferencia,estado_preferencia
) VALUES (
    :'intento_a',:'observado',53000,'MXN','mercadopago','prueba','999000000000000001',
    'QA-PREF-'||:'intento_a','lista'
),(
    :'intento_b',:'sin_observaciones',88000,'MXN','mercadopago','prueba','999000000000000001',
    NULL,'creando'
);

-- Usar la referencia generada por PostgreSQL, sin imponer su formato.
SELECT referencia_externa AS referencia_qa
FROM public.intentos_pago
WHERE id=:'intento_a'::uuid AND referencia_externa IS NOT NULL
\gset

-- Identificadores externos QA numericos unicos, no asociados a operaciones reales.
INSERT INTO public.pagos(
    id,intento_id,modo,id_pago_proveedor,id_cuenta_observada,referencia_observada,
    monto_observado_centavos,moneda_observada,estado_proveedor,detalle_proveedor,
    live_mode_proveedor,fecha_actualizacion_proveedor,fecha_aprobacion_proveedor,
    fecha_primera_observacion,fecha_ultima_observacion,estado_aplicacion
) VALUES
    (:'pago_a',:'intento_a','prueba',
     '991'||left(translate(replace(:'pago_a','-',''),'abcdef','123456'),25),
     '999000000000000001',:'referencia_qa',53000,'MXN','approved','QA-DETALLE-NO-EXPONER',
     false,:'version_obs'::timestamptz,:'version_obs'::timestamptz,:'version_obs'::timestamptz,:'version_obs'::timestamptz,'sin_aplicar'),
    (:'pago_b',:'intento_a','prueba',
     '992'||left(translate(replace(:'pago_b','-',''),'abcdef','123456'),25),
     '999000000000000002','QA-REFERENCIA-DIFERENTE',51000,'USD','pending',NULL,
     true,:'version_obs'::timestamptz,NULL,:'version_obs'::timestamptz,:'version_obs'::timestamptz,'sin_aplicar'),
    (:'pago_c',:'intento_a','prueba',
     '993'||left(translate(replace(:'pago_c','-',''),'abcdef','123456'),25),
     '999000000000000001',:'referencia_qa',0,'MXN','rejected',NULL,
     NULL,:'version_obs'::timestamptz,NULL,:'version_obs'::timestamptz,:'version_obs'::timestamptz,'sin_aplicar');

-- Evidencias y conflictos sinteticos de QA, solo para distinguir versiones.
-- Se insertan en la transaccion privada, nunca se envian al procesador.
INSERT INTO public.evidencias_pago_prueba(
    pago_id,version_proveedor,vendedor_id,comprador_id,origen,invalidada
) VALUES
    (:'pago_a',:'version_obs'::timestamptz,'999000000000000001','999000000000000003','consulta',false),
    (:'pago_b',:'version_obs'::timestamptz,'999000000000000001','999000000000000003','webhook',true),
    (:'pago_c',:'version_obs'::timestamptz-interval '1 second','999000000000000001','999000000000000003','conciliacion',false);

INSERT INTO public.conflictos_pago_prueba(pago_id,version_proveedor) VALUES
    (:'pago_a',:'version_obs'::timestamptz-interval '1 second'),
    (:'pago_b',:'version_obs'::timestamptz);

SELECT set_config('lrg.qa_pay_no_intent',:'sin_intento',true) AS no_intent,
       set_config('lrg.qa_pay_observed',:'observado',true) AS observed,
       set_config('lrg.qa_pay_no_obs',:'sin_observaciones',true) AS no_obs,
       set_config('lrg.qa_pay_a',:'pago_a',true) AS a,
       set_config('lrg.qa_pay_b',:'pago_b',true) AS b,
       set_config('lrg.qa_pay_c',:'pago_c',true) AS c,
       set_config('lrg.qa_pay_intent_a',:'intento_a',true) AS intent_a,
       set_config('lrg.qa_pay_intent_b',:'intento_b',true) AS intent_b,
       set_config('lrg.qa_pay_total',(
           SELECT count(*)::text FROM public.intentos_pago i
           LEFT JOIN public.pagos p ON p.intento_id=i.id AND p.modo=i.modo
       ),true) AS total,
       set_config('lrg.qa_pay_applied',(
           SELECT count(*)::text FROM public.pagos WHERE estado_aplicacion='aplicado_prueba'
       ),true) AS applied,
       set_config('lrg.qa_pay_order',(
           SELECT jsonb_agg(p.id ORDER BY p.fecha_ultima_observacion DESC,p.id)::text
           FROM public.pagos p WHERE p.intento_id=:'intento_a'::uuid
       ),true) AS orden
\gset

CREATE TEMP VIEW qa_orders_fixture_huella AS
SELECT md5(jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.productos x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.variantes_producto x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.variante_id) FROM public.inventario x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.tours x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.sesiones_tour x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.pedidos x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.pedido_items x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.pedido_id) FROM public.pedido_entregas x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.intentos_pago x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.pagos x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.boletos_tour_prueba x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.auditoria_administrativa x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.usuario_id) FROM public.administradores_panel x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.pago_id, x.version_proveedor) FROM public.conflictos_pago_prueba x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.pago_id, x.version_proveedor) FROM public.evidencias_pago_prueba x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.configuracion_envios x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.perfiles x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.unica) FROM public.cuentas_pago_prueba x)
)::text) AS huella;
SELECT huella AS huella_fixture FROM qa_orders_fixture_huella
\gset

SET LOCAL ROLE anon;
DO $test$ BEGIN
    BEGIN PERFORM public.listar_pagos_admin();
        RAISE EXCEPTION 'FALLO: Anonimo autorizado';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    RAISE NOTICE 'OK: Anonimo bloqueado';
END; $test$;
RESET ROLE;

SET LOCAL ROLE service_role;
DO $test$ BEGIN
    BEGIN PERFORM public.listar_pagos_admin();
        RAISE EXCEPTION 'FALLO: service_role autorizado';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    RAISE NOTICE 'OK: service_role bloqueado';
END; $test$;
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','',true) AS sub,
       set_config('request.jwt.claims','{}',true) AS claims
\gset
DO $test$ BEGIN
    BEGIN PERFORM public.listar_pagos_admin(0);
        RAISE EXCEPTION 'FALLO: Identidad ausente autorizada';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    RAISE NOTICE 'OK: Identidad ausente bloqueada antes de validar filtros';
END; $test$;

SELECT set_config('request.jwt.claim.sub',:'cliente_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'cliente_id','role','authenticated')::text,true) AS claims
\gset
DO $test$ BEGIN
    BEGIN PERFORM public.listar_pagos_admin(25,0,NULL,NULL,NULL,current_setting('lrg.qa_pay_observed')::uuid);
        RAISE EXCEPTION 'FALLO: Cliente autorizado a consulta administrativa de sus pagos';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        IF EXISTS (SELECT 1 FROM public.pagos WHERE id=current_setting('lrg.qa_pay_a')::uuid) THEN
            RAISE EXCEPTION 'FALLO: Lectura directa de pagos por cliente';
        END IF;
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    IF NOT EXISTS (SELECT 1 FROM public.pedidos WHERE id=current_setting('lrg.qa_pay_observed')::uuid)
    THEN RAISE EXCEPTION 'FALLO: Lectura propia del pedido alterada'; END IF;
    RAISE NOTICE 'OK: Cliente bloqueado de pagos administrativos y lectura propia intacta';
END; $test$;

SELECT set_config('request.jwt.claim.sub',:'admin_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text,true) AS claims
\gset
DO $test$
DECLARE
    r jsonb; row_data jsonb; g jsonb; p jsonb;
    observado uuid := current_setting('lrg.qa_pay_observed')::uuid;
    sin_obs uuid := current_setting('lrg.qa_pay_no_obs')::uuid;
    sin_int uuid := current_setting('lrg.qa_pay_no_intent')::uuid;
    a uuid := current_setting('lrg.qa_pay_a')::uuid;
    b uuid := current_setting('lrg.qa_pay_b')::uuid;
    c uuid := current_setting('lrg.qa_pay_c')::uuid;
    orden jsonb := current_setting('lrg.qa_pay_order')::jsonb;
BEGIN
    r:=public.listar_pagos_admin(25,0,'creando','sin_observaciones',NULL,sin_obs);
    row_data:=r->'registros'->0;
    IF r->>'total' IS DISTINCT FROM '1'
       OR row_data->>'intento_id' IS DISTINCT FROM current_setting('lrg.qa_pay_intent_b')
       OR row_data->>'pedido_id' IS DISTINCT FROM sin_obs::text
       OR row_data->>'estado_pedido' IS DISTINCT FROM 'reservado'
       OR row_data->>'monto_esperado_centavos' IS DISTINCT FROM '88000'
       OR row_data->>'moneda_esperada' IS DISTINCT FROM 'MXN'
       OR row_data->'pago' IS DISTINCT FROM 'null'::jsonb
    THEN RAISE EXCEPTION 'FALLO: Intento sin observacion'; END IF;
    r:=public.listar_pagos_admin(25,0,NULL,NULL,NULL,sin_int);
    IF r->>'total' IS DISTINCT FROM '0' OR r->'registros' IS DISTINCT FROM '[]'::jsonb THEN
        RAISE EXCEPTION 'FALLO: Pedido sin intento confundido con pago';
    END IF;

    r:=public.listar_pagos_admin(25,0,'lista','sin_aplicar',NULL,observado);
    IF r->>'total' IS DISTINCT FROM '3' OR jsonb_array_length(r->'registros')<>3 THEN
        RAISE EXCEPTION 'FALLO: Varias observaciones del mismo intento';
    END IF;
    FOR row_data IN SELECT value FROM jsonb_array_elements(r->'registros') LOOP
        g:=row_data->'pago';
        IF row_data->>'intento_id' IS DISTINCT FROM current_setting('lrg.qa_pay_intent_a')
           OR row_data->>'estado_pedido' IS DISTINCT FROM 'cancelado'
           OR row_data->>'proveedor' IS DISTINCT FROM 'mercadopago'
           OR row_data->>'modo' IS DISTINCT FROM 'prueba'
           OR row_data->>'monto_esperado_centavos' IS DISTINCT FROM '53000'
           OR row_data->>'moneda_esperada' IS DISTINCT FROM 'MXN'
           OR g->>'estado_aplicacion' IS DISTINCT FROM 'sin_aplicar'
           OR row_data - ARRAY['intento_id','pedido_id','estado_pedido','proveedor','modo',
                'estado_preferencia','monto_esperado_centavos','moneda_esperada',
                'fecha_creacion_intento','fecha_actualizacion_intento','pago'] IS DISTINCT FROM '{}'::jsonb
           OR g - ARRAY['id','estado_proveedor','estado_aplicacion','monto_observado_centavos',
                'moneda_observada','live_mode_proveedor','fecha_actualizacion_proveedor',
                'fecha_aprobacion_proveedor','fecha_primera_observacion','fecha_ultima_observacion',
                'monto_coincide','moneda_coincide','cuenta_coincide','referencia_coincide',
                'evidencia_version','conflicto_version','evidencia_anterior','conflicto_anterior'] IS DISTINCT FROM '{}'::jsonb
           OR position('QA-REFERENCIA-DIFERENTE' IN row_data::text)>0
           OR position('99900000000000000' IN row_data::text)>0
           OR position('QA-PREF-' IN row_data::text)>0
           OR position('QA-DETALLE-NO-EXPONER' IN row_data::text)>0
        THEN RAISE EXCEPTION 'FALLO: Contrato, estado independiente o privacidad'; END IF;
    END LOOP;
    RAISE NOTICE 'OK: Intento sin observaciones, multiples observaciones y pedido sin intento diferenciados; datos externos excluidos';

    r:=public.listar_pagos_admin(25,0,'lista','sin_aplicar','approved',observado);
    g:=r->'registros'->0->'pago';
    IF r->>'total' IS DISTINCT FROM '1'
       OR g->>'id' IS DISTINCT FROM a::text
       OR g->>'estado_proveedor' IS DISTINCT FROM 'approved'
       OR g->>'estado_aplicacion' IS DISTINCT FROM 'sin_aplicar'
       OR g->>'monto_observado_centavos' IS DISTINCT FROM '53000'
       OR g->>'moneda_observada' IS DISTINCT FROM 'MXN'
       OR g->>'live_mode_proveedor' IS DISTINCT FROM 'false'
       OR g->>'monto_coincide' IS DISTINCT FROM 'true'
       OR g->>'moneda_coincide' IS DISTINCT FROM 'true'
       OR g->>'cuenta_coincide' IS DISTINCT FROM 'true'
       OR g->>'referencia_coincide' IS DISTINCT FROM 'true'
       OR g->>'evidencia_version' IS DISTINCT FROM 'registrada'
       OR g->>'conflicto_version' IS DISTINCT FROM 'false'
       OR g->>'evidencia_anterior' IS DISTINCT FROM 'false'
       OR g->>'conflicto_anterior' IS DISTINCT FROM 'true'
    THEN RAISE EXCEPTION 'FALLO: Observacion aprobada sin aplicar o versiones'; END IF;
    RAISE NOTICE 'OK: Estado proveedor aprobado no equivale a pago aplicado; evidencia registrada y conflicto anterior diferenciados';

    r:=public.listar_pagos_admin(25,0,NULL,NULL,'pending',observado);
    g:=r->'registros'->0->'pago';
    IF r->>'total' IS DISTINCT FROM '1'
       OR g->>'id' IS DISTINCT FROM b::text
       OR g->>'monto_observado_centavos' IS DISTINCT FROM '51000'
       OR g->>'moneda_observada' IS DISTINCT FROM 'USD'
       OR g->>'live_mode_proveedor' IS DISTINCT FROM 'true'
       OR g->>'monto_coincide' IS DISTINCT FROM 'false'
       OR g->>'moneda_coincide' IS DISTINCT FROM 'false'
       OR g->>'cuenta_coincide' IS DISTINCT FROM 'false'
       OR g->>'referencia_coincide' IS DISTINCT FROM 'false'
       OR g->>'evidencia_version' IS DISTINCT FROM 'invalidada'
       OR g->>'conflicto_version' IS DISTINCT FROM 'true'
    THEN RAISE EXCEPTION 'FALLO: Discrepancias o conflicto actual'; END IF;

    r:=public.listar_pagos_admin(25,0,NULL,NULL,'rejected',observado);
    g:=r->'registros'->0->'pago';
    IF r->>'total' IS DISTINCT FROM '1'
       OR g->>'id' IS DISTINCT FROM c::text
       OR g->>'monto_observado_centavos' IS DISTINCT FROM '0'
       OR g->'live_mode_proveedor' IS DISTINCT FROM 'null'::jsonb
       OR g->'fecha_aprobacion_proveedor' IS DISTINCT FROM 'null'::jsonb
       OR g->>'evidencia_version' IS DISTINCT FROM 'ausente'
       OR g->>'evidencia_anterior' IS DISTINCT FROM 'true'
       OR g->>'conflicto_version' IS DISTINCT FROM 'false'
    THEN RAISE EXCEPTION 'FALLO: Evidencia anterior o indicadores desconocidos'; END IF;
    RAISE NOTICE 'OK: Discrepancias de monto, moneda, cuenta y referencia; evidencia ausente/invalidada y live_mode desconocido';

    r:=public.listar_pagos_admin(100,0,NULL,'aplicado_prueba');
    IF (r->>'total')::bigint IS DISTINCT FROM current_setting('lrg.qa_pay_applied')::bigint
       OR EXISTS (SELECT 1 FROM jsonb_array_elements(r->'registros') x(value)
                  WHERE value->'pago'->>'estado_aplicacion' IS DISTINCT FROM 'aplicado_prueba')
    THEN RAISE EXCEPTION 'FALLO: Filtro de pagos aplicados'; END IF;
    r:=public.listar_pagos_admin(25,0,NULL,'sin_observaciones','approved',observado);
    IF r->>'total' IS DISTINCT FROM '0' THEN RAISE EXCEPTION 'FALLO: Filtros incompatibles'; END IF;

    r:=public.listar_pagos_admin(1,0,NULL,NULL,NULL,observado);
    IF r->>'total' IS DISTINCT FROM '3' OR r->'registros'->0->'pago'->'id' IS DISTINCT FROM orden->0 THEN
        RAISE EXCEPTION 'FALLO: Primera pagina y desempate';
    END IF;
    r:=public.listar_pagos_admin(1,1,NULL,NULL,NULL,observado);
    IF r->>'total' IS DISTINCT FROM '3' OR r->'registros'->0->'pago'->'id' IS DISTINCT FROM orden->1
       OR r->>'limite' IS DISTINCT FROM '1' OR r->>'desplazamiento' IS DISTINCT FROM '1'
    THEN RAISE EXCEPTION 'FALLO: Segunda pagina y desempate'; END IF;
    r:=public.listar_pagos_admin(1,3,NULL,NULL,NULL,observado);
    IF r->>'total' IS DISTINCT FROM '3' OR r->'registros' IS DISTINCT FROM '[]'::jsonb THEN
        RAISE EXCEPTION 'FALLO: Total perdido en pagina vacia';
    END IF;
    r:=public.listar_pagos_admin(1,0);
    IF (r->>'total')::bigint IS DISTINCT FROM current_setting('lrg.qa_pay_total')::bigint THEN
        RAISE EXCEPTION 'FALLO: Conteo general';
    END IF;
    RAISE NOTICE 'OK: Filtros combinados, aplicado de prueba, paginacion y total en pagina vacia';

    BEGIN PERFORM public.listar_pagos_admin(0);
        RAISE EXCEPTION 'FALLO: Limite cero'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN PERFORM public.listar_pagos_admin(101);
        RAISE EXCEPTION 'FALLO: Limite excesivo'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN PERFORM public.listar_pagos_admin(NULL);
        RAISE EXCEPTION 'FALLO: Limite nulo'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN PERFORM public.listar_pagos_admin(25,-1);
        RAISE EXCEPTION 'FALLO: Offset negativo'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN PERFORM public.listar_pagos_admin(25,NULL);
        RAISE EXCEPTION 'FALLO: Offset nulo'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN PERFORM public.listar_pagos_admin(25,1000001);
        RAISE EXCEPTION 'FALLO: Offset excesivo'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN PERFORM public.listar_pagos_admin(25,0,'otro');
        RAISE EXCEPTION 'FALLO: Preferencia invalida'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN PERFORM public.listar_pagos_admin(25,0,NULL,'otro');
        RAISE EXCEPTION 'FALLO: Aplicacion invalida'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN PERFORM public.listar_pagos_admin(25,0,NULL,NULL,'not valid');
        RAISE EXCEPTION 'FALLO: Estado proveedor invalido'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    RAISE NOTICE 'OK: Parametros invalidos rechazados';
END;
$test$;
RESET ROLE;

-- La consulta no altero ni los fixtures ni los registros originales.
SELECT (SELECT huella FROM qa_orders_fixture_huella)=:'huella_fixture' AS sin_escrituras
\gset
\if :sin_escrituras
\echo OK: Todas las consultas conservaron las filas y estados
\else
DO $test$ BEGIN RAISE EXCEPTION 'FALLO: Lectura altero filas'; END; $test$;
\endif

UPDATE public.administradores_panel SET activo=false WHERE usuario_id=:'admin_id'::uuid;
SET LOCAL ROLE authenticated;
DO $test$ BEGIN
    BEGIN PERFORM public.listar_pagos_admin();
        RAISE EXCEPTION 'FALLO: Administrador desactivado autorizado';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    RAISE NOTICE 'OK: Administrador desactivado bloqueado';
END; $test$;
RESET ROLE;
ROLLBACK;

SELECT md5(jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.productos x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.variantes_producto x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.variante_id) FROM public.inventario x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.tours x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.sesiones_tour x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.pedidos x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.pedido_items x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.pedido_id) FROM public.pedido_entregas x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.intentos_pago x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.pagos x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.boletos_tour_prueba x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.auditoria_administrativa x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.usuario_id) FROM public.administradores_panel x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.pago_id, x.version_proveedor) FROM public.conflictos_pago_prueba x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.pago_id, x.version_proveedor) FROM public.evidencias_pago_prueba x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.configuracion_envios x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.perfiles x),
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.unica) FROM public.cuentas_pago_prueba x)
)::text)=:'huella_original' AS estado_original
\gset
\if :estado_original
\echo OK: Huella original de catalogo, inventario, pedidos, pagos, entregas, boletos y auditoria conservada
\else
DO $test$ BEGIN RAISE EXCEPTION 'FALLO: Huella original diferente'; END; $test$;
\endif
-- La consulta debe poder ejecutarse con una transaccion de solo lectura.
BEGIN READ ONLY;
SET LOCAL statement_timeout='30s';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',:'admin_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text,true) AS claims
\gset
DO $test$
BEGIN
    IF jsonb_typeof(public.listar_pagos_admin(1,0)->'registros') IS DISTINCT FROM 'array' THEN
        RAISE EXCEPTION 'FALLO: Respuesta READ ONLY';
    END IF;
    RAISE NOTICE 'OK: RPC de pagos ejecutable en transaccion READ ONLY';
END;
$test$;
RESET ROLE;
COMMIT;
\echo OK: TODAS LAS PRUEBAS DE LISTADO ADMINISTRATIVO DE PAGOS SUPERADAS
