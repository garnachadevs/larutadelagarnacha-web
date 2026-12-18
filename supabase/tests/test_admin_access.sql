\set ON_ERROR_STOP on
\if :{?qa_admin_id}
\else
  \echo ERROR: Ejecutar mediante scripts/qa-admin-mfa-recovery.mjs --regression
  \quit 1
\endif

BEGIN;

SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '5s';

SELECT md5(jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.usuario_id) FROM public.administradores_panel a),
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.perfiles p),
    (SELECT count(*) FROM public.pedidos),
    (SELECT count(*) FROM public.boletos_tour_prueba)
)::text) AS qa_access_digest
\gset

-- Identidad temporal creada por el runner; nunca seleccionar el administrador real.
SELECT u.id AS admin_id, s.id AS qa_admin_session
FROM auth.users u
JOIN public.administradores_panel a ON a.usuario_id=u.id AND a.activo
JOIN auth.sessions s ON s.user_id=u.id AND s.aal='aal2'
JOIN auth.mfa_factors f ON f.id=s.factor_id AND f.user_id=u.id
JOIN public.administradores_factores_mfa m ON m.factor_id=f.id AND m.usuario_id=u.id
WHERE u.id=:'qa_admin_id'::uuid
  AND u.email LIKE 'mfa-recovery-qa-%@example.com'
  AND f.factor_type='totp' AND f.status='verified' AND m.fecha_revocacion IS NULL
  AND (s.not_after IS NULL OR s.not_after>statement_timestamp())
ORDER BY s.updated_at DESC NULLS LAST,s.id LIMIT 1
\gset

SELECT p.id AS cliente_id FROM public.perfiles p
WHERE NOT EXISTS (SELECT 1 FROM public.administradores_panel a WHERE a.usuario_id=p.id)
ORDER BY p.id LIMIT 1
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
            'role', 'authenticated', 'aal', 'aal2', 'session_id', :'qa_admin_session'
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
SELECT md5(jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.usuario_id) FROM public.administradores_panel a),
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.perfiles p),
    (SELECT count(*) FROM public.pedidos),
    (SELECT count(*) FROM public.boletos_tour_prueba)
)::text)=:'qa_access_digest' AS qa_access_unchanged
\gset
\if :qa_access_unchanged
\echo OK: Datos originales conservados
\else
DO $test$ BEGIN RAISE EXCEPTION 'FALLO: Integridad final'; END; $test$;
\endif
\echo OK: TODAS LAS PRUEBAS ADMINISTRATIVAS SUPERADAS
