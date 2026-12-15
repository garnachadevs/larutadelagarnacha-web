-- Activacion limitada a pedidos expresamente autorizados por administrador SQL.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
CREATE TABLE public.autorizaciones_confirmacion_prueba (
  pedido_id uuid PRIMARY KEY REFERENCES public.pedidos(id) ON DELETE RESTRICT,
  fecha_autorizacion timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE public.autorizaciones_confirmacion_prueba ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.autorizaciones_confirmacion_prueba FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.confirmar_venta_autorizada_prueba(p_pedido_id uuid,p_pago_id uuid,p_version timestamptz)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
  IF p_pedido_id IS NULL OR p_pago_id IS NULL OR p_version IS NULL OR NOT isfinite(p_version) THEN
    RAISE EXCEPTION 'DATOS_CONFIRMACION_INVALIDOS';
  END IF;
  -- Solo el administrador puede autorizar un pedido. La revocacion espera a este lock.
  PERFORM 1 FROM public.autorizaciones_confirmacion_prueba WHERE pedido_id=p_pedido_id FOR SHARE;
  IF NOT FOUND THEN RETURN 'revision_no_autorizado'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.pagos p JOIN public.intentos_pago i ON i.id=p.intento_id
    WHERE p.id=p_pago_id AND i.pedido_id=p_pedido_id AND p.modo='prueba' AND i.modo='prueba') THEN
    RETURN 'revision_no_autorizado';
  END IF;
  RETURN public.confirmar_venta_con_evidencia_prueba(p_pago_id,p_version);
END; $$;
REVOKE ALL ON FUNCTION public.confirmar_venta_autorizada_prueba(uuid,uuid,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.confirmar_venta_autorizada_prueba(uuid,uuid,timestamptz) TO service_role;
REVOKE ALL ON FUNCTION public.confirmar_venta_con_evidencia_prueba(uuid,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.confirmar_venta_prueba_interna(uuid,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
