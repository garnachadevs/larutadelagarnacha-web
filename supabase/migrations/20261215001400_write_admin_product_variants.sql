BEGIN;

-- Alta y edicion de variantes. Una variante nueva nace inactiva
-- y recibe su fila de inventario con cero unidades en la misma transaccion.
-- Las existencias, la activacion y la publicacion tendran operaciones propias.

CREATE FUNCTION public.obtener_variante_admin(p_variante_id uuid)
RETURNS TABLE (
    id uuid,
    producto_id uuid,
    nombre_es text,
    nombre_en text,
    estado_producto text,
    sku text,
    talla text,
    color text,
    precio_centavos integer,
    activo boolean,
    inventario_registrado boolean,
    existencias integer,
    reservadas integer,
    disponibles integer,
    tiene_historial boolean,
    identidad_protegida boolean,
    precio_protegido boolean,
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
    SELECT v.id, v.producto_id, p.nombre_es, p.nombre_en, p.estado,
           v.sku, v.talla, v.color, v.precio_centavos, v.activo,
           i.variante_id IS NOT NULL, i.existencias, i.reservadas, i.disponibles,
           h.existe,
           (p.estado <> 'borrador' OR h.existe OR i.variante_id IS NULL
            OR i.existencias > 0 OR i.reservadas > 0),
           (i.variante_id IS NULL OR i.reservadas > 0 OR p.estado='archivado'),
           md5(jsonb_build_array(
               v.id, v.producto_id, v.sku, v.talla, v.color,
               v.precio_centavos, v.activo, p.estado,
               i.existencias, i.reservadas, h.existe
           )::text)
    FROM public.variantes_producto v
    JOIN public.productos p ON p.id=v.producto_id
    LEFT JOIN public.inventario i ON i.variante_id=v.id
    CROSS JOIN LATERAL (
        SELECT EXISTS (
            SELECT 1 FROM public.pedido_items pi WHERE pi.variante_id=v.id
        ) AS existe
    ) h
    WHERE v.id=p_variante_id;
END;
$function$;


CREATE FUNCTION public.crear_variante_admin(
    p_producto_id uuid,
    p_sku text,
    p_talla text,
    p_color text,
    p_precio_centavos integer
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
SET lock_timeout = '2s'
AS $function$
DECLARE
    v_estado text;
    v_id uuid;
    v_sku text := NULLIF(btrim(p_sku),'');
    v_talla text := NULLIF(btrim(p_talla),'');
    v_color text := NULLIF(btrim(p_color),'');
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
    END IF;

    IF p_producto_id IS NULL
       OR v_sku IS NULL OR char_length(v_sku)>80
       OR v_sku !~ '^[A-Za-z0-9][A-Za-z0-9._-]*$'
       OR v_talla IS NULL OR char_length(v_talla)>60
       OR v_color IS NULL OR char_length(v_color)>60
       OR p_precio_centavos IS NULL OR p_precio_centavos<=0
    THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Datos de variante invalidos';
    END IF;

    SELECT p.estado INTO v_estado FROM public.productos p
    WHERE p.id=p_producto_id
    FOR UPDATE NOWAIT;

    IF NOT FOUND OR v_estado NOT IN ('borrador','publicado') THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Producto no disponible';
    END IF;

    -- La restriccion UNIQUE original protege el SKU y la combinacion exacta.
    -- El bloqueo del producto tambien serializa comparaciones administrativas
    -- de talla/color ignorando mayusculas y espacios exteriores.
    IF EXISTS (
        SELECT 1 FROM public.variantes_producto v
        WHERE v.producto_id=p_producto_id
          AND lower(btrim(v.talla))=lower(v_talla)
          AND lower(btrim(v.color))=lower(v_color)
    ) THEN
        RAISE EXCEPTION USING ERRCODE='23505', MESSAGE='Combinacion talla y color existente';
    END IF;

    INSERT INTO public.variantes_producto (
        producto_id, sku, talla, color, precio_centavos, activo
    )
    VALUES (p_producto_id, v_sku, v_talla, v_color, p_precio_centavos, false)
    RETURNING id INTO v_id;

    INSERT INTO public.inventario (variante_id,existencias,reservadas)
    VALUES (v_id,0,0);

    INSERT INTO public.auditoria_administrativa
        (actor_id,accion,recurso,recurso_id,detalle)
    VALUES (auth.uid(),'crear_variante','variante_producto',v_id,
            jsonb_build_object('producto_id',p_producto_id,'sku',v_sku,
                               'precio_centavos',p_precio_centavos,'activo',false));

    RETURN v_id;
END;
$function$;


CREATE FUNCTION public.editar_variante_admin(
    p_variante_id uuid,
    p_sku text,
    p_talla text,
    p_color text,
    p_precio_centavos integer,
    p_version text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
SET lock_timeout = '2s'
AS $function$
DECLARE
    v_producto_id uuid;
    v_estado text;
    v_variante public.variantes_producto%ROWTYPE;
    v_inventario public.inventario%ROWTYPE;
    v_historial boolean;
    v_version text;
    v_campos text[];
    v_sku text := NULLIF(btrim(p_sku),'');
    v_talla text := NULLIF(btrim(p_talla),'');
    v_color text := NULLIF(btrim(p_color),'');
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
    END IF;

    IF p_variante_id IS NULL OR p_version IS NULL OR p_version !~ '^[0-9a-f]{32}$'
       OR v_sku IS NULL OR char_length(v_sku)>80
       OR v_sku !~ '^[A-Za-z0-9][A-Za-z0-9._-]*$'
       OR v_talla IS NULL OR char_length(v_talla)>60
       OR v_color IS NULL OR char_length(v_color)>60
       OR p_precio_centavos IS NULL OR p_precio_centavos<=0
    THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Datos de variante invalidos';
    END IF;

    -- Comprobar historial con instantaneas actualizadas despues de bloquear.
    IF current_setting('transaction_isolation') <> 'read committed' THEN
        RAISE EXCEPTION USING ERRCODE='25001', MESSAGE='La edicion requiere READ COMMITTED';
    END IF;

    SELECT v.producto_id INTO v_producto_id
    FROM public.variantes_producto v WHERE v.id=p_variante_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Variante inexistente';
    END IF;

    -- Checkout bloquea inventario y toma FOR SHARE de variante/producto.
    -- NOWAIT en las tres filas evita mantener un bloqueo mientras se espera
    -- a que otra transaccion financiera libere alguno de los otros.
    SELECT p.estado INTO v_estado FROM public.productos p
    WHERE p.id=v_producto_id
    FOR UPDATE NOWAIT;

    IF NOT FOUND OR v_estado NOT IN ('borrador','publicado') THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Producto no disponible';
    END IF;

    SELECT v.* INTO v_variante FROM public.variantes_producto v
    WHERE v.id=p_variante_id
    FOR UPDATE NOWAIT;

    IF NOT FOUND OR v_variante.producto_id<>v_producto_id THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Variante no disponible';
    END IF;

    SELECT i.* INTO v_inventario FROM public.inventario i
    WHERE i.variante_id=p_variante_id
    FOR UPDATE NOWAIT;

    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Variante sin inventario registrado';
    END IF;

    SELECT EXISTS (
        SELECT 1 FROM public.pedido_items pi WHERE pi.variante_id=p_variante_id
    ) INTO v_historial;

    v_version := md5(jsonb_build_array(
        v_variante.id, v_variante.producto_id, v_variante.sku,
        v_variante.talla, v_variante.color, v_variante.precio_centavos,
        v_variante.activo, v_estado, v_inventario.existencias,
        v_inventario.reservadas, v_historial
    )::text);

    IF p_version IS DISTINCT FROM v_version THEN
        RAISE EXCEPTION USING ERRCODE='40001', MESSAGE='La variante o su inventario cambiaron';
    END IF;

    IF (v_variante.sku IS DISTINCT FROM v_sku
        OR v_variante.talla IS DISTINCT FROM v_talla
        OR v_variante.color IS DISTINCT FROM v_color)
       AND (v_estado<>'borrador' OR v_historial OR v_inventario.existencias>0 OR v_inventario.reservadas>0)
    THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Identidad de variante protegida';
    END IF;

    -- Los pedidos guardan su precio unitario. Por precaucion el cambio
    -- de precio se limita a variantes sin unidades reservadas.
    IF v_variante.precio_centavos IS DISTINCT FROM p_precio_centavos
       AND v_inventario.reservadas>0
    THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Precio protegido por reservas';
    END IF;

    IF (v_variante.talla IS DISTINCT FROM v_talla OR v_variante.color IS DISTINCT FROM v_color)
       AND EXISTS (
        SELECT 1 FROM public.variantes_producto v
        WHERE v.producto_id=v_producto_id AND v.id<>p_variante_id
          AND lower(btrim(v.talla))=lower(v_talla)
          AND lower(btrim(v.color))=lower(v_color)
    ) THEN
        RAISE EXCEPTION USING ERRCODE='23505', MESSAGE='Combinacion talla y color existente';
    END IF;

    v_campos := array_remove(ARRAY[
        CASE WHEN v_variante.sku IS DISTINCT FROM v_sku THEN 'sku' END,
        CASE WHEN v_variante.talla IS DISTINCT FROM v_talla THEN 'talla' END,
        CASE WHEN v_variante.color IS DISTINCT FROM v_color THEN 'color' END,
        CASE WHEN v_variante.precio_centavos IS DISTINCT FROM p_precio_centavos THEN 'precio_centavos' END
    ],NULL);

    IF cardinality(v_campos)=0 THEN
        RETURN v_variante.id;
    END IF;

    UPDATE public.variantes_producto
    SET sku=v_sku,talla=v_talla,color=v_color,precio_centavos=p_precio_centavos
    WHERE id=v_variante.id;

    INSERT INTO public.auditoria_administrativa
        (actor_id,accion,recurso,recurso_id,detalle)
    VALUES (auth.uid(),'editar_variante','variante_producto',v_variante.id,
            jsonb_build_object('producto_id',v_producto_id,'campos',to_jsonb(v_campos),
                               'precio_anterior_centavos',v_variante.precio_centavos,
                               'precio_nuevo_centavos',p_precio_centavos));

    RETURN v_variante.id;
END;
$function$;


-- Los permisos se conceden solo a autenticados; cada RPC valida al administrador.
REVOKE ALL ON FUNCTION
    public.obtener_variante_admin(uuid),
    public.crear_variante_admin(uuid,text,text,text,integer),
    public.editar_variante_admin(uuid,text,text,text,integer,text)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
    public.obtener_variante_admin(uuid),
    public.crear_variante_admin(uuid,text,text,text,integer),
    public.editar_variante_admin(uuid,text,text,text,integer,text)
TO authenticated;

COMMENT ON FUNCTION public.obtener_variante_admin(uuid) IS
'Ficha administrativa de variante, inventario y version de contenido.';
COMMENT ON FUNCTION public.crear_variante_admin(uuid,text,text,text,integer) IS
'Alta de variante inactiva con inventario inicial cero y auditoria.';
COMMENT ON FUNCTION public.editar_variante_admin(uuid,text,text,text,integer,text) IS
'Edicion administrativa con version, bloqueos y proteccion de inventario y pedidos historicos.';

COMMIT;
