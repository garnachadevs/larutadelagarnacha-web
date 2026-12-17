BEGIN;
CREATE FUNCTION public.obtener_archivo_producto_admin(p_producto_id uuid)
RETURNS TABLE(id uuid,slug text,nombre_es text,nombre_en text,estado text,
              reservadas bigint,pedido_activo boolean,version text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF public.es_administrador_panel() IS DISTINCT FROM true THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Acceso administrativo requerido';
 END IF;
 RETURN QUERY
 SELECT f.id,f.slug,f.nombre_es,f.nombre_en,f.estado,s.n,h.activo,
 md5(jsonb_build_array(f.version,h.activo,(SELECT count(*) FROM public.auditoria_administrativa a
 WHERE a.recurso='producto' AND a.recurso_id=f.id AND a.accion IN ('archivar_producto','restaurar_producto')))::text)
 FROM public.obtener_publicacion_producto_admin(p_producto_id) f
 CROSS JOIN LATERAL (SELECT coalesce(sum(i.reservadas),0)::bigint n
 FROM public.variantes_producto v JOIN public.inventario i ON i.variante_id=v.id WHERE v.producto_id=f.id) s
 CROSS JOIN LATERAL (SELECT EXISTS(SELECT 1 FROM public.pedido_items d
 JOIN public.pedidos q ON q.id=d.pedido_id JOIN public.variantes_producto v ON v.id=d.variante_id
 WHERE v.producto_id=f.id AND q.estado='reservado') activo) h;
END;
$$;

CREATE FUNCTION public.cambiar_archivo_producto_admin(p_producto_id uuid,p_archivar boolean,p_version text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' SET lock_timeout='2s' AS $$
DECLARE f record; destino text;
BEGIN
 IF public.es_administrador_panel() IS DISTINCT FROM true THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Acceso administrativo requerido';
 END IF;
 IF p_producto_id IS NULL OR p_archivar IS NULL OR p_version IS NULL OR p_version !~ '^[0-9a-f]{32}$' THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Solicitud invalida';
 END IF;
 IF current_setting('transaction_isolation')<>'read committed' THEN
   RAISE EXCEPTION USING ERRCODE='25001',MESSAGE='Se requiere READ COMMITTED';
 END IF;
 PERFORM p.id FROM public.productos p WHERE p.id=p_producto_id FOR UPDATE NOWAIT;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Producto inexistente'; END IF;
 PERFORM v.id FROM public.variantes_producto v WHERE v.producto_id=p_producto_id ORDER BY v.id FOR UPDATE NOWAIT;
 PERFORM i.variante_id FROM public.inventario i JOIN public.variantes_producto v ON v.id=i.variante_id
 WHERE v.producto_id=p_producto_id ORDER BY i.variante_id FOR UPDATE OF i NOWAIT;
 SELECT * INTO STRICT f FROM public.obtener_archivo_producto_admin(p_producto_id);
 IF f.version IS DISTINCT FROM p_version THEN
   RAISE EXCEPTION USING ERRCODE='40001',MESSAGE='El producto cambio';
 END IF;
 IF (p_archivar AND f.estado NOT IN ('publicado','borrador')) OR (NOT p_archivar AND f.estado<>'archivado') THEN
   RAISE EXCEPTION USING ERRCODE='23514',MESSAGE='Transicion no permitida';
 END IF;
 IF f.reservadas>0 OR f.pedido_activo THEN
   RAISE EXCEPTION USING ERRCODE='23514',MESSAGE='Hay reservas activas';
 END IF;
 destino:=CASE WHEN p_archivar THEN 'archivado' ELSE 'borrador' END;
 UPDATE public.productos SET estado=destino WHERE id=p_producto_id;
 INSERT INTO public.auditoria_administrativa(actor_id,accion,recurso,recurso_id,detalle)
 VALUES(auth.uid(),CASE WHEN p_archivar THEN 'archivar_producto' ELSE 'restaurar_producto' END,
 'producto',p_producto_id,jsonb_build_object('anterior',f.estado,'nuevo',destino,'slug',f.slug));
 RETURN p_producto_id;
END;
$$;
REVOKE ALL ON FUNCTION public.obtener_archivo_producto_admin(uuid),public.cambiar_archivo_producto_admin(uuid,boolean,text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.obtener_archivo_producto_admin(uuid),public.cambiar_archivo_producto_admin(uuid,boolean,text)
 TO authenticated;
COMMIT;
