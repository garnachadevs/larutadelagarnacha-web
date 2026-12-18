\set ON_ERROR_STOP on
-- Runner versionado: scripts/qa-admin-mfa-recovery.mjs --storage-regression.
\if :{?qa_admin_id}
\else
  \echo ERROR: Falta identidad temporal MFA
  \quit 1
\endif
-- Ejecutar exclusivamente mediante qa-storage-gallery.mjs.
-- Los nueve objetos se cargan antes de esta transaccion usando Storage API.
\if :{?qa_producto}
\else
  \echo ERROR: Falta el identificador temporal; utilizar el script Node.
  \quit 1
\endif
\if :{?qa_rutas}
\else
  \echo ERROR: Faltan las rutas temporales; utilizar el script Node.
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
WHERE NOT EXISTS (SELECT 1 FROM public.administradores_panel a WHERE a.usuario_id=p.id AND a.activo)
ORDER BY p.id LIMIT 1
\gset
SELECT set_config('lrg.qa_galeria_producto',:'qa_producto',true) AS producto,
       set_config('lrg.qa_galeria_rutas',:'qa_rutas',true) AS rutas
\gset

DO $test$
DECLARE f text; r text; p uuid:=current_setting('lrg.qa_galeria_producto')::uuid;
    rutas jsonb:=current_setting('lrg.qa_galeria_rutas')::jsonb;
BEGIN
    IF jsonb_array_length(rutas)<>9 OR
       (SELECT count(DISTINCT x.ruta) FROM jsonb_array_elements_text(rutas) x(ruta))<>9
       OR EXISTS(SELECT 1 FROM jsonb_array_elements_text(rutas) x(ruta)
                 WHERE split_part(x.ruta,'/',1)<>p::text)
       OR EXISTS(SELECT 1 FROM public.productos WHERE id=p) THEN
        RAISE EXCEPTION 'FALLO: Fixture invalido';
    END IF;
    IF (SELECT count(*) FROM storage.objects o WHERE o.bucket_id='productos'
        AND o.name IN (SELECT jsonb_array_elements_text(rutas)))<>9 THEN
        RAISE EXCEPTION 'FALLO: Faltan objetos fisicos de prueba';
    END IF;
    FOREACH f IN ARRAY ARRAY[
        'public.obtener_imagenes_producto_admin(uuid)',
        'public.registrar_imagen_producto_admin(uuid,text,text,text,text)',
        'public.reordenar_imagenes_producto_admin(uuid,uuid[],text)'
    ] LOOP
        FOREACH r IN ARRAY ARRAY['anon','service_role'] LOOP
            IF has_function_privilege(r,f,'EXECUTE') THEN
                RAISE EXCEPTION 'FALLO: Permiso % para %',r,f;
            END IF;
        END LOOP;
        IF NOT has_function_privilege('authenticated',f,'EXECUTE') THEN
            RAISE EXCEPTION 'FALLO: Permiso de autenticados';
        END IF;
    END LOOP;
    FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP
        IF has_any_column_privilege(r,'public.imagenes_producto','INSERT')
           OR has_any_column_privilege(r,'public.imagenes_producto','UPDATE')
           OR has_table_privilege(r,'public.imagenes_producto','DELETE') THEN
            RAISE EXCEPTION 'FALLO: Escritura directa de %',r;
        END IF;
    END LOOP;
    RAISE NOTICE 'OK: Permisos administrativos y nueve objetos reales verificados';
END;
$test$;

-- Identificador preseleccionado para que los objetos ya cargados pertenezcan
-- a este fixture. No se cambia ningun producto existente.
INSERT INTO public.productos(id,slug,nombre_es,categoria,estado)
VALUES(:'qa_producto'::uuid,'qa-galeria-'||:'qa_producto','Producto temporal galeria','merch','borrador');

SET LOCAL ROLE anon;
DO $test$
BEGIN
    BEGIN
        PERFORM public.obtener_imagenes_producto_admin(current_setting('lrg.qa_galeria_producto')::uuid);
        RAISE EXCEPTION 'FALLO: Anonimo consulta galeria privada';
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
DECLARE p uuid:=current_setting('lrg.qa_galeria_producto')::uuid;
    rutas jsonb:=current_setting('lrg.qa_galeria_rutas')::jsonb;
BEGIN
    BEGIN
        PERFORM public.obtener_imagenes_producto_admin(p);
        RAISE EXCEPTION 'FALLO: Cliente consulta';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        PERFORM public.registrar_imagen_producto_admin(p,rutas->>0,NULL,NULL,repeat('0',32));
        RAISE EXCEPTION 'FALLO: Cliente registra';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        PERFORM public.reordenar_imagenes_producto_admin(p,ARRAY[]::uuid[],repeat('0',32));
        RAISE EXCEPTION 'FALLO: Cliente reordena';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    RAISE NOTICE 'OK: Cliente normal bloqueado';
END;
$test$;

SELECT set_config('request.jwt.claim.sub',:'admin_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text,true) AS claims
\gset
DO $test$
DECLARE p uuid:=current_setting('lrg.qa_galeria_producto')::uuid;
    rutas jsonb:=current_setting('lrg.qa_galeria_rutas')::jsonb;
    g record; v0 text; a uuid; b uuid; ids uuid[];
    k integer;
BEGIN
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
    IF g.estado<>'borrador' OR g.imagenes<>'[]'::jsonb THEN
        RAISE EXCEPTION 'FALLO: Galeria inicial';
    END IF;
    v0:=g.version;
    BEGIN
        PERFORM public.registrar_imagen_producto_admin(p,'https://example.com/foto.webp',NULL,NULL,v0);
        RAISE EXCEPTION 'FALLO: URL arbitraria aceptada';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN
        PERFORM public.registrar_imagen_producto_admin(p,gen_random_uuid()::text||'/'||gen_random_uuid()::text||'.webp',NULL,NULL,v0);
        RAISE EXCEPTION 'FALLO: Ruta de otro producto';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN
        PERFORM public.registrar_imagen_producto_admin(p,p::text||'/'||gen_random_uuid()::text||'.webp',NULL,NULL,v0);
        RAISE EXCEPTION 'FALLO: Imagen inexistente aceptada';
    EXCEPTION WHEN check_violation THEN NULL; END;
    BEGIN
        PERFORM public.registrar_imagen_producto_admin(p,rutas->>0,repeat('x',201),NULL,v0);
        RAISE EXCEPTION 'FALLO: Texto alternativo demasiado largo';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    RAISE NOTICE 'OK: URLs, rutas ajenas, archivos inexistentes y textos invalidos rechazados';

    a:=public.registrar_imagen_producto_admin(p,rutas->>0,'  Portada  ','Cover',v0);
    IF public.registrar_imagen_producto_admin(p,rutas->>0,'Portada','Cover',v0) IS DISTINCT FROM a THEN
        RAISE EXCEPTION 'FALLO: Reintento de alta';
    END IF;
    BEGIN
        PERFORM public.registrar_imagen_producto_admin(p,rutas->>0,'Diferente','Cover',v0);
        RAISE EXCEPTION 'FALLO: Ruta duplicada con texto diferente';
    EXCEPTION WHEN check_violation THEN NULL; END;
    BEGIN
        PERFORM public.registrar_imagen_producto_admin(p,rutas->>1,NULL,NULL,v0);
        RAISE EXCEPTION 'FALLO: Version anterior aceptada';
    EXCEPTION WHEN serialization_failure THEN NULL; END;
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
    IF g.imagenes->0->>'alt_es' IS DISTINCT FROM 'Portada'
        OR g.imagenes->0->>'orden' IS DISTINCT FROM '0' THEN
        RAISE EXCEPTION 'FALLO: Portada o texto guardado';
    END IF;
    b:=public.registrar_imagen_producto_admin(p,rutas->>1,NULL,NULL,g.version);
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
    IF jsonb_array_length(g.imagenes)<>2
       OR g.imagenes->1->>'id' IS DISTINCT FROM b::text THEN
        RAISE EXCEPTION 'FALLO: Orden de alta';
    END IF;
    RAISE NOTICE 'OK: Alta real, portada, textos, reintentos y version protegidos';

    BEGIN
        PERFORM public.reordenar_imagenes_producto_admin(p,ARRAY[a,a],g.version);
        RAISE EXCEPTION 'FALLO: Imagen duplicada';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN
        PERFORM public.reordenar_imagenes_producto_admin(p,ARRAY[a],g.version);
        RAISE EXCEPTION 'FALLO: Imagen omitida';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN
        PERFORM public.reordenar_imagenes_producto_admin(p,ARRAY[a,gen_random_uuid()],g.version);
        RAISE EXCEPTION 'FALLO: Imagen ajena';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    PERFORM public.reordenar_imagenes_producto_admin(p,ARRAY[b,a],g.version);
    BEGIN
        PERFORM public.reordenar_imagenes_producto_admin(p,ARRAY[a,b],g.version);
        RAISE EXCEPTION 'FALLO: Reordenamiento obsoleto';
    EXCEPTION WHEN serialization_failure THEN NULL; END;
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
    IF g.imagenes->0->>'id' IS DISTINCT FROM b::text
       OR g.imagenes->1->>'id' IS DISTINCT FROM a::text THEN
        RAISE EXCEPTION 'FALLO: Nueva portada incorrecta';
    END IF;
    PERFORM public.reordenar_imagenes_producto_admin(p,ARRAY[b,a],g.version);
    RAISE NOTICE 'OK: Reordenamiento completo y cambio de portada sin duplicados';

    FOR k IN 2..7 LOOP
        SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
        PERFORM public.registrar_imagen_producto_admin(p,rutas->>k,NULL,NULL,g.version);
    END LOOP;
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
    IF jsonb_array_length(g.imagenes)<>8 THEN RAISE EXCEPTION 'FALLO: Limite'; END IF;
    BEGIN
        PERFORM public.registrar_imagen_producto_admin(p,rutas->>8,NULL,NULL,g.version);
        RAISE EXCEPTION 'FALLO: Novena imagen aceptada';
    EXCEPTION WHEN check_violation THEN NULL; END;
    RAISE NOTICE 'OK: Limite de ocho imagenes';
END;
$test$;
RESET ROLE;

SET LOCAL ROLE anon;
DO $test$
BEGIN
    IF EXISTS(SELECT 1 FROM public.imagenes_producto
        WHERE producto_id=current_setting('lrg.qa_galeria_producto')::uuid) THEN
        RAISE EXCEPTION 'FALLO: Imagenes de borrador visibles en catalogo';
    END IF;
    RAISE NOTICE 'OK: RLS oculta metadatos de borrador';
END;
$test$;
RESET ROLE;

-- Cambio temporal del estado del fixture para comprobar RLS y edicion de
-- galeria publicada sin preparar variantes ni tocar inventario.
UPDATE public.productos SET estado='publicado' WHERE id=:'qa_producto'::uuid;
SET LOCAL ROLE anon;
DO $test$
BEGIN
    IF (SELECT count(*) FROM public.imagenes_producto
        WHERE producto_id=current_setting('lrg.qa_galeria_producto')::uuid)<>8 THEN
        RAISE EXCEPTION 'FALLO: Galeria publicada no visible';
    END IF;
    RAISE NOTICE 'OK: Galeria publicada visible para catalogo';
END;
$test$;
RESET ROLE;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE p uuid:=current_setting('lrg.qa_galeria_producto')::uuid;
    g record; ids uuid[];
BEGIN
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
    SELECT array_agg((v.imagen->>'id')::uuid ORDER BY v.pos DESC) INTO ids
    FROM jsonb_array_elements(g.imagenes) WITH ORDINALITY v(imagen,pos);
    PERFORM public.reordenar_imagenes_producto_admin(p,ids,g.version);
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
    IF g.estado<>'publicado' OR g.imagenes->0->>'id' IS DISTINCT FROM ids[1]::text THEN
        RAISE EXCEPTION 'FALLO: Portada publicada';
    END IF;
    RAISE NOTICE 'OK: Portada publicada editable sin modificar la ficha';
END;
$test$;
RESET ROLE;
UPDATE public.productos SET estado='archivado' WHERE id=:'qa_producto'::uuid;
SET LOCAL ROLE authenticated;
DO $test$
DECLARE p uuid:=current_setting('lrg.qa_galeria_producto')::uuid;
    rutas jsonb:=current_setting('lrg.qa_galeria_rutas')::jsonb;
    g record; ids uuid[];
BEGIN
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
    SELECT array_agg((v.imagen->>'id')::uuid ORDER BY v.pos) INTO ids
    FROM jsonb_array_elements(g.imagenes) WITH ORDINALITY v(imagen,pos);
    BEGIN
        PERFORM public.registrar_imagen_producto_admin(p,rutas->>8,NULL,NULL,g.version);
        RAISE EXCEPTION 'FALLO: Alta en archivado';
    EXCEPTION WHEN check_violation THEN NULL; END;
    BEGIN
        PERFORM public.reordenar_imagenes_producto_admin(p,ids,g.version);
        RAISE EXCEPTION 'FALLO: Reordenamiento en archivado';
    EXCEPTION WHEN check_violation THEN NULL; END;
    RAISE NOTICE 'OK: Archivado protegido';
END;
$test$;
RESET ROLE;

DO $test$
DECLARE p uuid:=current_setting('lrg.qa_galeria_producto')::uuid;
BEGIN
    IF (SELECT count(*) FROM public.auditoria_administrativa a
        WHERE a.recurso_id=p AND a.accion='registrar_imagen_producto')<>8
       OR (SELECT count(*) FROM public.auditoria_administrativa a
        WHERE a.recurso_id=p AND a.accion='reordenar_imagenes_producto')<>2
       OR EXISTS(SELECT 1 FROM public.variantes_producto WHERE producto_id=p) THEN
        RAISE EXCEPTION 'FALLO: Auditoria duplicada o cambios ajenos';
    END IF;
    RAISE NOTICE 'OK: Auditoria atomica y sin duplicados';
END;
$test$;

UPDATE public.administradores_panel SET activo=false WHERE usuario_id=:'admin_id'::uuid;
SET LOCAL ROLE authenticated;
DO $test$
BEGIN
    BEGIN
        PERFORM public.obtener_imagenes_producto_admin(current_setting('lrg.qa_galeria_producto')::uuid);
        RAISE EXCEPTION 'FALLO: Administrador desactivado';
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
    (SELECT jsonb_agg(to_jsonb(im) ORDER BY im.id) FROM public.imagenes_producto im),
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.pedidos p),
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.id) FROM public.pedido_items i),
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.pagos p),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM public.auditoria_administrativa a),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.usuario_id) FROM public.administradores_panel a)
)::text)=:'huella_original' AS huella_correcta
\gset
\if :huella_correcta
    \echo OK: Huella original de productos, inventario, imagenes, pedidos, pagos y auditoria conservada
\else
    DO $$ BEGIN RAISE EXCEPTION 'FALLO: Huella original diferente'; END $$;
\endif
\echo OK: TODAS LAS PRUEBAS SQL DE GALERIA SUPERADAS
