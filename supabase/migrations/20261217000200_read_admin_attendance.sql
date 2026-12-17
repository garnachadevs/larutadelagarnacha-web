BEGIN;
CREATE FUNCTION public.consultar_asistencias_admin(
 p_sesion uuid DEFAULT NULL, p_limite integer DEFAULT 25, p_offset integer DEFAULT 0
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $fn$
DECLARE r jsonb;
BEGIN
 IF auth.uid() IS NULL OR public.es_administrador_panel() IS DISTINCT FROM true THEN
   RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
 END IF;
 IF p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100 OR p_offset IS NULL OR p_offset NOT BETWEEN 0 AND 1000000 THEN
   RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Paginacion invalida';
 END IF;
 IF p_sesion IS NULL THEN
   WITH pagina AS (
     SELECT s.id,s.fecha_inicio,s.fecha_fin,s.estado,t.nombre_es,t.nombre_en
     FROM public.sesiones_tour s JOIN public.tours t ON t.id=s.tour_id
     ORDER BY s.fecha_inicio DESC,s.id LIMIT p_limite OFFSET p_offset
   )
   SELECT jsonb_build_object('total',(SELECT count(*) FROM public.sesiones_tour),
     'sesiones',coalesce(jsonb_agg(to_jsonb(p)||to_jsonb(c) ORDER BY p.fecha_inicio DESC,p.id),'[]'::jsonb))
   INTO r FROM pagina p CROSS JOIN LATERAL (
     SELECT count(*) AS emitidos,count(*) FILTER(WHERE b.estado='usado') AS asistencias,
       count(*) FILTER(WHERE b.estado='activo') AS activos,
       count(*) FILTER(WHERE b.estado='cancelado') AS cancelados
     FROM public.pedido_items i JOIN public.boletos_tour_prueba b ON b.pedido_item_id=i.id
     WHERE i.sesion_tour_id=p.id AND i.tipo='tour'
   ) c;
 ELSE
   IF NOT EXISTS(SELECT FROM public.sesiones_tour WHERE id=p_sesion) THEN RETURN NULL; END IF;
   WITH registros AS (
     SELECT b.id AS boleto_id,b.numero,b.fecha_validacion,b.validado_por
     FROM public.pedido_items i JOIN public.boletos_tour_prueba b ON b.pedido_item_id=i.id
     WHERE i.sesion_tour_id=p_sesion AND i.tipo='tour' AND b.estado='usado'
   ), pagina AS (
     SELECT * FROM registros ORDER BY fecha_validacion DESC,boleto_id LIMIT p_limite OFFSET p_offset
   )
   SELECT jsonb_build_object('sesion_id',p_sesion,'total',(SELECT count(*) FROM registros),
    'accesos',coalesce(jsonb_agg(to_jsonb(p) ORDER BY p.fecha_validacion DESC,p.boleto_id),'[]'::jsonb))
   INTO r FROM pagina p;
 END IF;
 RETURN r;
END;
$fn$;
REVOKE ALL ON FUNCTION public.consultar_asistencias_admin(uuid,integer,integer) FROM PUBLIC,anon,service_role,authenticated;
GRANT EXECUTE ON FUNCTION public.consultar_asistencias_admin(uuid,integer,integer) TO authenticated;
COMMIT;
