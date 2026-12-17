BEGIN;

-- Gestion de metadatos del catalogo. Nunca escribe en el esquema storage.
-- Las altas fisicas se realizan por la API de Storage con rutas inmutables.

CREATE FUNCTION public.obtener_imagenes_producto_admin(p_producto_id uuid)
RETURNS TABLE (
    id uuid,
    slug text,
    nombre_es text,
    nombre_en text,
    estado text,
    imagenes jsonb,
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
    SELECT p.id,p.slug,p.nombre_es,p.nombre_en,p.estado,g.imagenes,
           md5(jsonb_build_array(p.id,p.estado,g.imagenes)::text)
    FROM public.productos p
    CROSS JOIN LATERAL (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
            'id',im.id,'ruta',im.ruta,'alt_es',im.alt_es,'alt_en',im.alt_en,'orden',im.orden
        ) ORDER BY im.orden,im.ruta,im.id),'[]'::jsonb) AS imagenes
        FROM public.imagenes_producto im WHERE im.producto_id=p.id
    ) g
    WHERE p.id=p_producto_id;
END;
$function$;


CREATE FUNCTION public.registrar_imagen_producto_admin(
    p_producto_id uuid,
    p_ruta text,
    p_alt_es text,
    p_alt_en text,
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
    v_galeria record;
    v_existente public.imagenes_producto%ROWTYPE;
    v_metadata jsonb;
    v_tamano text;
    v_orden bigint;
    v_id uuid;
    v_alt_es text:=NULLIF(btrim(p_alt_es),'');
    v_alt_en text:=NULLIF(btrim(p_alt_en),'');
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
    END IF;
    IF p_producto_id IS NULL OR p_ruta IS NULL
       OR p_version IS NULL OR p_version !~ '^[0-9a-f]{32}$'
       OR p_ruta !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.]webp$'
       OR split_part(p_ruta,'/',1)<>p_producto_id::text
       OR coalesce(char_length(v_alt_es),0)>200 OR coalesce(char_length(v_alt_en),0)>200 THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Datos de imagen invalidos';
    END IF;
    IF current_setting('transaction_isolation')<>'read committed' THEN
        RAISE EXCEPTION USING ERRCODE='25001', MESSAGE='Se requiere READ COMMITTED';
    END IF;

    SELECT p.estado INTO v_estado FROM public.productos p
    WHERE p.id=p_producto_id FOR UPDATE NOWAIT;
    IF NOT FOUND OR v_estado NOT IN ('borrador','publicado') THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Producto no admite cambios de imagenes';
    END IF;
    PERFORM im.id FROM public.imagenes_producto im
    WHERE im.producto_id=p_producto_id ORDER BY im.id FOR UPDATE NOWAIT;

    -- Comprobar el objeto real, sin modificar metadatos de Storage.
    IF NOT EXISTS (
        SELECT 1 FROM storage.buckets b WHERE b.id='productos'
          AND b.public IS TRUE AND b.file_size_limit=2097152
          AND b.allowed_mime_types=ARRAY['image/webp']::text[]
    ) THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Bucket de productos no disponible';
    END IF;
    SELECT o.metadata INTO v_metadata FROM storage.objects o
    WHERE o.bucket_id='productos' AND o.name=p_ruta;
    IF NOT FOUND OR v_metadata IS NULL
       OR v_metadata->>'mimetype' IS DISTINCT FROM 'image/webp' THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Archivo WebP no disponible';
    END IF;
    v_tamano:=v_metadata->>'size';
    IF v_tamano IS NULL OR v_tamano !~ '^[0-9]{1,7}$' THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Tamano de archivo invalido';
    END IF;
    IF v_tamano::integer NOT BETWEEN 1 AND 2097152 THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Tamano de archivo fuera del limite';
    END IF;

    -- Reintento de la misma alta: no duplica ni cambia otra imagen.
    SELECT im.* INTO v_existente FROM public.imagenes_producto im
    WHERE im.producto_id=p_producto_id AND im.ruta=p_ruta;
    IF FOUND THEN
        IF v_existente.alt_es IS NOT DISTINCT FROM v_alt_es
           AND v_existente.alt_en IS NOT DISTINCT FROM v_alt_en THEN
            RETURN v_existente.id;
        END IF;
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Ruta de imagen ya registrada';
    END IF;

    SELECT * INTO STRICT v_galeria FROM public.obtener_imagenes_producto_admin(p_producto_id);
    IF v_galeria.version IS DISTINCT FROM p_version THEN
        RAISE EXCEPTION USING ERRCODE='40001', MESSAGE='La galeria cambio';
    END IF;
    IF jsonb_array_length(v_galeria.imagenes)>=8 THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Maximo de ocho imagenes';
    END IF;

    SELECT coalesce(max(im.orden)::bigint,-1)+1 INTO v_orden
    FROM public.imagenes_producto im WHERE im.producto_id=p_producto_id;
    IF v_orden>2147483647 THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Reordenar galeria antes de agregar imagen';
    END IF;
    INSERT INTO public.imagenes_producto(producto_id,ruta,alt_es,alt_en,orden)
    VALUES(p_producto_id,p_ruta,v_alt_es,v_alt_en,v_orden::integer)
    RETURNING id INTO v_id;

    INSERT INTO public.auditoria_administrativa(actor_id,accion,recurso,recurso_id,detalle)
    VALUES(auth.uid(),'registrar_imagen_producto','producto',p_producto_id,
        jsonb_build_object('imagen_id',v_id,'ruta',p_ruta,'orden',v_orden));
    RETURN v_id;
END;
$function$;


CREATE FUNCTION public.reordenar_imagenes_producto_admin(
    p_producto_id uuid,
    p_imagenes uuid[],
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
    v_galeria record;
    v_total integer;
    v_cambios integer;
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
    END IF;
    IF p_producto_id IS NULL OR p_imagenes IS NULL OR cardinality(p_imagenes)>8
       OR (cardinality(p_imagenes)>0 AND array_ndims(p_imagenes) IS DISTINCT FROM 1)
       OR p_version IS NULL OR p_version !~ '^[0-9a-f]{32}$' THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Orden de galeria invalido';
    END IF;
    IF EXISTS (SELECT 1 FROM unnest(p_imagenes) u(id) WHERE u.id IS NULL)
       OR (SELECT count(DISTINCT u.id) FROM unnest(p_imagenes) u(id))<>cardinality(p_imagenes) THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Imagenes nulas o duplicadas';
    END IF;
    IF current_setting('transaction_isolation')<>'read committed' THEN
        RAISE EXCEPTION USING ERRCODE='25001', MESSAGE='Se requiere READ COMMITTED';
    END IF;

    SELECT p.estado INTO v_estado FROM public.productos p
    WHERE p.id=p_producto_id FOR UPDATE NOWAIT;
    IF NOT FOUND OR v_estado NOT IN ('borrador','publicado') THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Producto no admite cambios de imagenes';
    END IF;
    PERFORM im.id FROM public.imagenes_producto im
    WHERE im.producto_id=p_producto_id ORDER BY im.id FOR UPDATE NOWAIT;
    SELECT * INTO STRICT v_galeria FROM public.obtener_imagenes_producto_admin(p_producto_id);
    IF v_galeria.version IS DISTINCT FROM p_version THEN
        RAISE EXCEPTION USING ERRCODE='40001', MESSAGE='La galeria cambio';
    END IF;
    v_total:=jsonb_array_length(v_galeria.imagenes);
    IF cardinality(p_imagenes)<>v_total OR EXISTS (
        SELECT 1 FROM unnest(p_imagenes) u(id)
        WHERE NOT EXISTS(SELECT 1 FROM public.imagenes_producto im
            WHERE im.producto_id=p_producto_id AND im.id=u.id)
    ) THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Se requiere el conjunto exacto de imagenes';
    END IF;

    UPDATE public.imagenes_producto im SET orden=(u.pos-1)::integer
    FROM unnest(p_imagenes) WITH ORDINALITY u(id,pos)
    WHERE im.producto_id=p_producto_id AND im.id=u.id AND im.orden<>(u.pos-1);
    GET DIAGNOSTICS v_cambios=ROW_COUNT;
    IF v_cambios>0 THEN
        INSERT INTO public.auditoria_administrativa(actor_id,accion,recurso,recurso_id,detalle)
        VALUES(auth.uid(),'reordenar_imagenes_producto','producto',p_producto_id,
            jsonb_build_object('orden_anterior',v_galeria.imagenes,'orden_nuevo',to_jsonb(p_imagenes)));
    END IF;
    RETURN p_producto_id;
END;
$function$;


-- Defender tambien el acceso directo a la tabla de metadatos de catalogo.
-- Se conserva SELECT y la politica de lectura existente.
REVOKE INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER
ON TABLE public.imagenes_producto FROM PUBLIC,anon,authenticated;
REVOKE INSERT(id,producto_id,ruta,alt_es,alt_en,orden,fecha_creacion),
       UPDATE(id,producto_id,ruta,alt_es,alt_en,orden,fecha_creacion),
       REFERENCES(id,producto_id,ruta,alt_es,alt_en,orden,fecha_creacion)
ON TABLE public.imagenes_producto FROM PUBLIC,anon,authenticated;

REVOKE ALL ON FUNCTION
    public.obtener_imagenes_producto_admin(uuid),
    public.registrar_imagen_producto_admin(uuid,text,text,text,text),
    public.reordenar_imagenes_producto_admin(uuid,uuid[],text)
FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION
    public.obtener_imagenes_producto_admin(uuid),
    public.registrar_imagen_producto_admin(uuid,text,text,text,text),
    public.reordenar_imagenes_producto_admin(uuid,uuid[],text)
TO authenticated;

COMMENT ON FUNCTION public.registrar_imagen_producto_admin(uuid,text,text,text,text) IS
'Vincula una ruta WebP previamente cargada por Storage API al producto correspondiente; sin escritura en storage.';
COMMENT ON FUNCTION public.reordenar_imagenes_producto_admin(uuid,uuid[],text) IS
'Orden completo y versionado de galeria; la primera imagen se utiliza como portada.';

COMMIT;
