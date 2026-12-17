BEGIN;

CREATE TABLE public.seguimiento_envios_admin (
 pedido_id uuid PRIMARY KEY REFERENCES public.pedido_entregas(pedido_id) ON DELETE RESTRICT,
 estado text NOT NULL CHECK (estado IN ('pendiente','preparacion','enviado','entregado')),
 paqueteria text,
 guia text,
 version bigint NOT NULL DEFAULT 1 CHECK (version > 0),
 fecha_actualizacion timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK ((paqueteria IS NULL AND guia IS NULL) OR
        (paqueteria IS NOT NULL AND guia IS NOT NULL AND length(paqueteria) BETWEEN 1 AND 100 AND length(guia) BETWEEN 1 AND 120)),
 CHECK (estado NOT IN ('enviado','entregado') OR (paqueteria IS NOT NULL AND guia IS NOT NULL))
);
CREATE TABLE public.historial_envios_admin (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 pedido_id uuid NOT NULL REFERENCES public.seguimiento_envios_admin(pedido_id) ON DELETE RESTRICT,
 actor_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
 version bigint NOT NULL,
 estado_anterior text,
 estado_nuevo text NOT NULL,
 paqueteria text,
 guia text,
 fecha timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE (pedido_id,version)
);
ALTER TABLE public.seguimiento_envios_admin ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.historial_envios_admin ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.seguimiento_envios_admin,public.historial_envios_admin FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.obtener_envio_admin(p_pedido uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE r jsonb;
BEGIN
 IF public.es_administrador_panel() IS DISTINCT FROM true THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Acceso administrativo requerido';
 END IF;
 IF p_pedido IS NULL THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Pedido invalido'; END IF;
 SELECT jsonb_build_object('pedido_id',p.id,'estado_pedido',p.estado,'metodo',e.metodo,
   'seguimiento',CASE WHEN s.pedido_id IS NULL THEN NULL ELSE jsonb_build_object(
   'estado',s.estado,'paqueteria',s.paqueteria,'guia',s.guia,'version',s.version,'fecha_actualizacion',s.fecha_actualizacion) END,
   'historial',COALESCE((SELECT jsonb_agg(jsonb_build_object('version',h.version,'estado_anterior',h.estado_anterior,
   'estado_nuevo',h.estado_nuevo,'paqueteria',h.paqueteria,'guia',h.guia,'fecha',h.fecha)
   ORDER BY h.version DESC) FROM public.historial_envios_admin h WHERE h.pedido_id=p.id),'[]'::jsonb))
 INTO r FROM public.pedidos p JOIN public.pedido_entregas e ON e.pedido_id=p.id
 LEFT JOIN public.seguimiento_envios_admin s ON s.pedido_id=p.id
 WHERE p.id=p_pedido AND e.metodo='domicilio';
 RETURN r;
END;
$$;

CREATE FUNCTION public.guardar_envio_admin(p_pedido uuid,p_estado text,p_paqueteria text,p_guia text,p_version bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' SET lock_timeout='2s' AS $$
DECLARE actual public.seguimiento_envios_admin%ROWTYPE; pedido_estado text; metodo text;
  v_estado text; v_paqueteria text := NULLIF(btrim(p_paqueteria),''); v_guia text := NULLIF(btrim(p_guia),'');
  nueva_version bigint;
BEGIN
 IF public.es_administrador_panel() IS DISTINCT FROM true THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='Acceso administrativo requerido';
 END IF;
 IF p_pedido IS NULL OR p_version IS NULL OR p_version < 0 OR p_estado IS NULL
    OR p_estado NOT IN ('pendiente','preparacion','enviado','entregado')
    OR (v_paqueteria IS NULL) <> (v_guia IS NULL)
    OR length(v_paqueteria)>100 OR length(v_guia)>120
    OR (p_estado IN ('enviado','entregado') AND v_guia IS NULL)
 THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='Datos de envio invalidos'; END IF;
 IF current_setting('transaction_isolation') <> 'read committed' THEN
  RAISE EXCEPTION USING ERRCODE='25001',MESSAGE='Se requiere READ COMMITTED';
 END IF;
 SELECT p.estado,e.metodo INTO pedido_estado,metodo FROM public.pedidos p
 JOIN public.pedido_entregas e ON e.pedido_id=p.id WHERE p.id=p_pedido FOR UPDATE OF p,e;
 IF NOT FOUND OR metodo <> 'domicilio' OR pedido_estado <> 'confirmado_prueba' THEN
  RAISE EXCEPTION USING ERRCODE='23514',MESSAGE='Pedido no habilitado para seguimiento de prueba';
 END IF;
 SELECT * INTO actual FROM public.seguimiento_envios_admin WHERE pedido_id=p_pedido;
 IF COALESCE(actual.version,0) <> p_version THEN
  RAISE EXCEPTION USING ERRCODE='40001',MESSAGE='El envio cambio, actualiza la pagina';
 END IF;
 v_estado := COALESCE(actual.estado,'pendiente');
 IF p_estado <> v_estado AND NOT (
   (v_estado='pendiente' AND p_estado='preparacion') OR
   (v_estado='preparacion' AND p_estado='enviado') OR
   (v_estado='enviado' AND p_estado='entregado')
 ) THEN RAISE EXCEPTION USING ERRCODE='23514',MESSAGE='Transicion no permitida'; END IF;
 IF actual.estado='entregado' AND (v_paqueteria IS DISTINCT FROM actual.paqueteria OR v_guia IS DISTINCT FROM actual.guia) THEN
  RAISE EXCEPTION USING ERRCODE='23514',MESSAGE='Envio entregado bloqueado'; END IF;
 IF actual.version IS NOT NULL AND p_estado=actual.estado AND v_paqueteria IS NOT DISTINCT FROM actual.paqueteria AND v_guia IS NOT DISTINCT FROM actual.guia THEN
  RETURN public.obtener_envio_admin(p_pedido);
 END IF;
 nueva_version := p_version+1;
 INSERT INTO public.seguimiento_envios_admin(pedido_id,estado,paqueteria,guia,version)
 VALUES(p_pedido,p_estado,v_paqueteria,v_guia,nueva_version)
 ON CONFLICT (pedido_id) DO UPDATE SET estado=EXCLUDED.estado,paqueteria=EXCLUDED.paqueteria,
 guia=EXCLUDED.guia,version=EXCLUDED.version,fecha_actualizacion=clock_timestamp();
 INSERT INTO public.historial_envios_admin(pedido_id,actor_id,version,estado_anterior,estado_nuevo,paqueteria,guia)
 VALUES(p_pedido,auth.uid(),nueva_version,actual.estado,p_estado,v_paqueteria,v_guia);
 INSERT INTO public.auditoria_administrativa(actor_id,accion,recurso,recurso_id,detalle)
 VALUES(auth.uid(),'actualizar_envio','pedido',p_pedido,jsonb_build_object('estado_anterior',actual.estado,'estado_nuevo',p_estado,'version',nueva_version));
 RETURN public.obtener_envio_admin(p_pedido);
END;
$$;
REVOKE ALL ON FUNCTION public.obtener_envio_admin(uuid),public.guardar_envio_admin(uuid,text,text,text,bigint)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.obtener_envio_admin(uuid),public.guardar_envio_admin(uuid,text,text,text,bigint) TO authenticated;
COMMIT;
