BEGIN;

-- Primera etapa de administracion del catalogo: consulta paginada.
-- No cambia tablas, politicas de clientes, reservas ni reglas de precios.
CREATE FUNCTION public.listar_productos_admin(
    p_limite integer DEFAULT 50,
    p_desplazamiento integer DEFAULT 0
)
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
    fecha_creacion timestamptz,
    variantes jsonb,
    imagenes jsonb,
    total_productos bigint
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING
            ERRCODE = '42501',
            MESSAGE = 'Acceso administrativo requerido';
    END IF;

    IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100
       OR p_desplazamiento IS NULL OR p_desplazamiento < 0 THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'Paginacion invalida';
    END IF;

    RETURN QUERY
    WITH pagina AS (
        SELECT p.*, count(*) OVER () AS total
        FROM public.productos p
        ORDER BY p.fecha_creacion DESC, p.id
        LIMIT p_limite OFFSET p_desplazamiento
    )
    SELECT
        p.id,
        p.slug,
        p.nombre_es,
        p.nombre_en,
        p.descripcion_es,
        p.descripcion_en,
        p.categoria,
        p.etiqueta_es,
        p.etiqueta_en,
        p.estado,
        p.fecha_creacion,
        COALESCE((
            SELECT jsonb_agg(
                jsonb_build_object(
                    'id', v.id,
                    'sku', v.sku,
                    'talla', v.talla,
                    'color', v.color,
                    'precio_centavos', v.precio_centavos,
                    'activo', v.activo,
                    'inventario_registrado', i.variante_id IS NOT NULL,
                    'existencias', i.existencias,
                    'reservadas', i.reservadas,
                    'disponibles', i.disponibles
                )
                ORDER BY v.talla, v.color, v.sku, v.id
            )
            FROM public.variantes_producto v
            LEFT JOIN public.inventario i ON i.variante_id = v.id
            WHERE v.producto_id = p.id
        ), '[]'::jsonb),
        COALESCE((
            SELECT jsonb_agg(
                jsonb_build_object(
                    'id', im.id,
                    'ruta', im.ruta,
                    'alt_es', im.alt_es,
                    'alt_en', im.alt_en,
                    'orden', im.orden
                )
                ORDER BY im.orden, im.id
            )
            FROM public.imagenes_producto im
            WHERE im.producto_id = p.id
        ), '[]'::jsonb),
        p.total
    FROM pagina p
    ORDER BY p.fecha_creacion DESC, p.id;
END;
$function$;

REVOKE ALL ON FUNCTION public.listar_productos_admin(integer, integer)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.listar_productos_admin(integer, integer)
TO authenticated;

COMMENT ON FUNCTION public.listar_productos_admin(integer, integer) IS
'Catalogo administrativo paginado, con variantes, imagenes y existencias; solo administradores activos.';

COMMIT;
