BEGIN;

-- Registro duradero de retirada. La ruta no se reutiliza, aun cuando
-- Storage haya confirmado la eliminacion fisica del archivo.
CREATE TABLE public.bajas_imagenes_producto (
    imagen_id uuid PRIMARY KEY,
    producto_id uuid NOT NULL,
    ruta text NOT NULL UNIQUE,
    alt_es text,
    alt_en text,
    orden_anterior integer NOT NULL CHECK (orden_anterior>=0),
    actor_retiro uuid NOT NULL,
    fecha_retiro timestamptz NOT NULL DEFAULT clock_timestamp(),
    actor_limpieza uuid,
    fecha_limpieza timestamptz,
    CONSTRAINT bajas_imagenes_ruta_check CHECK (
        ruta ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.]webp$'
        AND split_part(ruta,'/',1)=producto_id::text
    ),
    CONSTRAINT bajas_imagenes_limpieza_check CHECK (
        (actor_limpieza IS NULL AND fecha_limpieza IS NULL)
        OR (actor_limpieza IS NOT NULL AND fecha_limpieza IS NOT NULL)
    )
);
-- Sin FK para conservar la huella aun si en el futuro se purga un producto.
CREATE INDEX bajas_imagenes_pendientes_idx
ON public.bajas_imagenes_producto(producto_id,fecha_retiro,imagen_id)
WHERE fecha_limpieza IS NULL;
ALTER TABLE public.bajas_imagenes_producto ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.bajas_imagenes_producto FROM PUBLIC,anon,authenticated,service_role;

-- La carga fisica usa el cliente privilegiado de Storage, no escrituras
-- directas de metadatos del catalogo. Solo las RPC autorizadas escriben.
REVOKE INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER
ON TABLE public.imagenes_producto FROM service_role;
DO $privilegios$
DECLARE columnas text;
BEGIN
    SELECT string_agg(quote_ident(a.attname),',' ORDER BY a.attnum)
    INTO columnas FROM pg_attribute a
    WHERE a.attrelid='public.imagenes_producto'::regclass
      AND a.attnum>0 AND NOT a.attisdropped;
    EXECUTE format('REVOKE INSERT(%s),UPDATE(%s),REFERENCES(%s) ON TABLE public.imagenes_producto FROM service_role',
        columnas,columnas,columnas);
END;
$privilegios$;

CREATE FUNCTION public.proteger_ruta_imagen_retirada()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
    IF EXISTS (
        SELECT 1 FROM public.bajas_imagenes_producto b
        WHERE b.ruta=NEW.ruta OR b.imagen_id=NEW.id
    ) THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Imagen retirada no reutilizable';
    END IF;
    RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.proteger_ruta_imagen_retirada()
FROM PUBLIC,anon,authenticated,service_role;

CREATE TRIGGER imagenes_producto_proteger_ruta_retirada
BEFORE INSERT OR UPDATE OF ruta,producto_id,id ON public.imagenes_producto
FOR EACH ROW EXECUTE FUNCTION public.proteger_ruta_imagen_retirada();


CREATE FUNCTION public.retirar_imagen_producto_admin(
    p_producto_id uuid,
    p_imagen_id uuid,
    p_version text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
SET lock_timeout='2s'
AS $function$
DECLARE
    v_estado text;
    v_galeria record;
    v_imagen public.imagenes_producto%ROWTYPE;
    v_portada boolean;
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
    END IF;
    IF p_producto_id IS NULL OR p_imagen_id IS NULL
       OR p_version IS NULL OR p_version !~ '^[0-9a-f]{32}$' THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Solicitud de retirada invalida';
    END IF;
    IF current_setting('transaction_isolation')<>'read committed' THEN
        RAISE EXCEPTION USING ERRCODE='25001', MESSAGE='Se requiere READ COMMITTED';
    END IF;

    -- Orden de bloqueo compartido con alta, reordenamiento y publicacion.
    SELECT p.estado INTO v_estado FROM public.productos p
    WHERE p.id=p_producto_id FOR UPDATE NOWAIT;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Producto inexistente';
    END IF;

    -- Repetir una retirada confirmada no elimina otra foto ni duplica auditoria.
    IF EXISTS(SELECT 1 FROM public.bajas_imagenes_producto b
        WHERE b.producto_id=p_producto_id AND b.imagen_id=p_imagen_id) THEN
        RETURN p_imagen_id;
    END IF;
    IF v_estado NOT IN ('borrador','publicado') THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Producto no admite retirada';
    END IF;
    PERFORM im.id FROM public.imagenes_producto im
    WHERE im.producto_id=p_producto_id ORDER BY im.id FOR UPDATE NOWAIT;
    SELECT * INTO STRICT v_galeria FROM public.obtener_imagenes_producto_admin(p_producto_id);
    IF v_galeria.version IS DISTINCT FROM p_version THEN
        RAISE EXCEPTION USING ERRCODE='40001', MESSAGE='La galeria cambio';
    END IF;

    SELECT im.* INTO v_imagen FROM public.imagenes_producto im
    WHERE im.id=p_imagen_id AND im.producto_id=p_producto_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Imagen no pertenece al producto';
    END IF;
    IF v_imagen.ruta !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.]webp$'
       OR split_part(v_imagen.ruta,'/',1)<>p_producto_id::text
       OR EXISTS(SELECT 1 FROM public.imagenes_producto im
            WHERE im.ruta=v_imagen.ruta AND im.id<>p_imagen_id) THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Ruta antigua o compartida requiere revision';
    END IF;
    v_portada:=(v_galeria.imagenes->0->>'id')=p_imagen_id::text;

    INSERT INTO public.bajas_imagenes_producto(
        imagen_id,producto_id,ruta,alt_es,alt_en,orden_anterior,actor_retiro
    ) VALUES(p_imagen_id,p_producto_id,v_imagen.ruta,v_imagen.alt_es,
            v_imagen.alt_en,v_imagen.orden,auth.uid());
    DELETE FROM public.imagenes_producto im
    WHERE im.id=p_imagen_id AND im.producto_id=p_producto_id;

    -- Conservar la secuencia relativa de las fotos restantes.
    WITH nuevo AS (
        SELECT im.id,(row_number() OVER(ORDER BY im.orden,im.ruta,im.id)-1)::integer AS posicion
        FROM public.imagenes_producto im WHERE im.producto_id=p_producto_id
    )
    UPDATE public.imagenes_producto im SET orden=n.posicion
    FROM nuevo n WHERE im.id=n.id AND im.orden<>n.posicion;

    INSERT INTO public.auditoria_administrativa(actor_id,accion,recurso,recurso_id,detalle)
    VALUES(auth.uid(),'retirar_imagen_producto','producto',p_producto_id,
        jsonb_build_object('imagen_id',p_imagen_id,'ruta',v_imagen.ruta,
            'orden_anterior',v_imagen.orden,'era_portada',v_portada,
            'limpieza_pendiente',true));
    RETURN p_imagen_id;
END;
$function$;


-- Consultar el registro de retirada antes de invocar la API de Storage.
-- La ruta devuelta es del registro duradero, nunca un dato del formulario.
CREATE FUNCTION public.obtener_baja_imagen_producto_admin(
    p_producto_id uuid,
    p_imagen_id uuid
)
RETURNS TABLE (
    imagen_id uuid,
    producto_id uuid,
    ruta text,
    pendiente boolean,
    archivo_existe boolean,
    fecha_retiro timestamptz,
    fecha_limpieza timestamptz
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
    IF EXISTS(SELECT 1 FROM public.bajas_imagenes_producto b
        JOIN public.imagenes_producto im ON im.ruta=b.ruta OR im.id=b.imagen_id
        WHERE b.producto_id=p_producto_id AND b.imagen_id=p_imagen_id) THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Referencia activa impide limpieza';
    END IF;
    RETURN QUERY SELECT b.imagen_id,b.producto_id,b.ruta,b.fecha_limpieza IS NULL,
        EXISTS(SELECT 1 FROM storage.objects o WHERE o.bucket_id='productos' AND o.name=b.ruta),
        b.fecha_retiro,b.fecha_limpieza
    FROM public.bajas_imagenes_producto b
    WHERE b.producto_id=p_producto_id AND b.imagen_id=p_imagen_id;
END;
$function$;


CREATE FUNCTION public.listar_bajas_imagenes_producto_admin(
    p_producto_id uuid,
    p_limite integer DEFAULT 20,
    p_desplazamiento integer DEFAULT 0
)
RETURNS TABLE (
    imagen_id uuid,
    producto_id uuid,
    ruta text,
    fecha_retiro timestamptz,
    total_pendientes bigint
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
    IF p_producto_id IS NULL OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100
       OR p_desplazamiento IS NULL OR p_desplazamiento<0 THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Paginacion invalida';
    END IF;
    RETURN QUERY SELECT b.imagen_id,b.producto_id,b.ruta,b.fecha_retiro,count(*) OVER()
    FROM public.bajas_imagenes_producto b
    WHERE b.producto_id=p_producto_id AND b.fecha_limpieza IS NULL
    ORDER BY b.fecha_retiro,b.imagen_id
    LIMIT p_limite OFFSET p_desplazamiento;
END;
$function$;


-- Solo se confirma la ausencia del objeto; NUNCA se elimina un registro
-- de storage.objects por SQL. Los reintentos conservan el historial.
CREATE FUNCTION public.confirmar_limpieza_imagen_producto_admin(
    p_producto_id uuid,
    p_imagen_id uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
SET lock_timeout='2s'
AS $function$
DECLARE
    v_baja public.bajas_imagenes_producto%ROWTYPE;
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
    END IF;
    IF p_producto_id IS NULL OR p_imagen_id IS NULL THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Solicitud de limpieza invalida';
    END IF;
    IF current_setting('transaction_isolation')<>'read committed' THEN
        RAISE EXCEPTION USING ERRCODE='25001', MESSAGE='Se requiere READ COMMITTED';
    END IF;

    SELECT b.* INTO v_baja FROM public.bajas_imagenes_producto b
    WHERE b.producto_id=p_producto_id AND b.imagen_id=p_imagen_id FOR UPDATE NOWAIT;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Retirada inexistente';
    END IF;
    IF EXISTS(SELECT 1 FROM public.imagenes_producto im
        WHERE im.ruta=v_baja.ruta OR im.id=v_baja.imagen_id)
       OR NOT EXISTS(SELECT 1 FROM storage.buckets b WHERE b.id='productos')
       OR EXISTS(SELECT 1 FROM storage.objects o
                 WHERE o.bucket_id='productos' AND o.name=v_baja.ruta) THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Limpieza fisica no confirmada';
    END IF;
    IF v_baja.fecha_limpieza IS NOT NULL THEN
        RETURN p_imagen_id;
    END IF;

    UPDATE public.bajas_imagenes_producto SET actor_limpieza=auth.uid(),fecha_limpieza=clock_timestamp()
    WHERE imagen_id=p_imagen_id;
    INSERT INTO public.auditoria_administrativa(actor_id,accion,recurso,recurso_id,detalle)
    VALUES(auth.uid(),'confirmar_limpieza_imagen_producto','producto',p_producto_id,
        jsonb_build_object('imagen_id',p_imagen_id,'ruta',v_baja.ruta));
    RETURN p_imagen_id;
END;
$function$;


REVOKE ALL ON FUNCTION
    public.retirar_imagen_producto_admin(uuid,uuid,text),
    public.obtener_baja_imagen_producto_admin(uuid,uuid),
    public.listar_bajas_imagenes_producto_admin(uuid,integer,integer),
    public.confirmar_limpieza_imagen_producto_admin(uuid,uuid)
FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION
    public.retirar_imagen_producto_admin(uuid,uuid,text),
    public.obtener_baja_imagen_producto_admin(uuid,uuid),
    public.listar_bajas_imagenes_producto_admin(uuid,integer,integer),
    public.confirmar_limpieza_imagen_producto_admin(uuid,uuid)
TO authenticated;

COMMENT ON TABLE public.bajas_imagenes_producto IS
'Historial privado de retiradas y cola de eliminacion fisica de objetos Storage. Las rutas no se reutilizan.';
COMMENT ON FUNCTION public.retirar_imagen_producto_admin(uuid,uuid,text) IS
'Retira los metadatos de una fotografia y registra una limpieza pendiente en una sola transaccion.';
COMMENT ON FUNCTION public.confirmar_limpieza_imagen_producto_admin(uuid,uuid) IS
'Confirma la ausencia del archivo previamente retirado; no modifica el esquema storage.';

COMMIT;
