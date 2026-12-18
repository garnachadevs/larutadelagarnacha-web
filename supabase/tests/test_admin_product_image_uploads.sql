\set ON_ERROR_STOP on
-- Runner versionado: scripts/qa-admin-mfa-recovery.mjs --storage-regression.
\if :{?qa_admin_id}
\else
  \echo ERROR: Falta identidad temporal MFA
  \quit 1
\endif
-- Ejecutar solo mediante qa-storage-uploads.mjs. El runner
-- coordina Storage con una transaccion temporal y rollback.
\if :{?qa_producto}
\else
  \echo ERROR: Usar el runner local de cargas.
  \quit 1
\endif
\if :{?qa_rutas}
\else
  \echo ERROR: Faltan identificadores QA.
  \quit 1
\endif

BEGIN ISOLATION LEVEL READ COMMITTED;
SET LOCAL statement_timeout='20s';
SET LOCAL lock_timeout='5s';
SET LOCAL idle_in_transaction_session_timeout='150s';

SELECT md5(jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.productos p),
    (SELECT jsonb_agg(to_jsonb(v) ORDER BY v.id) FROM public.variantes_producto v),
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.variante_id) FROM public.inventario i),
    (SELECT jsonb_agg(to_jsonb(im) ORDER BY im.id) FROM public.imagenes_producto im),
    (SELECT jsonb_agg(to_jsonb(b) ORDER BY b.imagen_id) FROM public.bajas_imagenes_producto b),
    (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.id) FROM public.cargas_imagenes_producto c),
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.pedidos p),
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.id) FROM public.pedido_items i),
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.pagos p),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM public.auditoria_administrativa a),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.usuario_id) FROM public.administradores_panel a)
)::text) AS huella_original
\gset

-- Identidad temporal creada por el runner MFA; nunca la cuenta principal.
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
WHERE NOT EXISTS(SELECT 1 FROM public.administradores_panel a WHERE a.usuario_id=p.id AND a.activo)
ORDER BY p.id LIMIT 1
\gset
SELECT set_config('lrg.qa_carga_producto',:'qa_producto',true) AS producto,
       set_config('lrg.qa_carga_ids',:'qa_rutas',true) AS ids
\gset
DO $qa$
DECLARE f text; r text;
BEGIN
    FOREACH f IN ARRAY ARRAY[
       'public.iniciar_carga_imagen_producto_admin(uuid,uuid,text,text,text)',
       'public.finalizar_carga_imagen_producto_admin(uuid,uuid)',
       'public.listar_cargas_limpieza_admin(uuid,integer,integer)',
       'public.preparar_limpieza_carga_admin(uuid,uuid)',
       'public.confirmar_limpieza_carga_admin(uuid,uuid)'
    ] LOOP
       IF NOT has_function_privilege('authenticated',f,'EXECUTE') THEN RAISE EXCEPTION 'FALLO permiso'; END IF;
       FOREACH r IN ARRAY ARRAY['anon','service_role'] LOOP
          IF has_function_privilege(r,f,'EXECUTE') THEN RAISE EXCEPTION 'FALLO permiso %: %',r,f; END IF;
       END LOOP;
    END LOOP;
    IF NOT EXISTS(SELECT 1 FROM pg_class WHERE oid='public.cargas_imagenes_producto'::regclass AND relrowsecurity) THEN
        RAISE EXCEPTION 'FALLO RLS';
    END IF;
    FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
       IF has_table_privilege(r,'public.cargas_imagenes_producto','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
          OR has_any_column_privilege(r,'public.cargas_imagenes_producto','SELECT,INSERT,UPDATE') THEN
           RAISE EXCEPTION 'FALLO acceso directo %',r;
       END IF;
    END LOOP;
    RAISE NOTICE 'OK: Registro privado y RPC restringidas';
END;
$qa$;
INSERT INTO public.productos(id,slug,nombre_es,categoria,estado)
VALUES(:'qa_producto'::uuid,'qa-carga-'||:'qa_producto','QA carga','merch','borrador');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',:'cliente_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'cliente_id','role','authenticated')::text,true) AS claims
\gset
DO $qa$
DECLARE p uuid:=current_setting('lrg.qa_carga_producto')::uuid;
        i uuid:=gen_random_uuid();
BEGIN
    BEGIN PERFORM public.iniciar_carga_imagen_producto_admin(p,i,NULL,NULL,repeat('0',32));
    RAISE EXCEPTION 'FALLO cliente inicia'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN PERFORM public.finalizar_carga_imagen_producto_admin(p,i);
    RAISE EXCEPTION 'FALLO cliente finaliza'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN PERFORM public.listar_cargas_limpieza_admin(p,20,0);
    RAISE EXCEPTION 'FALLO cliente lista'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN PERFORM public.preparar_limpieza_carga_admin(p,i);
    RAISE EXCEPTION 'FALLO cliente prepara'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN PERFORM public.confirmar_limpieza_carga_admin(p,i);
    RAISE EXCEPTION 'FALLO cliente confirma'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    RAISE NOTICE 'OK: Cliente bloqueado de todas las operaciones de carga';
END;
$qa$;
SELECT set_config('request.jwt.claim.sub',:'admin_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text,true) AS claims
\gset
DO $qa$
DECLARE p uuid:=current_setting('lrg.qa_carga_producto')::uuid;
        ids jsonb:=current_setting('lrg.qa_carga_ids')::jsonb;
        a uuid:=(ids->>0)::uuid; b uuid:=(ids->>1)::uuid; c uuid:=(ids->>2)::uuid;
        g record; r text;
BEGIN
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
    BEGIN PERFORM public.iniciar_carga_imagen_producto_admin(p,a,NULL,NULL,repeat('0',32));
    RAISE EXCEPTION 'FALLO version'; EXCEPTION WHEN serialization_failure THEN NULL; END;
    r:=public.iniciar_carga_imagen_producto_admin(p,a,'Portada','Cover',g.version);
    IF r<>p::text||'/'||a::text||'.webp' THEN RAISE EXCEPTION 'FALLO ruta'; END IF;
    IF public.iniciar_carga_imagen_producto_admin(p,a,'Portada','Cover',g.version) IS DISTINCT FROM r THEN
        RAISE EXCEPTION 'FALLO reintento';
    END IF;
    PERFORM public.iniciar_carga_imagen_producto_admin(p,b,NULL,NULL,g.version);
    PERFORM public.iniciar_carga_imagen_producto_admin(p,c,NULL,NULL,g.version);
    BEGIN PERFORM public.iniciar_carga_imagen_producto_admin(p,a,'Otro','Cover',g.version);
    RAISE EXCEPTION 'FALLO reutilizacion'; EXCEPTION WHEN check_violation THEN NULL; END;
    BEGIN PERFORM public.finalizar_carga_imagen_producto_admin(p,a);
    RAISE EXCEPTION 'FALLO alta sin archivo'; EXCEPTION WHEN check_violation THEN NULL; END;
    BEGIN PERFORM public.preparar_limpieza_carga_admin(p,b);
    RAISE EXCEPTION 'FALLO limpieza prematura'; EXCEPTION WHEN check_violation THEN NULL; END;
    IF EXISTS(SELECT 1 FROM public.listar_cargas_limpieza_admin(p,20,0)) THEN
        RAISE EXCEPTION 'FALLO carga reciente elegible';
    END IF;
    RAISE NOTICE 'OK: Intenciones creadas antes de Storage, ventana activa protegida, reintento seguro';
END;
$qa$;
RESET ROLE;
SELECT 'LRG_QA_UPLOAD';
-- LRG_STORAGE_PHASE
SET LOCAL ROLE authenticated;
DO $qa$
DECLARE p uuid:=current_setting('lrg.qa_carga_producto')::uuid;
        ids jsonb:=current_setting('lrg.qa_carga_ids')::jsonb;
        a uuid:=(ids->>0)::uuid; b uuid:=(ids->>1)::uuid; g record; im uuid;
BEGIN
    im:=public.finalizar_carga_imagen_producto_admin(p,a);
    IF public.finalizar_carga_imagen_producto_admin(p,a) IS DISTINCT FROM im THEN RAISE EXCEPTION 'FALLO idempotencia'; END IF;
    PERFORM set_config('lrg.qa_carga_im',im::text,true);
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
    IF jsonb_array_length(g.imagenes)<>1 OR g.imagenes->0->>'id' IS DISTINCT FROM im::text THEN
        RAISE EXCEPTION 'FALLO galeria';
    END IF;
    BEGIN PERFORM public.finalizar_carga_imagen_producto_admin(p,b);
    RAISE EXCEPTION 'FALLO carga con version antigua'; EXCEPTION WHEN serialization_failure THEN NULL; END;
    BEGIN PERFORM public.preparar_limpieza_carga_admin(p,a);
    RAISE EXCEPTION 'FALLO limpiar foto vinculada'; EXCEPTION WHEN check_violation THEN NULL; END;
    RAISE NOTICE 'OK: Alta y vinculacion atomicas, version obsoleta y foto vinculada protegidas';
END;
$qa$;
RESET ROLE;

-- Solo fixtures temporales: simular el paso de 30 minutos sin esperar.
UPDATE public.cargas_imagenes_producto
SET fecha_inicio=clock_timestamp()-interval '31 minutes',vence=clock_timestamp()-interval '1 minute'
WHERE producto_id=:'qa_producto'::uuid AND estado='pendiente';
-- La limpieza debe seguir disponible incluso en productos archivados.
UPDATE public.productos SET estado='archivado' WHERE id=:'qa_producto'::uuid;
SET LOCAL ROLE authenticated;
DO $qa$
DECLARE p uuid:=current_setting('lrg.qa_carga_producto')::uuid;
        ids jsonb:=current_setting('lrg.qa_carga_ids')::jsonb;
        b uuid:=(ids->>1)::uuid; c uuid:=(ids->>2)::uuid; d uuid:=(ids->>3)::uuid; x record;
BEGIN
    IF (SELECT count(*) FROM public.listar_cargas_limpieza_admin(p,20,0))<>2 THEN
        RAISE EXCEPTION 'FALLO cola';
    END IF;
    IF (SELECT total_pendientes FROM public.listar_cargas_limpieza_admin(p,1,1))<>2 THEN
        RAISE EXCEPTION 'FALLO paginacion';
    END IF;
    BEGIN PERFORM public.preparar_limpieza_carga_admin(p,d);
    RAISE EXCEPTION 'FALLO objeto sin registro'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    SELECT * INTO STRICT x FROM public.preparar_limpieza_carga_admin(p,b);
    IF x.ruta<>p::text||'/'||b::text||'.webp' OR x.archivo_existe IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'FALLO preparar archivo';
    END IF;
    BEGIN PERFORM public.confirmar_limpieza_carga_admin(p,b);
    RAISE EXCEPTION 'FALLO confirmar existente'; EXCEPTION WHEN check_violation THEN NULL; END;
    PERFORM public.preparar_limpieza_carga_admin(p,b);
    SELECT * INTO STRICT x FROM public.preparar_limpieza_carga_admin(p,c);
    IF x.archivo_existe IS DISTINCT FROM false THEN RAISE EXCEPTION 'FALLO ausencia'; END IF;
    PERFORM public.confirmar_limpieza_carga_admin(p,c);
    RAISE NOTICE 'OK: Descarte duradero, carga sin objeto confirmada, objeto antiguo ajeno intacto';
END;
$qa$;
RESET ROLE;
SELECT 'LRG_QA_REMOVE_AND_LATE';
-- LRG_STORAGE_PHASE
SET LOCAL ROLE authenticated;
DO $qa$
DECLARE p uuid:=current_setting('lrg.qa_carga_producto')::uuid;
        ids jsonb:=current_setting('lrg.qa_carga_ids')::jsonb;
        b uuid:=(ids->>1)::uuid; c uuid:=(ids->>2)::uuid; x record;
BEGIN
    PERFORM public.confirmar_limpieza_carga_admin(p,b);
    PERFORM public.confirmar_limpieza_carga_admin(p,b);
    IF (SELECT count(*) FROM public.listar_cargas_limpieza_admin(p,20,0))<>1
       OR (SELECT carga_id FROM public.listar_cargas_limpieza_admin(p,20,0)) IS DISTINCT FROM c THEN
        RAISE EXCEPTION 'FALLO carga tardia no detectada';
    END IF;
    SELECT * INTO STRICT x FROM public.preparar_limpieza_carga_admin(p,c);
    IF NOT x.archivo_existe THEN RAISE EXCEPTION 'FALLO reapertura'; END IF;
    RAISE NOTICE 'OK: Eliminacion comprobada y llegada tardia detectada';
END;
$qa$;
RESET ROLE;
SELECT 'LRG_QA_REMOVE_LATE';
-- LRG_STORAGE_PHASE
SET LOCAL ROLE authenticated;
DO $qa$
DECLARE p uuid:=current_setting('lrg.qa_carga_producto')::uuid;
        ids jsonb:=current_setting('lrg.qa_carga_ids')::jsonb;
        c uuid:=(ids->>2)::uuid;
BEGIN
    PERFORM public.confirmar_limpieza_carga_admin(p,c);
    IF EXISTS(SELECT 1 FROM public.listar_cargas_limpieza_admin(p,20,0)) THEN RAISE EXCEPTION 'FALLO cola no vacia'; END IF;
END;
$qa$;
RESET ROLE;
UPDATE public.productos SET estado='borrador' WHERE id=:'qa_producto'::uuid;
DO $qa$
DECLARE p uuid:=current_setting('lrg.qa_carga_producto')::uuid;
        ids jsonb:=current_setting('lrg.qa_carga_ids')::jsonb;
        b uuid:=(ids->>1)::uuid; c uuid:=(ids->>2)::uuid;
BEGIN
    BEGIN
        INSERT INTO public.imagenes_producto(producto_id,ruta,orden) VALUES(p,p::text||'/'||b::text||'.webp',1);
        RAISE EXCEPTION 'FALLO ruta descartada reutilizada';
    EXCEPTION WHEN check_violation THEN NULL; END;
    IF (SELECT count(*) FROM public.cargas_imagenes_producto x WHERE x.producto_id=p AND x.estado='vinculada')<>1
       OR (SELECT count(*) FROM public.cargas_imagenes_producto x WHERE x.producto_id=p AND x.estado='descartada' AND x.fecha_limpieza IS NOT NULL)<>2
       OR (SELECT count(*) FROM public.imagenes_producto im WHERE im.producto_id=p)<>1
       OR (SELECT count(*) FROM public.auditoria_administrativa au WHERE au.recurso_id=p AND au.accion='iniciar_carga_imagen_producto')<>3
       OR (SELECT count(*) FROM public.auditoria_administrativa au WHERE au.recurso_id=p AND au.accion='descartar_carga_imagen_producto')<>2
       OR (SELECT count(*) FROM public.auditoria_administrativa au WHERE au.recurso_id=p AND au.accion='confirmar_limpieza_carga_imagen')<>3
       OR (SELECT count(*) FROM public.auditoria_administrativa au WHERE au.recurso_id=p AND au.accion='reabrir_limpieza_carga_imagen')<>1 THEN
        RAISE EXCEPTION 'FALLO historial';
    END IF;
    RAISE NOTICE 'OK: Rutas bloqueadas permanentemente, auditoria sin duplicados';
END;
$qa$;
UPDATE public.administradores_panel SET activo=false WHERE usuario_id=:'admin_id'::uuid;
SET LOCAL ROLE authenticated;
DO $qa$
BEGIN
    BEGIN PERFORM public.listar_cargas_limpieza_admin(current_setting('lrg.qa_carga_producto')::uuid,20,0);
    RAISE EXCEPTION 'FALLO administrador desactivado'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END;
$qa$;
RESET ROLE;
ROLLBACK;
SELECT md5(jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.productos p),
    (SELECT jsonb_agg(to_jsonb(v) ORDER BY v.id) FROM public.variantes_producto v),
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.variante_id) FROM public.inventario i),
    (SELECT jsonb_agg(to_jsonb(im) ORDER BY im.id) FROM public.imagenes_producto im),
    (SELECT jsonb_agg(to_jsonb(b) ORDER BY b.imagen_id) FROM public.bajas_imagenes_producto b),
    (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.id) FROM public.cargas_imagenes_producto c),
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.pedidos p),
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.id) FROM public.pedido_items i),
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.pagos p),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM public.auditoria_administrativa a),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.usuario_id) FROM public.administradores_panel a)
)::text)=:'huella_original' AS huella_correcta
\gset
\if :huella_correcta
  \echo OK: Huella original de catalogo, imagenes, bajas, stock, pedidos, pagos y auditoria conservada
\else
  DO $$ BEGIN RAISE EXCEPTION 'FALLO: Huella original diferente'; END $$;
\endif
\echo OK: TODAS LAS PRUEBAS SQL DE CARGAS SUPERADAS
