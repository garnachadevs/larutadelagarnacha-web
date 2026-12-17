BEGIN;

-- Activacion de variantes y publicacion de fichas, separadas de la
-- edicion de precios, los movimientos de inventario y el checkout.
CREATE FUNCTION public.configurar_variante_activa_admin(
    p_variante_id uuid,
    p_activo boolean,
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
    v_version text;
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
    END IF;
    IF p_variante_id IS NULL OR p_activo IS NULL
       OR p_version IS NULL OR p_version !~ '^[0-9a-f]{32}$' THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Solicitud de activacion invalida';
    END IF;
    IF current_setting('transaction_isolation') <> 'read committed' THEN
        RAISE EXCEPTION USING ERRCODE='25001', MESSAGE='Se requiere READ COMMITTED';
    END IF;

    SELECT v.producto_id INTO v_producto_id
    FROM public.variantes_producto v WHERE v.id=p_variante_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Variante inexistente';
    END IF;

    -- El mismo orden que las RPC administrativas de variantes e inventario.
    SELECT p.estado INTO v_estado FROM public.productos p
    WHERE p.id=v_producto_id FOR UPDATE NOWAIT;
    IF NOT FOUND OR v_estado NOT IN ('borrador','publicado') THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Producto no admite cambios de activacion';
    END IF;

    SELECT v.* INTO v_variante FROM public.variantes_producto v
    WHERE v.id=p_variante_id FOR UPDATE NOWAIT;
    IF NOT FOUND OR v_variante.producto_id<>v_producto_id THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Variante no disponible';
    END IF;

    SELECT i.* INTO v_inventario FROM public.inventario i
    WHERE i.variante_id=p_variante_id FOR UPDATE NOWAIT;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Inventario no registrado';
    END IF;

    SELECT v.version INTO STRICT v_version
    FROM public.obtener_variante_admin(p_variante_id) v;
    IF v_version IS DISTINCT FROM p_version THEN
        RAISE EXCEPTION USING ERRCODE='40001', MESSAGE='La variante o su inventario cambiaron';
    END IF;

    IF v_variante.activo IS NOT DISTINCT FROM p_activo THEN
        RETURN v_variante.id;
    END IF;

    IF p_activo THEN
        -- Activacion inicial requiere al menos una unidad libre. Una variante
        -- ya activa puede agotarse por ventas sin desactivarse automaticamente.
        IF v_inventario.disponibles<=0 THEN
            RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Activacion requiere existencias disponibles';
        END IF;
    ELSE
        IF v_inventario.reservadas>0 THEN
            RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Variante con reservas activas';
        END IF;

        -- El bloqueo del producto serializa desactivaciones; una ficha
        -- publicada no queda sin ninguna variante activa con inventario.
        IF v_estado='publicado' AND NOT EXISTS (
            SELECT 1 FROM public.variantes_producto v
            JOIN public.inventario i ON i.variante_id=v.id
            WHERE v.producto_id=v_producto_id AND v.id<>p_variante_id AND v.activo
        ) THEN
            RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Ultima variante activa de producto publicado';
        END IF;
    END IF;

    UPDATE public.variantes_producto SET activo=p_activo WHERE id=p_variante_id;

    INSERT INTO public.auditoria_administrativa(actor_id,accion,recurso,recurso_id,detalle)
    VALUES (auth.uid(),CASE WHEN p_activo THEN 'activar_variante' ELSE 'desactivar_variante' END,
        'variante_producto',p_variante_id,
        jsonb_build_object('producto_id',v_producto_id,'sku',v_variante.sku,
            'activo_anterior',v_variante.activo,'activo_nuevo',p_activo,
            'existencias',v_inventario.existencias,'reservadas',v_inventario.reservadas));

    RETURN p_variante_id;
END;
$function$;


-- Snapshot especifico de confirmacion de publicacion. La version incluye
-- ficha, variantes, precios, activacion, existencias, reservas e imagenes.
CREATE FUNCTION public.obtener_publicacion_producto_admin(p_producto_id uuid)
RETURNS TABLE (
    id uuid,
    slug text,
    nombre_es text,
    nombre_en text,
    estado text,
    variantes_total bigint,
    variantes_activas bigint,
    activas_sin_inventario bigint,
    activas_con_disponibilidad bigint,
    unidades_disponibles bigint,
    imagenes_total bigint,
    puede_publicar boolean,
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
    SELECT p.id,p.slug,p.nombre_es,p.nombre_en,p.estado,
        vs.total,vs.activas,vs.sin_inventario,vs.con_disponibilidad,vs.unidades,ims.total,
        (p.estado='borrador' AND vs.activas>0 AND vs.sin_inventario=0
         AND vs.con_disponibilidad>0),
        md5(jsonb_build_array(p.id,p.slug,p.nombre_es,p.nombre_en,p.descripcion_es,p.descripcion_en,
            p.categoria,p.etiqueta_es,p.etiqueta_en,p.estado,vs.datos,ims.datos)::text)
    FROM public.productos p
    CROSS JOIN LATERAL (
        SELECT count(*) AS total,
            count(*) FILTER (WHERE v.activo) AS activas,
            count(*) FILTER (WHERE v.activo AND i.variante_id IS NULL) AS sin_inventario,
            count(*) FILTER (WHERE v.activo AND i.disponibles>0) AS con_disponibilidad,
            coalesce(sum(i.disponibles) FILTER (WHERE v.activo),0::bigint) AS unidades,
            coalesce(jsonb_agg(jsonb_build_array(v.id,v.sku,v.talla,v.color,
                v.precio_centavos,v.activo,i.existencias,i.reservadas) ORDER BY v.id),'[]'::jsonb) AS datos
        FROM public.variantes_producto v
        LEFT JOIN public.inventario i ON i.variante_id=v.id
        WHERE v.producto_id=p.id
    ) vs
    CROSS JOIN LATERAL (
        SELECT count(*) AS total,
            coalesce(jsonb_agg(jsonb_build_array(im.id,im.ruta,im.alt_es,im.alt_en,im.orden)
                ORDER BY im.id),'[]'::jsonb) AS datos
        FROM public.imagenes_producto im WHERE im.producto_id=p.id
    ) ims
    WHERE p.id=p_producto_id;
END;
$function$;


CREATE FUNCTION public.publicar_producto_admin(
    p_producto_id uuid,
    p_version text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
SET lock_timeout = '2s'
AS $function$
DECLARE
    v_estado text;
    v_ficha record;
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
    END IF;
    IF p_producto_id IS NULL OR p_version IS NULL OR p_version !~ '^[0-9a-f]{32}$' THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Solicitud de publicacion invalida';
    END IF;
    IF current_setting('transaction_isolation') <> 'read committed' THEN
        RAISE EXCEPTION USING ERRCODE='25001', MESSAGE='Se requiere READ COMMITTED';
    END IF;

    SELECT p.estado INTO v_estado FROM public.productos p
    WHERE p.id=p_producto_id FOR UPDATE NOWAIT;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Producto inexistente';
    END IF;
    IF v_estado NOT IN ('borrador','publicado') THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Producto no publicable';
    END IF;

    -- El producto serializa alta/edicion/activacion. Tomar las filas de
    -- inventario evita competir con confirmaciones o liberaciones de pedidos.
    PERFORM v.id FROM public.variantes_producto v
    WHERE v.producto_id=p_producto_id ORDER BY v.id FOR UPDATE NOWAIT;
    PERFORM i.variante_id FROM public.inventario i
    JOIN public.variantes_producto v ON v.id=i.variante_id
    WHERE v.producto_id=p_producto_id ORDER BY i.variante_id FOR UPDATE OF i NOWAIT;
    PERFORM im.id FROM public.imagenes_producto im
    WHERE im.producto_id=p_producto_id ORDER BY im.id FOR UPDATE NOWAIT;

    SELECT * INTO STRICT v_ficha FROM public.obtener_publicacion_producto_admin(p_producto_id);
    IF v_ficha.version IS DISTINCT FROM p_version THEN
        RAISE EXCEPTION USING ERRCODE='40001', MESSAGE='La ficha o sus variantes cambiaron';
    END IF;

    IF v_estado='publicado' THEN
        RETURN p_producto_id;
    END IF;
    IF v_ficha.puede_publicar IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Producto requiere variantes activas con inventario y disponibilidad';
    END IF;

    -- Las fotos se gestionaran por separado. En esta fase local se permite
    -- publicar sin fotos, igual que las fichas de prueba preexistentes.
    UPDATE public.productos SET estado='publicado' WHERE id=p_producto_id;
    INSERT INTO public.auditoria_administrativa(actor_id,accion,recurso,recurso_id,detalle)
    VALUES (auth.uid(),'publicar_producto','producto',p_producto_id,
        jsonb_build_object('slug',v_ficha.slug,'estado_anterior','borrador',
            'estado_nuevo','publicado','variantes_activas',v_ficha.variantes_activas,
            'unidades_disponibles',v_ficha.unidades_disponibles,
            'imagenes_total',v_ficha.imagenes_total));

    RETURN p_producto_id;
END;
$function$;

REVOKE ALL ON FUNCTION
    public.configurar_variante_activa_admin(uuid,boolean,text),
    public.obtener_publicacion_producto_admin(uuid),
    public.publicar_producto_admin(uuid,text)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION
    public.configurar_variante_activa_admin(uuid,boolean,text),
    public.obtener_publicacion_producto_admin(uuid),
    public.publicar_producto_admin(uuid,text)
TO authenticated;

COMMENT ON FUNCTION public.configurar_variante_activa_admin(uuid,boolean,text) IS
'Activa o desactiva variantes bajo bloqueo; protege reservas y la ultima variante activa publicada.';
COMMENT ON FUNCTION public.publicar_producto_admin(uuid,text) IS
'Publicacion de borradores con confirmacion de version y variantes activas con disponibilidad.';

COMMIT;
