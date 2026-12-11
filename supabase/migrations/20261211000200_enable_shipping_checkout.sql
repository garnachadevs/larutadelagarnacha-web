-- Ejecutar con el servidor Next.js detenido y el checkout nuevo ya copiado.
BEGIN;
SET LOCAL lock_timeout = '5s';
REVOKE EXECUTE ON FUNCTION public.crear_pedido_reservado(uuid,uuid,jsonb)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.crear_pedido_con_entrega(uuid,uuid,jsonb,text,jsonb) TO service_role;
COMMIT;
