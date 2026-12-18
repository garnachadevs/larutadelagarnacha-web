\set ON_ERROR_STOP on
\if :{?qa_admin_id}
\else
  \echo ERROR: Ejecutar mediante scripts/qa-admin-mfa-recovery.mjs --regression
  \quit 1
\endif

BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL statement_timeout = '40s';
SET LOCAL lock_timeout = '5s';

CREATE TEMP TABLE qa_sesiones_baseline AS
SELECT
    (SELECT count(*) FROM public.tours) AS tours,
    (SELECT count(*) FROM public.sesiones_tour) AS sesiones,
    (SELECT count(*) FROM public.pedidos) AS pedidos,
    (SELECT count(*) FROM public.pagos) AS pagos,
    (SELECT count(*) FROM public.boletos_tour_prueba) AS boletos,
    (SELECT count(*) FROM public.auditoria_administrativa) AS auditoria;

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

SELECT p.id AS cliente_id
FROM public.perfiles p
WHERE NOT EXISTS (
    SELECT 1 FROM public.administradores_panel a
    WHERE a.usuario_id = p.id AND a.activo
)
AND NOT EXISTS (
    SELECT 1 FROM public.pedidos q
    WHERE q.usuario_id = p.id AND q.estado = 'reservado'
)
ORDER BY p.id LIMIT 1
\gset

SELECT set_config('lrg.qa_cliente', :'cliente_id', true) AS config
\gset

-- Comprobar que el rol de servicio no tiene acceso a las RPC administrativas.
DO $test$
BEGIN
    IF has_function_privilege('service_role', 'public.obtener_sesion_admin(uuid)', 'EXECUTE')
       OR has_function_privilege(
           'service_role',
           'public.editar_sesion_admin(uuid,timestamp without time zone,timestamp without time zone,timestamp without time zone,timestamp without time zone,integer,integer,boolean,text)',
           'EXECUTE'
       )
    THEN
        RAISE EXCEPTION 'FALLO: service_role tiene acceso a la edicion administrativa';
    END IF;
    RAISE NOTICE 'OK: RPC administrativas restringidas';
END;
$test$;

SET LOCAL ROLE anon;
DO $test$
BEGIN
    BEGIN
        PERFORM public.obtener_sesion_admin('3f069e1a-9ed9-4ea4-9b90-3a2b3ec4081f');
        RAISE EXCEPTION 'FALLO: Consulta anonima permitida';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Consulta anonima bloqueada';
    END;
    BEGIN
        PERFORM public.editar_sesion_admin(
            '3f069e1a-9ed9-4ea4-9b90-3a2b3ec4081f',
            NULL, NULL, NULL, NULL, NULL, 15, NULL, repeat('0', 32)
        );
        RAISE EXCEPTION 'FALLO: Edicion anonima permitida';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Edicion anonima bloqueada';
    END;
END;
$test$;
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT
    set_config('request.jwt.claim.sub', :'cliente_id', true) AS sub,
    set_config('request.jwt.claims',
        json_build_object('sub', :'cliente_id', 'role', 'authenticated')::text, true) AS claims
\gset
DO $test$
BEGIN
    BEGIN
        PERFORM public.obtener_sesion_admin('3f069e1a-9ed9-4ea4-9b90-3a2b3ec4081f');
        RAISE EXCEPTION 'FALLO: Consulta de cliente permitida';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Consulta de cliente bloqueada';
    END;
    BEGIN
        PERFORM public.editar_sesion_admin(
            '3f069e1a-9ed9-4ea4-9b90-3a2b3ec4081f',
            NULL, NULL, NULL, NULL, NULL, 15, NULL, repeat('0', 32)
        );
        RAISE EXCEPTION 'FALLO: Edicion de cliente permitida';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Edicion de cliente bloqueada';
    END;
END;
$test$;

SELECT
    set_config('request.jwt.claim.sub', :'admin_id', true) AS sub,
    set_config('request.jwt.claims',
        json_build_object('sub', :'admin_id', 'role', 'authenticated','aal','aal2','session_id',:'qa_admin_session')::text, true) AS claims
\gset

-- Crear y editar sesiones ficticias con fechas relativas al momento de prueba.
DO $test$
DECLARE
    v_tour uuid;
    v_borrador uuid;
    v_programada uuid;
    v_ahora timestamp := date_trunc('minute',
        clock_timestamp() AT TIME ZONE 'America/Mexico_City');
    v_a record;
    v_b record;
    v_p record;
BEGIN
    v_tour := public.crear_tour_admin(
        'qa-sesion-' || replace(gen_random_uuid()::text, '-', ''),
        'Tour temporal para pruebas de sesion', NULL,
        NULL, NULL, 'CDMX', 3
    );

    v_borrador := public.crear_sesion_tour_admin(
        v_tour, v_ahora + interval '7 days', v_ahora + interval '7 days 3 hours',
        v_ahora - interval '1 day', v_ahora + interval '2 days',
        120000, 12, true
    );

    v_programada := public.crear_sesion_tour_admin(
        v_tour, v_ahora + interval '14 days', v_ahora + interval '14 days 3 hours',
        v_ahora - interval '1 day', v_ahora + interval '2 days',
        95000, 18, true
    );

    SELECT * INTO STRICT v_a FROM public.obtener_sesion_admin(v_borrador);
    IF NOT v_a.editable OR v_a.tiene_compromisos OR v_a.estado <> 'borrador' THEN
        RAISE EXCEPTION 'FALLO: Estado inicial del borrador';
    END IF;

    PERFORM public.editar_sesion_admin(
        v_borrador, v_ahora + interval '8 days', v_ahora + interval '8 days 3 hours',
        v_ahora - interval '2 days', v_ahora + interval '3 days',
        125000, 15, false, v_a.version
    );
    SELECT * INTO STRICT v_b FROM public.obtener_sesion_admin(v_borrador);

    IF v_b.estado <> 'borrador' OR v_b.capacidad <> 15
       OR v_b.precio_centavos <> 125000 OR v_b.entrega_merch_habilitada
       OR v_b.inicio_local <> v_ahora + interval '8 days'
       OR v_b.fin_local <> v_ahora + interval '8 days 3 hours'
       OR v_b.ventas_desde_local <> v_ahora - interval '2 days'
       OR v_b.ventas_hasta_local <> v_ahora + interval '3 days'
       OR v_b.disponibles <> 15 OR v_b.reservados <> 0 OR v_b.vendidos <> 0
       OR v_b.version = v_a.version
    THEN RAISE EXCEPTION 'FALLO: Edicion borrador'; END IF;
    RAISE NOTICE 'OK: Borrador y sus horarios editados';

    BEGIN
        PERFORM public.editar_sesion_admin(
            v_borrador, NULL, NULL, NULL, NULL, NULL, 16, NULL, v_a.version
        );
        RAISE EXCEPTION 'FALLO: Version vieja aceptada';
    EXCEPTION WHEN serialization_failure THEN
        RAISE NOTICE 'OK: Version vieja bloqueada';
    END;

    BEGIN
        PERFORM public.editar_sesion_admin(
            v_borrador, NULL, NULL, NULL, NULL, NULL, 0, NULL, v_b.version
        );
        RAISE EXCEPTION 'FALLO: Capacidad cero aceptada';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: Capacidad invalida rechazada';
    END;

    BEGIN
        PERFORM public.editar_sesion_admin(
            v_borrador, NULL, NULL, NULL,
            v_b.inicio_local + interval '1 hour',
            NULL, 15, NULL, v_b.version
        );
        RAISE EXCEPTION 'FALLO: Horario de venta invalido aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: Horarios invalidos rechazados';
    END;

    BEGIN
        PERFORM public.editar_sesion_admin(
            v_borrador, NULL, NULL, NULL, NULL, 0, 15, NULL, v_b.version
        );
        RAISE EXCEPTION 'FALLO: Precio cero aceptado';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: Precio invalido rechazado';
    END;

    BEGIN
        PERFORM public.editar_sesion_admin(
            v_borrador, v_ahora + interval '14 days', v_ahora + interval '14 days 3 hours',
            NULL, NULL, NULL, 15, NULL, v_b.version
        );
        RAISE EXCEPTION 'FALLO: Sesion duplicada aceptada';
    EXCEPTION WHEN unique_violation THEN
        RAISE NOTICE 'OK: Inicio duplicado rechazado';
    END;

    -- Sin cambios: devuelve el ID y no crea auditoria.
    PERFORM public.editar_sesion_admin(
        v_borrador, NULL, NULL, NULL, NULL, NULL, 15, NULL, v_b.version
    );

    PERFORM public.publicar_sesion_admin(v_programada);
    SELECT * INTO STRICT v_p FROM public.obtener_sesion_admin(v_programada);
    IF v_p.estado <> 'programada' OR v_p.tiene_compromisos OR NOT v_p.editable THEN
        RAISE EXCEPTION 'FALLO: Sesion programada no editable';
    END IF;

    PERFORM public.editar_sesion_admin(
        v_programada, v_p.inicio_local + interval '1 day', v_p.fin_local + interval '1 day',
        NULL, NULL, 99000, 20, NULL, v_p.version
    );
    SELECT * INTO STRICT v_p FROM public.obtener_sesion_admin(v_programada);
    IF v_p.estado <> 'programada' OR v_p.precio_centavos <> 99000
       OR v_p.capacidad <> 20 OR v_p.tiene_compromisos
       OR v_p.inicio_local <> v_ahora + interval '15 days'
    THEN RAISE EXCEPTION 'FALLO: Edicion programada'; END IF;

    RAISE NOTICE 'OK: Sesion publicada sin pedidos editable';

    PERFORM set_config('lrg.qa_borrador', v_borrador::text, true);
    PERFORM set_config('lrg.qa_programada', v_programada::text, true);
    PERFORM set_config('lrg.qa_version_previa', v_p.version, true);
END;
$test$;

RESET ROLE;

-- Crear una reserva real para dos personas usando el RPC interno del checkout.
-- Se invoca como postgres solo para preparar la prueba local; no se otorgan permisos.
SELECT public.crear_pedido_reservado(
    current_setting('lrg.qa_cliente')::uuid,
    gen_random_uuid(),
    jsonb_build_array(jsonb_build_object(
        'tipo', 'tour',
        'id', current_setting('lrg.qa_programada'),
        'cantidad', 2
    ))
) AS pedido_id
\gset

SELECT set_config('lrg.qa_pedido', :'pedido_id', true) AS config
\gset

CREATE TEMP TABLE qa_sesion_pedido_snapshot AS
SELECT
    (SELECT to_jsonb(p) FROM public.pedidos p
     WHERE p.id = :'pedido_id'::uuid) AS pedido,
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.id) FROM public.pedido_items i
     WHERE i.pedido_id = :'pedido_id'::uuid) AS items;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE
    v_id uuid := current_setting('lrg.qa_programada')::uuid;
    v_s record;
    v_final record;
BEGIN
    SELECT * INTO STRICT v_s FROM public.obtener_sesion_admin(v_id);
    IF NOT v_s.tiene_compromisos OR v_s.reservados <> 2
       OR v_s.vendidos <> 0 OR v_s.disponibles <> 18
    THEN RAISE EXCEPTION 'FALLO: Reserva no detectada'; END IF;
    RAISE NOTICE 'OK: Reserva real detectada';

    BEGIN
        PERFORM public.editar_sesion_admin(
            v_id, NULL, NULL, NULL, NULL, NULL, 21, NULL,
            current_setting('lrg.qa_version_previa')
        );
        RAISE EXCEPTION 'FALLO: Version anterior a reserva aceptada';
    EXCEPTION WHEN serialization_failure THEN
        RAISE NOTICE 'OK: Reserva invalida la version anterior';
    END;

    BEGIN
        PERFORM public.editar_sesion_admin(
            v_id, NULL, NULL, NULL, NULL, 100000, 20, NULL, v_s.version
        );
        RAISE EXCEPTION 'FALLO: Precio comprometido cambiado';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: Precio reservado protegido';
    END;

    BEGIN
        PERFORM public.editar_sesion_admin(
            v_id, v_s.inicio_local + interval '1 hour', NULL,
            NULL, NULL, NULL, 20, NULL, v_s.version
        );
        RAISE EXCEPTION 'FALLO: Fecha comprometida cambiada';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: Fecha reservada protegida';
    END;

    BEGIN
        PERFORM public.editar_sesion_admin(
            v_id, NULL, NULL, NULL, v_s.ventas_hasta_local + interval '1 hour',
            NULL, 20, NULL, v_s.version
        );
        RAISE EXCEPTION 'FALLO: Ventas comprometidas cambiadas';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: Cierre de ventas protegido';
    END;

    BEGIN
        PERFORM public.editar_sesion_admin(
            v_id, NULL, NULL, NULL, NULL, NULL, 20,
            NOT v_s.entrega_merch_habilitada, v_s.version
        );
        RAISE EXCEPTION 'FALLO: Recogida comprometida cambiada';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: Recogida protegida';
    END;

    BEGIN
        PERFORM public.editar_sesion_admin(
            v_id, NULL, NULL, NULL, NULL, NULL, 19, NULL, v_s.version
        );
        RAISE EXCEPTION 'FALLO: Capacidad comprometida reducida';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: Reduccion de capacidad bloqueada';
    END;

    PERFORM public.editar_sesion_admin(
        v_id, NULL, NULL, NULL, NULL, NULL, 25, NULL, v_s.version
    );
    SELECT * INTO STRICT v_final FROM public.obtener_sesion_admin(v_id);
    IF v_final.capacidad <> 25 OR v_final.reservados <> 2 OR v_final.vendidos <> 0
       OR v_final.disponibles <> 23 OR v_final.precio_centavos <> v_s.precio_centavos
       OR v_final.inicio_local <> v_s.inicio_local OR v_final.fin_local <> v_s.fin_local
       OR v_final.ventas_desde_local <> v_s.ventas_desde_local
       OR v_final.ventas_hasta_local <> v_s.ventas_hasta_local
       OR v_final.entrega_merch_habilitada IS DISTINCT FROM v_s.entrega_merch_habilitada
    THEN RAISE EXCEPTION 'FALLO: Aumento de capacidad'; END IF;
    RAISE NOTICE 'OK: Capacidad aumentada sin alterar reserva';

    -- Repeticion sin cambios.
    PERFORM public.editar_sesion_admin(
        v_id, NULL, NULL, NULL, NULL, NULL, 25, NULL, v_final.version
    );
END;
$test$;

RESET ROLE;

-- Marcar exclusivamente el borrador ficticio como cancelado para probar el guard.
UPDATE public.sesiones_tour
SET estado = 'cancelada'
WHERE id = current_setting('lrg.qa_borrador')::uuid;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE
    v_s record;
BEGIN
    SELECT * INTO STRICT v_s
    FROM public.obtener_sesion_admin(current_setting('lrg.qa_borrador')::uuid);
    IF v_s.editable THEN RAISE EXCEPTION 'FALLO: Cancelada figura editable'; END IF;
    BEGIN
        PERFORM public.editar_sesion_admin(
            v_s.id, NULL, NULL, NULL, NULL, NULL, v_s.capacidad + 1,
            NULL, v_s.version
        );
        RAISE EXCEPTION 'FALLO: Sesion cancelada editada';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: Sesion cancelada bloqueada';
    END;
END;
$test$;
RESET ROLE;

DO $test$
DECLARE
    v_original record;
    v_baseline record;
    v_pedido uuid := current_setting('lrg.qa_pedido')::uuid;
BEGIN
    SELECT * INTO STRICT v_original FROM qa_sesion_pedido_snapshot;
    SELECT * INTO STRICT v_baseline FROM qa_sesiones_baseline;
    IF v_original.pedido IS DISTINCT FROM (
        SELECT to_jsonb(p) FROM public.pedidos p WHERE p.id = v_pedido
    ) OR v_original.items IS DISTINCT FROM (
        SELECT jsonb_agg(to_jsonb(i) ORDER BY i.id)
        FROM public.pedido_items i WHERE i.pedido_id = v_pedido
    ) THEN
        RAISE EXCEPTION 'FALLO: Pedido o lineas modificados';
    END IF;

    IF (SELECT count(*) FROM public.tours) <> v_baseline.tours + 1
       OR (SELECT count(*) FROM public.sesiones_tour) <> v_baseline.sesiones + 2
       OR (SELECT count(*) FROM public.pedidos) <> v_baseline.pedidos + 1
       OR (SELECT count(*) FROM public.pagos) <> v_baseline.pagos
       OR (SELECT count(*) FROM public.boletos_tour_prueba) <> v_baseline.boletos
       OR (SELECT count(*) FROM public.auditoria_administrativa) <> v_baseline.auditoria + 8
    THEN RAISE EXCEPTION 'FALLO: Conteos comerciales o auditoria'; END IF;

    RAISE NOTICE 'OK: Pedido, precio y fechas originales conservados';
    RAISE NOTICE 'OK: Pagos y boletos conservados';
    RAISE NOTICE 'OK: Auditoria correcta, sin duplicar guardados';
    RAISE NOTICE 'OK: TODAS LAS PRUEBAS FUNCIONALES EJECUTADAS SUPERADAS';
END;
$test$;

ROLLBACK;

SELECT
    (SELECT count(*) FROM public.tours) AS tours,
    (SELECT count(*) FROM public.sesiones_tour) AS sesiones,
    (SELECT count(*) FROM public.pedidos) AS pedidos,
    (SELECT count(*) FROM public.pagos) AS pagos,
    (SELECT count(*) FROM public.boletos_tour_prueba) AS boletos,
    (SELECT count(*) FROM public.auditoria_administrativa) AS auditoria;
