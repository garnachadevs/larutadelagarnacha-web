\set ON_ERROR_STOP on
-- Runner versionado: scripts/qa-admin-mfa-recovery.mjs --storage-regression.
\if :{?qa_admin_id}
\else
  \echo ERROR: Falta identidad temporal MFA
  \quit 1
\endif
-- Ejecutar solo mediante qa-storage-removal.mjs. El runner
-- mantiene esta transaccion abierta mientras elimina un archivo real de QA.
\if :{?qa_producto}
\else
  \echo ERROR: Usar el runner local de retirada.
  \quit 1
\endif
\if :{?qa_rutas}
\else
  \echo ERROR: Faltan objetos fisicos de QA.
  \quit 1
\endif

BEGIN ISOLATION LEVEL READ COMMITTED;
SET LOCAL statement_timeout='20s';
SET LOCAL lock_timeout='5s';
SET LOCAL idle_in_transaction_session_timeout='60s';

SELECT md5(jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.productos p),
    (SELECT jsonb_agg(to_jsonb(v) ORDER BY v.id) FROM public.variantes_producto v),
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.variante_id) FROM public.inventario i),
    (SELECT jsonb_agg(to_jsonb(im) ORDER BY im.id) FROM public.imagenes_producto im),
    (SELECT jsonb_agg(to_jsonb(b) ORDER BY b.imagen_id) FROM public.bajas_imagenes_producto b),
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
SELECT set_config('lrg.qa_baja_producto',:'qa_producto',true) AS producto,
       set_config('lrg.qa_baja_rutas',:'qa_rutas',true) AS rutas,
       set_config('lrg.qa_baja_otro',gen_random_uuid()::text,true) AS otro
\gset

DO $test$
DECLARE f text; r text;
    p uuid:=current_setting('lrg.qa_baja_producto')::uuid;
    rutas jsonb:=current_setting('lrg.qa_baja_rutas')::jsonb;
BEGIN
    IF jsonb_array_length(rutas)<>2 OR
       (SELECT count(DISTINCT x.ruta) FROM jsonb_array_elements_text(rutas) x(ruta))<>2
       OR EXISTS(SELECT 1 FROM jsonb_array_elements_text(rutas) x(ruta)
                 WHERE split_part(x.ruta,'/',1)<>p::text)
       OR EXISTS(SELECT 1 FROM public.productos WHERE id=p)
       OR (SELECT count(*) FROM storage.objects o WHERE o.bucket_id='productos'
           AND o.name IN (SELECT jsonb_array_elements_text(rutas)))<>2 THEN
        RAISE EXCEPTION 'FALLO: Fixture invalido';
    END IF;
    FOREACH f IN ARRAY ARRAY[
        'public.retirar_imagen_producto_admin(uuid,uuid,text)',
        'public.obtener_baja_imagen_producto_admin(uuid,uuid)',
        'public.listar_bajas_imagenes_producto_admin(uuid,integer,integer)',
        'public.confirmar_limpieza_imagen_producto_admin(uuid,uuid)'
    ] LOOP
        FOREACH r IN ARRAY ARRAY['anon','service_role'] LOOP
            IF has_function_privilege(r,f,'EXECUTE') THEN RAISE EXCEPTION 'FALLO: Permiso % en %',r,f; END IF;
        END LOOP;
        IF NOT has_function_privilege('authenticated',f,'EXECUTE') THEN
            RAISE EXCEPTION 'FALLO: Permiso RPC faltante';
        END IF;
    END LOOP;
    IF NOT EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
        WHERE n.nspname='public' AND c.relname='bajas_imagenes_producto' AND c.relrowsecurity) THEN
        RAISE EXCEPTION 'FALLO: RLS faltante';
    END IF;
    FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
        IF has_table_privilege(r,'public.bajas_imagenes_producto','SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
           OR has_any_column_privilege(r,'public.bajas_imagenes_producto','SELECT,INSERT,UPDATE')
           OR has_any_column_privilege(r,'public.imagenes_producto','INSERT,UPDATE')
           OR has_table_privilege(r,'public.imagenes_producto','DELETE,TRUNCATE') THEN
            RAISE EXCEPTION 'FALLO: Acceso directo de %',r;
        END IF;
    END LOOP;
    RAISE NOTICE 'OK: Historial privado, RLS y permisos restringidos';
END;
$test$;

INSERT INTO public.productos(id,slug,nombre_es,categoria,estado)
VALUES (:'qa_producto'::uuid,'qa-retiro-'||:'qa_producto','QA retirada','merch','borrador'),
(current_setting('lrg.qa_baja_otro')::uuid,'qa-retiro-otro-'||current_setting('lrg.qa_baja_otro'),'QA otro producto','merch','borrador');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',:'cliente_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'cliente_id','role','authenticated')::text,true) AS claims
\gset
DO $test$
DECLARE p uuid:=current_setting('lrg.qa_baja_producto')::uuid; i uuid:=gen_random_uuid();
BEGIN
    BEGIN
        PERFORM public.retirar_imagen_producto_admin(p,i,repeat('0',32));
        RAISE EXCEPTION 'FALLO: Cliente retira';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        PERFORM public.obtener_baja_imagen_producto_admin(p,i);
        RAISE EXCEPTION 'FALLO: Cliente consulta retirada';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        PERFORM public.listar_bajas_imagenes_producto_admin(p,20,0);
        RAISE EXCEPTION 'FALLO: Cliente lista pendientes';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        PERFORM public.confirmar_limpieza_imagen_producto_admin(p,i);
        RAISE EXCEPTION 'FALLO: Cliente confirma limpieza';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    RAISE NOTICE 'OK: Cliente normal bloqueado de las cuatro RPC';
END;
$test$;

SELECT set_config('request.jwt.claim.sub',:'admin_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text,true) AS claims
\gset
DO $test$
DECLARE p uuid:=current_setting('lrg.qa_baja_producto')::uuid;
    rutas jsonb:=current_setting('lrg.qa_baja_rutas')::jsonb;
    g record; a uuid; b uuid; v0 text;
BEGIN
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
    v0:=g.version;
    a:=public.registrar_imagen_producto_admin(p,rutas->>0,'Primera portada','First cover',g.version);
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
    b:=public.registrar_imagen_producto_admin(p,rutas->>1,'Segunda','Second',g.version);
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
    PERFORM set_config('lrg.qa_baja_a',a::text,true);
    PERFORM set_config('lrg.qa_baja_b',b::text,true);
    BEGIN
        PERFORM public.retirar_imagen_producto_admin(p,a,v0);
        RAISE EXCEPTION 'FALLO: Retirada obsoleta aceptada';
    EXCEPTION WHEN serialization_failure THEN NULL; END;
    BEGIN
        PERFORM public.retirar_imagen_producto_admin(p,gen_random_uuid(),g.version);
        RAISE EXCEPTION 'FALLO: Imagen ajena aceptada';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN
        PERFORM public.confirmar_limpieza_imagen_producto_admin(p,a);
        RAISE EXCEPTION 'FALLO: Limpieza sin retirada';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    BEGIN
        PERFORM public.listar_bajas_imagenes_producto_admin(p,101,0);
        RAISE EXCEPTION 'FALLO: Limite de pagina';
    EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
    RAISE NOTICE 'OK: Imagenes fisicas vinculadas y version, identidad y paginacion validadas';
END;
$test$;
RESET ROLE;

-- Simular exclusivamente dentro de la prueba una referencia antigua compartida.
DO $test$
DECLARE p uuid:=current_setting('lrg.qa_baja_producto')::uuid;
    otro uuid:=current_setting('lrg.qa_baja_otro')::uuid;
    rutas jsonb:=current_setting('lrg.qa_baja_rutas')::jsonb;
BEGIN
    BEGIN
        INSERT INTO public.imagenes_producto(producto_id,ruta,orden)
        VALUES(otro,rutas->>0,0);
        PERFORM set_config('lrg.qa_baja_compartida','true',true);
    EXCEPTION WHEN unique_violation THEN
        -- Si el esquema ya impide compartir rutas globalmente, probar
        -- una referencia no canonica independiente.
        INSERT INTO public.imagenes_producto(producto_id,ruta,orden)
        VALUES(otro,p::text||'/'||gen_random_uuid()::text||'.webp',0);
        PERFORM set_config('lrg.qa_baja_compartida','false',true);
    END;
END;
$test$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE p uuid:=current_setting('lrg.qa_baja_producto')::uuid;
    a uuid:=current_setting('lrg.qa_baja_a')::uuid; g record; otro record;
BEGIN
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
    IF current_setting('lrg.qa_baja_compartida')='true' THEN
        BEGIN
            PERFORM public.retirar_imagen_producto_admin(p,a,g.version);
            RAISE EXCEPTION 'FALLO: Ruta compartida retirada';
        EXCEPTION WHEN check_violation THEN NULL; END;
    END IF;
    SELECT * INTO STRICT otro FROM public.obtener_imagenes_producto_admin(current_setting('lrg.qa_baja_otro')::uuid);
    BEGIN
        PERFORM public.retirar_imagen_producto_admin(otro.id,(otro.imagenes->0->>'id')::uuid,otro.version);
        RAISE EXCEPTION 'FALLO: Ruta de otro producto retirada';
    EXCEPTION WHEN check_violation THEN NULL; END;
    RAISE NOTICE 'OK: Las rutas antiguas o compartidas quedan protegidas';
END;
$test$;
RESET ROLE;
DELETE FROM public.imagenes_producto WHERE producto_id=current_setting('lrg.qa_baja_otro')::uuid;

UPDATE public.productos SET estado='archivado' WHERE id=:'qa_producto'::uuid;
SET LOCAL ROLE authenticated;
DO $test$
DECLARE g record;
BEGIN
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(current_setting('lrg.qa_baja_producto')::uuid);
    BEGIN
        PERFORM public.retirar_imagen_producto_admin(g.id,current_setting('lrg.qa_baja_a')::uuid,g.version);
        RAISE EXCEPTION 'FALLO: Retirada nueva de archivado';
    EXCEPTION WHEN check_violation THEN NULL; END;
    RAISE NOTICE 'OK: Archivado protegido de nuevas retiradas';
END;
$test$;
RESET ROLE;
UPDATE public.productos SET estado='publicado' WHERE id=:'qa_producto'::uuid;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE p uuid:=current_setting('lrg.qa_baja_producto')::uuid;
    a uuid:=current_setting('lrg.qa_baja_a')::uuid;
    b uuid:=current_setting('lrg.qa_baja_b')::uuid;
    rutas jsonb:=current_setting('lrg.qa_baja_rutas')::jsonb;
    g record; baja record; v0 text;
BEGIN
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
    v0:=g.version;
    IF public.retirar_imagen_producto_admin(p,a,v0) IS DISTINCT FROM a THEN
        RAISE EXCEPTION 'FALLO: Retirada';
    END IF;
    IF public.retirar_imagen_producto_admin(p,a,v0) IS DISTINCT FROM a THEN
        RAISE EXCEPTION 'FALLO: Reintento de retirada';
    END IF;
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
    IF jsonb_array_length(g.imagenes)<>1 OR g.imagenes->0->>'id' IS DISTINCT FROM b::text
       OR g.imagenes->0->>'orden' IS DISTINCT FROM '0' OR g.version=v0 OR g.estado<>'publicado' THEN
        RAISE EXCEPTION 'FALLO: Portada sustituta o version';
    END IF;
    SELECT * INTO STRICT baja FROM public.obtener_baja_imagen_producto_admin(p,a);
    IF baja.ruta IS DISTINCT FROM rutas->>0 OR NOT baja.pendiente OR NOT baja.archivo_existe
       OR baja.fecha_limpieza IS NOT NULL THEN
        RAISE EXCEPTION 'FALLO: Retirada no registrada o archivo tocado prematuramente';
    END IF;
    BEGIN
        PERFORM public.confirmar_limpieza_imagen_producto_admin(p,a);
        RAISE EXCEPTION 'FALLO: Limpieza aceptada con objeto existente';
    EXCEPTION WHEN check_violation THEN NULL; END;
    BEGIN
        PERFORM public.registrar_imagen_producto_admin(p,rutas->>0,NULL,NULL,g.version);
        RAISE EXCEPTION 'FALLO: Ruta retirada reutilizada';
    EXCEPTION WHEN check_violation THEN NULL; END;
    RAISE NOTICE 'OK: Retirada atomica, portada siguiente, no reutilizacion y reintento sin duplicados';
END;
$test$;
RESET ROLE;
SET LOCAL ROLE anon;
DO $test$
BEGIN
    IF EXISTS(SELECT 1 FROM public.imagenes_producto
        WHERE id=current_setting('lrg.qa_baja_a')::uuid)
       OR NOT EXISTS(SELECT 1 FROM public.imagenes_producto
        WHERE id=current_setting('lrg.qa_baja_b')::uuid) THEN
        RAISE EXCEPTION 'FALLO: Lectura publica de galeria';
    END IF;
    RAISE NOTICE 'OK: Catalogo publico deja de mostrar solo la fotografia retirada';
END;
$test$;
RESET ROLE;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE p uuid:=current_setting('lrg.qa_baja_producto')::uuid;
    g record; a uuid:=current_setting('lrg.qa_baja_a')::uuid;
    b uuid:=current_setting('lrg.qa_baja_b')::uuid;
BEGIN
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
    PERFORM public.retirar_imagen_producto_admin(p,b,g.version);
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p);
    IF g.imagenes<>'[]'::jsonb OR g.estado<>'publicado' THEN
        RAISE EXCEPTION 'FALLO: Ultima foto no retirada o cambio de estado';
    END IF;
    IF (SELECT count(*) FROM public.listar_bajas_imagenes_producto_admin(p,20,0))<>2
       OR (SELECT count(*) FROM public.listar_bajas_imagenes_producto_admin(p,1,0))<>1
       OR (SELECT total_pendientes FROM public.listar_bajas_imagenes_producto_admin(p,1,0))<>2 THEN
        RAISE EXCEPTION 'FALLO: Cola de pendientes';
    END IF;
    RAISE NOTICE 'OK: Ultima foto retirada sin despublicar; dos limpiezas pendientes paginadas';
END;
$test$;
RESET ROLE;

-- El historial y la limpieza de una retirada previa siguen permitidos en archivado.
UPDATE public.productos SET estado='archivado' WHERE id=:'qa_producto'::uuid;

SELECT 'LRG_QA_READY_STORAGE';
-- LRG_STORAGE_PHASE

SET LOCAL ROLE authenticated;
DO $test$
DECLARE p uuid:=current_setting('lrg.qa_baja_producto')::uuid;
    a uuid:=current_setting('lrg.qa_baja_a')::uuid;
    b uuid:=current_setting('lrg.qa_baja_b')::uuid;
    baja record; otra record;
BEGIN
    SELECT * INTO STRICT baja FROM public.obtener_baja_imagen_producto_admin(p,a);
    SELECT * INTO STRICT otra FROM public.obtener_baja_imagen_producto_admin(p,b);
    IF baja.archivo_existe OR NOT baja.pendiente OR NOT otra.archivo_existe OR NOT otra.pendiente THEN
        RAISE EXCEPTION 'FALLO: Ausencia fisica selectiva no comprobada';
    END IF;
    IF public.confirmar_limpieza_imagen_producto_admin(p,a) IS DISTINCT FROM a THEN
        RAISE EXCEPTION 'FALLO: Confirmacion de limpieza';
    END IF;
    IF public.confirmar_limpieza_imagen_producto_admin(p,a) IS DISTINCT FROM a THEN
        RAISE EXCEPTION 'FALLO: Confirmacion idempotente';
    END IF;
    SELECT * INTO STRICT baja FROM public.obtener_baja_imagen_producto_admin(p,a);
    IF baja.pendiente OR baja.fecha_limpieza IS NULL OR baja.archivo_existe THEN
        RAISE EXCEPTION 'FALLO: Estado de limpieza';
    END IF;
    IF (SELECT count(*) FROM public.listar_bajas_imagenes_producto_admin(p,20,0))<>1
       OR (SELECT imagen_id FROM public.listar_bajas_imagenes_producto_admin(p,20,0)) IS DISTINCT FROM b THEN
        RAISE EXCEPTION 'FALLO: Otra retirada pendiente alterada';
    END IF;
    BEGIN
        PERFORM public.confirmar_limpieza_imagen_producto_admin(p,b);
        RAISE EXCEPTION 'FALLO: Segundo objeto confirmado sin retirar fisicamente';
    EXCEPTION WHEN check_violation THEN NULL; END;
    RAISE NOTICE 'OK: Objeto borrado mediante Storage API, confirmacion idempotente y otro pendiente conservado';
END;
$test$;
RESET ROLE;

-- Aun despues de confirmar la eliminacion, la ruta y el identificador no
-- se pueden reutilizar en la tabla del catalogo (ni por SQL privilegiado).
DO $test$
DECLARE p uuid:=current_setting('lrg.qa_baja_producto')::uuid;
    rutas jsonb:=current_setting('lrg.qa_baja_rutas')::jsonb;
    a uuid:=current_setting('lrg.qa_baja_a')::uuid;
BEGIN
    BEGIN
        INSERT INTO public.imagenes_producto(producto_id,ruta,orden) VALUES(p,rutas->>0,0);
        RAISE EXCEPTION 'FALLO: Ruta retirada reutilizable despues de confirmar';
    EXCEPTION WHEN check_violation THEN NULL; END;
    BEGIN
        INSERT INTO public.imagenes_producto(id,producto_id,ruta,orden)
        VALUES(a,p,p::text||'/'||gen_random_uuid()::text||'.webp',0);
        RAISE EXCEPTION 'FALLO: Identificador retirado reutilizado';
    EXCEPTION WHEN check_violation THEN NULL; END;
    IF (SELECT count(*) FROM public.auditoria_administrativa a1
        WHERE a1.recurso_id=p AND a1.accion='retirar_imagen_producto')<>2
       OR (SELECT count(*) FROM public.auditoria_administrativa a1
        WHERE a1.recurso_id=p AND a1.accion='confirmar_limpieza_imagen_producto')<>1
       OR NOT EXISTS(SELECT 1 FROM public.bajas_imagenes_producto b
          WHERE b.imagen_id=a AND b.alt_es='Primera portada' AND b.orden_anterior=0 AND b.actor_limpieza IS NOT NULL) THEN
        RAISE EXCEPTION 'FALLO: Historial o auditoria';
    END IF;
    RAISE NOTICE 'OK: Rutas e historial conservados; auditoria sin duplicados';
END;
$test$;

UPDATE public.administradores_panel SET activo=false WHERE usuario_id=:'admin_id'::uuid;
SET LOCAL ROLE authenticated;
DO $test$
DECLARE p uuid:=current_setting('lrg.qa_baja_producto')::uuid;
BEGIN
    BEGIN
        PERFORM public.listar_bajas_imagenes_producto_admin(p,20,0);
        RAISE EXCEPTION 'FALLO: Administrador desactivado consulta';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
        PERFORM public.confirmar_limpieza_imagen_producto_admin(p,current_setting('lrg.qa_baja_a')::uuid);
        RAISE EXCEPTION 'FALLO: Administrador desactivado confirma';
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
    (SELECT jsonb_agg(to_jsonb(b) ORDER BY b.imagen_id) FROM public.bajas_imagenes_producto b),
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
\echo OK: TODAS LAS PRUEBAS SQL DE RETIRADA SUPERADAS
