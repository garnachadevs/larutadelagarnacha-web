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
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.perfiles x)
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
DECLARE f text := 'public.listar_pedidos_admin(integer,integer,text,text,text,uuid)';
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

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',:'admin_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text,true) AS claims
\gset

SELECT public.crear_tour_admin(
    'qa-pedidos-'||gen_random_uuid()::text,
    'Tour QA pedidos',NULL,NULL,NULL,'CDMX',3
) AS tour_id
\gset

SELECT date_trunc('minute',clock_timestamp() AT TIME ZONE 'America/Mexico_City') AS qa_base
\gset
SELECT public.crear_sesion_tour_admin(
    :'tour_id'::uuid,
    :'qa_base'::timestamp+interval '12 days',
    :'qa_base'::timestamp+interval '12 days 3 hours',
    :'qa_base'::timestamp-interval '1 day',
    :'qa_base'::timestamp+interval '10 days',
    95000, 12, true
) AS sesion_id
\gset
SELECT public.publicar_sesion_admin(:'sesion_id'::uuid);
RESET ROLE;

-- 1. Pedido antiguo sin registro de entrega, cancelado mediante el RPC real.
SELECT public.crear_pedido_reservado(
    :'cliente_id'::uuid,gen_random_uuid(),
    jsonb_build_array(jsonb_build_object('tipo','producto','id',:'variante_id','cantidad',2))
) AS legado_id
\gset
SELECT public.liberar_pedido_reservado(:'legado_id'::uuid,'cancelado') AS legado_liberado
\gset
\if :legado_liberado
\else
DO $test$ BEGIN RAISE EXCEPTION 'FALLO: Liberar pedido QA'; END; $test$;
\endif

-- 2. Pedido de mercancia con una entrega sintetica de QA.
-- La direccion marcada es ficticia; no se solicita una guia ni un pago.
SELECT public.crear_pedido_reservado(
    :'cliente_id'::uuid,gen_random_uuid(),
    jsonb_build_array(jsonb_build_object('tipo','producto','id',:'variante_id','cantidad',1))
) AS domicilio_id
\gset
INSERT INTO public.pedido_entregas(
    pedido_id,metodo,direccion,subtotal_mercancia_centavos,subtotal_pedido_centavos,
    tarifa_aplicada_centavos,umbral_aplicado_centavos,envio_gratis_habilitado,costo_envio_centavos
)
VALUES (
    :'domicilio_id','domicilio','{"pais":"MX","nombre":"QA-DIRECCION-NO-EXPONER","calle":"Ficticia"}'::jsonb,
    35000,35000,18000,100000,true,18000
);
SELECT public.liberar_pedido_reservado(:'domicilio_id'::uuid,'cancelado') AS domicilio_liberado
\gset
\if :domicilio_liberado
\else
DO $test$ BEGIN RAISE EXCEPTION 'FALLO: Liberar pedido QA domicilio'; END; $test$;
\endif

-- 3. Solo tour; sin envio y sin mercancia.
SELECT public.crear_pedido_con_entrega(
    :'cliente_id'::uuid,gen_random_uuid(),
    jsonb_build_array(jsonb_build_object('tipo','tour','id',:'sesion_id','cantidad',2)),
    'sin_envio',NULL
) AS solo_tour_id
\gset
SELECT public.liberar_pedido_reservado(:'solo_tour_id'::uuid,'cancelado') AS tour_liberado
\gset
\if :tour_liberado
\else
DO $test$ BEGIN RAISE EXCEPTION 'FALLO: Liberar pedido QA tour'; END; $test$;
\endif

-- 4. Compra mixta con recogida en tour, reservada.
SELECT public.crear_pedido_con_recogida(
    :'cliente_id'::uuid,gen_random_uuid(),
    jsonb_build_array(
        jsonb_build_object('tipo','producto','id',:'variante_id','cantidad',3),
        jsonb_build_object('tipo','tour','id',:'sesion_id','cantidad',1)
    ), :'sesion_id'::uuid
) AS mixto_id
\gset
-- Simular retraso de la tarea de expiracion SOLO en la fila QA no confirmada.
UPDATE public.pedidos
SET fecha_creacion=clock_timestamp()-interval '20 minutes',
    fecha_expiracion=clock_timestamp()-interval '10 minutes'
WHERE id=:'mixto_id'::uuid AND estado='reservado';

-- Empate temporal entre los dos pedidos cerrados QA: desempate por UUID.
UPDATE public.pedidos
SET fecha_creacion=(SELECT q.fecha_creacion FROM public.pedidos q WHERE q.id=:'legado_id'::uuid)
WHERE id=:'domicilio_id'::uuid;

SELECT set_config('lrg.qa_orders_cliente',:'cliente_id',true) AS cliente,
       set_config('lrg.qa_orders_legado',:'legado_id',true) AS legado,
       set_config('lrg.qa_orders_domicilio',:'domicilio_id',true) AS domicilio,
       set_config('lrg.qa_orders_tour',:'solo_tour_id',true) AS tour,
       set_config('lrg.qa_orders_mixto',:'mixto_id',true) AS mixto,
       set_config('lrg.qa_orders_total',(SELECT count(*)::text FROM public.pedidos),true) AS total,
       set_config('lrg.qa_orders_paginas',(SELECT jsonb_agg(x.id ORDER BY x.fecha_creacion DESC,x.id)::text FROM (
           SELECT p.id,p.fecha_creacion FROM public.pedidos p ORDER BY p.fecha_creacion DESC,p.id LIMIT 2
       ) x),true) AS paginas,
       set_config('lrg.qa_orders_pos_legado',(
           SELECT count(*)::text FROM public.pedidos p
           CROSS JOIN public.pedidos q
           WHERE q.id=:'legado_id'::uuid AND (
               p.fecha_creacion>q.fecha_creacion OR
               (p.fecha_creacion=q.fecha_creacion AND p.id<q.id)
           )
       ),true) AS pos_legado,
       set_config('lrg.qa_orders_pos_domicilio',(
           SELECT count(*)::text FROM public.pedidos p
           CROSS JOIN public.pedidos q
           WHERE q.id=:'domicilio_id'::uuid AND (
               p.fecha_creacion>q.fecha_creacion OR
               (p.fecha_creacion=q.fecha_creacion AND p.id<q.id)
           )
       ),true) AS pos_domicilio,
       set_config('lrg.qa_orders_estados',(
           SELECT COALESCE(jsonb_object_agg(x.estado,x.n),'{}'::jsonb)::text
           FROM (SELECT p.estado,count(*) n FROM public.pedidos p GROUP BY p.estado) x
       ),true) AS estados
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
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.perfiles x)
)::text) AS huella;
SELECT huella AS huella_fixture FROM qa_orders_fixture_huella
\gset

SET LOCAL ROLE anon;
DO $test$ BEGIN
    BEGIN PERFORM public.listar_pedidos_admin();
        RAISE EXCEPTION 'FALLO: Anonimo autorizado';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    RAISE NOTICE 'OK: Anonimo bloqueado';
END; $test$;
RESET ROLE;

SET LOCAL ROLE service_role;
DO $test$ BEGIN
    BEGIN PERFORM public.listar_pedidos_admin();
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
    BEGIN PERFORM public.listar_pedidos_admin();
        RAISE EXCEPTION 'FALLO: Identidad vacia autorizada';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    RAISE NOTICE 'OK: Identidad ausente bloqueada';
END; $test$;
SELECT set_config('request.jwt.claim.sub',:'cliente_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'cliente_id','role','authenticated')::text,true) AS claims
\gset
DO $test$ BEGIN
    BEGIN PERFORM public.listar_pedidos_admin(25,0,NULL,NULL,NULL,current_setting('lrg.qa_orders_mixto')::uuid);
        RAISE EXCEPTION 'FALLO: Cliente accede aun a RPC con pedido propio';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    IF NOT EXISTS (
        SELECT 1 FROM public.pedidos WHERE id=current_setting('lrg.qa_orders_mixto')::uuid
    ) OR EXISTS (
        SELECT 1 FROM public.pedidos WHERE usuario_id<>auth.uid()
    ) THEN RAISE EXCEPTION 'FALLO: RLS de pedidos propios'; END IF;
    RAISE NOTICE 'OK: Cliente bloqueado de RPC; lectura propia intacta';
END; $test$;

SELECT set_config('request.jwt.claim.sub',:'admin_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text,true) AS claims
\gset
DO $test$
DECLARE
    a jsonb; b jsonb; r jsonb; row_data jsonb;
    v_state text;
    v_estados jsonb := current_setting('lrg.qa_orders_estados')::jsonb;
    v_total bigint := current_setting('lrg.qa_orders_total')::bigint;
    v_paginas jsonb := current_setting('lrg.qa_orders_paginas')::jsonb;
    legado uuid := current_setting('lrg.qa_orders_legado')::uuid;
    domicilio uuid := current_setting('lrg.qa_orders_domicilio')::uuid;
    tour_only uuid := current_setting('lrg.qa_orders_tour')::uuid;
    mixto uuid := current_setting('lrg.qa_orders_mixto')::uuid;
BEGIN
    -- La lectura administrativa solo ocurre por la RPC, no por una RLS ampliada.
    IF EXISTS (SELECT 1 FROM public.pedidos WHERE id=mixto) THEN
        RAISE EXCEPTION 'FALLO: Lectura directa entre usuarios';
    END IF;

    a := public.listar_pedidos_admin(25,0,'cancelado','producto','sin_registro',legado);
    row_data := a->'pedidos'->0;
    IF a->>'total' IS DISTINCT FROM '1'
       OR row_data->>'id' IS DISTINCT FROM legado::text
       OR row_data->>'tipo' IS DISTINCT FROM 'producto'
       OR row_data->>'estado' IS DISTINCT FROM 'cancelado'
       OR row_data->>'subtotal_centavos' IS DISTINCT FROM '70000'
       OR row_data->>'unidades_producto' IS DISTINCT FROM '2'
       OR row_data->>'lugares_tour' IS DISTINCT FROM '0'
       OR row_data->'costo_envio_centavos' IS DISTINCT FROM 'null'::jsonb
       OR row_data->'total_centavos' IS DISTINCT FROM 'null'::jsonb
       OR row_data->>'metodo_entrega' IS DISTINCT FROM 'sin_registro'
    THEN RAISE EXCEPTION 'FALLO: Pedido sin entrega'; END IF;
    RAISE NOTICE 'OK: Pedido historico conserva subtotal y entrega desconocida';

    a := public.listar_pedidos_admin(25,0,'cancelado','producto','domicilio',domicilio);
    row_data := a->'pedidos'->0;
    IF a->>'total' IS DISTINCT FROM '1'
       OR row_data->>'id' IS DISTINCT FROM domicilio::text
       OR row_data->>'subtotal_centavos' IS DISTINCT FROM '35000'
       OR row_data->>'costo_envio_centavos' IS DISTINCT FROM '18000'
       OR row_data->>'total_centavos' IS DISTINCT FROM '53000'
       OR row_data->>'moneda' IS DISTINCT FROM 'MXN'
       OR row_data->>'metodo_entrega' IS DISTINCT FROM 'domicilio'
       OR row_data - ARRAY[
            'id','estado','moneda','fecha_creacion','fecha_expiracion','fecha_cierre',
            'reserva_vencida_sin_liberar','tipo','lineas','unidades_producto',
            'lugares_tour','metodo_entrega','subtotal_centavos','costo_envio_centavos','total_centavos'
       ] IS DISTINCT FROM '{}'::jsonb
       OR position('QA-DIRECCION-NO-EXPONER' IN a::text)>0
    THEN RAISE EXCEPTION 'FALLO: Entrega historica o datos privados'; END IF;
    RAISE NOTICE 'OK: Envio e importe historico correctos, direccion y datos privados excluidos';

    a := public.listar_pedidos_admin(25,0,'cancelado','tour','sin_envio',tour_only);
    row_data := a->'pedidos'->0;
    IF a->>'total' IS DISTINCT FROM '1'
       OR row_data->>'id' IS DISTINCT FROM tour_only::text
       OR row_data->>'unidades_producto' IS DISTINCT FROM '0'
       OR row_data->>'lugares_tour' IS DISTINCT FROM '2'
       OR row_data->>'subtotal_centavos' IS DISTINCT FROM '190000'
       OR row_data->>'costo_envio_centavos' IS DISTINCT FROM '0'
       OR row_data->>'total_centavos' IS DISTINCT FROM '190000'
    THEN RAISE EXCEPTION 'FALLO: Pedido de tour'; END IF;

    a := public.listar_pedidos_admin(25,0,'reservado','mixto','recogida_tour',mixto);
    row_data := a->'pedidos'->0;
    IF a->>'total' IS DISTINCT FROM '1'
       OR row_data->>'id' IS DISTINCT FROM mixto::text
       OR row_data->>'lineas' IS DISTINCT FROM '2'
       OR row_data->>'unidades_producto' IS DISTINCT FROM '3'
       OR row_data->>'lugares_tour' IS DISTINCT FROM '1'
       OR row_data->>'total_centavos' IS DISTINCT FROM '200000'
       OR row_data->>'costo_envio_centavos' IS DISTINCT FROM '0'
       OR row_data->>'estado' IS DISTINCT FROM 'reservado'
       OR row_data->>'reserva_vencida_sin_liberar' IS DISTINCT FROM 'true'
    THEN RAISE EXCEPTION 'FALLO: Mixto o vencimiento'; END IF;
    RAISE NOTICE 'OK: Tour, mixto y recogida; vencimiento no modifica la reserva';

    r := public.listar_pedidos_admin(25,0,NULL,'producto',NULL,mixto);
    IF r->>'total' IS DISTINCT FROM '0' OR r->'pedidos' IS DISTINCT FROM '[]'::jsonb THEN
        RAISE EXCEPTION 'FALLO: El filtro producto incluye mixtos';
    END IF;
    r := public.listar_pedidos_admin(25,0,NULL,NULL,'sin_envio',legado);
    IF r->>'total' IS DISTINCT FROM '0' THEN RAISE EXCEPTION 'FALLO: Entrega faltante confundida con sin envio'; END IF;
    r := public.listar_pedidos_admin(25,0,NULL,NULL,NULL,gen_random_uuid());
    IF r->>'total' IS DISTINCT FROM '0' OR r->'pedidos' IS DISTINCT FROM '[]'::jsonb THEN
        RAISE EXCEPTION 'FALLO: Pedido inexistente'; END IF;

    FOREACH v_state IN ARRAY ARRAY['reservado','cancelado','expirado','confirmado_prueba'] LOOP
        r := public.listar_pedidos_admin(100,0,v_state);
        IF (r->>'total')::bigint IS DISTINCT FROM COALESCE((v_estados->>v_state)::bigint,0)
           OR EXISTS (SELECT 1 FROM jsonb_array_elements(r->'pedidos') AS x(e) WHERE e->>'estado' IS DISTINCT FROM v_state)
        THEN RAISE EXCEPTION 'FALLO: Filtro estado %',v_state; END IF;
    END LOOP;
    RAISE NOTICE 'OK: Filtros combinados y todos los estados registrados';

    a := public.listar_pedidos_admin(1,0);
    b := public.listar_pedidos_admin(1,1);
    IF (a->>'total')::bigint IS DISTINCT FROM v_total
       OR (b->>'total')::bigint IS DISTINCT FROM v_total
       OR a->'pedidos'->0->'id' IS DISTINCT FROM v_paginas->0
       OR b->'pedidos'->0->'id' IS DISTINCT FROM v_paginas->1
       OR a->>'limite' IS DISTINCT FROM '1'
       OR b->>'desplazamiento' IS DISTINCT FROM '1'
    THEN RAISE EXCEPTION 'FALLO: Paginacion'; END IF;
    r := public.listar_pedidos_admin(1,current_setting('lrg.qa_orders_pos_legado')::int);
    IF r->'pedidos'->0->>'id' IS DISTINCT FROM legado::text THEN
        RAISE EXCEPTION 'FALLO: Desempate legado por UUID';
    END IF;
    r := public.listar_pedidos_admin(1,current_setting('lrg.qa_orders_pos_domicilio')::int);
    IF r->'pedidos'->0->>'id' IS DISTINCT FROM domicilio::text THEN
        RAISE EXCEPTION 'FALLO: Desempate domicilio por UUID';
    END IF;
    r := public.listar_pedidos_admin(1,1,NULL,NULL,NULL,mixto);
    IF r->>'total' IS DISTINCT FROM '1' OR r->'pedidos' IS DISTINCT FROM '[]'::jsonb THEN
        RAISE EXCEPTION 'FALLO: Total perdido en pagina vacia';
    END IF;

    BEGIN PERFORM public.listar_pedidos_admin(0);
        RAISE EXCEPTION 'FALLO: Limite cero'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN PERFORM public.listar_pedidos_admin(101);
        RAISE EXCEPTION 'FALLO: Limite excesivo'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN PERFORM public.listar_pedidos_admin(NULL);
        RAISE EXCEPTION 'FALLO: Limite nulo'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN PERFORM public.listar_pedidos_admin(25,-1);
        RAISE EXCEPTION 'FALLO: Offset negativo'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN PERFORM public.listar_pedidos_admin(25,NULL);
        RAISE EXCEPTION 'FALLO: Offset nulo'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN PERFORM public.listar_pedidos_admin(25,1000001);
        RAISE EXCEPTION 'FALLO: Offset excesivo'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN PERFORM public.listar_pedidos_admin(25,0,'pagado');
        RAISE EXCEPTION 'FALLO: Estado desconocido'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN PERFORM public.listar_pedidos_admin(25,0,NULL,'otro');
        RAISE EXCEPTION 'FALLO: Tipo desconocido'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN PERFORM public.listar_pedidos_admin(25,0,NULL,NULL,'otro');
        RAISE EXCEPTION 'FALLO: Metodo desconocido'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    RAISE NOTICE 'OK: Paginacion estable, total en pagina vacia y parametros invalidos rechazados';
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
    BEGIN PERFORM public.listar_pedidos_admin();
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
    (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.id) FROM public.perfiles x)
)::text)=:'huella_original' AS estado_original
\gset
\if :estado_original
\echo OK: Huella original de catalogo, inventario, pedidos, pagos, entregas, boletos y auditoria conservada
\else
DO $test$ BEGIN RAISE EXCEPTION 'FALLO: Huella original diferente'; END; $test$;
\endif
-- Verificar adicionalmente que la RPC funciona en una transaccion READ ONLY.
BEGIN READ ONLY;
SET LOCAL statement_timeout='30s';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',:'admin_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text,true) AS claims
\gset
DO $test$
BEGIN
    IF jsonb_typeof(public.listar_pedidos_admin(1,0)->'pedidos') IS DISTINCT FROM 'array' THEN
        RAISE EXCEPTION 'FALLO: Respuesta READ ONLY';
    END IF;
    RAISE NOTICE 'OK: RPC ejecutable en transaccion READ ONLY';
END;
$test$;
RESET ROLE;
COMMIT;
\echo OK: TODAS LAS PRUEBAS DE LISTADO ADMINISTRATIVO DE PEDIDOS SUPERADAS
