BEGIN;

-- Registro permanente previo a la carga fisica. Solo se limpia una ruta
-- asignada por esta operacion, nunca archivos descubiertos por antiguedad.
CREATE TABLE public.cargas_imagenes_producto (
    id uuid PRIMARY KEY,
    producto_id uuid NOT NULL,
    ruta text NOT NULL UNIQUE,
    alt_es text,
    alt_en text,
    version_galeria text NOT NULL CHECK (version_galeria ~ '^[0-9a-f]{32}$'),
    actor_inicio uuid NOT NULL,
    fecha_inicio timestamptz NOT NULL,
    vence timestamptz NOT NULL CHECK (vence>fecha_inicio),
    estado text NOT NULL DEFAULT 'pendiente',
    imagen_id uuid UNIQUE,
    fecha_vinculacion timestamptz,
    fecha_descarte timestamptz,
    fecha_limpieza timestamptz,
    CHECK (ruta=producto_id::text||'/'||id::text||'.webp'),
    CHECK (coalesce(char_length(alt_es),0)<=200 AND coalesce(char_length(alt_en),0)<=200),
    CHECK (
      (estado='pendiente' AND imagen_id IS NULL AND fecha_vinculacion IS NULL AND fecha_descarte IS NULL AND fecha_limpieza IS NULL)
      OR (estado='vinculada' AND imagen_id IS NOT NULL AND fecha_vinculacion IS NOT NULL AND fecha_descarte IS NULL AND fecha_limpieza IS NULL)
      OR (estado='descartada' AND imagen_id IS NULL AND fecha_vinculacion IS NULL AND fecha_descarte IS NOT NULL)
    )
);
ALTER TABLE public.cargas_imagenes_producto ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.cargas_imagenes_producto FROM PUBLIC,anon,authenticated,service_role;
CREATE INDEX cargas_imagenes_por_producto_idx
ON public.cargas_imagenes_producto(producto_id,estado,vence,id);

CREATE FUNCTION public.iniciar_carga_imagen_producto_admin(
    p_producto_id uuid,p_carga_id uuid,p_alt_es text,p_alt_en text,p_version text
)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
SET lock_timeout='2s' AS $fn$
DECLARE
    g record;
    c public.cargas_imagenes_producto%ROWTYPE;
    r text;
    ae text:=nullif(btrim(p_alt_es),'');
    an text:=nullif(btrim(p_alt_en),'');
    ahora timestamptz;
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
    END IF;
    IF p_producto_id IS NULL OR p_carga_id IS NULL OR p_version IS NULL
       OR p_version !~ '^[0-9a-f]{32}$'
       OR coalesce(char_length(ae),0)>200 OR coalesce(char_length(an),0)>200 THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Solicitud de carga invalida';
    END IF;
    IF current_setting('transaction_isolation')<>'read committed' THEN
        RAISE EXCEPTION USING ERRCODE='25001', MESSAGE='Se requiere READ COMMITTED';
    END IF;
    PERFORM p.id FROM public.productos p WHERE p.id=p_producto_id FOR UPDATE NOWAIT;
    IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Producto inexistente'; END IF;
    SELECT * INTO STRICT g FROM public.obtener_imagenes_producto_admin(p_producto_id);
    IF g.estado NOT IN ('borrador','publicado') THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Producto protegido';
    END IF;
    IF g.version IS DISTINCT FROM p_version THEN
        RAISE EXCEPTION USING ERRCODE='40001', MESSAGE='La galeria cambio';
    END IF;
    IF jsonb_array_length(g.imagenes)>=8 THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Maximo de ocho imagenes';
    END IF;

    r:=p_producto_id::text||'/'||p_carga_id::text||'.webp';
    SELECT x.* INTO c FROM public.cargas_imagenes_producto x WHERE x.id=p_carga_id FOR UPDATE NOWAIT;
    IF FOUND THEN
        IF c.producto_id=p_producto_id AND c.actor_inicio=auth.uid()
           AND c.estado='pendiente' AND c.vence>clock_timestamp()
           AND c.version_galeria=p_version
           AND c.alt_es IS NOT DISTINCT FROM ae AND c.alt_en IS NOT DISTINCT FROM an THEN
            RETURN c.ruta;
        END IF;
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Identificador no reutilizable';
    END IF;
    IF NOT EXISTS(SELECT 1 FROM storage.buckets b WHERE b.id='productos'
        AND b.public IS TRUE AND b.file_size_limit=2097152
        AND b.allowed_mime_types=ARRAY['image/webp']::text[])
       OR EXISTS(SELECT 1 FROM storage.objects o WHERE o.bucket_id='productos' AND o.name=r)
       OR EXISTS(SELECT 1 FROM public.imagenes_producto i WHERE i.ruta=r)
       OR EXISTS(SELECT 1 FROM public.bajas_imagenes_producto b WHERE b.ruta=r) THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Bucket no disponible o ruta ocupada';
    END IF;
    ahora:=clock_timestamp();
    IF (SELECT count(*) FROM public.cargas_imagenes_producto x
        WHERE x.producto_id=p_producto_id AND x.estado='pendiente' AND x.vence>ahora)>=8 THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Limite de cargas pendientes';
    END IF;
    INSERT INTO public.cargas_imagenes_producto(id,producto_id,ruta,alt_es,alt_en,version_galeria,actor_inicio,fecha_inicio,vence)
    VALUES(p_carga_id,p_producto_id,r,ae,an,p_version,auth.uid(),ahora,ahora+interval '30 minutes');
    INSERT INTO public.auditoria_administrativa(actor_id,accion,recurso,recurso_id,detalle)
    VALUES(auth.uid(),'iniciar_carga_imagen_producto','producto',p_producto_id,
        jsonb_build_object('carga_id',p_carga_id,'ruta',r));
    RETURN r;
END;
$fn$;

-- El alta anterior sigue funcionando para rutas historicas no registradas.
-- Si una ruta tiene una intencion, TODA alta sobre ella debe respetarla.
-- El alta de metadatos y el cambio a vinculada se confirman juntos.
CREATE FUNCTION public.proteger_carga_imagen_producto()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
SET lock_timeout='2s' AS $fn$
DECLARE c public.cargas_imagenes_producto%ROWTYPE;
        v_version text;
BEGIN
    IF TG_OP='UPDATE' THEN
        IF NEW.id=OLD.id AND NEW.producto_id=OLD.producto_id AND NEW.ruta=OLD.ruta THEN RETURN NEW; END IF;
        IF EXISTS(SELECT 1 FROM public.cargas_imagenes_producto x WHERE x.ruta=OLD.ruta) THEN
            RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Ruta de carga inmutable';
        END IF;
    END IF;
    SELECT x.* INTO c FROM public.cargas_imagenes_producto x
    WHERE x.ruta=NEW.ruta FOR UPDATE NOWAIT;
    IF NOT FOUND THEN RETURN NEW; END IF;
    IF c.estado<>'pendiente' OR c.vence<=clock_timestamp()
       OR c.producto_id<>NEW.producto_id OR c.actor_inicio IS DISTINCT FROM auth.uid()
       OR c.alt_es IS DISTINCT FROM NEW.alt_es OR c.alt_en IS DISTINCT FROM NEW.alt_en THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Carga no vinculable';
    END IF;
    SELECT g.version INTO STRICT v_version FROM public.obtener_imagenes_producto_admin(c.producto_id) g;
    IF c.version_galeria IS DISTINCT FROM v_version THEN
        RAISE EXCEPTION USING ERRCODE='40001', MESSAGE='La galeria cambio';
    END IF;
    UPDATE public.cargas_imagenes_producto SET estado='vinculada',
      imagen_id=NEW.id,fecha_vinculacion=clock_timestamp() WHERE id=c.id;
    RETURN NEW;
END;
$fn$;
REVOKE ALL ON FUNCTION public.proteger_carga_imagen_producto() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER imagenes_producto_proteger_carga
BEFORE INSERT OR UPDATE OF ruta,producto_id,id ON public.imagenes_producto
FOR EACH ROW EXECUTE FUNCTION public.proteger_carga_imagen_producto();

-- Nunca recibe la ruta del navegador: usa exclusivamente la intencion.
CREATE FUNCTION public.finalizar_carga_imagen_producto_admin(p_producto_id uuid,p_carga_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
SET lock_timeout='2s' AS $fn$
DECLARE c public.cargas_imagenes_producto%ROWTYPE;
        i uuid;
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
    END IF;
    IF p_producto_id IS NULL OR p_carga_id IS NULL THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Solicitud invalida';
    END IF;
    IF current_setting('transaction_isolation')<>'read committed' THEN
        RAISE EXCEPTION USING ERRCODE='25001', MESSAGE='Se requiere READ COMMITTED';
    END IF;
    PERFORM p.id FROM public.productos p WHERE p.id=p_producto_id FOR UPDATE NOWAIT;
    IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Producto inexistente'; END IF;
    SELECT x.* INTO c FROM public.cargas_imagenes_producto x
    WHERE x.id=p_carga_id AND x.producto_id=p_producto_id FOR UPDATE NOWAIT;
    IF NOT FOUND OR c.actor_inicio IS DISTINCT FROM auth.uid() THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Carga no autorizada';
    END IF;
    IF c.estado='vinculada' AND EXISTS(SELECT 1 FROM public.imagenes_producto im
        WHERE im.id=c.imagen_id AND im.ruta=c.ruta AND im.producto_id=p_producto_id) THEN
        RETURN c.imagen_id;
    END IF;
    IF c.estado<>'pendiente' OR c.vence<=clock_timestamp() THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Carga no vinculable';
    END IF;
    i:=public.registrar_imagen_producto_admin(p_producto_id,c.ruta,c.alt_es,c.alt_en,c.version_galeria);
    IF NOT EXISTS(SELECT 1 FROM public.cargas_imagenes_producto x
        WHERE x.id=c.id AND x.estado='vinculada' AND x.imagen_id=i) THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Alta no confirmada';
    END IF;
    RETURN i;
END;
$fn$;

-- Se incluyen descartes ya confirmados si un objeto reaparece por una
-- respuesta tardia del servicio. La ruta queda bloqueada permanentemente.
CREATE FUNCTION public.listar_cargas_limpieza_admin(
    p_producto_id uuid,p_limite integer DEFAULT 20,p_desplazamiento integer DEFAULT 0
)
RETURNS TABLE(carga_id uuid,producto_id uuid,ruta text,archivo_existe boolean,
    fecha_inicio timestamptz,total_pendientes bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $fn$
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
    END IF;
    IF p_producto_id IS NULL OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100
       OR p_desplazamiento IS NULL OR p_desplazamiento<0 THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Paginacion invalida';
    END IF;
    RETURN QUERY
    SELECT x.id,x.producto_id,x.ruta,o.existe,x.fecha_inicio,count(*) OVER()
    FROM public.cargas_imagenes_producto x
    CROSS JOIN LATERAL (SELECT EXISTS(SELECT 1 FROM storage.objects s WHERE s.bucket_id='productos' AND s.name=x.ruta) AS existe) o
    WHERE x.producto_id=p_producto_id
      AND ((x.estado='pendiente' AND x.vence<=statement_timestamp())
           OR (x.estado='descartada' AND (x.fecha_limpieza IS NULL OR o.existe)))
      AND NOT EXISTS(SELECT 1 FROM public.imagenes_producto im WHERE im.ruta=x.ruta)
    ORDER BY x.fecha_inicio,x.id LIMIT p_limite OFFSET p_desplazamiento;
END;
$fn$;

-- La intencion se sella en la BD antes de borrar el archivo por Storage API.
-- Un proceso interrumpido puede repetir este paso aun en un producto archivado.
CREATE FUNCTION public.preparar_limpieza_carga_admin(p_producto_id uuid,p_carga_id uuid)
RETURNS TABLE(carga_id uuid,producto_id uuid,ruta text,archivo_existe boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' SET lock_timeout='2s' AS $fn$
DECLARE c public.cargas_imagenes_producto%ROWTYPE; hay boolean;
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
    END IF;
    IF p_producto_id IS NULL OR p_carga_id IS NULL THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Solicitud invalida';
    END IF;
    IF current_setting('transaction_isolation')<>'read committed' THEN
        RAISE EXCEPTION USING ERRCODE='25001', MESSAGE='Se requiere READ COMMITTED';
    END IF;
    PERFORM p.id FROM public.productos p WHERE p.id=p_producto_id FOR UPDATE NOWAIT;
    SELECT x.* INTO c FROM public.cargas_imagenes_producto x
    WHERE x.id=p_carga_id AND x.producto_id=p_producto_id FOR UPDATE NOWAIT;
    IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Carga inexistente'; END IF;
    IF c.estado='vinculada' OR (c.estado='pendiente' AND c.vence>clock_timestamp())
       OR EXISTS(SELECT 1 FROM public.imagenes_producto im WHERE im.ruta=c.ruta)
       OR EXISTS(SELECT 1 FROM public.bajas_imagenes_producto b WHERE b.ruta=c.ruta)
       OR NOT EXISTS(SELECT 1 FROM storage.buckets b WHERE b.id='productos') THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Carga protegida';
    END IF;
    SELECT EXISTS(SELECT 1 FROM storage.objects o WHERE o.bucket_id='productos' AND o.name=c.ruta) INTO hay;
    IF c.estado='pendiente' THEN
        UPDATE public.cargas_imagenes_producto SET estado='descartada',fecha_descarte=clock_timestamp()
        WHERE id=c.id;
        INSERT INTO public.auditoria_administrativa(actor_id,accion,recurso,recurso_id,detalle)
        VALUES(auth.uid(),'descartar_carga_imagen_producto','producto',p_producto_id,
            jsonb_build_object('carga_id',c.id,'ruta',c.ruta));
    ELSIF c.fecha_limpieza IS NOT NULL AND hay THEN
        UPDATE public.cargas_imagenes_producto SET fecha_limpieza=NULL WHERE id=c.id;
        INSERT INTO public.auditoria_administrativa(actor_id,accion,recurso,recurso_id,detalle)
        VALUES(auth.uid(),'reabrir_limpieza_carga_imagen','producto',p_producto_id,
            jsonb_build_object('carga_id',c.id,'ruta',c.ruta));
    END IF;
    RETURN QUERY SELECT c.id,c.producto_id,c.ruta,hay;
END;
$fn$;

CREATE FUNCTION public.confirmar_limpieza_carga_admin(p_producto_id uuid,p_carga_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
SET lock_timeout='2s' AS $fn$
DECLARE c public.cargas_imagenes_producto%ROWTYPE;
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
    END IF;
    IF p_producto_id IS NULL OR p_carga_id IS NULL THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Solicitud invalida';
    END IF;
    IF current_setting('transaction_isolation')<>'read committed' THEN
        RAISE EXCEPTION USING ERRCODE='25001', MESSAGE='Se requiere READ COMMITTED';
    END IF;
    SELECT x.* INTO c FROM public.cargas_imagenes_producto x
    WHERE x.id=p_carga_id AND x.producto_id=p_producto_id FOR UPDATE NOWAIT;
    IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Carga inexistente'; END IF;
    IF c.estado<>'descartada' OR EXISTS(SELECT 1 FROM public.imagenes_producto im WHERE im.ruta=c.ruta)
       OR NOT EXISTS(SELECT 1 FROM storage.buckets b WHERE b.id='productos')
       OR EXISTS(SELECT 1 FROM storage.objects o WHERE o.bucket_id='productos' AND o.name=c.ruta) THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Limpieza no confirmada';
    END IF;
    IF c.fecha_limpieza IS NULL THEN
        UPDATE public.cargas_imagenes_producto SET fecha_limpieza=clock_timestamp() WHERE id=c.id;
        INSERT INTO public.auditoria_administrativa(actor_id,accion,recurso,recurso_id,detalle)
        VALUES(auth.uid(),'confirmar_limpieza_carga_imagen','producto',p_producto_id,
            jsonb_build_object('carga_id',c.id,'ruta',c.ruta));
    END IF;
    RETURN c.id;
END;
$fn$;

REVOKE ALL ON FUNCTION
 public.iniciar_carga_imagen_producto_admin(uuid,uuid,text,text,text),
 public.finalizar_carga_imagen_producto_admin(uuid,uuid),
 public.listar_cargas_limpieza_admin(uuid,integer,integer),
 public.preparar_limpieza_carga_admin(uuid,uuid),
 public.confirmar_limpieza_carga_admin(uuid,uuid)
FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION
 public.iniciar_carga_imagen_producto_admin(uuid,uuid,text,text,text),
 public.finalizar_carga_imagen_producto_admin(uuid,uuid),
 public.listar_cargas_limpieza_admin(uuid,integer,integer),
 public.preparar_limpieza_carga_admin(uuid,uuid),
 public.confirmar_limpieza_carga_admin(uuid,uuid)
TO authenticated;

COMMIT;
