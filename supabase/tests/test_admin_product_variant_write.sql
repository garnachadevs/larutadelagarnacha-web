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

SELECT v.sku AS sku_existente FROM public.variantes_producto v ORDER BY v.id LIMIT 1
\gset
SELECT set_config('lrg.qa_variant_sku','QA-V-'||gen_random_uuid()::text,true) AS sku,
       set_config('lrg.qa_variant_duplicate',:'sku_existente',true) AS existente
\gset

DO $test$
DECLARE v_rol text; v_fn text;
BEGIN
    FOREACH v_fn IN ARRAY ARRAY[
        'public.obtener_variante_admin(uuid)',
        'public.crear_variante_admin(uuid,text,text,text,integer)',
        'public.editar_variante_admin(uuid,text,text,text,integer,text)'
    ] LOOP
        FOREACH v_rol IN ARRAY ARRAY['anon','service_role'] LOOP
            IF has_function_privilege(v_rol,v_fn,'EXECUTE') THEN
                RAISE EXCEPTION 'FALLO: Permiso % para %',v_fn,v_rol;
            END IF;
        END LOOP;
        IF NOT has_function_privilege('authenticated',v_fn,'EXECUTE') THEN
            RAISE EXCEPTION 'FALLO: Permiso authenticated';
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
        PERFORM public.obtener_variante_admin(gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Cliente consulta variante';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    BEGIN
        PERFORM public.crear_variante_admin(gen_random_uuid(),'QA','M','Negro',35000);
        RAISE EXCEPTION 'FALLO: Cliente crea variante';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    BEGIN
        PERFORM public.editar_variante_admin(gen_random_uuid(),'QA','M','Negro',35000,repeat('0',32));
        RAISE EXCEPTION 'FALLO: Cliente edita variante';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    RAISE NOTICE 'OK: Cliente normal bloqueado en las tres RPC';
END;
$test$;

SELECT set_config('request.jwt.claim.sub',:'admin_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text,true) AS claims
\gset

SELECT public.crear_producto_admin('qa-variante-'||gen_random_uuid()::text,
    'Producto temporal variantes','Temporary variants',NULL,NULL,'merch',NULL,NULL) AS producto_id
\gset
SELECT set_config('lrg.qa_variant_product',:'producto_id',true) AS product
\gset

DO $test$
DECLARE v_p uuid:=current_setting('lrg.qa_variant_product')::uuid;
        v_sku text:=current_setting('lrg.qa_variant_sku');
BEGIN
    BEGIN
        PERFORM public.crear_variante_admin(v_p,'SKU invalido','M','Negro',35000);
        RAISE EXCEPTION 'FALLO: SKU invalido aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    BEGIN
        PERFORM public.crear_variante_admin(v_p,v_sku,' ','Negro',35000);
        RAISE EXCEPTION 'FALLO: Talla vacia aceptada';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    BEGIN
        PERFORM public.crear_variante_admin(v_p,v_sku,'M',' ',35000);
        RAISE EXCEPTION 'FALLO: Color vacio aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    BEGIN
        PERFORM public.crear_variante_admin(v_p,v_sku,'M','Negro',0);
        RAISE EXCEPTION 'FALLO: Precio cero aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    RAISE NOTICE 'OK: SKU, talla, color y precio validados';
    BEGIN
        PERFORM public.crear_variante_admin(v_p,current_setting('lrg.qa_variant_duplicate'),'M','Negro',35000);
        RAISE EXCEPTION 'FALLO: SKU duplicado aceptado';
    EXCEPTION WHEN unique_violation THEN
        RAISE NOTICE 'OK: SKU duplicado rechazado';
    END;
END;
$test$;

SELECT public.crear_variante_admin(:'producto_id'::uuid,
    ' '||current_setting('lrg.qa_variant_sku')||' ',' M ',' Negro ',35000) AS variante_id
\gset
SELECT set_config('lrg.qa_variant_id',:'variante_id',true) AS variant
\gset

DO $test$
DECLARE
    v_id uuid:=current_setting('lrg.qa_variant_id')::uuid;
    v_product uuid:=current_setting('lrg.qa_variant_product')::uuid;
    v_sku text:=current_setting('lrg.qa_variant_sku');
    v_old record;
    v_now record;
BEGIN
    SELECT * INTO STRICT v_old FROM public.obtener_variante_admin(v_id);
    IF v_old.producto_id IS DISTINCT FROM v_product
       OR v_old.sku IS DISTINCT FROM v_sku
       OR v_old.talla IS DISTINCT FROM 'M' OR v_old.color IS DISTINCT FROM 'Negro'
       OR v_old.precio_centavos IS DISTINCT FROM 35000
       OR v_old.estado_producto IS DISTINCT FROM 'borrador'
       OR v_old.activo IS DISTINCT FROM false
       OR v_old.inventario_registrado IS DISTINCT FROM true
       OR v_old.existencias IS DISTINCT FROM 0
       OR v_old.reservadas IS DISTINCT FROM 0
       OR v_old.disponibles IS DISTINCT FROM 0
       OR v_old.identidad_protegida IS DISTINCT FROM false
       OR v_old.precio_protegido IS DISTINCT FROM false
       OR v_old.tiene_historial IS DISTINCT FROM false
       OR v_old.version IS NULL OR v_old.version !~ '^[0-9a-f]{32}$'
    THEN RAISE EXCEPTION 'FALLO: Alta de variante'; END IF;
    RAISE NOTICE 'OK: Alta atomica, variante inactiva e inventario cero';

    BEGIN
        PERFORM public.crear_variante_admin(v_product,v_sku||'-D','m','negro',35000);
        RAISE EXCEPTION 'FALLO: Talla/color duplicados aceptados';
    EXCEPTION WHEN unique_violation THEN
        RAISE NOTICE 'OK: Combinacion duplicada bloqueada aun con distinta capitalizacion';
    END;

    PERFORM public.editar_variante_admin(v_id,v_sku||'-E','L','Azul',36000,v_old.version);
    SELECT * INTO STRICT v_now FROM public.obtener_variante_admin(v_id);
    IF v_now.sku IS DISTINCT FROM v_sku||'-E'
       OR v_now.talla IS DISTINCT FROM 'L' OR v_now.color IS DISTINCT FROM 'Azul'
       OR v_now.precio_centavos IS DISTINCT FROM 36000
       OR v_now.activo IS DISTINCT FROM false
       OR v_now.existencias IS DISTINCT FROM 0 OR v_now.reservadas IS DISTINCT FROM 0
       OR v_now.version IS NOT DISTINCT FROM v_old.version
    THEN RAISE EXCEPTION 'FALLO: Edicion de variante'; END IF;
    RAISE NOTICE 'OK: SKU, talla, color y precio editables en borrador sin stock ni historia';

    BEGIN
        PERFORM public.editar_variante_admin(v_id,v_sku,'M','Negro',35000,v_old.version);
        RAISE EXCEPTION 'FALLO: Version desactualizada aceptada';
    EXCEPTION WHEN serialization_failure THEN
        RAISE NOTICE 'OK: Version desactualizada bloqueada';
    END;
    PERFORM public.editar_variante_admin(v_id,v_now.sku,v_now.talla,v_now.color,v_now.precio_centavos,v_now.version);
    RAISE NOTICE 'OK: Guardado identico aceptado sin modificar datos';
END;
$test$;
RESET ROLE;

-- Un inventario faltante no se sustituye por cero ni se repara
-- silenciosamente desde el formulario de variante.
SELECT gen_random_uuid() AS missing_id
\gset
INSERT INTO public.variantes_producto (id,producto_id,sku,talla,color,precio_centavos,activo)
VALUES (:'missing_id',:'producto_id',current_setting('lrg.qa_variant_sku')||'-MISS','S','Verde',40000,false);
SELECT set_config('lrg.qa_variant_missing',:'missing_id',true) AS missing
\gset

UPDATE public.inventario SET existencias=10 WHERE variante_id=:'variante_id'::uuid;
SET LOCAL ROLE authenticated;
DO $test$
DECLARE v_actual record; v_missing record;
BEGIN
    SELECT * INTO STRICT v_missing FROM public.obtener_variante_admin(current_setting('lrg.qa_variant_missing')::uuid);
    IF v_missing.inventario_registrado IS DISTINCT FROM false
       OR v_missing.existencias IS NOT NULL OR v_missing.reservadas IS NOT NULL
       OR v_missing.precio_protegido IS DISTINCT FROM true
    THEN RAISE EXCEPTION 'FALLO: Inventario ausente no detectado'; END IF;
    BEGIN
        PERFORM public.editar_variante_admin(v_missing.id,v_missing.sku,v_missing.talla,v_missing.color,
            42000,v_missing.version);
        RAISE EXCEPTION 'FALLO: Edicion sin inventario permitido';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'OK: Variante sin fila de inventario no editable';
    END;

    SELECT * INTO STRICT v_actual FROM public.obtener_variante_admin(current_setting('lrg.qa_variant_id')::uuid);
    IF v_actual.tiene_historial IS DISTINCT FROM false
       OR v_actual.identidad_protegida IS DISTINCT FROM true
    THEN RAISE EXCEPTION 'FALLO: Stock de borrador no protege identidad'; END IF;
    BEGIN
        PERFORM public.editar_variante_admin(v_actual.id,v_actual.sku,v_actual.talla,'Otro',
            v_actual.precio_centavos,v_actual.version);
        RAISE EXCEPTION 'FALLO: Identidad de variante con stock modificada';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'OK: Identidad protegida si hay existencias aun en borrador';
    END;
END;
$test$;
RESET ROLE;
UPDATE public.inventario SET existencias=0 WHERE variante_id=:'variante_id'::uuid;

-- No debe verse en la tienda, aunque el producto se publique.
-- Simulamos la publicacion/activacion exclusivamente dentro del fixture.
UPDATE public.productos SET estado='publicado' WHERE id=:'producto_id'::uuid;
SET LOCAL ROLE anon;
DO $test$
BEGIN
    IF EXISTS (
        SELECT 1 FROM public.variantes_producto WHERE id=current_setting('lrg.qa_variant_id')::uuid
    ) THEN RAISE EXCEPTION 'FALLO: Variante inactiva visible'; END IF;
    RAISE NOTICE 'OK: Variante inactiva oculta a clientes';
END;
$test$;
RESET ROLE;

-- Mantener el fixture sin activar realmente ningun producto del usuario.
UPDATE public.variantes_producto SET activo=true WHERE id=:'variante_id'::uuid;
UPDATE public.inventario SET existencias=10 WHERE variante_id=:'variante_id'::uuid;

SET LOCAL ROLE authenticated;
SELECT set_config('lrg.qa_variant_version_before_order',version,true) AS version
FROM public.obtener_variante_admin(:'variante_id'::uuid)
\gset
RESET ROLE;

-- Usar el motor real de reservas del checkout, no una reserva simulada.
SELECT public.crear_pedido_reservado(
    :'cliente_id'::uuid,gen_random_uuid(),
    jsonb_build_array(jsonb_build_object('tipo','producto','id',:'variante_id','cantidad',2))
) AS pedido_id
\gset
SELECT set_config('lrg.qa_variant_order',:'pedido_id',true) AS pedido
\gset

SET LOCAL ROLE authenticated;
DO $test$
DECLARE
    v_id uuid:=current_setting('lrg.qa_variant_id')::uuid;
    v_actual record;
BEGIN
    SELECT * INTO STRICT v_actual FROM public.obtener_variante_admin(v_id);
    IF v_actual.existencias IS DISTINCT FROM 10
       OR v_actual.reservadas IS DISTINCT FROM 2
       OR v_actual.disponibles IS DISTINCT FROM 8
       OR v_actual.tiene_historial IS DISTINCT FROM true
       OR v_actual.identidad_protegida IS DISTINCT FROM true
       OR v_actual.precio_protegido IS DISTINCT FROM true
    THEN RAISE EXCEPTION 'FALLO: Reserva real no detectada'; END IF;
    RAISE NOTICE 'OK: Reserva real detectada y stock protegido';

    BEGIN
        PERFORM public.editar_variante_admin(v_id,v_actual.sku,v_actual.talla,v_actual.color,38000,
            current_setting('lrg.qa_variant_version_before_order'));
        RAISE EXCEPTION 'FALLO: Version anterior a reserva aceptada';
    EXCEPTION WHEN serialization_failure THEN
        RAISE NOTICE 'OK: La reserva invalida la version anterior';
    END;

    BEGIN
        PERFORM public.editar_variante_admin(v_id,v_actual.sku,v_actual.talla,v_actual.color,38000,v_actual.version);
        RAISE EXCEPTION 'FALLO: Precio modificado con reserva';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'OK: Precio protegido durante reserva';
    END;
    BEGIN
        PERFORM public.editar_variante_admin(v_id,v_actual.sku||'-CAMBIO',v_actual.talla,v_actual.color,
            v_actual.precio_centavos,v_actual.version);
        RAISE EXCEPTION 'FALLO: Identidad publicada modificada';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'OK: Identidad publicada protegida';
    END;
END;
$test$;
RESET ROLE;

DO $test$
BEGIN
    IF public.liberar_pedido_reservado(current_setting('lrg.qa_variant_order')::uuid,'cancelado') IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'FALLO: Reserva temporal no liberada';
    END IF;
    RAISE NOTICE 'OK: Reserva liberada por RPC real';
END;
$test$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE v_actual record; v_final record;
BEGIN
    SELECT * INTO STRICT v_actual FROM public.obtener_variante_admin(current_setting('lrg.qa_variant_id')::uuid);
    IF v_actual.reservadas IS DISTINCT FROM 0 OR v_actual.disponibles IS DISTINCT FROM 10
       OR v_actual.tiene_historial IS DISTINCT FROM true OR v_actual.precio_protegido IS DISTINCT FROM false
    THEN RAISE EXCEPTION 'FALLO: Inventario despues de liberar reserva'; END IF;
    PERFORM public.editar_variante_admin(v_actual.id,v_actual.sku,v_actual.talla,v_actual.color,39000,v_actual.version);
    SELECT * INTO STRICT v_final FROM public.obtener_variante_admin(v_actual.id);
    IF v_final.precio_centavos IS DISTINCT FROM 39000
       OR v_final.activo IS DISTINCT FROM true
       OR v_final.existencias IS DISTINCT FROM 10
       OR v_final.reservadas IS DISTINCT FROM 0
       OR v_final.disponibles IS DISTINCT FROM 10
    THEN RAISE EXCEPTION 'FALLO: Nuevo precio o inventario'; END IF;
    RAISE NOTICE 'OK: Nuevo precio permitido tras liberar reserva, sin cambiar existencias';
END;
$test$;
RESET ROLE;

DO $test$
DECLARE v_pedido uuid:=current_setting('lrg.qa_variant_order')::uuid;
        v_variante uuid:=current_setting('lrg.qa_variant_id')::uuid;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.pedidos p JOIN public.pedido_items i ON i.pedido_id=p.id
        WHERE p.id=v_pedido AND p.estado='cancelado'
          AND i.variante_id=v_variante AND i.cantidad=2
          AND i.precio_unitario_centavos=36000 AND i.subtotal_centavos=72000
          AND i.talla='L' AND i.color='Azul'
    ) THEN RAISE EXCEPTION 'FALLO: Precio o identidad historicos alterados'; END IF;
    IF (SELECT count(*) FROM public.auditoria_administrativa
        WHERE recurso='variante_producto' AND recurso_id=v_variante AND accion='crear_variante')<>1
       OR (SELECT count(*) FROM public.auditoria_administrativa
        WHERE recurso='variante_producto' AND recurso_id=v_variante AND accion='editar_variante')<>2
    THEN RAISE EXCEPTION 'FALLO: Auditoria incorrecta o guardado duplicado'; END IF;
    RAISE NOTICE 'OK: Precio del pedido historico conservado y auditoria sin duplicados';
END;
$test$;

-- Comprobar historia aun si un operador privilegiado vuelve el fixture
-- a borrador. No se ofrece esta transicion desde el panel.
UPDATE public.productos SET estado='borrador' WHERE id=:'producto_id'::uuid;
UPDATE public.inventario SET existencias=0 WHERE variante_id=:'variante_id'::uuid;
SET LOCAL ROLE authenticated;
DO $test$
DECLARE v_actual record;
BEGIN
    SELECT * INTO STRICT v_actual FROM public.obtener_variante_admin(current_setting('lrg.qa_variant_id')::uuid);
    IF v_actual.identidad_protegida IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'FALLO: Historial no detectado en borrador';
    END IF;
    BEGIN
        PERFORM public.editar_variante_admin(v_actual.id,v_actual.sku,v_actual.talla,'Otro',
            v_actual.precio_centavos,v_actual.version);
        RAISE EXCEPTION 'FALLO: Identidad historica alterada';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'OK: Identidad protegida aun en borrador con historial';
    END;
END;
$test$;
RESET ROLE;

UPDATE public.productos SET estado='archivado' WHERE id=:'producto_id'::uuid;
SET LOCAL ROLE authenticated;
DO $test$
DECLARE v_actual record;
BEGIN
    SELECT * INTO STRICT v_actual FROM public.obtener_variante_admin(current_setting('lrg.qa_variant_id')::uuid);
    BEGIN
        PERFORM public.editar_variante_admin(v_actual.id,v_actual.sku,v_actual.talla,v_actual.color,
            41000,v_actual.version);
        RAISE EXCEPTION 'FALLO: Variante archivada editable';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    BEGIN
        PERFORM public.crear_variante_admin(v_actual.producto_id,v_actual.sku||'-N','S','Rojo',41000);
        RAISE EXCEPTION 'FALLO: Alta de variante en archivado';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    RAISE NOTICE 'OK: Producto archivado bloquea alta y edicion de variantes';
END;
$test$;
RESET ROLE;

UPDATE public.administradores_panel SET activo=false WHERE usuario_id=:'admin_id'::uuid;
SET LOCAL ROLE authenticated;
DO $test$
BEGIN
    BEGIN
        PERFORM public.obtener_variante_admin(current_setting('lrg.qa_variant_id')::uuid);
        RAISE EXCEPTION 'FALLO: Administrador desactivado autorizado';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Administrador desactivado bloqueado';
    END;
END;
$test$;
RESET ROLE;

ROLLBACK;

SELECT md5(jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.productos p),
    (SELECT jsonb_agg(to_jsonb(v) ORDER BY v.id) FROM public.variantes_producto v),
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.variante_id) FROM public.inventario i),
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
\echo OK: Huella original de catalogo, inventario, pedidos, pagos, entregas, boletos y auditoria conservada
\else
DO $test$ BEGIN RAISE EXCEPTION 'FALLO: Datos originales diferentes'; END; $test$;
\endif
\echo OK: TODAS LAS PRUEBAS DE ALTA Y EDICION DE VARIANTES SUPERADAS
