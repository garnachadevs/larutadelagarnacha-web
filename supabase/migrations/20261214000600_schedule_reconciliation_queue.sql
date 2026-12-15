
BEGIN;

DO $migration$
DECLARE
    v_job_id bigint;
BEGIN

    IF NOT EXISTS (
        SELECT 1 FROM pg_extension
        WHERE extname = 'pg_cron'
    ) THEN
        RAISE EXCEPTION 'PG_CRON_NO_DISPONIBLE';
    END IF;

    IF EXISTS (
        SELECT 1 FROM cron.job
        WHERE jobname = 'lrg-procesar-conciliacion-prueba'
    ) THEN
        RAISE EXCEPTION 'PROGRAMADOR_YA_EXISTENTE';
    END IF;

    v_job_id := cron.schedule(
        'lrg-procesar-conciliacion-prueba',
        '5 seconds',
        'SELECT public.procesar_cola_conciliacion_prueba();'
    );

    -- Desactivado inicialmente.
    -- Requiere activacion administrativa explicita.

    PERFORM cron.alter_job(
        v_job_id,
        active := false
    );

    RAISE NOTICE 'OK: Programador de conciliacion creado';

END;
$migration$;

COMMIT;

