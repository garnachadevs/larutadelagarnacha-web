\set ON_ERROR_STOP on
\if :{?qa_admin_id}
\else
  \echo ERROR: Ejecutar mediante scripts/qa-admin-mfa-recovery.mjs --regression
  \quit 1
\endif

BEGIN ISOLATION LEVEL READ COMMITTED;
SET LOCAL statement_timeout='30s';
SET LOCAL lock_timeout='5s';

SELECT md5(jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.productos p),
    (SELECT jsonb_agg(to_jsonb(v) ORDER BY v.id) FROM public.variantes_producto v),
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.variante_id) FROM public.inventario i),
    (SELECT jsonb_agg(to_jsonb(m) ORDER BY m.id) FROM public.movimientos_inventario_admin m),
    (SELECT jsonb_agg(to_jsonb(im) ORDER BY im.id) FROM public.imagenes_producto im),
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.pedidos p),
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.id) FROM public.pedido_items i),
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.pagos p),
    (SELECT jsonb_agg(to_jsonb(e) ORDER BY to_jsonb(e)::text) FROM public.pedido_entregas e),
    (SELECT jsonb_agg(to_jsonb(b) ORDER BY b.id) FROM public.boletos_tour_prueba b),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM public.auditoria_administrativa a),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.usuario_id) FROM public.administradores_panel a)
)::text) AS huella_original
\gset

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
SELECT p.id AS cliente_id FROM public.perfiles p
WHERE NOT EXISTS (SELECT 1 FROM public.administradores_panel a WHERE a.usuario_id=p.id AND a.activo)
  AND NOT EXISTS (SELECT 1 FROM public.pedidos q WHERE q.usuario_id=p.id AND q.estado='reservado')
ORDER BY p.id LIMIT 1
\gset

DO $test$
DECLARE f text; r text;
BEGIN
    FOREACH f IN ARRAY ARRAY[
        'public.configurar_variante_activa_admin(uuid,boolean,text)',
        'public.obtener_publicacion_producto_admin(uuid)',
        'public.publicar_producto_admin(uuid,text)'
    ] LOOP
        FOREACH r IN ARRAY ARRAY['anon','service_role'] LOOP
            IF has_function_privilege(r,f,'EXECUTE') THEN
                RAISE EXCEPTION 'FALLO: Permiso % para %',f,r;
            END IF;
        END LOOP;
        IF NOT has_function_privilege('authenticated',f,'EXECUTE') THEN
            RAISE EXCEPTION 'FALLO: Permiso autenticado faltante';
        END IF;
    END LOOP;
    RAISE NOTICE 'OK: Permisos RPC restringidos';
END;
$test$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',:'cliente_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'cliente_id','role','authenticated')::text,true) AS claims
\gset
DO $test$
BEGIN
    BEGIN
        PERFORM public.obtener_publicacion_producto_admin(gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Cliente consulta publicacion';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        PERFORM public.configurar_variante_activa_admin(gen_random_uuid(),true,repeat('0',32));
        RAISE EXCEPTION 'FALLO: Cliente activa variante';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        PERFORM public.publicar_producto_admin(gen_random_uuid(),repeat('0',32));
        RAISE EXCEPTION 'FALLO: Cliente publica producto';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    RAISE NOTICE 'OK: Cliente bloqueado de todas las RPC';
END;
$test$;

SELECT set_config('request.jwt.claim.sub',:'admin_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text,true) AS claims
\gset

SELECT public.crear_producto_admin('qa-publicacion-'||gen_random_uuid()::text,
    'Producto temporal publicacion',NULL,NULL,NULL,'merch',NULL,NULL) AS producto_id
\gset
SELECT set_config('lrg.qa_pub_product',:'producto_id',true) AS producto
\gset

DO $test$
DECLARE v_ficha record;
BEGIN
    SELECT * INTO STRICT v_ficha FROM public.obtener_publicacion_producto_admin(
        current_setting('lrg.qa_pub_product')::uuid);
    IF v_ficha.variantes_total<>0 OR v_ficha.variantes_activas<>0 OR v_ficha.puede_publicar
       OR v_ficha.estado<>'borrador' THEN
        RAISE EXCEPTION 'FALLO: Ficha inicial'; END IF;
    PERFORM set_config('lrg.qa_pub_empty_version',v_ficha.version,true);
    BEGIN
        PERFORM public.publicar_producto_admin(v_ficha.id,v_ficha.version);
        RAISE EXCEPTION 'FALLO: Producto sin variantes publicado';
    EXCEPTION WHEN check_violation THEN NULL; END;
    RAISE NOTICE 'OK: Ficha sin variantes no publicable';
END;
$test$;

SELECT public.crear_variante_admin(:'producto_id'::uuid,
    'QA-PUB-A-'||gen_random_uuid()::text,'M','Negro',35000) AS variante_a
\gset
SELECT public.crear_variante_admin(:'producto_id'::uuid,
    'QA-PUB-B-'||gen_random_uuid()::text,'L','Azul',48000) AS variante_b
\gset
SELECT set_config('lrg.qa_pub_a',:'variante_a',true) AS a,
       set_config('lrg.qa_pub_b',:'variante_b',true) AS b
\gset

DO $test$
DECLARE
    p uuid:=current_setting('lrg.qa_pub_product')::uuid;
    a uuid:=current_setting('lrg.qa_pub_a')::uuid;
    b uuid:=current_setting('lrg.qa_pub_b')::uuid;
    v_a record; v_b record; v_ficha record; v_antes text;
BEGIN
    SELECT * INTO STRICT v_ficha FROM public.obtener_publicacion_producto_admin(p);
    BEGIN
        PERFORM public.publicar_producto_admin(p,current_setting('lrg.qa_pub_empty_version'));
        RAISE EXCEPTION 'FALLO: Version anterior a variantes aceptada';
    EXCEPTION WHEN serialization_failure THEN NULL; END;
    IF v_ficha.variantes_total<>2 OR v_ficha.variantes_activas<>0 OR v_ficha.puede_publicar THEN
        RAISE EXCEPTION 'FALLO: Variantes inactivas cuentan como publicables'; END IF;

    SELECT * INTO STRICT v_a FROM public.obtener_variante_admin(a);
    BEGIN
        PERFORM public.configurar_variante_activa_admin(a,true,v_a.version);
        RAISE EXCEPTION 'FALLO: Variante sin stock activada';
    EXCEPTION WHEN check_violation THEN NULL; END;
    BEGIN
        PERFORM public.configurar_variante_activa_admin(a,NULL,v_a.version);
        RAISE EXCEPTION 'FALLO: Estado nulo aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    v_antes := v_a.version;

    PERFORM public.registrar_movimiento_inventario_admin(a,'entrada',12,'Recepcion inicial',
        v_a.version,gen_random_uuid());
    SELECT * INTO STRICT v_a FROM public.obtener_variante_admin(a);
    SELECT * INTO STRICT v_ficha FROM public.obtener_publicacion_producto_admin(p);
    IF v_ficha.puede_publicar OR v_ficha.variantes_activas<>0
       OR v_ficha.unidades_disponibles<>0 THEN
        RAISE EXCEPTION 'FALLO: Stock de variante inactiva cuenta como disponible'; END IF;
    BEGIN
        PERFORM public.publicar_producto_admin(p,v_ficha.version);
        RAISE EXCEPTION 'FALLO: Publicacion sin variante activa aceptada';
    EXCEPTION WHEN check_violation THEN NULL; END;
    BEGIN
        PERFORM public.configurar_variante_activa_admin(a,true,v_antes);
        RAISE EXCEPTION 'FALLO: Version de inventario previa aceptada';
    EXCEPTION WHEN serialization_failure THEN NULL; END;

    PERFORM public.configurar_variante_activa_admin(a,true,v_a.version);
    SELECT * INTO STRICT v_a FROM public.obtener_variante_admin(a);
    SELECT * INTO STRICT v_ficha FROM public.obtener_publicacion_producto_admin(p);
    IF v_a.activo IS DISTINCT FROM true OR v_a.existencias<>12
       OR v_a.reservadas<>0 OR v_a.precio_centavos<>35000
       OR v_ficha.estado<>'borrador' OR v_ficha.puede_publicar IS DISTINCT FROM true
       OR v_ficha.variantes_activas<>1 OR v_ficha.unidades_disponibles<>12
    THEN RAISE EXCEPTION 'FALLO: Variante activa o preview'; END IF;
    PERFORM public.configurar_variante_activa_admin(a,true,v_a.version);
    RAISE NOTICE 'OK: Activacion requiere stock, version vigente y conserva datos sin publicar';

    v_antes:=v_ficha.version;
    PERFORM public.registrar_movimiento_inventario_admin(a,'ajuste',0,'Conteo temporal sin stock',
        v_a.version,gen_random_uuid());
    SELECT * INTO STRICT v_ficha FROM public.obtener_publicacion_producto_admin(p);
    IF v_ficha.variantes_activas<>1 OR v_ficha.activas_con_disponibilidad<>0
       OR v_ficha.puede_publicar IS DISTINCT FROM false THEN
        RAISE EXCEPTION 'FALLO: Agotada se considera publicable'; END IF;
    BEGIN
        PERFORM public.publicar_producto_admin(p,v_antes);
        RAISE EXCEPTION 'FALLO: Version anterior al ajuste aceptada';
    EXCEPTION WHEN serialization_failure THEN NULL; END;
    BEGIN
        PERFORM public.publicar_producto_admin(p,v_ficha.version);
        RAISE EXCEPTION 'FALLO: Producto sin disponibilidad publicado';
    EXCEPTION WHEN check_violation THEN NULL; END;

    SELECT * INTO STRICT v_a FROM public.obtener_variante_admin(a);
    IF v_a.activo IS DISTINCT FROM true THEN RAISE EXCEPTION 'FALLO: Ajuste desactiva variante'; END IF;
    PERFORM public.registrar_movimiento_inventario_admin(a,'entrada',12,'Reposicion temporal',
        v_a.version,gen_random_uuid());

    SELECT * INTO STRICT v_b FROM public.obtener_variante_admin(b);
    PERFORM public.registrar_movimiento_inventario_admin(b,'entrada',4,'Recepcion segunda variante',
        v_b.version,gen_random_uuid());
    SELECT * INTO STRICT v_b FROM public.obtener_variante_admin(b);
    PERFORM public.configurar_variante_activa_admin(b,true,v_b.version);
    RAISE NOTICE 'OK: Producto agotado no publicable; reposicion conserva activacion';
END;
$test$;
RESET ROLE;

-- Crear un tercer SKU sin inventario solo en el fixture.
SELECT gen_random_uuid() AS variante_missing
\gset
INSERT INTO public.variantes_producto(id,producto_id,sku,talla,color,precio_centavos,activo)
VALUES (:'variante_missing',:'producto_id','QA-PUB-MISS-'||gen_random_uuid()::text,'S','Verde',39000,false);
SELECT set_config('lrg.qa_pub_missing',:'variante_missing',true) AS missing
\gset
SET LOCAL ROLE authenticated;
DO $test$
DECLARE v_missing record;
BEGIN
    SELECT * INTO STRICT v_missing FROM public.obtener_variante_admin(
        current_setting('lrg.qa_pub_missing')::uuid);
    BEGIN
        PERFORM public.configurar_variante_activa_admin(v_missing.id,true,v_missing.version);
        RAISE EXCEPTION 'FALLO: Variante sin inventario activada';
    EXCEPTION WHEN check_violation THEN NULL; END;
    RAISE NOTICE 'OK: Variante sin inventario no activable';
END;
$test$;
RESET ROLE;

-- Simular una inconsistencia preexistente y confirmar bloqueo.
UPDATE public.variantes_producto SET activo=true WHERE id=:'variante_missing'::uuid;
SET LOCAL ROLE authenticated;
DO $test$
DECLARE v_ficha record;
BEGIN
    SELECT * INTO STRICT v_ficha FROM public.obtener_publicacion_producto_admin(
        current_setting('lrg.qa_pub_product')::uuid);
    IF v_ficha.activas_sin_inventario<>1 OR v_ficha.puede_publicar IS DISTINCT FROM false THEN
        RAISE EXCEPTION 'FALLO: Inconsistencia activa no detectada'; END IF;
    BEGIN
        PERFORM public.publicar_producto_admin(v_ficha.id,v_ficha.version);
        RAISE EXCEPTION 'FALLO: Producto con variante activa sin inventario publicado';
    EXCEPTION WHEN check_violation THEN NULL; END;
    RAISE NOTICE 'OK: Activa sin inventario bloquea publicacion';
END;
$test$;
RESET ROLE;
UPDATE public.variantes_producto SET activo=false WHERE id=:'variante_missing'::uuid;

SET LOCAL ROLE anon;
DO $test$
BEGIN
    IF EXISTS (SELECT 1 FROM public.productos WHERE id=current_setting('lrg.qa_pub_product')::uuid)
       OR EXISTS (SELECT 1 FROM public.variantes_producto
                  WHERE producto_id=current_setting('lrg.qa_pub_product')::uuid)
    THEN RAISE EXCEPTION 'FALLO: Borrador o variantes activas visibles'; END IF;
    RAISE NOTICE 'OK: RLS oculta producto borrador incluso con variantes activas';
END;
$test$;
RESET ROLE;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE v_ficha record; v_final record; v_a record; v_b record;
BEGIN
    SELECT * INTO STRICT v_ficha FROM public.obtener_publicacion_producto_admin(
        current_setting('lrg.qa_pub_product')::uuid);
    IF v_ficha.variantes_total<>3 OR v_ficha.variantes_activas<>2
       OR v_ficha.activas_con_disponibilidad<>2 OR v_ficha.activas_sin_inventario<>0
       OR v_ficha.imagenes_total<>0 OR v_ficha.unidades_disponibles<>16
       OR v_ficha.puede_publicar IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'FALLO: Resumen publicacion'; END IF;

    IF public.publicar_producto_admin(v_ficha.id,v_ficha.version) IS DISTINCT FROM v_ficha.id THEN
        RAISE EXCEPTION 'FALLO: ID publicacion'; END IF;
    SELECT * INTO STRICT v_final FROM public.obtener_publicacion_producto_admin(v_ficha.id);
    IF v_final.estado<>'publicado' OR v_final.version=v_ficha.version
       OR v_final.variantes_activas<>2 OR v_final.unidades_disponibles<>16 THEN
        RAISE EXCEPTION 'FALLO: Estado posterior'; END IF;
    PERFORM public.publicar_producto_admin(v_final.id,v_final.version);

    SELECT * INTO STRICT v_a FROM public.obtener_variante_admin(current_setting('lrg.qa_pub_a')::uuid);
    SELECT * INTO STRICT v_b FROM public.obtener_variante_admin(current_setting('lrg.qa_pub_b')::uuid);
    IF v_a.precio_centavos<>35000 OR v_a.existencias<>12 OR v_a.reservadas<>0
       OR v_b.precio_centavos<>48000 OR v_b.existencias<>4 OR v_b.reservadas<>0
       OR NOT v_a.activo OR NOT v_b.activo THEN
        RAISE EXCEPTION 'FALLO: Publicacion cambia inventario/variante'; END IF;
    PERFORM set_config('lrg.qa_pub_before_order',v_a.version,true);
    RAISE NOTICE 'OK: Publicacion explicita, sin alterar precio, stock ni variantes; no-op sin duplicado';
END;
$test$;
RESET ROLE;

SET LOCAL ROLE anon;
DO $test$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.productos WHERE id=current_setting('lrg.qa_pub_product')::uuid
          AND estado='publicado'
    ) OR (
        SELECT count(*) FROM public.variantes_producto
        WHERE producto_id=current_setting('lrg.qa_pub_product')::uuid
    )<>2 OR EXISTS (
        SELECT 1 FROM public.variantes_producto WHERE id=current_setting('lrg.qa_pub_missing')::uuid
    ) THEN RAISE EXCEPTION 'FALLO: RLS catalogo publicado'; END IF;
    RAISE NOTICE 'OK: Catalogo publico muestra producto y solo variantes activas';
END;
$test$;
RESET ROLE;

-- Usar el checkout real con la variante publicada por la nueva RPC.
SELECT public.crear_pedido_reservado(
    :'cliente_id'::uuid,gen_random_uuid(),
    jsonb_build_array(jsonb_build_object('tipo','producto','id',:'variante_a','cantidad',2))
) AS pedido_id
\gset
SELECT set_config('lrg.qa_pub_order',:'pedido_id',true) AS pedido
\gset

SET LOCAL ROLE authenticated;
DO $test$
DECLARE v_a record;
BEGIN
    SELECT * INTO STRICT v_a FROM public.obtener_variante_admin(current_setting('lrg.qa_pub_a')::uuid);
    IF v_a.existencias<>12 OR v_a.reservadas<>2 OR v_a.disponibles<>10 THEN
        RAISE EXCEPTION 'FALLO: Checkout publicado'; END IF;
    BEGIN
        PERFORM public.configurar_variante_activa_admin(v_a.id,false,current_setting('lrg.qa_pub_before_order'));
        RAISE EXCEPTION 'FALLO: Version previa a la reserva aceptada';
    EXCEPTION WHEN serialization_failure THEN NULL; END;
    BEGIN
        PERFORM public.configurar_variante_activa_admin(v_a.id,false,v_a.version);
        RAISE EXCEPTION 'FALLO: Variante reservada desactivada';
    EXCEPTION WHEN check_violation THEN NULL; END;
    RAISE NOTICE 'OK: Checkout real funciona; variante comprometida no se puede desactivar';
END;
$test$;
RESET ROLE;

DO $test$
BEGIN
    IF public.liberar_pedido_reservado(current_setting('lrg.qa_pub_order')::uuid,'cancelado')
       IS DISTINCT FROM true THEN RAISE EXCEPTION 'FALLO: Liberacion'; END IF;
END;
$test$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE v_a record; v_b record; v_ficha record;
BEGIN
    SELECT * INTO STRICT v_a FROM public.obtener_variante_admin(current_setting('lrg.qa_pub_a')::uuid);
    IF v_a.reservadas<>0 OR v_a.disponibles<>12 THEN RAISE EXCEPTION 'FALLO: Stock liberado'; END IF;
    PERFORM public.configurar_variante_activa_admin(v_a.id,false,v_a.version);
    SELECT * INTO STRICT v_a FROM public.obtener_variante_admin(v_a.id);
    IF v_a.activo IS DISTINCT FROM false OR v_a.existencias<>12 OR v_a.precio_centavos<>35000 THEN
        RAISE EXCEPTION 'FALLO: Desactivacion altera datos'; END IF;
    SELECT * INTO STRICT v_b FROM public.obtener_variante_admin(current_setting('lrg.qa_pub_b')::uuid);
    BEGIN
        PERFORM public.configurar_variante_activa_admin(v_b.id,false,v_b.version);
        RAISE EXCEPTION 'FALLO: Ultima variante desactivada';
    EXCEPTION WHEN check_violation THEN NULL; END;
    SELECT * INTO STRICT v_ficha FROM public.obtener_publicacion_producto_admin(v_a.producto_id);
    IF v_ficha.estado<>'publicado' OR v_ficha.variantes_activas<>1 OR v_ficha.unidades_disponibles<>4 THEN
        RAISE EXCEPTION 'FALLO: Producto publicado sin variante valida'; END IF;
    RAISE NOTICE 'OK: Desactivacion tras liberar reserva; ultima variante activa protegida';
END;
$test$;
RESET ROLE;

SET LOCAL ROLE anon;
DO $test$
BEGIN
    IF EXISTS (SELECT 1 FROM public.variantes_producto WHERE id=current_setting('lrg.qa_pub_a')::uuid)
       OR NOT EXISTS (SELECT 1 FROM public.variantes_producto WHERE id=current_setting('lrg.qa_pub_b')::uuid)
    THEN RAISE EXCEPTION 'FALLO: Variante desactivada visible o activa oculta'; END IF;
    RAISE NOTICE 'OK: Variante desactivada oculta, otra variante sigue visible';
END;
$test$;
RESET ROLE;

SELECT set_config('lrg.qa_pub_client',:'cliente_id',true) AS cliente
\gset
DO $test$
BEGIN
    BEGIN
        PERFORM public.crear_pedido_reservado(
            current_setting('lrg.qa_pub_client')::uuid,gen_random_uuid(),
            jsonb_build_array(jsonb_build_object('tipo','producto','id',current_setting('lrg.qa_pub_a'),'cantidad',1))
        );
        RAISE EXCEPTION 'FALLO: Compra de variante inactiva aceptada';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM<>'PRODUCTO_NO_DISPONIBLE' THEN RAISE; END IF;
    END;
    RAISE NOTICE 'OK: Checkout rechaza nuevas compras de variante inactiva';
END;
$test$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE v_a record;
BEGIN
    SELECT * INTO STRICT v_a FROM public.obtener_variante_admin(current_setting('lrg.qa_pub_a')::uuid);
    PERFORM public.configurar_variante_activa_admin(v_a.id,true,v_a.version);
    SELECT * INTO STRICT v_a FROM public.obtener_variante_admin(v_a.id);
    IF NOT v_a.activo OR v_a.existencias<>12 OR v_a.reservadas<>0
       OR v_a.tiene_historial IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'FALLO: Reactivacion con historial'; END IF;
    RAISE NOTICE 'OK: Reactivacion conserva inventario e historial';
END;
$test$;
RESET ROLE;

DO $test$
DECLARE
    p uuid:=current_setting('lrg.qa_pub_product')::uuid;
    a uuid:=current_setting('lrg.qa_pub_a')::uuid;
    b uuid:=current_setting('lrg.qa_pub_b')::uuid;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.pedidos q JOIN public.pedido_items i ON i.pedido_id=q.id
        WHERE q.id=current_setting('lrg.qa_pub_order')::uuid AND q.estado='cancelado'
          AND i.variante_id=a AND i.cantidad=2 AND i.precio_unitario_centavos=35000
          AND i.subtotal_centavos=70000 AND i.talla='M' AND i.color='Negro'
    ) THEN RAISE EXCEPTION 'FALLO: Pedido historico alterado'; END IF;

    IF (SELECT count(*) FROM public.auditoria_administrativa WHERE recurso_id=p AND accion='publicar_producto')<>1
       OR (SELECT count(*) FROM public.auditoria_administrativa WHERE recurso_id=a AND accion='activar_variante')<>2
       OR (SELECT count(*) FROM public.auditoria_administrativa WHERE recurso_id=a AND accion='desactivar_variante')<>1
       OR (SELECT count(*) FROM public.auditoria_administrativa WHERE recurso_id=b AND accion='activar_variante')<>1
       OR (SELECT count(*) FROM public.auditoria_administrativa WHERE recurso_id=b AND accion='desactivar_variante')<>0
       OR (SELECT count(*) FROM public.movimientos_inventario_admin WHERE variante_id IN (a,b))<>4
    THEN RAISE EXCEPTION 'FALLO: Auditoria o historial manual duplicado'; END IF;
    RAISE NOTICE 'OK: Pedidos, precios historicos, stock, movimientos y auditoria correctos';
END;
$test$;

UPDATE public.productos SET estado='archivado' WHERE id=:'producto_id'::uuid;
SET LOCAL ROLE authenticated;
DO $test$
DECLARE v_a record; v_ficha record;
BEGIN
    SELECT * INTO STRICT v_a FROM public.obtener_variante_admin(current_setting('lrg.qa_pub_a')::uuid);
    SELECT * INTO STRICT v_ficha FROM public.obtener_publicacion_producto_admin(v_a.producto_id);
    BEGIN
        PERFORM public.configurar_variante_activa_admin(v_a.id,false,v_a.version);
        RAISE EXCEPTION 'FALLO: Archivado admite cambios';
    EXCEPTION WHEN check_violation THEN NULL; END;
    BEGIN
        PERFORM public.publicar_producto_admin(v_ficha.id,v_ficha.version);
        RAISE EXCEPTION 'FALLO: Archivado republicado';
    EXCEPTION WHEN check_violation THEN NULL; END;
    RAISE NOTICE 'OK: Producto archivado protegido';
END;
$test$;
RESET ROLE;

UPDATE public.administradores_panel SET activo=false WHERE usuario_id=:'admin_id'::uuid;
SET LOCAL ROLE authenticated;
DO $test$
BEGIN
    BEGIN
        PERFORM public.obtener_publicacion_producto_admin(current_setting('lrg.qa_pub_product')::uuid);
        RAISE EXCEPTION 'FALLO: Admin desactivado consulta';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        PERFORM public.configurar_variante_activa_admin(current_setting('lrg.qa_pub_a')::uuid,false,repeat('0',32));
        RAISE EXCEPTION 'FALLO: Admin desactivado configura';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        PERFORM public.publicar_producto_admin(current_setting('lrg.qa_pub_product')::uuid,repeat('0',32));
        RAISE EXCEPTION 'FALLO: Admin desactivado publica';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    RAISE NOTICE 'OK: Administrador desactivado bloqueado';
END;
$test$;
RESET ROLE;

ROLLBACK;

SELECT md5(jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.productos p),
    (SELECT jsonb_agg(to_jsonb(v) ORDER BY v.id) FROM public.variantes_producto v),
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.variante_id) FROM public.inventario i),
    (SELECT jsonb_agg(to_jsonb(m) ORDER BY m.id) FROM public.movimientos_inventario_admin m),
    (SELECT jsonb_agg(to_jsonb(im) ORDER BY im.id) FROM public.imagenes_producto im),
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.pedidos p),
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.id) FROM public.pedido_items i),
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.pagos p),
    (SELECT jsonb_agg(to_jsonb(e) ORDER BY to_jsonb(e)::text) FROM public.pedido_entregas e),
    (SELECT jsonb_agg(to_jsonb(b) ORDER BY b.id) FROM public.boletos_tour_prueba b),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM public.auditoria_administrativa a),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.usuario_id) FROM public.administradores_panel a)
)::text)=:'huella_original' AS estado_original
\gset
\if :estado_original
\echo OK: Huella original de catalogo, inventario, movimientos, pedidos, pagos, entregas, boletos y auditoria conservada
\else
DO $test$ BEGIN RAISE EXCEPTION 'FALLO: Datos originales diferentes'; END; $test$;
\endif
\echo OK: TODAS LAS PRUEBAS DE ACTIVACION Y PUBLICACION DE PRODUCTOS SUPERADAS
