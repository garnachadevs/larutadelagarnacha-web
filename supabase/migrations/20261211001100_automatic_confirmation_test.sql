-- Solo desarrollo: ventana administrativa temporal, desactivada por defecto.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';
CREATE TABLE public.config_confirmacion_automatica_prueba (
  unica boolean PRIMARY KEY DEFAULT true CHECK (unica),
  desde timestamptz,
  hasta timestamptz,
  CHECK ((desde IS NULL AND hasta IS NULL) OR
    (desde IS NOT NULL AND hasta IS NOT NULL AND isfinite(desde) AND isfinite(hasta)
      AND hasta>desde AND hasta<=desde+interval '30 minutes'))
);
INSERT INTO public.config_confirmacion_automatica_prueba(unica) VALUES(true);
ALTER TABLE public.config_confirmacion_automatica_prueba ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.config_confirmacion_automatica_prueba FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.ventana_confirmacion_automatica_prueba()
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path='' AS $$
 SELECT coalesce((SELECT jsonb_build_object('desde',desde,'hasta',hasta)
   FROM public.config_confirmacion_automatica_prueba
   WHERE unica AND desde<=clock_timestamp() AND hasta>clock_timestamp()),'null'::jsonb);
$$;
CREATE FUNCTION public.confirmar_venta_automatica_prueba(p_pago_id uuid,p_version timestamptz)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v_gate public.config_confirmacion_automatica_prueba%ROWTYPE; v_result text;
BEGIN
  IF p_pago_id IS NULL OR p_version IS NULL OR NOT isfinite(p_version) THEN
    RAISE EXCEPTION 'DATOS_CONFIRMACION_INVALIDOS';
  END IF;
  -- La revocacion administrativa espera al final de la llamada en curso.
  SELECT * INTO STRICT v_gate FROM public.config_confirmacion_automatica_prueba WHERE unica FOR SHARE;
  IF v_gate.desde IS NULL OR v_gate.hasta IS NULL OR clock_timestamp()<v_gate.desde OR clock_timestamp()>=v_gate.hasta THEN
    RETURN 'revision_no_autorizado';
  END IF;
  -- No incorporar pedidos ni intentos anteriores a la ventana.
  IF NOT EXISTS (SELECT 1 FROM public.pagos p JOIN public.intentos_pago i ON i.id=p.intento_id
    JOIN public.pedidos o ON o.id=i.pedido_id WHERE p.id=p_pago_id AND p.modo='prueba' AND i.modo='prueba'
    AND o.fecha_creacion>=v_gate.desde AND i.fecha_creacion>=v_gate.desde
    AND o.fecha_creacion<v_gate.hasta AND i.fecha_creacion<v_gate.hasta) THEN
    RETURN 'revision_no_autorizado';
  END IF;
  -- El puente existente bloquea y valida configuracion de cuentas, pedido,
  -- intento, pago, evidencia y luego existencias/cupos. RPC separado del registro.
  BEGIN
    v_result:=public.confirmar_venta_con_evidencia_prueba(p_pago_id,p_version);
    IF v_result='confirmado_prueba' THEN
      -- El nucleo mantiene el lock del intento hasta el fin de esta transaccion.
      -- Si hay otro pago no terminal conocido, revertir la confirmacion.
      IF EXISTS (SELECT 1 FROM public.pagos otro JOIN public.pagos elegido ON elegido.intento_id=otro.intento_id
        WHERE elegido.id=p_pago_id AND otro.id<>p_pago_id AND otro.estado_proveedor NOT IN ('rejected','cancelled')) THEN
        RAISE EXCEPTION 'AUTO_OTRO_PAGO_NO_TERMINAL';
      END IF;
      IF clock_timestamp()>=v_gate.hasta THEN RAISE EXCEPTION 'AUTO_VENTANA_VENCIDA'; END IF;
    END IF;
    RETURN v_result;
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM='AUTO_OTRO_PAGO_NO_TERMINAL' THEN RETURN 'revision_multiple'; END IF;
    IF SQLERRM='AUTO_VENTANA_VENCIDA' THEN RETURN 'revision_no_autorizado'; END IF;
    RAISE;
  END;
END; $$;
REVOKE ALL ON FUNCTION public.ventana_confirmacion_automatica_prueba() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.confirmar_venta_automatica_prueba(uuid,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.ventana_confirmacion_automatica_prueba(),public.confirmar_venta_automatica_prueba(uuid,timestamptz) TO service_role;
REVOKE ALL ON FUNCTION public.confirmar_venta_con_evidencia_prueba(uuid,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.confirmar_venta_prueba_interna(uuid,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
