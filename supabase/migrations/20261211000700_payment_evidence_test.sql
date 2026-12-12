-- Evidencia de verificacion en ambiente de prueba. No habilita ventas.
BEGIN;
SET LOCAL lock_timeout='5s';
SET LOCAL statement_timeout='60s';

-- Lista autorizada de cuentas ficticias de este proyecto de desarrollo.
-- No contiene credenciales. La identidad del titular del token debe ser
-- verificada por el adaptador contra /users/me antes de llamar a la RPC.
CREATE TABLE public.cuentas_pago_prueba (
  unica boolean PRIMARY KEY DEFAULT true CHECK (unica),
  vendedor_id text NOT NULL CHECK (vendedor_id ~ '^[0-9]{1,30}$'),
  comprador_id text NOT NULL CHECK (comprador_id ~ '^[0-9]{1,30}$'),
  pais text NOT NULL DEFAULT 'MX' CHECK (pais='MX'),
  CHECK (vendedor_id<>comprador_id)
);
INSERT INTO public.cuentas_pago_prueba(vendedor_id,comprador_id)
VALUES ('3898259156','3898253258');

-- Version historica, no una autorizacion permanente. No almacenar datos
-- de tarjetas, nombres, correos, tokens ni payloads completos.
CREATE TABLE public.evidencias_pago_prueba (
  pago_id uuid NOT NULL REFERENCES public.pagos(id) ON DELETE RESTRICT,
  version_proveedor timestamptz NOT NULL CHECK (isfinite(version_proveedor)),
  vendedor_id text NOT NULL CHECK (vendedor_id ~ '^[0-9]{1,30}$'),
  comprador_id text NOT NULL CHECK (comprador_id ~ '^[0-9]{1,30}$'),
  origen text NOT NULL CHECK (origen IN ('consulta','webhook','conciliacion')),
  fecha_verificacion timestamptz NOT NULL DEFAULT clock_timestamp(),
  invalidada boolean NOT NULL DEFAULT false,
  CHECK (vendedor_id<>comprador_id),
  PRIMARY KEY(pago_id,version_proveedor)
);
ALTER TABLE public.cuentas_pago_prueba ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.evidencias_pago_prueba ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cuentas_pago_prueba,public.evidencias_pago_prueba FROM PUBLIC,anon,authenticated,service_role;

-- En el futuro, solo un adaptador de confianza invocara esta funcion tras
-- consultar el pago individual y comprobar /users/me (ID, test_user y MX).
-- Los argumentos NO son por si mismos prueba criptografica de Mercado Pago.
-- Reutiliza el RPC de observacion, en la misma transaccion y con el mismo
-- orden de locks (intento -> pago). No toma locks de pedido ni de stock.
CREATE FUNCTION public.registrar_pago_con_evidencia_prueba(
  p_referencia text,p_id_pago text,p_cuenta text,p_monto bigint,p_moneda text,
  p_estado text,p_detalle text,p_live_mode boolean,p_actualizado timestamptz,p_aprobado timestamptz,
  p_vendedor_verificado text,p_comprador_observado text,p_origen text
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
DECLARE
  v_config public.cuentas_pago_prueba%ROWTYPE;
  v_intento public.intentos_pago%ROWTYPE;
  v_pago public.pagos%ROWTYPE;
  v_registro jsonb;
  v_valida boolean;
  v_invalidada boolean;
BEGIN
  IF p_origen IS NULL OR p_origen NOT IN ('consulta','webhook','conciliacion')
    OR (p_vendedor_verificado IS NOT NULL AND p_vendedor_verificado !~ '^[0-9]{1,30}$')
    OR (p_comprador_observado IS NOT NULL AND p_comprador_observado !~ '^[0-9]{1,30}$') THEN
    RAISE EXCEPTION 'EVIDENCIA_INVALIDA';
  END IF;
  SELECT * INTO STRICT v_config FROM public.cuentas_pago_prueba WHERE unica FOR SHARE;
  v_registro:=public.registrar_pago_observado(p_referencia,p_id_pago,p_cuenta,p_monto,p_moneda,
    p_estado,p_detalle,p_live_mode,p_actualizado,p_aprobado);
  IF v_registro->>'resultado'='antiguo' THEN
    RETURN v_registro||jsonb_build_object('evidencia','version_antigua');
  END IF;
  SELECT * INTO STRICT v_pago FROM public.pagos WHERE id=(v_registro->>'id')::uuid;
  SELECT * INTO STRICT v_intento FROM public.intentos_pago WHERE id=v_pago.intento_id;
  -- Solo pagos aprobados y version exacta; no inferir el ambiente de live_mode.
  v_valida:=coalesce(
    v_intento.modo='prueba' AND v_pago.modo='prueba'
    AND v_intento.estado_preferencia='lista'
    AND p_vendedor_verificado=v_config.vendedor_id
    AND p_comprador_observado=v_config.comprador_id
    AND v_pago.id_cuenta_observada=v_config.vendedor_id
    AND v_intento.id_cuenta_proveedor=v_config.vendedor_id
    AND v_pago.referencia_observada=v_intento.referencia_externa
    AND v_pago.monto_observado_centavos=v_intento.monto_esperado_centavos
    AND v_pago.moneda_observada='MXN' AND v_intento.moneda='MXN'
    AND v_pago.estado_proveedor='approved' AND v_pago.detalle_proveedor='accredited'
    AND v_pago.live_mode_proveedor IS NOT NULL
    AND v_pago.fecha_actualizacion_proveedor=p_actualizado
    AND v_pago.fecha_aprobacion_proveedor>=v_intento.fecha_creacion
    AND v_pago.fecha_aprobacion_proveedor<=p_actualizado
    AND p_actualizado<=clock_timestamp(),false);
  IF NOT v_valida THEN
    -- Una observacion incompatible en la misma version invalida la constancia.
    -- No se guarda el ID de un comprador no autorizado.
    UPDATE public.evidencias_pago_prueba SET invalidada=true
    WHERE pago_id=v_pago.id AND version_proveedor=p_actualizado;
    RETURN v_registro||jsonb_build_object('evidencia','revision');
  END IF;
  INSERT INTO public.evidencias_pago_prueba(pago_id,version_proveedor,vendedor_id,comprador_id,origen)
    VALUES(v_pago.id,p_actualizado,v_config.vendedor_id,v_config.comprador_id,p_origen)
  ON CONFLICT(pago_id,version_proveedor) DO UPDATE
    SET fecha_verificacion=clock_timestamp(),origen=excluded.origen,
      invalidada=public.evidencias_pago_prueba.invalidada
        OR public.evidencias_pago_prueba.vendedor_id<>excluded.vendedor_id
        OR public.evidencias_pago_prueba.comprador_id<>excluded.comprador_id
    RETURNING invalidada INTO v_invalidada;
  RETURN v_registro||jsonb_build_object('evidencia',CASE WHEN v_invalidada THEN 'revision' ELSE 'registrada' END);
END; $$;
-- NO conceder EXECUTE al backend hasta unificar los adaptadores y la UI.
REVOKE ALL ON FUNCTION public.registrar_pago_con_evidencia_prueba(text,text,text,bigint,text,text,text,boolean,timestamptz,timestamptz,text,text,text)
FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
