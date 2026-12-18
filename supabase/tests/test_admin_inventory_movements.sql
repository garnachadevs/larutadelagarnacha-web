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
DECLARE
    r text;
    p text;
    f text;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
        WHERE n.nspname='public' AND c.relname='movimientos_inventario_admin' AND c.relrowsecurity
    ) THEN RAISE EXCEPTION 'FALLO: RLS no habilitada'; END IF;

    FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
        FOREACH p IN ARRAY ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER'] LOOP
            IF has_table_privilege(r,'public.movimientos_inventario_admin',p) THEN
                RAISE EXCEPTION 'FALLO: Permiso directo % para %',p,r;
            END IF;
        END LOOP;
    END LOOP;

    FOREACH f IN ARRAY ARRAY[
        'public.registrar_movimiento_inventario_admin(uuid,text,integer,text,text,uuid)',
        'public.listar_movimientos_inventario_admin(uuid,integer,integer)'
    ] LOOP
        FOREACH r IN ARRAY ARRAY['anon','service_role'] LOOP
            IF has_function_privilege(r,f,'EXECUTE') THEN
                RAISE EXCEPTION 'FALLO: Permiso RPC % para %',f,r;
            END IF;
        END LOOP;
        IF NOT has_function_privilege('authenticated',f,'EXECUTE') THEN
            RAISE EXCEPTION 'FALLO: Permiso RPC autenticado faltante';
        END IF;
    END LOOP;
    RAISE NOTICE 'OK: Historial privado, RLS y permisos RPC correctos';
END;
$test$;

SET LOCAL ROLE anon;
DO $test$
BEGIN
    BEGIN
        PERFORM public.listar_movimientos_inventario_admin(gen_random_uuid(),20,0);
        RAISE EXCEPTION 'FALLO: Anonimo consulta historial';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(gen_random_uuid(),'entrada',1,
            'Prueba anonima',repeat('0',32),gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Anonimo registra movimiento';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    RAISE NOTICE 'OK: Anonimo bloqueado';
END;
$test$;
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',:'cliente_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'cliente_id','role','authenticated')::text,true) AS claims
\gset
DO $test$
BEGIN
    BEGIN
        PERFORM public.listar_movimientos_inventario_admin(gen_random_uuid(),20,0);
        RAISE EXCEPTION 'FALLO: Cliente consulta historial';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(gen_random_uuid(),'entrada',1,
            'Prueba cliente',repeat('0',32),gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Cliente registra movimiento';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    RAISE NOTICE 'OK: Cliente bloqueado de lectura y escritura';
END;
$test$;

SELECT set_config('request.jwt.claim.sub',:'admin_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text,true) AS claims
\gset

SELECT public.crear_producto_admin('qa-inventario-'||gen_random_uuid()::text,
    'Producto temporal inventario',NULL,NULL,NULL,'merch',NULL,NULL) AS producto_id
\gset
SELECT public.crear_variante_admin(:'producto_id'::uuid,
    'QA-INV-'||gen_random_uuid()::text,'M','Negro',35000) AS variante_id
\gset
SELECT set_config('lrg.qa_inv_id',:'variante_id',true) AS variante
\gset

DO $test$
DECLARE
    v_id uuid := current_setting('lrg.qa_inv_id')::uuid;
    v_antes record;
    v_actual record;
    v_id_1 uuid;
    v_clave uuid := gen_random_uuid();
    v_count bigint;
    v_total bigint;
BEGIN
    SELECT * INTO STRICT v_antes FROM public.obtener_variante_admin(v_id);
    IF v_antes.existencias<>0 OR v_antes.reservadas<>0 OR v_antes.activo IS DISTINCT FROM false THEN
        RAISE EXCEPTION 'FALLO: Fixture inicial';
    END IF;

    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(v_id,'venta',1,'Tipo invalido',
            v_antes.version,gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Tipo invalido aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(v_id,'entrada',0,'Cantidad cero',
            v_antes.version,gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Entrada cero aceptada';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(v_id,'ajuste',-1,'Cantidad negativa',
            v_antes.version,gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Cantidad negativa aceptada';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(v_id,'entrada',1,' ',
            v_antes.version,gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Motivo vacio aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(v_id,'entrada',1,repeat('x',501),
            v_antes.version,gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Motivo largo aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(v_id,'entrada',1,'Sin clave',
            v_antes.version,NULL);
        RAISE EXCEPTION 'FALLO: Operacion sin clave aceptada';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(v_id,'entrada',1,'Version invalida',
            'mal',gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Version invalida aceptada';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    RAISE NOTICE 'OK: Tipo, cantidad, motivo, clave y version validados';

    v_id_1 := public.registrar_movimiento_inventario_admin(v_id,'entrada',20,'Recepcion inicial',
        v_antes.version,v_clave);
    SELECT * INTO STRICT v_actual FROM public.obtener_variante_admin(v_id);
    IF v_actual.existencias IS DISTINCT FROM 20 OR v_actual.reservadas IS DISTINCT FROM 0
       OR v_actual.disponibles IS DISTINCT FROM 20 OR v_actual.activo IS DISTINCT FROM false
       OR v_actual.precio_centavos IS DISTINCT FROM 35000
       OR v_actual.version IS NOT DISTINCT FROM v_antes.version
    THEN RAISE EXCEPTION 'FALLO: Entrada inicial'; END IF;
    RAISE NOTICE 'OK: Entrada registrada, inventario derivado correcto, variante inactiva';

    IF public.registrar_movimiento_inventario_admin(v_id,'entrada',20,'Recepcion inicial',
        v_antes.version,v_clave) IS DISTINCT FROM v_id_1
    THEN RAISE EXCEPTION 'FALLO: Repeticion no devuelve el mismo movimiento'; END IF;
    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(v_id,'entrada',21,'Recepcion inicial',
            v_antes.version,v_clave);
        RAISE EXCEPTION 'FALLO: Clave reutilizada con distinta cantidad';
    EXCEPTION WHEN unique_violation THEN NULL; END;
    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(v_id,'salida',1,'Version anterior',
            v_antes.version,gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Version anterior aceptada';
    EXCEPTION WHEN serialization_failure THEN NULL; END;
    RAISE NOTICE 'OK: Reintentos idempotentes y version desactualizada bloqueada';

    PERFORM public.registrar_movimiento_inventario_admin(v_id,'salida',5,'Salida de almacen',
        v_actual.version,gen_random_uuid());
    SELECT * INTO STRICT v_actual FROM public.obtener_variante_admin(v_id);
    IF v_actual.existencias<>15 OR v_actual.disponibles<>15 THEN
        RAISE EXCEPTION 'FALLO: Salida'; END IF;

    PERFORM public.registrar_movimiento_inventario_admin(v_id,'ajuste',12,'Conteo fisico',
        v_actual.version,gen_random_uuid());
    SELECT * INTO STRICT v_actual FROM public.obtener_variante_admin(v_id);
    IF v_actual.existencias<>12 OR v_actual.disponibles<>12 THEN
        RAISE EXCEPTION 'FALLO: Ajuste'; END IF;
    RAISE NOTICE 'OK: Salida y ajuste absoluto correctos';

    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(v_id,'salida',13,'Salida excesiva',
            v_actual.version,gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Stock negativo aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(v_id,'entrada',2147483647,'Desbordamiento',
            v_actual.version,gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Stock desbordado aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(v_id,'ajuste',12,'Ajuste identico',
            v_actual.version,gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Ajuste sin cambio aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    IF public.registrar_movimiento_inventario_admin(v_id,'entrada',20,'Recepcion inicial',
        v_antes.version,v_clave) IS DISTINCT FROM v_id_1
    THEN RAISE EXCEPTION 'FALLO: Reintento posterior no idempotente'; END IF;
    SELECT * INTO STRICT v_actual FROM public.obtener_variante_admin(v_id);
    IF v_actual.existencias<>12 THEN RAISE EXCEPTION 'FALLO: Inventario cambiado por reintento'; END IF;
    RAISE NOTICE 'OK: Stock negativo, desbordamiento, no-op y repeticion protegidos';

    SELECT count(*),max(total_movimientos) INTO v_count,v_total
    FROM public.listar_movimientos_inventario_admin(v_id,2,0);
    IF v_count<>2 OR v_total IS DISTINCT FROM 3::bigint THEN
        RAISE EXCEPTION 'FALLO: Paginacion inicial'; END IF;
    SELECT count(*),max(total_movimientos) INTO v_count,v_total
    FROM public.listar_movimientos_inventario_admin(v_id,2,2);
    IF v_count<>1 OR v_total IS DISTINCT FROM 3::bigint THEN
        RAISE EXCEPTION 'FALLO: Segunda pagina'; END IF;
    BEGIN
        PERFORM public.listar_movimientos_inventario_admin(v_id,101,0);
        RAISE EXCEPTION 'FALLO: Limite invalido aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN
        PERFORM public.listar_movimientos_inventario_admin(v_id,20,-1);
        RAISE EXCEPTION 'FALLO: Desplazamiento invalido aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    RAISE NOTICE 'OK: Historial manual paginado y sin duplicados';
END;
$test$;
RESET ROLE;

-- Crear una variante sin inventario solo en el fixture; la RPC no la repara.
SELECT gen_random_uuid() AS missing_id
\gset
INSERT INTO public.variantes_producto(id,producto_id,sku,talla,color,precio_centavos,activo)
VALUES (:'missing_id',:'producto_id','QA-INV-MISS-'||gen_random_uuid()::text,'S','Azul',35000,false);
SELECT set_config('lrg.qa_inv_missing',:'missing_id',true) AS missing
\gset
SET LOCAL ROLE authenticated;
DO $test$
DECLARE v_missing record;
BEGIN
    SELECT * INTO STRICT v_missing FROM public.obtener_variante_admin(
        current_setting('lrg.qa_inv_missing')::uuid
    );
    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(v_missing.id,'entrada',2,
            'Inventario ausente',v_missing.version,gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Inventario ausente aceptado';
    EXCEPTION WHEN check_violation THEN NULL; END;
    RAISE NOTICE 'OK: Inventario ausente no se confunde con cero ni se repara';
END;
$test$;
RESET ROLE;

-- Activacion/publicacion exclusivamente temporal para usar checkout real.
UPDATE public.productos SET estado='publicado' WHERE id=:'producto_id'::uuid;
UPDATE public.variantes_producto SET activo=true WHERE id=:'variante_id'::uuid;
SET LOCAL ROLE authenticated;
SELECT set_config('lrg.qa_inv_before_order',version,true) AS version
FROM public.obtener_variante_admin(:'variante_id'::uuid)
\gset
RESET ROLE;

SELECT public.crear_pedido_reservado(
    :'cliente_id'::uuid,gen_random_uuid(),
    jsonb_build_array(jsonb_build_object('tipo','producto','id',:'variante_id','cantidad',2))
) AS pedido_id
\gset
SELECT set_config('lrg.qa_inv_order',:'pedido_id',true) AS pedido
\gset

SET LOCAL ROLE authenticated;
DO $test$
DECLARE
    v_id uuid:=current_setting('lrg.qa_inv_id')::uuid;
    v_actual record;
BEGIN
    SELECT * INTO STRICT v_actual FROM public.obtener_variante_admin(v_id);
    IF v_actual.existencias<>12 OR v_actual.reservadas<>2 OR v_actual.disponibles<>10 THEN
        RAISE EXCEPTION 'FALLO: Reserva real no detectada'; END IF;
    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(v_id,'entrada',1,'Version antes de reserva',
            current_setting('lrg.qa_inv_before_order'),gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Version anterior a la reserva aceptada';
    EXCEPTION WHEN serialization_failure THEN NULL; END;
    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(v_id,'salida',11,'Salida afecta reserva',
            v_actual.version,gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Salida consume reserva';
    EXCEPTION WHEN check_violation THEN NULL; END;
    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(v_id,'ajuste',1,'Ajuste afecta reserva',
            v_actual.version,gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Ajuste consume reserva';
    EXCEPTION WHEN check_violation THEN NULL; END;
    RAISE NOTICE 'OK: Checkout real invalida version y protege las unidades reservadas';

    PERFORM public.registrar_movimiento_inventario_admin(v_id,'salida',10,'Salida de unidades libres',
        v_actual.version,gen_random_uuid());
    SELECT * INTO STRICT v_actual FROM public.obtener_variante_admin(v_id);
    IF v_actual.existencias<>2 OR v_actual.reservadas<>2 OR v_actual.disponibles<>0 THEN
        RAISE EXCEPTION 'FALLO: Salida hasta limite de reservas'; END IF;

    PERFORM public.registrar_movimiento_inventario_admin(v_id,'entrada',3,'Nueva recepcion',
        v_actual.version,gen_random_uuid());
    SELECT * INTO STRICT v_actual FROM public.obtener_variante_admin(v_id);
    IF v_actual.existencias<>5 OR v_actual.reservadas<>2 OR v_actual.disponibles<>3
       OR v_actual.precio_centavos<>35000 OR v_actual.activo IS DISTINCT FROM true
    THEN RAISE EXCEPTION 'FALLO: Entrada durante reserva'; END IF;
    RAISE NOTICE 'OK: Salidas libres y entradas con reserva conservada';
END;
$test$;
RESET ROLE;

DO $test$
BEGIN
    IF public.liberar_pedido_reservado(current_setting('lrg.qa_inv_order')::uuid,'cancelado')
       IS DISTINCT FROM true THEN RAISE EXCEPTION 'FALLO: No se libero reserva'; END IF;
END;
$test$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE v_actual record; v_final record;
BEGIN
    SELECT * INTO STRICT v_actual FROM public.obtener_variante_admin(current_setting('lrg.qa_inv_id')::uuid);
    IF v_actual.existencias<>5 OR v_actual.reservadas<>0 OR v_actual.disponibles<>5 THEN
        RAISE EXCEPTION 'FALLO: Liberacion altera existencias'; END IF;
    PERFORM public.registrar_movimiento_inventario_admin(v_actual.id,'ajuste',0,'Conteo de cierre',
        v_actual.version,gen_random_uuid());
    SELECT * INTO STRICT v_final FROM public.obtener_variante_admin(v_actual.id);
    IF v_final.existencias<>0 OR v_final.reservadas<>0 OR v_final.disponibles<>0
       OR v_final.precio_centavos<>35000 OR v_final.activo IS DISTINCT FROM true
       OR v_final.estado_producto<>'publicado'
    THEN RAISE EXCEPTION 'FALLO: Ajuste a cero'; END IF;
    RAISE NOTICE 'OK: Liberacion real conserva existencias; ajuste a cero permitido despues';
END;
$test$;
RESET ROLE;

DO $test$
DECLARE
    v_id uuid:=current_setting('lrg.qa_inv_id')::uuid;
    v_pedido uuid:=current_setting('lrg.qa_inv_order')::uuid;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.pedidos p JOIN public.pedido_items i ON i.pedido_id=p.id
        WHERE p.id=v_pedido AND p.estado='cancelado' AND i.tipo='producto'
          AND i.variante_id=v_id AND i.cantidad=2 AND i.precio_unitario_centavos=35000
          AND i.subtotal_centavos=70000 AND i.talla='M' AND i.color='Negro'
    ) THEN RAISE EXCEPTION 'FALLO: Pedido historico alterado'; END IF;
    IF (SELECT count(*) FROM public.movimientos_inventario_admin WHERE variante_id=v_id)<>6
       OR (SELECT count(*) FROM public.auditoria_administrativa
           WHERE recurso='variante_producto' AND recurso_id=v_id AND accion='movimiento_inventario')<>6
       OR EXISTS (
           SELECT 1 FROM public.movimientos_inventario_admin m
           WHERE m.variante_id=v_id AND NOT EXISTS (
               SELECT 1 FROM public.auditoria_administrativa a
               WHERE a.recurso_id=v_id AND a.accion='movimiento_inventario'
                 AND a.actor_id=m.actor_id AND a.detalle->>'movimiento_id'=m.id::text
           )
       )
       OR (SELECT sum(delta) FROM public.movimientos_inventario_admin WHERE variante_id=v_id)<>0
    THEN RAISE EXCEPTION 'FALLO: Movimientos, auditoria o saldos inconsistentes'; END IF;
    IF NOT EXISTS (
        SELECT 1 FROM public.movimientos_inventario_admin
        WHERE variante_id=v_id AND tipo='salida' AND existencias_anteriores=12
          AND existencias_nuevas=2 AND reservadas=2 AND delta=-10
    ) THEN RAISE EXCEPTION 'FALLO: No se guardo la reserva en historial'; END IF;
    RAISE NOTICE 'OK: Seis movimientos, auditoria atomica y pedido historico conservado';
END;
$test$;

UPDATE public.productos SET estado='archivado' WHERE id=:'producto_id'::uuid;
SET LOCAL ROLE authenticated;
DO $test$
DECLARE v_actual record;
BEGIN
    SELECT * INTO STRICT v_actual FROM public.obtener_variante_admin(current_setting('lrg.qa_inv_id')::uuid);
    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(v_actual.id,'entrada',1,
            'Producto archivado',v_actual.version,gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Movimiento archivado permitido';
    EXCEPTION WHEN check_violation THEN NULL; END;
    IF (SELECT count(*) FROM public.listar_movimientos_inventario_admin(v_actual.id,20,0))<>6 THEN
        RAISE EXCEPTION 'FALLO: Historial archivado no visible'; END IF;
    RAISE NOTICE 'OK: Archivado sin movimientos nuevos, historial consultable';
END;
$test$;
RESET ROLE;

UPDATE public.administradores_panel SET activo=false WHERE usuario_id=:'admin_id'::uuid;
SET LOCAL ROLE authenticated;
DO $test$
BEGIN
    BEGIN
        PERFORM public.listar_movimientos_inventario_admin(current_setting('lrg.qa_inv_id')::uuid,20,0);
        RAISE EXCEPTION 'FALLO: Admin desactivado consulta';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        PERFORM public.registrar_movimiento_inventario_admin(current_setting('lrg.qa_inv_id')::uuid,
            'entrada',1,'Admin desactivado',repeat('0',32),gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Admin desactivado registra';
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
\echo OK: TODAS LAS PRUEBAS DE MOVIMIENTOS DE INVENTARIO SUPERADAS
