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
DECLARE f text := 'public.obtener_pedido_admin(uuid)';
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

-- Cambiar exclusivamente el catalogo de QA despues de cerrar los tres pedidos.
-- La variante usa su RPC real; los nombres se modifican en los fixtures.
SET LOCAL ROLE authenticated;
SELECT public.editar_variante_admin(v.id,v.sku,v.talla,v.color,39000,v.version)
FROM public.obtener_variante_admin(:'variante_id'::uuid) v;
RESET ROLE;
UPDATE public.productos SET nombre_es='Producto QA actualizado',nombre_en='Updated QA product'
WHERE id=:'producto_id'::uuid;
UPDATE public.tours SET nombre_es='Tour QA actualizado',nombre_en='Updated QA tour'
WHERE id=:'tour_id'::uuid;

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

-- Caso historico incompleto, aislado y cerrado: sin lineas ni entrega.
SELECT gen_random_uuid() AS vacio_id
\gset
INSERT INTO public.pedidos(
    id,usuario_id,clave_idempotencia,solicitud,estado,moneda,subtotal_centavos,
    fecha_creacion,fecha_expiracion,fecha_cierre
) VALUES (
    :'vacio_id',:'cliente_id',gen_random_uuid(),'[]'::jsonb,'cancelado','MXN',0,
    clock_timestamp()-interval '2 hours',
    clock_timestamp()-interval '1 hour',
    clock_timestamp()-interval '1 hour'
);

SELECT set_config('lrg.qa_orders_cliente',:'cliente_id',true) AS cliente,
       set_config('lrg.qa_orders_legado',:'legado_id',true) AS legado,
       set_config('lrg.qa_orders_domicilio',:'domicilio_id',true) AS domicilio,
       set_config('lrg.qa_orders_tour',:'solo_tour_id',true) AS tour,
       set_config('lrg.qa_orders_mixto',:'mixto_id',true) AS mixto,
       set_config('lrg.qa_orders_vacio',:'vacio_id',true) AS vacio,
       set_config('lrg.qa_orders_sesion_inicio',(SELECT fecha_inicio::text FROM public.sesiones_tour WHERE id=:'sesion_id'::uuid),true) AS inicio,
       set_config('lrg.qa_orders_sesion_fin',(SELECT fecha_fin::text FROM public.sesiones_tour WHERE id=:'sesion_id'::uuid),true) AS fin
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
    BEGIN PERFORM public.obtener_pedido_admin(current_setting('lrg.qa_orders_mixto')::uuid);
        RAISE EXCEPTION 'FALLO: Anonimo autorizado';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    RAISE NOTICE 'OK: Anonimo bloqueado';
END; $test$;
RESET ROLE;

SET LOCAL ROLE service_role;
DO $test$ BEGIN
    BEGIN PERFORM public.obtener_pedido_admin(current_setting('lrg.qa_orders_mixto')::uuid);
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
    BEGIN PERFORM public.obtener_pedido_admin(NULL);
        RAISE EXCEPTION 'FALLO: Identidad ausente autorizada';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    RAISE NOTICE 'OK: Acceso sin identidad bloqueado antes de validar parametros';
END; $test$;

SELECT set_config('request.jwt.claim.sub',:'cliente_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'cliente_id','role','authenticated')::text,true) AS claims
\gset
DO $test$ BEGIN
    BEGIN PERFORM public.obtener_pedido_admin(current_setting('lrg.qa_orders_mixto')::uuid);
        RAISE EXCEPTION 'FALLO: Cliente autorizado a detalle administrativo propio';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN PERFORM public.obtener_pedido_admin(gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Cliente puede distinguir pedido inexistente';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    IF NOT EXISTS (SELECT 1 FROM public.pedido_items WHERE pedido_id=current_setting('lrg.qa_orders_mixto')::uuid)
    THEN RAISE EXCEPTION 'FALLO: Lectura propia alterada'; END IF;
    RAISE NOTICE 'OK: Cliente bloqueado de detalle administrativo, lectura propia intacta';
END; $test$;

SELECT set_config('request.jwt.claim.sub',:'admin_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text,true) AS claims
\gset

DO $test$
DECLARE
    d jsonb; p jsonb; i jsonb; e jsonb; v_id uuid;
    legado uuid := current_setting('lrg.qa_orders_legado')::uuid;
    domicilio uuid := current_setting('lrg.qa_orders_domicilio')::uuid;
    tour_only uuid := current_setting('lrg.qa_orders_tour')::uuid;
    mixto uuid := current_setting('lrg.qa_orders_mixto')::uuid;
    vacio uuid := current_setting('lrg.qa_orders_vacio')::uuid;
    v_inicio timestamptz := current_setting('lrg.qa_orders_sesion_inicio')::timestamptz;
    v_fin timestamptz := current_setting('lrg.qa_orders_sesion_fin')::timestamptz;
BEGIN
    IF EXISTS (SELECT 1 FROM public.pedido_items WHERE pedido_id=mixto) THEN
        RAISE EXCEPTION 'FALLO: RLS permite lectura directa de partidas ajenas';
    END IF;
    BEGIN PERFORM public.obtener_pedido_admin(NULL);
        RAISE EXCEPTION 'FALLO: UUID nulo aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    IF public.obtener_pedido_admin(gen_random_uuid()) IS NOT NULL THEN
        RAISE EXCEPTION 'FALLO: Respuesta para pedido inexistente';
    END IF;

    FOREACH v_id IN ARRAY ARRAY[legado,domicilio,tour_only,mixto,vacio] LOOP
        d:=public.obtener_pedido_admin(v_id);
        p:=d->'pedido';
        IF d IS NULL OR p->>'id' IS DISTINCT FROM v_id::text
           OR p IS DISTINCT FROM (public.listar_pedidos_admin(1,0,NULL,NULL,NULL,v_id)->'pedidos'->0)
           OR d - ARRAY['pedido','partidas','entrega','subtotal_partidas_centavos','subtotal_coincide'] IS DISTINCT FROM '{}'::jsonb
           OR p - ARRAY['id','estado','moneda','fecha_creacion','fecha_expiracion','fecha_cierre',
                        'reserva_vencida_sin_liberar','tipo','lineas','unidades_producto','lugares_tour',
                        'metodo_entrega','subtotal_centavos','costo_envio_centavos','total_centavos'] IS DISTINCT FROM '{}'::jsonb
           OR jsonb_typeof(d->'partidas') IS DISTINCT FROM 'array'
           OR jsonb_array_length(d->'partidas') IS DISTINCT FROM (p->>'lineas')::integer
        THEN RAISE EXCEPTION 'FALLO: Contrato o resumen no coincide'; END IF;

        IF EXISTS (
            SELECT 1 FROM jsonb_array_elements(d->'partidas') AS x(item)
            WHERE item - ARRAY['id','tipo','nombre_es','nombre_en','sku','talla','color',
                'cantidad','precio_unitario_centavos','subtotal_centavos','fecha_inicio_tour',
                'fecha_fin_tour','recogida_en_esta_sesion'] IS DISTINCT FROM '{}'::jsonb
        ) THEN RAISE EXCEPTION 'FALLO: Campo de partida no autorizado'; END IF;
        IF d->'entrega' IS DISTINCT FROM 'null'::jsonb AND (
            (d->'entrega') - ARRAY['metodo','subtotal_mercancia_centavos','subtotal_pedido_centavos',
                'tarifa_aplicada_centavos','umbral_aplicado_centavos','envio_gratis_habilitado',
                'costo_envio_centavos','total_centavos','fecha_creacion'] IS DISTINCT FROM '{}'::jsonb
            OR position('QA-DIRECCION-NO-EXPONER' IN d::text)>0
        ) THEN RAISE EXCEPTION 'FALLO: Se expusieron datos privados'; END IF;
    END LOOP;
    RAISE NOTICE 'OK: Resumen coincide con listado; contratos explicitos sin direcciones, clientes, pagos ni QR';

    d:=public.obtener_pedido_admin(legado);
    p:=d->'pedido'; i:=d->'partidas'->0;
    IF p->>'estado' IS DISTINCT FROM 'cancelado'
       OR p->>'subtotal_centavos' IS DISTINCT FROM '70000'
       OR d->'entrega' IS DISTINCT FROM 'null'::jsonb
       OR p->'total_centavos' IS DISTINCT FROM 'null'::jsonb
       OR d->>'subtotal_partidas_centavos' IS DISTINCT FROM '70000'
       OR d->>'subtotal_coincide' IS DISTINCT FROM 'true'
       OR i->>'tipo' IS DISTINCT FROM 'producto'
       OR i->>'nombre_es' IS DISTINCT FROM 'Producto QA pedidos'
       OR i->>'nombre_en' IS DISTINCT FROM 'QA order product'
       OR i->>'precio_unitario_centavos' IS DISTINCT FROM '35000'
       OR i->>'cantidad' IS DISTINCT FROM '2'
       OR i->>'subtotal_centavos' IS DISTINCT FROM '70000'
       OR i->>'talla' IS DISTINCT FROM 'M' OR i->>'color' IS DISTINCT FROM 'Negro'
       OR COALESCE(i->>'sku','') NOT LIKE 'QA-ORD-%'
       OR i->'fecha_inicio_tour' IS DISTINCT FROM 'null'::jsonb
       OR i->'fecha_fin_tour' IS DISTINCT FROM 'null'::jsonb
       OR i->>'recogida_en_esta_sesion' IS DISTINCT FROM 'false'
    THEN RAISE EXCEPTION 'FALLO: Partida historica o entrega faltante'; END IF;
    RAISE NOTICE 'OK: Nombre bilingue, SKU, color, talla y precio historicos sobreviven a cambios de catalogo';

    d:=public.obtener_pedido_admin(domicilio);
    e:=d->'entrega';
    IF e->>'metodo' IS DISTINCT FROM 'domicilio'
       OR e->>'subtotal_mercancia_centavos' IS DISTINCT FROM '35000'
       OR e->>'subtotal_pedido_centavos' IS DISTINCT FROM '35000'
       OR e->>'tarifa_aplicada_centavos' IS DISTINCT FROM '18000'
       OR e->>'umbral_aplicado_centavos' IS DISTINCT FROM '100000'
       OR e->>'envio_gratis_habilitado' IS DISTINCT FROM 'true'
       OR e->>'costo_envio_centavos' IS DISTINCT FROM '18000'
       OR e->>'total_centavos' IS DISTINCT FROM '53000'
       OR d->>'subtotal_coincide' IS DISTINCT FROM 'true'
    THEN RAISE EXCEPTION 'FALLO: Foto historica de entrega'; END IF;
    RAISE NOTICE 'OK: Importes y condiciones de envio historicos, sin domicilio personal';

    d:=public.obtener_pedido_admin(tour_only);
    p:=d->'pedido'; i:=d->'partidas'->0;
    IF p->>'tipo' IS DISTINCT FROM 'tour'
       OR p->>'metodo_entrega' IS DISTINCT FROM 'sin_envio'
       OR p->>'total_centavos' IS DISTINCT FROM '190000'
       OR i->>'nombre_es' IS DISTINCT FROM 'Tour QA pedidos'
       OR i->'sku' IS DISTINCT FROM 'null'::jsonb
       OR i->'talla' IS DISTINCT FROM 'null'::jsonb
       OR i->'color' IS DISTINCT FROM 'null'::jsonb
       OR i->>'cantidad' IS DISTINCT FROM '2'
       OR i->>'precio_unitario_centavos' IS DISTINCT FROM '95000'
       OR (i->>'fecha_inicio_tour')::timestamptz IS DISTINCT FROM v_inicio
       OR (i->>'fecha_fin_tour')::timestamptz IS DISTINCT FROM v_fin
       OR i->>'recogida_en_esta_sesion' IS DISTINCT FROM 'false'
    THEN RAISE EXCEPTION 'FALLO: Datos historicos tour'; END IF;

    d:=public.obtener_pedido_admin(mixto);
    p:=d->'pedido'; i:=d->'partidas'->0; e:=d->'entrega';
    IF p->>'tipo' IS DISTINCT FROM 'mixto'
       OR p->>'estado' IS DISTINCT FROM 'reservado'
       OR p->>'reserva_vencida_sin_liberar' IS DISTINCT FROM 'true'
       OR p->>'total_centavos' IS DISTINCT FROM '212000'
       OR d->>'subtotal_partidas_centavos' IS DISTINCT FROM '212000'
       OR d->>'subtotal_coincide' IS DISTINCT FROM 'true'
       OR jsonb_array_length(d->'partidas')<>2
       OR i->>'tipo' IS DISTINCT FROM 'producto'
       OR i->>'nombre_es' IS DISTINCT FROM 'Producto QA actualizado'
       OR i->>'precio_unitario_centavos' IS DISTINCT FROM '39000'
       OR i->>'cantidad' IS DISTINCT FROM '3'
       OR i->>'recogida_en_esta_sesion' IS DISTINCT FROM 'false'
       OR d->'partidas'->1->>'tipo' IS DISTINCT FROM 'tour'
       OR d->'partidas'->1->>'nombre_es' IS DISTINCT FROM 'Tour QA actualizado'
       OR d->'partidas'->1->>'recogida_en_esta_sesion' IS DISTINCT FROM 'true'
       OR e->>'metodo' IS DISTINCT FROM 'recogida_tour'
       OR e->>'subtotal_mercancia_centavos' IS DISTINCT FROM '117000'
       OR e->>'costo_envio_centavos' IS DISTINCT FROM '0'
    THEN RAISE EXCEPTION 'FALLO: Pedido mixto, recogida o cambios historicos'; END IF;
    RAISE NOTICE 'OK: Tour, varias partidas, precios del nuevo pedido, recogida y reserva vencida correctos';

    d:=public.obtener_pedido_admin(vacio);
    IF d->'pedido'->>'tipo' IS DISTINCT FROM 'sin_items'
       OR d->'partidas' IS DISTINCT FROM '[]'::jsonb
       OR d->'entrega' IS DISTINCT FROM 'null'::jsonb
       OR d->'subtotal_partidas_centavos' IS DISTINCT FROM 'null'::jsonb
       OR d->'subtotal_coincide' IS DISTINCT FROM 'null'::jsonb
    THEN RAISE EXCEPTION 'FALLO: Pedido incompleto confundido con importe cero'; END IF;
    RAISE NOTICE 'OK: Inexistente, identificador nulo y pedido historico incompleto diferenciados';
END;
$test$;
RESET ROLE;

-- Simular una discrepancia preexistente solo en el pedido QA cerrado.
SAVEPOINT qa_discrepancia;
UPDATE public.pedidos SET subtotal_centavos=71000 WHERE id=:'legado_id'::uuid;
SET LOCAL ROLE authenticated;
DO $test$
DECLARE d jsonb := public.obtener_pedido_admin(current_setting('lrg.qa_orders_legado')::uuid);
BEGIN
    IF d->'pedido'->>'subtotal_centavos' IS DISTINCT FROM '71000'
       OR d->>'subtotal_partidas_centavos' IS DISTINCT FROM '70000'
       OR d->>'subtotal_coincide' IS DISTINCT FROM 'false'
    THEN RAISE EXCEPTION 'FALLO: Discrepancia no detectada o dato corregido automaticamente'; END IF;
    RAISE NOTICE 'OK: Discrepancia presentada sin recalcular ni corregir el pedido';
END;
$test$;
RESET ROLE;
ROLLBACK TO SAVEPOINT qa_discrepancia;
RELEASE SAVEPOINT qa_discrepancia;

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
    BEGIN PERFORM public.obtener_pedido_admin(current_setting('lrg.qa_orders_mixto')::uuid);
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
-- Confirmar que la nueva RPC realmente acepta una transaccion de lectura.
BEGIN READ ONLY;
SET LOCAL statement_timeout='30s';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',:'admin_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text,true) AS claims
\gset
DO $test$
DECLARE f jsonb; d jsonb;
BEGIN
    f:=public.listar_pedidos_admin(1,0)->'pedidos'->0;
    IF f IS NOT NULL THEN
        d:=public.obtener_pedido_admin((f->>'id')::uuid);
        IF d->'pedido' IS DISTINCT FROM f OR jsonb_typeof(d->'partidas') IS DISTINCT FROM 'array'
        THEN RAISE EXCEPTION 'FALLO: Detalle READ ONLY'; END IF;
    ELSE
        IF public.obtener_pedido_admin(gen_random_uuid()) IS NOT NULL THEN
            RAISE EXCEPTION 'FALLO: Pedido inesperado'; END IF;
    END IF;
    RAISE NOTICE 'OK: Detalle ejecutable en transaccion READ ONLY';
END;
$test$;
RESET ROLE;
COMMIT;
\echo OK: TODAS LAS PRUEBAS DE DETALLE ADMINISTRATIVO DE PEDIDOS SUPERADAS
