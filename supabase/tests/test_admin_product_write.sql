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
    (SELECT jsonb_agg(to_jsonb(b) ORDER BY b.id) FROM public.boletos_tour_prueba b),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM public.auditoria_administrativa a),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.usuario_id) FROM public.administradores_panel a)
)::text) AS huella_original
\gset

SELECT md5(jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.pedidos p),
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.id) FROM public.pedido_items i),
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.pagos p),
    (SELECT jsonb_agg(to_jsonb(b) ORDER BY b.id) FROM public.boletos_tour_prueba b)
)::text) AS huella_financiera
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
WHERE NOT EXISTS (
    SELECT 1 FROM public.administradores_panel a
    WHERE a.usuario_id=p.id AND a.activo
)
ORDER BY p.id LIMIT 1
\gset

SELECT 'qa-producto-'||gen_random_uuid()::text AS slug,
       slug AS slug_existente
FROM public.productos ORDER BY id LIMIT 1
\gset

SELECT set_config('lrg.qa_product_write_slug',:'slug',true) AS slug,
       set_config('lrg.qa_product_write_existing',:'slug_existente',true) AS existente
\gset

DO $test$
DECLARE v_rol text; v_fn text;
BEGIN
    FOREACH v_fn IN ARRAY ARRAY[
        'public.obtener_producto_admin(uuid)',
        'public.crear_producto_admin(text,text,text,text,text,text,text,text)',
        'public.editar_producto_admin(uuid,text,text,text,text,text,text,text,text,text)'
    ] LOOP
        FOREACH v_rol IN ARRAY ARRAY['anon','service_role'] LOOP
            IF has_function_privilege(v_rol,v_fn,'EXECUTE') THEN
                RAISE EXCEPTION 'FALLO: RPC % disponible para %',v_fn,v_rol;
            END IF;
        END LOOP;
        IF NOT has_function_privilege('authenticated',v_fn,'EXECUTE') THEN
            RAISE EXCEPTION 'FALLO: RPC % sin permiso authenticated',v_fn;
        END IF;
    END LOOP;
    RAISE NOTICE 'OK: RPC restringidas a autenticados y validadas por autorizacion';
END;
$test$;

SET LOCAL ROLE anon;
DO $test$
BEGIN
    BEGIN
        PERFORM public.crear_producto_admin(current_setting('lrg.qa_product_write_slug'),'QA',NULL,NULL,NULL,'merch',NULL,NULL);
        RAISE EXCEPTION 'FALLO: Anonimo crea producto';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Anonimo bloqueado';
    END;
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
        PERFORM public.crear_producto_admin(current_setting('lrg.qa_product_write_slug'),'QA',NULL,NULL,NULL,'merch',NULL,NULL);
        RAISE EXCEPTION 'FALLO: Cliente crea producto';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    BEGIN
        PERFORM public.obtener_producto_admin(gen_random_uuid());
        RAISE EXCEPTION 'FALLO: Cliente consulta ficha';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    BEGIN
        PERFORM public.editar_producto_admin(gen_random_uuid(),current_setting('lrg.qa_product_write_slug'),'QA',NULL,NULL,NULL,'merch',NULL,NULL,repeat('0',32));
        RAISE EXCEPTION 'FALLO: Cliente edita producto';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    RAISE NOTICE 'OK: Cliente sin acceso a alta, consulta ni edicion';
END;
$test$;

SELECT set_config('request.jwt.claim.sub',:'admin_id',true) AS sub,
       set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text,true) AS claims
\gset

DO $test$
DECLARE
    v_slug text := current_setting('lrg.qa_product_write_slug');
    v_existente text := current_setting('lrg.qa_product_write_existing');
BEGIN
    BEGIN
        PERFORM public.crear_producto_admin('Slug Invalido','QA',NULL,NULL,NULL,'merch',NULL,NULL);
        RAISE EXCEPTION 'FALLO: Slug invalido aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: Slug invalido rechazado';
    END;
    BEGIN
        PERFORM public.crear_producto_admin(v_slug,' ',NULL,NULL,NULL,'merch',NULL,NULL);
        RAISE EXCEPTION 'FALLO: Nombre vacio aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    BEGIN
        PERFORM public.crear_producto_admin(v_slug,'QA',NULL,repeat('a',5001),NULL,'merch',NULL,NULL);
        RAISE EXCEPTION 'FALLO: Descripcion excesiva aceptada';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    BEGIN
        PERFORM public.crear_producto_admin(v_slug,'QA',NULL,NULL,NULL,'categoria invalida',NULL,NULL);
        RAISE EXCEPTION 'FALLO: Categoria invalida aceptada';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    BEGIN
        PERFORM public.crear_producto_admin(v_slug,'QA',NULL,NULL,NULL,'merch',repeat('x',81),NULL);
        RAISE EXCEPTION 'FALLO: Etiqueta excesiva aceptada';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    RAISE NOTICE 'OK: Nombre, categoria, descripcion y etiqueta validados';
    BEGIN
        PERFORM public.crear_producto_admin(v_existente,'QA',NULL,NULL,NULL,'merch',NULL,NULL);
        RAISE EXCEPTION 'FALLO: Slug repetido aceptado';
    EXCEPTION WHEN unique_violation THEN
        RAISE NOTICE 'OK: Slug duplicado rechazado';
    END;
END;
$test$;

SELECT public.crear_producto_admin(
    ' ' || current_setting('lrg.qa_product_write_slug') || ' ',
    ' Ficha de prueba QA ', ' QA product ', ' ', NULL,
    ' merch ', ' Etiqueta QA ', ' QA label '
) AS producto_id
\gset

SELECT set_config('lrg.qa_product_write_id',:'producto_id',true) AS id
\gset

DO $test$
DECLARE
    v_id uuid := current_setting('lrg.qa_product_write_id')::uuid;
    v_slug text := current_setting('lrg.qa_product_write_slug');
    v_actual record;
    v_nuevo record;
BEGIN
    SELECT * INTO STRICT v_actual FROM public.obtener_producto_admin(v_id);
    IF v_actual.estado IS DISTINCT FROM 'borrador'
       OR v_actual.slug IS DISTINCT FROM v_slug
       OR v_actual.nombre_es IS DISTINCT FROM 'Ficha de prueba QA'
       OR v_actual.nombre_en IS DISTINCT FROM 'QA product'
       OR v_actual.descripcion_es IS NOT NULL
       OR v_actual.descripcion_en IS NOT NULL
       OR v_actual.categoria IS DISTINCT FROM 'merch'
       OR v_actual.etiqueta_es IS DISTINCT FROM 'Etiqueta QA'
       OR v_actual.etiqueta_en IS DISTINCT FROM 'QA label'
       OR v_actual.version IS NULL OR v_actual.version !~ '^[0-9a-f]{32}$'
    THEN RAISE EXCEPTION 'FALLO: Alta o normalizacion'; END IF;
    RAISE NOTICE 'OK: Producto creado exclusivamente como borrador';

    IF NOT EXISTS (
        SELECT 1 FROM public.listar_productos_admin(100,0)
        WHERE id=v_id AND variantes='[]'::jsonb AND imagenes='[]'::jsonb
    ) THEN RAISE EXCEPTION 'FALLO: Alta genero variantes o imagenes'; END IF;

    IF public.editar_producto_admin(v_id,v_slug||'-editado','Ficha editada',
       'Edited product','Descripcion ES','Description EN','ropa','Etiqueta ES','Tag EN',v_actual.version)
       IS DISTINCT FROM v_id
    THEN RAISE EXCEPTION 'FALLO: Edicion no retorno producto'; END IF;
    SELECT * INTO STRICT v_nuevo FROM public.obtener_producto_admin(v_id);
    IF v_nuevo.slug IS DISTINCT FROM v_slug||'-editado'
       OR v_nuevo.nombre_es IS DISTINCT FROM 'Ficha editada'
       OR v_nuevo.nombre_en IS DISTINCT FROM 'Edited product'
       OR v_nuevo.descripcion_es IS DISTINCT FROM 'Descripcion ES'
       OR v_nuevo.descripcion_en IS DISTINCT FROM 'Description EN'
       OR v_nuevo.categoria IS DISTINCT FROM 'ropa'
       OR v_nuevo.etiqueta_es IS DISTINCT FROM 'Etiqueta ES'
       OR v_nuevo.etiqueta_en IS DISTINCT FROM 'Tag EN'
       OR v_nuevo.estado IS DISTINCT FROM 'borrador'
       OR v_nuevo.version IS NOT DISTINCT FROM v_actual.version
    THEN RAISE EXCEPTION 'FALLO: Datos de edicion'; END IF;
    RAISE NOTICE 'OK: Ficha bilingue, categoria y slug de borrador editados';

    BEGIN
        PERFORM public.editar_producto_admin(v_id,v_slug,'Edicion vieja',NULL,NULL,NULL,'merch',NULL,NULL,v_actual.version);
        RAISE EXCEPTION 'FALLO: Version vieja aceptada';
    EXCEPTION WHEN serialization_failure THEN
        RAISE NOTICE 'OK: Version desactualizada bloqueada';
    END;
    BEGIN
        PERFORM public.editar_producto_admin(v_id,current_setting('lrg.qa_product_write_existing'),'Duplicado',NULL,NULL,NULL,'merch',NULL,NULL,v_nuevo.version);
        RAISE EXCEPTION 'FALLO: Edicion acepto slug duplicado';
    EXCEPTION WHEN unique_violation THEN
        RAISE NOTICE 'OK: Edicion con slug duplicado bloqueada';
    END;

    PERFORM public.editar_producto_admin(v_id,v_nuevo.slug,v_nuevo.nombre_es,v_nuevo.nombre_en,
        v_nuevo.descripcion_es,v_nuevo.descripcion_en,v_nuevo.categoria,v_nuevo.etiqueta_es,v_nuevo.etiqueta_en,v_nuevo.version);
    RAISE NOTICE 'OK: Guardado identico aceptado sin cambio';
END;
$test$;
RESET ROLE;

-- Confirmar que no se concedio acceso publico a la nueva ficha.
SET LOCAL ROLE anon;
DO $test$
BEGIN
    IF EXISTS (SELECT 1 FROM public.productos
               WHERE id=current_setting('lrg.qa_product_write_id')::uuid)
    THEN RAISE EXCEPTION 'FALLO: Borrador visible en catalogo'; END IF;
    RAISE NOTICE 'OK: Borrador no visible a clientes';
END;
$test$;
RESET ROLE;

-- Simulacion aislada de ficha publicada; la publicacion administrativa
-- se implementara en otra migracion. No hay COMMIT de esta prueba.
SELECT gen_random_uuid() AS variante_id, gen_random_uuid() AS imagen_id
\gset

INSERT INTO public.variantes_producto(id,producto_id,sku,talla,color,precio_centavos,activo)
VALUES (:'variante_id',:'producto_id','QA-'||:'variante_id','M','Negro',42000,true);

INSERT INTO public.inventario(variante_id,existencias,reservadas)
VALUES (:'variante_id',10,2)
ON CONFLICT (variante_id) DO UPDATE
SET existencias=EXCLUDED.existencias,reservadas=EXCLUDED.reservadas;

INSERT INTO public.imagenes_producto(id,producto_id,ruta,alt_es,orden)
VALUES (:'imagen_id',:'producto_id','/brand/qa-producto.webp','QA',0);

UPDATE public.productos SET estado='publicado' WHERE id=:'producto_id'::uuid;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE
    v_id uuid := current_setting('lrg.qa_product_write_id')::uuid;
    v_actual record;
    v_final record;
BEGIN
    SELECT * INTO STRICT v_actual FROM public.obtener_producto_admin(v_id);

    BEGIN
        PERFORM public.editar_producto_admin(v_id,v_actual.slug||'-nuevo','QA',NULL,NULL,NULL,
            v_actual.categoria,NULL,NULL,v_actual.version);
        RAISE EXCEPTION 'FALLO: Slug publicado modificable';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'OK: Slug publicado protegido';
    END;
    BEGIN
        PERFORM public.editar_producto_admin(v_id,v_actual.slug,'QA',NULL,NULL,NULL,
            'otra-categoria',NULL,NULL,v_actual.version);
        RAISE EXCEPTION 'FALLO: Categoria publicada modificable';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'OK: Categoria publicada protegida';
    END;

    PERFORM public.editar_producto_admin(v_id,v_actual.slug,'Publicado editado',NULL,'Nueva descripcion',
        NULL,v_actual.categoria,NULL,NULL,v_actual.version);
    SELECT * INTO STRICT v_final FROM public.obtener_producto_admin(v_id);
    IF v_final.estado IS DISTINCT FROM 'publicado'
       OR v_final.slug IS DISTINCT FROM v_actual.slug
       OR v_final.categoria IS DISTINCT FROM v_actual.categoria
       OR v_final.nombre_es IS DISTINCT FROM 'Publicado editado'
       OR v_final.nombre_en IS NOT NULL
       OR v_final.descripcion_es IS DISTINCT FROM 'Nueva descripcion'
       OR v_final.descripcion_en IS NOT NULL
       OR v_final.etiqueta_es IS NOT NULL
       OR v_final.etiqueta_en IS NOT NULL
    THEN RAISE EXCEPTION 'FALLO: Edicion publicada'; END IF;
    RAISE NOTICE 'OK: Ficha publicada editable sin cambiar estado, slug ni categoria';
END;
$test$;
RESET ROLE;

DO $test$
DECLARE v_id uuid := current_setting('lrg.qa_product_write_id')::uuid;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.variantes_producto v
        JOIN public.inventario i ON i.variante_id=v.id
        WHERE v.producto_id=v_id AND v.talla='M' AND v.color='Negro'
          AND v.activo AND v.precio_centavos=42000 AND i.existencias=10
          AND i.reservadas=2 AND i.disponibles=8
    ) OR (SELECT count(*) FROM public.variantes_producto WHERE producto_id=v_id)<>1
      OR NOT EXISTS (
        SELECT 1 FROM public.imagenes_producto WHERE producto_id=v_id
          AND ruta='/brand/qa-producto.webp' AND alt_es='QA' AND orden=0
    ) OR (SELECT count(*) FROM public.imagenes_producto WHERE producto_id=v_id)<>1
    THEN RAISE EXCEPTION 'FALLO: Variantes, precios, inventario o imagenes alterados'; END IF;

    IF (SELECT count(*) FROM public.auditoria_administrativa
        WHERE recurso='producto' AND recurso_id=v_id AND accion='crear_producto')<>1
       OR (SELECT count(*) FROM public.auditoria_administrativa
        WHERE recurso='producto' AND recurso_id=v_id AND accion='editar_producto')<>2
       OR NOT EXISTS (
        SELECT 1 FROM public.auditoria_administrativa
        WHERE recurso='producto' AND recurso_id=v_id AND accion='editar_producto'
          AND detalle->'campos' @> '["slug","categoria","nombre_es"]'::jsonb
       )
    THEN RAISE EXCEPTION 'FALLO: Auditoria incorrecta o guardado duplicado'; END IF;
    RAISE NOTICE 'OK: Auditoria de alta y edicion correcta, sin duplicar guardados';
    RAISE NOTICE 'OK: Variantes, precios, inventario e imagenes originales del fixture conservados';
END;
$test$;

SELECT md5(jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.pedidos p),
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.id) FROM public.pedido_items i),
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.pagos p),
    (SELECT jsonb_agg(to_jsonb(b) ORDER BY b.id) FROM public.boletos_tour_prueba b)
)::text)=:'huella_financiera' AS finanzas_intactas
\gset
\if :finanzas_intactas
\echo OK: Pedidos, precios historicos, pagos y boletos intactos durante edicion
\else
DO $test$ BEGIN RAISE EXCEPTION 'FALLO: Datos financieros modificados'; END; $test$;
\endif

UPDATE public.productos SET estado='archivado' WHERE id=:'producto_id'::uuid;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE v_actual record;
BEGIN
    SELECT * INTO STRICT v_actual FROM public.obtener_producto_admin(current_setting('lrg.qa_product_write_id')::uuid);
    BEGIN
        PERFORM public.editar_producto_admin(v_actual.id,v_actual.slug,'Archivado modificado',NULL,NULL,NULL,
            v_actual.categoria,NULL,NULL,v_actual.version);
        RAISE EXCEPTION 'FALLO: Archivado editable';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: Producto archivado protegido';
    END;
END;
$test$;
RESET ROLE;

UPDATE public.administradores_panel SET activo=false WHERE usuario_id=:'admin_id'::uuid;
SET LOCAL ROLE authenticated;
DO $test$
BEGIN
    BEGIN
        PERFORM public.obtener_producto_admin(current_setting('lrg.qa_product_write_id')::uuid);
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
    (SELECT jsonb_agg(to_jsonb(b) ORDER BY b.id) FROM public.boletos_tour_prueba b),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM public.auditoria_administrativa a),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.usuario_id) FROM public.administradores_panel a)
)::text)=:'huella_original' AS estado_original
\gset
\if :estado_original
\echo OK: Huella original de productos, variantes, inventario, pedidos, pagos y auditoria conservada
\else
DO $test$ BEGIN RAISE EXCEPTION 'FALLO: Datos originales diferentes'; END; $test$;
\endif
\echo OK: TODAS LAS PRUEBAS DE ALTA Y EDICION DE PRODUCTOS SUPERADAS
