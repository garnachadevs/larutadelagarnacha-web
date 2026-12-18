\set ON_ERROR_STOP on
\if :{?qa_admin_id}
\else
  \echo ERROR: Ejecutar mediante scripts/qa-admin-mfa-recovery.mjs --regression
  \quit 1
\endif

BEGIN ISOLATION LEVEL READ COMMITTED;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '5s';

-- Conservar una huella de registros completos, no solo conteos.
SELECT md5(jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.productos p),
    (SELECT jsonb_agg(to_jsonb(v) ORDER BY v.id) FROM public.variantes_producto v),
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.variante_id) FROM public.inventario i),
    (SELECT jsonb_agg(to_jsonb(im) ORDER BY im.id) FROM public.imagenes_producto im),
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.pedidos p),
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.id) FROM public.pedido_items i),
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.pagos p),
    (SELECT jsonb_agg(to_jsonb(b) ORDER BY b.id) FROM public.boletos_tour_prueba b),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY to_jsonb(a)::text) FROM public.auditoria_administrativa a),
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

SELECT p.id AS cliente_id
FROM public.perfiles p
WHERE NOT EXISTS (
    SELECT 1 FROM public.administradores_panel a WHERE a.usuario_id=p.id AND a.activo
)
ORDER BY p.id LIMIT 1
\gset

DO $test$
DECLARE v_rol text;
BEGIN
    IF (SELECT count(*) FROM public.productos) > 97 THEN
        RAISE EXCEPTION 'Prueba local requiere hasta 97 productos';
    END IF;
    FOREACH v_rol IN ARRAY ARRAY['anon','service_role']
    LOOP
        IF has_function_privilege(v_rol,'public.listar_productos_admin(integer,integer)','EXECUTE') THEN
            RAISE EXCEPTION 'FALLO: Ejecucion permitida a %',v_rol;
        END IF;
    END LOOP;
    IF NOT has_function_privilege('authenticated','public.listar_productos_admin(integer,integer)','EXECUTE') THEN
        RAISE EXCEPTION 'FALLO: Permiso RPC para autenticados';
    END IF;
    IF EXISTS (
        SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
        WHERE n.nspname='public'
          AND c.relname IN ('productos','variantes_producto','imagenes_producto','inventario','pedido_items')
          AND NOT c.relrowsecurity
    ) THEN RAISE EXCEPTION 'FALLO: RLS deshabilitado'; END IF;
    RAISE NOTICE 'OK: Permisos de RPC y RLS correctos';
END;
$test$;

-- Fixtures nuevos y aislados: se revierten al finalizar.
SELECT gen_random_uuid() AS draft_id, gen_random_uuid() AS pub_id,
       gen_random_uuid() AS archived_id, gen_random_uuid() AS active_id,
       gen_random_uuid() AS inactive_id, gen_random_uuid() AS missing_id
\gset

INSERT INTO public.productos (id,slug,nombre_es,nombre_en,descripcion_es,descripcion_en,categoria,etiqueta_es,etiqueta_en,estado)
VALUES
    (:'draft_id', 'qa-borrador-' || :'draft_id','Borrador QA','QA draft',NULL,NULL,'merch',NULL,NULL,'borrador'),
    (:'pub_id', 'qa-publicado-' || :'pub_id','Producto QA','QA product','Descripcion QA','QA description','merch','Etiqueta QA','QA label','publicado'),
    (:'archived_id','qa-archivado-' || :'archived_id','Archivado QA',NULL,NULL,NULL,'merch',NULL,NULL,'archivado');

INSERT INTO public.variantes_producto (id,producto_id,sku,talla,color,precio_centavos,activo)
VALUES
    (:'active_id',:'pub_id','QA-' || :'active_id','M','negro',45900,true),
    (:'inactive_id',:'pub_id','QA-' || :'inactive_id','L','negro',49900,false),
    (:'missing_id',:'draft_id','QA-' || :'missing_id','unica','sin_color',29900,true);

-- Inventario sintetico solo para probar la lectura, sin checkout.
INSERT INTO public.inventario (variante_id,existencias,reservadas)
VALUES (:'active_id',12,4),(:'inactive_id',5,0)
ON CONFLICT (variante_id) DO UPDATE
SET existencias=EXCLUDED.existencias,reservadas=EXCLUDED.reservadas;

-- Si hubiera un trigger de alta de inventario, retiramos exclusivamente
-- la fila del fixture nuevo para representar un inventario no registrado.
DELETE FROM public.inventario WHERE variante_id=:'missing_id'::uuid;

INSERT INTO public.imagenes_producto (producto_id,ruta,alt_es,alt_en,orden)
VALUES
    (:'pub_id','/brand/qa-listado-segunda.webp','Segunda','Second',2),
    (:'pub_id','/brand/qa-listado-primera.webp','Primera','First',1),
    (:'draft_id','/brand/qa-listado-borrador.webp',NULL,NULL,0);

SELECT set_config('lrg.qa_product_draft', :'draft_id',true) AS draft,
       set_config('lrg.qa_product_pub', :'pub_id',true) AS pub,
       set_config('lrg.qa_product_archive', :'archived_id',true) AS archived,
       set_config('lrg.qa_product_active', :'active_id',true) AS active,
       set_config('lrg.qa_product_inactive', :'inactive_id',true) AS inactive,
       set_config('lrg.qa_product_missing', :'missing_id',true) AS missing,
       set_config('lrg.qa_product_count',(SELECT count(*)::text FROM public.productos),true) AS total
\gset

-- Los permisos publicos no deben cambiar por la nueva RPC.
SET LOCAL ROLE anon;
DO $test$
BEGIN
    BEGIN
        PERFORM public.listar_productos_admin();
        RAISE EXCEPTION 'FALLO: Anonimo autorizado';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Anonimo sin acceso administrativo';
    END;
    IF NOT EXISTS (
        SELECT 1 FROM public.productos WHERE id=current_setting('lrg.qa_product_pub')::uuid
    ) OR EXISTS (
        SELECT 1 FROM public.productos WHERE id IN (
            current_setting('lrg.qa_product_draft')::uuid,
            current_setting('lrg.qa_product_archive')::uuid
        )
    ) OR NOT EXISTS (
        SELECT 1 FROM public.variantes_producto WHERE id=current_setting('lrg.qa_product_active')::uuid
    ) OR EXISTS (
        SELECT 1 FROM public.variantes_producto WHERE id=current_setting('lrg.qa_product_inactive')::uuid
    ) OR EXISTS (
        SELECT 1 FROM public.imagenes_producto WHERE producto_id=current_setting('lrg.qa_product_draft')::uuid
    ) THEN RAISE EXCEPTION 'FALLO: Lectura publica del catalogo'; END IF;
    RAISE NOTICE 'OK: Catalogo publico conserva filtros de publicacion y variantes';
END;
$test$;
RESET ROLE;

SET LOCAL ROLE service_role;
DO $test$
BEGIN
    BEGIN
        PERFORM public.listar_productos_admin();
        RAISE EXCEPTION 'FALLO: service_role autorizado a RPC';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: RPC bloqueada para service_role';
    END;
END;
$test$;
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','',true) AS sub,
       set_config('request.jwt.claims','{}',true) AS claims
\gset
DO $test$
BEGIN
    BEGIN
        PERFORM public.listar_productos_admin();
        RAISE EXCEPTION 'FALLO: Identidad vacia autorizada';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Acceso sin identidad bloqueado';
    END;
END;
$test$;

SELECT set_config('request.jwt.claim.sub',:'cliente_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'cliente_id','role','authenticated')::text,true) AS claims
\gset
DO $test$
BEGIN
    BEGIN
        PERFORM public.listar_productos_admin(100,0);
        RAISE EXCEPTION 'FALLO: Cliente autorizado';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Cliente normal bloqueado';
    END;
END;
$test$;

SELECT set_config('request.jwt.claim.sub',:'admin_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text,true) AS claims
\gset
DO $test$
DECLARE
    v_pub record;
    v_draft record;
    v_archive record;
    v_variant jsonb;
    v_missing jsonb;
    v_total bigint := current_setting('lrg.qa_product_count')::bigint;
    v_ids uuid[];
    v_page uuid;
    v_offset integer;
    v_limit integer;
BEGIN
    SELECT * INTO STRICT v_pub FROM public.listar_productos_admin(100,0)
    WHERE id=current_setting('lrg.qa_product_pub')::uuid;
    SELECT * INTO STRICT v_draft FROM public.listar_productos_admin(100,0)
    WHERE id=current_setting('lrg.qa_product_draft')::uuid;
    SELECT * INTO STRICT v_archive FROM public.listar_productos_admin(100,0)
    WHERE id=current_setting('lrg.qa_product_archive')::uuid;

    IF v_pub.estado IS DISTINCT FROM 'publicado' OR v_draft.estado IS DISTINCT FROM 'borrador'
       OR v_archive.estado IS DISTINCT FROM 'archivado' OR v_pub.nombre_en IS DISTINCT FROM 'QA product'
       OR v_pub.descripcion_es IS DISTINCT FROM 'Descripcion QA' OR v_pub.etiqueta_en IS DISTINCT FROM 'QA label'
       OR v_pub.total_productos IS DISTINCT FROM v_total
       OR (SELECT count(*) FROM public.listar_productos_admin(100,0)) <> v_total
    THEN RAISE EXCEPTION 'FALLO: Campos y estados del catalogo'; END IF;
    RAISE NOTICE 'OK: Admin consulta publicados, borradores y archivados';

    SELECT value INTO STRICT v_variant FROM jsonb_array_elements(v_pub.variantes)
    WHERE value->>'id'=current_setting('lrg.qa_product_active');
    IF jsonb_array_length(v_pub.variantes) <> 2
       OR (v_variant->>'precio_centavos')::int IS DISTINCT FROM 45900
       OR (v_variant->>'existencias')::int IS DISTINCT FROM 12
       OR (v_variant->>'reservadas')::int IS DISTINCT FROM 4
       OR (v_variant->>'disponibles')::int IS DISTINCT FROM 8
       OR (v_variant->>'inventario_registrado')::boolean IS DISTINCT FROM true
       OR NOT EXISTS (
           SELECT 1 FROM jsonb_array_elements(v_pub.variantes) e(value)
           WHERE value->>'id'=current_setting('lrg.qa_product_inactive')
             AND (value->>'activo')::boolean=false
       )
    THEN RAISE EXCEPTION 'FALLO: Lectura de variantes o inventario'; END IF;
    RAISE NOTICE 'OK: Precio, existencias, reservas, disponibles y variantes inactivas correctos';

    SELECT value INTO STRICT v_missing FROM jsonb_array_elements(v_draft.variantes)
    WHERE value->>'id'=current_setting('lrg.qa_product_missing');
    IF (v_missing->>'inventario_registrado')::boolean IS DISTINCT FROM false
       OR v_missing->'existencias' IS DISTINCT FROM 'null'::jsonb
       OR v_missing->'reservadas' IS DISTINCT FROM 'null'::jsonb
       OR v_missing->'disponibles' IS DISTINCT FROM 'null'::jsonb
       OR v_archive.variantes IS DISTINCT FROM '[]'::jsonb
       OR v_archive.imagenes IS DISTINCT FROM '[]'::jsonb
    THEN RAISE EXCEPTION 'FALLO: Inventario faltante o colecciones vacias'; END IF;
    RAISE NOTICE 'OK: Inventario faltante no se confunde con stock cero';

    IF jsonb_array_length(v_pub.imagenes) <> 2
       OR v_pub.imagenes->0->>'ruta' IS DISTINCT FROM '/brand/qa-listado-primera.webp'
       OR v_pub.imagenes->0->>'alt_en' IS DISTINCT FROM 'First'
       OR v_pub.imagenes->1->>'ruta' IS DISTINCT FROM '/brand/qa-listado-segunda.webp'
    THEN RAISE EXCEPTION 'FALLO: Orden de imagenes'; END IF;
    RAISE NOTICE 'OK: Imagenes ordenadas y traducciones conservadas';

    SELECT array_agg(id ORDER BY fecha_creacion DESC,id) INTO v_ids
    FROM public.listar_productos_admin(100,0);
    FOR v_offset IN 0..(v_total::integer-1) LOOP
        SELECT id INTO STRICT v_page FROM public.listar_productos_admin(1,v_offset)
        WHERE total_productos=v_total;
        IF v_page IS DISTINCT FROM v_ids[v_offset+1] THEN
            RAISE EXCEPTION 'FALLO: Orden paginado';
        END IF;
    END LOOP;
    IF EXISTS (SELECT 1 FROM public.listar_productos_admin(1,v_total::integer)) THEN
        RAISE EXCEPTION 'FALLO: Pagina posterior al total';
    END IF;

    FOREACH v_limit IN ARRAY ARRAY[0,101,NULL::integer] LOOP
        BEGIN
            PERFORM public.listar_productos_admin(v_limit,0);
            RAISE EXCEPTION 'FALLO: Limite invalido aceptado';
        EXCEPTION WHEN invalid_parameter_value THEN NULL;
        END;
    END LOOP;
    BEGIN
        PERFORM public.listar_productos_admin(1,-1);
        RAISE EXCEPTION 'FALLO: Offset negativo aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    BEGIN
        PERFORM public.listar_productos_admin(1,NULL);
        RAISE EXCEPTION 'FALLO: Offset nulo aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    RAISE NOTICE 'OK: Paginacion estable y limites invalidos rechazados';
END;
$test$;
RESET ROLE;

-- Verificar que la autorizacion se comprueba en cada consulta.
UPDATE public.administradores_panel SET activo=false WHERE usuario_id=:'admin_id'::uuid;
SET LOCAL ROLE authenticated;
DO $test$
BEGIN
    BEGIN
        PERFORM public.listar_productos_admin();
        RAISE EXCEPTION 'FALLO: Admin desactivado autorizado';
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
    (SELECT jsonb_agg(to_jsonb(b) ORDER BY b.id) FROM public.boletos_tour_prueba b),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY to_jsonb(a)::text) FROM public.auditoria_administrativa a),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.usuario_id) FROM public.administradores_panel a)
)::text)=:'huella_original' AS estado_original
\gset
\if :estado_original
\echo OK: Huella original de catalogo, inventario, pedidos, pagos y boletos conservada
\else
DO $test$ BEGIN RAISE EXCEPTION 'FALLO: Datos originales diferentes'; END; $test$;
\endif

\echo OK: TODAS LAS PRUEBAS DE LISTADO ADMINISTRATIVO DE PRODUCTOS SUPERADAS
