BEGIN;

-- Gestion exclusivamente de la ficha comercial: no crea variantes,
-- no modifica inventario, precios, reservas, imagenes ni estado.

CREATE FUNCTION public.obtener_producto_admin(p_producto_id uuid)
RETURNS TABLE (
    id uuid,
    slug text,
    nombre_es text,
    nombre_en text,
    descripcion_es text,
    descripcion_en text,
    categoria text,
    etiqueta_es text,
    etiqueta_en text,
    estado text,
    version text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
    END IF;

    RETURN QUERY
    SELECT p.id, p.slug, p.nombre_es, p.nombre_en,
           p.descripcion_es, p.descripcion_en, p.categoria,
           p.etiqueta_es, p.etiqueta_en, p.estado,
           md5(jsonb_build_array(p.slug, p.nombre_es, p.nombre_en, p.descripcion_es, p.descripcion_en, p.categoria, p.etiqueta_es, p.etiqueta_en, p.estado)::text)
    FROM public.productos p
    WHERE p.id=p_producto_id;
END;
$function$;


CREATE FUNCTION public.crear_producto_admin(
    p_slug text,
    p_nombre_es text,
    p_nombre_en text,
    p_descripcion_es text,
    p_descripcion_en text,
    p_categoria text,
    p_etiqueta_es text,
    p_etiqueta_en text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_id uuid;
    v_slug text := NULLIF(btrim(p_slug), '');
    v_nombre_es text := NULLIF(btrim(p_nombre_es), '');
    v_nombre_en text := NULLIF(btrim(p_nombre_en), '');
    v_descripcion_es text := NULLIF(btrim(p_descripcion_es), '');
    v_descripcion_en text := NULLIF(btrim(p_descripcion_en), '');
    v_categoria text := NULLIF(btrim(p_categoria), '');
    v_etiqueta_es text := NULLIF(btrim(p_etiqueta_es), '');
    v_etiqueta_en text := NULLIF(btrim(p_etiqueta_en), '');
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
    END IF;

    IF v_slug IS NULL OR char_length(v_slug) > 100 OR v_slug !~ '^[a-z0-9]+(-[a-z0-9]+)*$'
       OR v_nombre_es IS NULL OR char_length(v_nombre_es) > 160
       OR COALESCE(char_length(v_nombre_en),0) > 160
       OR COALESCE(char_length(v_descripcion_es),0) > 5000
       OR COALESCE(char_length(v_descripcion_en),0) > 5000
       OR v_categoria IS NULL OR char_length(v_categoria) > 80
       OR v_categoria !~ '^[a-z0-9]+(-[a-z0-9]+)*$'
       OR COALESCE(char_length(v_etiqueta_es),0) > 80
       OR COALESCE(char_length(v_etiqueta_en),0) > 80
    THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Datos del producto invalidos';
    END IF;

    INSERT INTO public.productos (
        slug, nombre_es, nombre_en, descripcion_es, descripcion_en, categoria, etiqueta_es, etiqueta_en, estado
    )
    VALUES (
        v_slug, v_nombre_es, v_nombre_en, v_descripcion_es, v_descripcion_en, v_categoria, v_etiqueta_es, v_etiqueta_en, 'borrador'
    )
    RETURNING id INTO v_id;

    INSERT INTO public.auditoria_administrativa
        (actor_id, accion, recurso, recurso_id, detalle)
    VALUES (auth.uid(), 'crear_producto', 'producto', v_id,
            jsonb_build_object('slug',v_slug,'estado','borrador'));

    RETURN v_id;
END;
$function$;


CREATE FUNCTION public.editar_producto_admin(
    p_producto_id uuid,
    p_slug text,
    p_nombre_es text,
    p_nombre_en text,
    p_descripcion_es text,
    p_descripcion_en text,
    p_categoria text,
    p_etiqueta_es text,
    p_etiqueta_en text,
    p_version text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_producto public.productos%ROWTYPE;
    v_version text;
    v_campos text[];
    v_slug text := NULLIF(btrim(p_slug), '');
    v_nombre_es text := NULLIF(btrim(p_nombre_es), '');
    v_nombre_en text := NULLIF(btrim(p_nombre_en), '');
    v_descripcion_es text := NULLIF(btrim(p_descripcion_es), '');
    v_descripcion_en text := NULLIF(btrim(p_descripcion_en), '');
    v_categoria text := NULLIF(btrim(p_categoria), '');
    v_etiqueta_es text := NULLIF(btrim(p_etiqueta_es), '');
    v_etiqueta_en text := NULLIF(btrim(p_etiqueta_en), '');
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
    END IF;

    IF p_producto_id IS NULL OR p_version IS NULL OR p_version !~ '^[0-9a-f]{32}$' THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Solicitud de edicion invalida';
    END IF;

    IF v_slug IS NULL OR char_length(v_slug) > 100 OR v_slug !~ '^[a-z0-9]+(-[a-z0-9]+)*$'
       OR v_nombre_es IS NULL OR char_length(v_nombre_es) > 160
       OR COALESCE(char_length(v_nombre_en),0) > 160
       OR COALESCE(char_length(v_descripcion_es),0) > 5000
       OR COALESCE(char_length(v_descripcion_en),0) > 5000
       OR v_categoria IS NULL OR char_length(v_categoria) > 80
       OR v_categoria !~ '^[a-z0-9]+(-[a-z0-9]+)*$'
       OR COALESCE(char_length(v_etiqueta_es),0) > 80
       OR COALESCE(char_length(v_etiqueta_en),0) > 80
    THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Datos del producto invalidos';
    END IF;

    -- Una edicion en curso no espera indefinidamente por otra operacion.
    SELECT p.* INTO v_producto FROM public.productos p
    WHERE p.id=p_producto_id
    FOR UPDATE NOWAIT;

    IF NOT FOUND OR v_producto.estado NOT IN ('borrador','publicado') THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Producto no disponible para edicion';
    END IF;

    v_version := md5(jsonb_build_array(v_producto.slug, v_producto.nombre_es, v_producto.nombre_en, v_producto.descripcion_es, v_producto.descripcion_en, v_producto.categoria, v_producto.etiqueta_es, v_producto.etiqueta_en, v_producto.estado)::text);

    IF p_version IS DISTINCT FROM v_version THEN
        RAISE EXCEPTION USING ERRCODE='40001', MESSAGE='La ficha del producto cambio';
    END IF;

    -- Conservar enlaces publicados y clasificacion de productos con historial.
    -- Los nombres de lineas ya compradas son instantaneas en pedido_items.
    IF (v_producto.slug IS DISTINCT FROM v_slug
        OR v_producto.categoria IS DISTINCT FROM v_categoria)
       AND (
           v_producto.estado='publicado'
           OR EXISTS (
               SELECT 1
               FROM public.pedido_items i
               JOIN public.variantes_producto v ON v.id=i.variante_id
               WHERE v.producto_id=v_producto.id
           )
       )
    THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Identificador o categoria protegidos';
    END IF;

    v_campos := array_remove(ARRAY[
        CASE WHEN v_producto.slug IS DISTINCT FROM v_slug THEN 'slug' END,
        CASE WHEN v_producto.nombre_es IS DISTINCT FROM v_nombre_es THEN 'nombre_es' END,
        CASE WHEN v_producto.nombre_en IS DISTINCT FROM v_nombre_en THEN 'nombre_en' END,
        CASE WHEN v_producto.descripcion_es IS DISTINCT FROM v_descripcion_es THEN 'descripcion_es' END,
        CASE WHEN v_producto.descripcion_en IS DISTINCT FROM v_descripcion_en THEN 'descripcion_en' END,
        CASE WHEN v_producto.categoria IS DISTINCT FROM v_categoria THEN 'categoria' END,
        CASE WHEN v_producto.etiqueta_es IS DISTINCT FROM v_etiqueta_es THEN 'etiqueta_es' END,
        CASE WHEN v_producto.etiqueta_en IS DISTINCT FROM v_etiqueta_en THEN 'etiqueta_en' END
    ],NULL);

    IF cardinality(v_campos)=0 THEN
        RETURN v_producto.id;
    END IF;

    UPDATE public.productos
    SET slug=v_slug,
        nombre_es=v_nombre_es,
        nombre_en=v_nombre_en,
        descripcion_es=v_descripcion_es,
        descripcion_en=v_descripcion_en,
        categoria=v_categoria,
        etiqueta_es=v_etiqueta_es,
        etiqueta_en=v_etiqueta_en
    WHERE id=v_producto.id;

    INSERT INTO public.auditoria_administrativa
        (actor_id, accion, recurso, recurso_id, detalle)
    VALUES (auth.uid(), 'editar_producto', 'producto', v_producto.id,
            jsonb_build_object('campos',to_jsonb(v_campos)));

    RETURN v_producto.id;
END;
$function$;


REVOKE ALL ON FUNCTION
    public.obtener_producto_admin(uuid),
    public.crear_producto_admin(text, text, text, text, text, text, text, text),
    public.editar_producto_admin(uuid, text, text, text, text, text, text, text, text, text)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
    public.obtener_producto_admin(uuid),
    public.crear_producto_admin(text, text, text, text, text, text, text, text),
    public.editar_producto_admin(uuid, text, text, text, text, text, text, text, text, text)
TO authenticated;

COMMENT ON FUNCTION public.obtener_producto_admin(uuid) IS
'Consulta de ficha de producto para edicion, con version de contenido.';
COMMENT ON FUNCTION public.crear_producto_admin(text, text, text, text, text, text, text, text) IS
'Creacion de ficha comercial en borrador, sin variantes ni inventario.';
COMMENT ON FUNCTION public.editar_producto_admin(uuid, text, text, text, text, text, text, text, text, text) IS
'Edicion auditada de ficha comercial con version y proteccion del identificador publicado.';

COMMIT;
