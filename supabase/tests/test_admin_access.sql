
BEGIN;

SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '5s';

DO $test$
BEGIN

    IF (
        SELECT count(*) FROM public.perfiles
    ) <> 2 OR EXISTS (
        SELECT 1 FROM public.administradores_panel
    ) THEN
        RAISE EXCEPTION 'FALLO: Estado inicial inesperado';
    END IF;

    RAISE NOTICE 'OK: Estado inicial preparado';

END;
$test$;


SELECT id AS admin_id
FROM public.perfiles
ORDER BY id
LIMIT 1
\gset

SELECT id AS cliente_id
FROM public.perfiles
ORDER BY id
OFFSET 1
LIMIT 1
\gset


-- PRUEBA 1: USUARIO ANONIMO

SET LOCAL ROLE anon;

DO $test$
BEGIN

    BEGIN
        PERFORM public.es_administrador_panel();

        RAISE EXCEPTION 'FALLO: Anonimo autorizado';

    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Usuario anonimo bloqueado';
    END;

END;
$test$;

RESET ROLE;


-- PRUEBA 2: SIN IDENTIDAD AUTENTICADA

SET LOCAL ROLE authenticated;

SELECT
    set_config('request.jwt.claim.sub', '', true) AS sub_config,
    set_config('request.jwt.claims', '{}', true) AS jwt_config
\gset

DO $test$
BEGIN

    IF public.es_administrador_panel() IS DISTINCT FROM false THEN
        RAISE EXCEPTION 'FALLO: Acceso sin identidad';
    END IF;

    RAISE NOTICE 'OK: Acceso sin identidad bloqueado';

END;
$test$;

RESET ROLE;


-- PREPARAR ADMINISTRADOR TEMPORAL

INSERT INTO public.administradores_panel (
    usuario_id,
    activo
)
VALUES (
    :'admin_id'::uuid,
    true
);


-- PRUEBA 3: CLIENTE NORMAL

SET LOCAL ROLE authenticated;

SELECT
    set_config(
        'request.jwt.claim.sub',
        :'cliente_id',
        true
    ) AS sub_config,

    set_config(
        'request.jwt.claims',
        json_build_object(
            'sub', :'cliente_id',
            'role', 'authenticated'
        )::text,
        true
    ) AS jwt_config
\gset

DO $test$
BEGIN

    IF public.es_administrador_panel() IS DISTINCT FROM false THEN
        RAISE EXCEPTION 'FALLO: Cliente autorizado';
    END IF;

    RAISE NOTICE 'OK: Cliente normal bloqueado';

    BEGIN

        INSERT INTO public.administradores_panel (
            usuario_id
        )
        VALUES (
            auth.uid()
        );

        RAISE EXCEPTION 'FALLO: Elevacion de privilegios';

    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Cliente no puede hacerse administrador';
    END;

END;
$test$;

RESET ROLE;


-- PRUEBA 4: ADMINISTRADOR ACTIVO

SET LOCAL ROLE authenticated;

SELECT
    set_config(
        'request.jwt.claim.sub',
        :'admin_id',
        true
    ) AS sub_config,

    set_config(
        'request.jwt.claims',
        json_build_object(
            'sub', :'admin_id',
            'role', 'authenticated'
        )::text,
        true
    ) AS jwt_config
\gset

DO $test$
BEGIN

    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'FALLO: Administrador rechazado';
    END IF;

    RAISE NOTICE 'OK: Administrador activo autorizado';

END;
$test$;


-- PRUEBA 5: ACCESO DIRECTO A PERMISOS

DO $test$
BEGIN

    BEGIN

        PERFORM 1 FROM public.administradores_panel;

        RAISE EXCEPTION 'FALLO: Lectura directa permitida';

    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Lectura directa bloqueada';
    END;

    BEGIN

        UPDATE public.administradores_panel
        SET activo = false
        WHERE usuario_id = auth.uid();

        RAISE EXCEPTION 'FALLO: Modificacion directa permitida';

    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Modificacion directa bloqueada';
    END;

    BEGIN

        DELETE FROM public.administradores_panel
        WHERE usuario_id = auth.uid();

        RAISE EXCEPTION 'FALLO: Eliminacion directa permitida';

    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Eliminacion directa bloqueada';
    END;

END;
$test$;

RESET ROLE;


-- PRUEBA 6: REVOCACION DEL ACCESO

UPDATE public.administradores_panel
SET activo = false
WHERE usuario_id = :'admin_id'::uuid;

SET LOCAL ROLE authenticated;

DO $test$
BEGIN

    IF public.es_administrador_panel() IS DISTINCT FROM false THEN
        RAISE EXCEPTION 'FALLO: Revocacion inefectiva';
    END IF;

    RAISE NOTICE 'OK: Administrador desactivado bloqueado';

END;
$test$;

RESET ROLE;


-- REVERTIR TODOS LOS CAMBIOS

ROLLBACK;


-- PRUEBA 7: INTEGRIDAD FINAL

DO $test$
BEGIN

    IF EXISTS (
        SELECT 1 FROM public.administradores_panel
    ) OR (
        SELECT count(*) FROM public.perfiles
    ) <> 2 OR (
        SELECT count(*) FROM public.pedidos
    ) <> 3 OR (
        SELECT count(*) FROM public.boletos_tour_prueba
    ) <> 3 THEN

        RAISE EXCEPTION 'FALLO: Integridad final';

    END IF;

    RAISE NOTICE 'OK: Sin administradores permanentes';
    RAISE NOTICE 'OK: Datos originales conservados';
    RAISE NOTICE 'OK: TODAS LAS PRUEBAS ADMINISTRATIVAS SUPERADAS';

END;
$test$;
