\set ON_ERROR_STOP on
\if :{?qa_admin_id}
\else
  \echo ERROR: Ejecutar mediante scripts/qa-admin-mfa-recovery.mjs --regression
  \quit 1
\endif

BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL statement_timeout = '40s';
SET LOCAL lock_timeout = '5s';

CREATE TEMP TABLE qa_ventas_baseline AS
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

SELECT p.id AS cliente_a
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

SELECT p.id AS cliente_b
FROM public.perfiles p
WHERE p.id <> :'cliente_a'::uuid
AND NOT EXISTS (
    SELECT 1 FROM public.pedidos q
    WHERE q.usuario_id = p.id AND q.estado = 'reservado'
)
-- Preferir otro cliente normal. Si solo hay uno, el perfil
-- administrativo puede servir como segundo comprador de prueba.
ORDER BY EXISTS (
    SELECT 1 FROM public.administradores_panel a
    WHERE a.usuario_id = p.id AND a.activo
), p.id LIMIT 1
\gset

SELECT v.id AS variante_id
FROM public.variantes_producto v
JOIN public.productos p ON p.id = v.producto_id
JOIN public.inventario i ON i.variante_id = v.id
WHERE v.activo AND p.estado = 'publicado' AND i.disponibles >= 1
ORDER BY v.id LIMIT 1
\gset

-- Guardar identificadores de prueba, sin mostrar datos personales.
SELECT
    set_config('lrg.qa_ventas_cliente_a', :'cliente_a', true) AS qa_a,
    set_config('lrg.qa_ventas_cliente_b', :'cliente_b', true) AS qa_b,
    set_config('lrg.qa_ventas_variante', :'variante_id', true) AS qa_variante
\gset

DO $test$
BEGIN
    IF has_function_privilege('service_role', 'public.configurar_ventas_sesion_admin(uuid,boolean)', 'EXECUTE')
       OR has_function_privilege('anon', 'public.configurar_ventas_sesion_admin(uuid,boolean)', 'EXECUTE')
       OR NOT has_function_privilege('authenticated', 'public.configurar_ventas_sesion_admin(uuid,boolean)', 'EXECUTE')
       OR has_column_privilege('anon', 'public.sesiones_tour', 'ventas_suspendidas', 'UPDATE')
       OR has_column_privilege('authenticated', 'public.sesiones_tour', 'ventas_suspendidas', 'UPDATE')
       OR NOT has_column_privilege('anon', 'public.sesiones_tour', 'ventas_suspendidas', 'SELECT')
    THEN
        RAISE EXCEPTION 'FALLO: Permisos de suspension incorrectos';
    END IF;
    RAISE NOTICE 'OK: Permisos administrativos y lectura publica correctos';
END;
$test$;

SET LOCAL ROLE anon;
DO $test$
BEGIN
    BEGIN
        PERFORM public.configurar_ventas_sesion_admin(
            '3f069e1a-9ed9-4ea4-9b90-3a2b3ec4081f', true
        );
        RAISE EXCEPTION 'FALLO: Suspension anonima permitida';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Suspension anonima bloqueada';
    END;
END;
$test$;
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT
    set_config('request.jwt.claim.sub', :'cliente_a', true) AS sub,
    set_config('request.jwt.claims',
        json_build_object('sub', :'cliente_a', 'role', 'authenticated')::text, true) AS claims
\gset
DO $test$
BEGIN
    BEGIN
        PERFORM public.configurar_ventas_sesion_admin(
            '3f069e1a-9ed9-4ea4-9b90-3a2b3ec4081f', true
        );
        RAISE EXCEPTION 'FALLO: Suspension de cliente permitida';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Suspension de cliente bloqueada';
    END;
END;
$test$;

SELECT
    set_config('request.jwt.claim.sub', :'admin_id', true) AS sub,
    set_config('request.jwt.claims',
        json_build_object('sub', :'admin_id', 'role', 'authenticated','aal','aal2','session_id',:'qa_admin_session')::text, true) AS claims
\gset

SELECT public.crear_tour_admin(
    'qa-ventas-' || gen_random_uuid()::text,
    'Tour temporal para suspension QA', NULL, NULL, NULL, 'CDMX', 3
) AS tour_id
\gset

SELECT public.crear_sesion_tour_admin(
    :'tour_id'::uuid,
    (now() AT TIME ZONE 'America/Mexico_City') + interval '9 days',
    (now() AT TIME ZONE 'America/Mexico_City') + interval '9 days 3 hours',
    (now() AT TIME ZONE 'America/Mexico_City') - interval '1 day',
    (now() AT TIME ZONE 'America/Mexico_City') + interval '8 days',
    95000, 12, true
) AS sesion_id
\gset

SELECT public.publicar_sesion_admin(:'sesion_id'::uuid);

SELECT
    set_config('lrg.qa_ventas_tour', :'tour_id', true) AS qa_tour,
    set_config('lrg.qa_ventas_sesion', :'sesion_id', true) AS qa_sesion,
    set_config('lrg.qa_ventas_clave_a', gen_random_uuid()::text, true) AS qa_clave
\gset

RESET ROLE;

-- Reserva existente antes de la suspension.
SELECT public.crear_pedido_reservado(
    current_setting('lrg.qa_ventas_cliente_a')::uuid,
    current_setting('lrg.qa_ventas_clave_a')::uuid,
    jsonb_build_array(jsonb_build_object('tipo', 'tour', 'id', :'sesion_id', 'cantidad', 2))
) AS pedido_a
\gset

SELECT set_config('lrg.qa_ventas_pedido_a', :'pedido_a', true) AS qa_pedido_a
\gset

CREATE TEMP TABLE qa_ventas_snapshot AS
SELECT
    (SELECT to_jsonb(s) FROM public.sesiones_tour s WHERE id = :'sesion_id'::uuid) AS sesion,
    (SELECT to_jsonb(p) FROM public.pedidos p WHERE id = :'pedido_a'::uuid) AS pedido,
    (SELECT jsonb_agg(to_jsonb(i) ORDER BY id) FROM public.pedido_items i
     WHERE pedido_id = :'pedido_a'::uuid) AS items,
    (SELECT to_jsonb(i) FROM public.inventario i
     WHERE variante_id = :'variante_id'::uuid) AS inventario;

-- Pausar desde el panel, con una reserva activa.
SET LOCAL ROLE authenticated;
SELECT public.configurar_ventas_sesion_admin(:'sesion_id'::uuid, true);
SELECT public.configurar_ventas_sesion_admin(:'sesion_id'::uuid, true);

DO $test$
DECLARE v_suspendidas boolean;
BEGIN
    SELECT (e.value->>'ventas_suspendidas')::boolean INTO STRICT v_suspendidas
    FROM public.listar_tours_admin() t
    CROSS JOIN LATERAL jsonb_array_elements(t.sesiones) e(value)
    WHERE t.id = current_setting('lrg.qa_ventas_tour')::uuid
      AND e.value->>'id' = current_setting('lrg.qa_ventas_sesion');

    IF v_suspendidas IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'FALLO: Indicador del panel administrativo';
    END IF;
    RAISE NOTICE 'OK: Suspension visible en panel administrativo';
END;
$test$;

RESET ROLE;
SET LOCAL ROLE anon;

DO $test$
DECLARE v_suspendidas boolean;
BEGIN
    SELECT s.ventas_suspendidas INTO STRICT v_suspendidas
    FROM public.sesiones_tour s
    WHERE s.id = current_setting('lrg.qa_ventas_sesion')::uuid;

    IF v_suspendidas IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'FALLO: Indicador publico incorrecto';
    END IF;

    BEGIN
        UPDATE public.sesiones_tour
        SET ventas_suspendidas = false
        WHERE id = current_setting('lrg.qa_ventas_sesion')::uuid;
        RAISE EXCEPTION 'FALLO: Edicion directa anonima permitida';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Edicion directa anonima bloqueada';
    END;

    RAISE NOTICE 'OK: Sesion suspendida sigue visible en catalogo publico';
END;
$test$;
RESET ROLE;


-- Checkout bajo postgres para preparar pruebas locales, sin otorgar permisos.
DO $test$
DECLARE
    v_id uuid := current_setting('lrg.qa_ventas_sesion')::uuid;
    v_a uuid := current_setting('lrg.qa_ventas_cliente_a')::uuid;
    v_b uuid := current_setting('lrg.qa_ventas_cliente_b')::uuid;
    v_orden uuid := current_setting('lrg.qa_ventas_pedido_a')::uuid;
    v_variante uuid := current_setting('lrg.qa_ventas_variante')::uuid;
    v_original record;
    v_items jsonb;
BEGIN
    SELECT * INTO STRICT v_original FROM qa_ventas_snapshot;

    IF (SELECT to_jsonb(s) - 'ventas_suspendidas' FROM public.sesiones_tour s WHERE id = v_id)
       IS DISTINCT FROM (v_original.sesion - 'ventas_suspendidas')
    THEN
        RAISE EXCEPTION 'FALLO: Suspension modifico otros campos de sesion';
    END IF;

    -- Repetir una solicitud existente conserva la idempotencia.
    IF public.crear_pedido_reservado(
        v_a, current_setting('lrg.qa_ventas_clave_a')::uuid,
        jsonb_build_array(jsonb_build_object('tipo', 'tour', 'id', v_id::text, 'cantidad', 2))
    ) IS DISTINCT FROM v_orden THEN
        RAISE EXCEPTION 'FALLO: Reserva existente perdida';
    END IF;
    RAISE NOTICE 'OK: Reserva existente conserva idempotencia';

    -- Un cliente sin pedido activo no puede crear una reserva nueva.
    BEGIN
        PERFORM public.crear_pedido_reservado(
            v_b, gen_random_uuid(),
            jsonb_build_array(jsonb_build_object('tipo', 'tour', 'id', v_id::text, 'cantidad', 1))
        );
        RAISE EXCEPTION 'FALLO: Venta nueva aceptada durante suspension';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'TOUR_NO_DISPONIBLE' THEN RAISE; END IF;
        RAISE NOTICE 'OK: Nueva reserva bloqueada';
    END;

    v_items := jsonb_build_array(
        jsonb_build_object('tipo', 'producto', 'id', v_variante::text, 'cantidad', 1),
        jsonb_build_object('tipo', 'tour', 'id', v_id::text, 'cantidad', 1)
    );

    BEGIN
        PERFORM public.crear_pedido_con_recogida(v_b, gen_random_uuid(), v_items, v_id);
        RAISE EXCEPTION 'FALLO: Compra con recogida aceptada durante suspension';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'TOUR_NO_DISPONIBLE' THEN RAISE; END IF;
        RAISE NOTICE 'OK: Nueva compra con recogida bloqueada';
    END;

    IF (SELECT to_jsonb(i) FROM public.inventario i WHERE variante_id = v_variante)
       IS DISTINCT FROM v_original.inventario THEN
        RAISE EXCEPTION 'FALLO: Inventario de mercancia alterado por compra rechazada';
    END IF;

    IF (SELECT to_jsonb(p) FROM public.pedidos p WHERE id = v_orden)
       IS DISTINCT FROM v_original.pedido
       OR (SELECT jsonb_agg(to_jsonb(i) ORDER BY id) FROM public.pedido_items i
           WHERE pedido_id = v_orden) IS DISTINCT FROM v_original.items
    THEN
        RAISE EXCEPTION 'FALLO: Pedido preexistente modificado';
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.pedidos p
        WHERE p.usuario_id = v_b AND p.estado = 'reservado'
    ) THEN
        RAISE EXCEPTION 'FALLO: Pedido parcial creado';
    END IF;

    RAISE NOTICE 'OK: Sin pedidos parciales ni inventario alterado';
    RAISE NOTICE 'OK: Reserva previa y condiciones intactas';

END;
$test$;


-- Reanudar y comprobar que la venta funciona nuevamente.
SET LOCAL ROLE authenticated;
SELECT public.configurar_ventas_sesion_admin(:'sesion_id'::uuid, false);
SELECT public.configurar_ventas_sesion_admin(:'sesion_id'::uuid, false);
RESET ROLE;

DO $test$
DECLARE
    v_id uuid := current_setting('lrg.qa_ventas_sesion')::uuid;
    v_b uuid := current_setting('lrg.qa_ventas_cliente_b')::uuid;
    v_variante uuid := current_setting('lrg.qa_ventas_variante')::uuid;
    v_pedido uuid;
    v_baseline record;
    v_original record;
BEGIN
    v_pedido := public.crear_pedido_con_recogida(
        v_b, gen_random_uuid(),
        jsonb_build_array(
            jsonb_build_object('tipo', 'producto', 'id', v_variante::text, 'cantidad', 1),
            jsonb_build_object('tipo', 'tour', 'id', v_id::text, 'cantidad', 1)
        ),
        v_id
    );

    IF NOT EXISTS (
        SELECT 1 FROM public.pedido_entregas e
        WHERE e.pedido_id = v_pedido
          AND e.metodo = 'recogida_tour'
          AND e.sesion_recogida_id = v_id
    ) THEN
        RAISE EXCEPTION 'FALLO: Recogida no disponible tras reanudar';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM public.sesiones_tour s
        WHERE s.id = v_id AND s.estado = 'programada'
          AND NOT s.ventas_suspendidas
          AND s.capacidad = 12 AND s.reservados = 3
          AND s.vendidos = 0 AND s.disponibles = 9
    ) THEN
        RAISE EXCEPTION 'FALLO: Inventario de tour tras reanudar';
    END IF;

    SELECT * INTO STRICT v_original FROM qa_ventas_snapshot;
    IF (SELECT to_jsonb(p) FROM public.pedidos p
        WHERE id = current_setting('lrg.qa_ventas_pedido_a')::uuid)
       IS DISTINCT FROM v_original.pedido
       OR (SELECT jsonb_agg(to_jsonb(i) ORDER BY id) FROM public.pedido_items i
           WHERE pedido_id = current_setting('lrg.qa_ventas_pedido_a')::uuid)
       IS DISTINCT FROM v_original.items
    THEN
        RAISE EXCEPTION 'FALLO: Pedido previo alterado al reanudar';
    END IF;

    SELECT * INTO STRICT v_baseline FROM qa_ventas_baseline;
    IF (SELECT count(*) FROM public.tours) <> v_baseline.tours + 1
       OR (SELECT count(*) FROM public.sesiones_tour) <> v_baseline.sesiones + 1
       OR (SELECT count(*) FROM public.pedidos) <> v_baseline.pedidos + 2
       OR (SELECT count(*) FROM public.pagos) <> v_baseline.pagos
       OR (SELECT count(*) FROM public.boletos_tour_prueba) <> v_baseline.boletos
       OR (SELECT count(*) FROM public.auditoria_administrativa) <> v_baseline.auditoria + 6
    THEN
        RAISE EXCEPTION 'FALLO: Conteos finales o auditoria';
    END IF;

    RAISE NOTICE 'OK: Compra nueva con recogida permitida tras reanudar';
    RAISE NOTICE 'OK: La sesion sigue programada y su inventario es correcto';
    RAISE NOTICE 'OK: Pedidos anteriores, pagos y boletos conservados';
    RAISE NOTICE 'OK: Auditoria de suspension y reanudacion sin duplicados';
    RAISE NOTICE 'OK: TODAS LAS PRUEBAS DE SUSPENSION EJECUTADAS SUPERADAS';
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
