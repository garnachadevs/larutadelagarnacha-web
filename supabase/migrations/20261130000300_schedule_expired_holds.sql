-- Fase 4: ejecutar en desarrollo, antes de integrar pagos reales.
-- Requiere habilitar Supabase Cron (pg_cron).
BEGIN;

CREATE OR REPLACE FUNCTION public.expirar_pedidos_vencidos()
RETURNS integer
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
SET lock_timeout = '3s'
AS $func$
DECLARE
    v_id uuid;
    v_total integer := 0;
BEGIN
    FOR v_id IN
        SELECT p.id
        FROM public.pedidos AS p
        WHERE p.estado = 'reservado'
          AND p.fecha_expiracion <= statement_timestamp()
        ORDER BY p.fecha_expiracion, p.id
        LIMIT 25
        FOR UPDATE SKIP LOCKED
    LOOP
        IF public.liberar_pedido_reservado(v_id, 'expirado') THEN
            v_total := v_total + 1;
        END IF;
    END LOOP;
    RETURN v_total;
END;
$func$;

REVOKE ALL ON FUNCTION public.expirar_pedidos_vencidos()
    FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.expirar_pedidos_vencidos()
    TO postgres;

SELECT cron.schedule(
    'lrg-expirar-pedidos-vencidos',
    '* * * * *',
    'SELECT public.expirar_pedidos_vencidos();'
) AS job_id;

COMMIT;
