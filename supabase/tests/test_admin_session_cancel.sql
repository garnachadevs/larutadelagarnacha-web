\set ON_ERROR_STOP on
\if :{?qa_admin_id}
\else
  \echo ERROR: Ejecutar mediante scripts/qa-admin-mfa-recovery.mjs --regression
  \quit 1
\endif

BEGIN ISOLATION LEVEL READ COMMITTED;
SET LOCAL statement_timeout = '40s';
SET LOCAL lock_timeout = '5s';

CREATE TEMP TABLE qa_cancel_base AS
SELECT
    (SELECT count(*) FROM public.tours) AS tours,
    (SELECT count(*) FROM public.sesiones_tour) AS sesiones,
    (SELECT count(*) FROM public.pedidos) AS pedidos,
    (SELECT count(*) FROM public.pagos) AS pagos,
    (SELECT count(*) FROM public.boletos_tour_prueba) AS boletos,
    (SELECT count(*) FROM public.pedido_entregas) AS entregas,
    (SELECT count(*) FROM public.asignaciones_acceso_tour) AS asignaciones,
    (SELECT count(*) FROM public.auditoria_administrativa) AS auditoria;

CREATE TEMP TABLE qa_cancel_originales AS
SELECT id, to_jsonb(s) AS datos
FROM public.sesiones_tour s;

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

SELECT colaborador_id AS colaborador_id
FROM public.asignaciones_acceso_tour
ORDER BY sesion_tour_id, colaborador_id LIMIT 1
\gset

SELECT v.id AS variante_id
FROM public.variantes_producto v
JOIN public.productos p ON p.id = v.producto_id
JOIN public.inventario i ON i.variante_id = v.id
WHERE v.activo AND p.estado = 'publicado' AND i.disponibles >= 1
ORDER BY v.id LIMIT 1
\gset

SELECT
    set_config('lrg.qa_cancel_cliente', :'cliente_id', true) AS cliente,
    set_config('lrg.qa_cancel_colaborador', :'colaborador_id', true) AS colaborador,
    set_config('lrg.qa_cancel_variante', :'variante_id', true) AS variante
\gset

DO $test$
BEGIN
    IF has_function_privilege('anon', 'public.cancelar_sesion_admin(uuid,text)', 'EXECUTE')
       OR has_function_privilege('service_role', 'public.cancelar_sesion_admin(uuid,text)', 'EXECUTE')
       OR NOT has_function_privilege('authenticated', 'public.cancelar_sesion_admin(uuid,text)', 'EXECUTE')
       OR has_function_privilege('authenticated', 'public.proteger_asignacion_sesion_cancelada()', 'EXECUTE')
       OR has_function_privilege('anon', 'public.proteger_asignacion_sesion_cancelada()', 'EXECUTE')
       OR has_function_privilege('service_role', 'public.proteger_asignacion_sesion_cancelada()', 'EXECUTE')
       OR has_column_privilege('authenticated', 'public.sesiones_tour', 'estado', 'UPDATE')
       OR has_column_privilege('anon', 'public.sesiones_tour', 'estado', 'UPDATE')
    THEN
        RAISE EXCEPTION 'FALLO: Permisos de cancelacion';
    END IF;
    RAISE NOTICE 'OK: Permisos administrativos restringidos';
END;
$test$;

SET LOCAL ROLE authenticated;
SELECT
    set_config('request.jwt.claim.sub', :'admin_id', true) AS sub,
    set_config('request.jwt.claims',
        json_build_object('sub', :'admin_id', 'role', 'authenticated','aal','aal2','session_id',:'qa_admin_session')::text, true) AS claims
\gset

SELECT public.crear_tour_admin(
    'qa-cancelacion-' || gen_random_uuid()::text,
    'Tour temporal de cancelacion QA', NULL, NULL, NULL, 'CDMX', 3
) AS tour_id
\gset

SELECT set_config('lrg.qa_cancel_tour', :'tour_id', true) AS tour
\gset

DO $test$
DECLARE
    v_tour uuid := current_setting('lrg.qa_cancel_tour')::uuid;
    v_clave text;
    v_inicio timestamp;
    v_id uuid;
    v_indice integer := 0;
BEGIN
    FOREACH v_clave IN ARRAY ARRAY[
        'borrador', 'limpia', 'reservada', 'asignada', 'finalizada'
    ]
    LOOP
        v_indice := v_indice + 1;
        v_inicio := date_trunc('minute', clock_timestamp() AT TIME ZONE 'America/Mexico_City')
            + interval '12 days' + v_indice * interval '1 day';

        v_id := public.crear_sesion_tour_admin(
            v_tour,
            v_inicio,
            v_inicio + interval '3 hours',
            (clock_timestamp() AT TIME ZONE 'America/Mexico_City') - interval '1 day',
            v_inicio - interval '1 hour',
            95000, 12, true
        );
        PERFORM set_config('lrg.qa_cancel_' || v_clave, v_id::text, true);
        IF v_clave <> 'borrador' THEN
            PERFORM public.publicar_sesion_admin(v_id);
        END IF;
    END LOOP;
    RAISE NOTICE 'OK: Cinco sesiones temporales preparadas';
END;
$test$;

DO $test$
DECLARE
    v_tour uuid := current_setting('lrg.qa_cancel_tour')::uuid;
    v_clave text;
    v_fila jsonb;
BEGIN
    FOREACH v_clave IN ARRAY ARRAY['borrador', 'limpia', 'reservada', 'asignada', 'finalizada']
    LOOP
        SELECT e.value INTO STRICT v_fila
        FROM public.listar_tours_admin() t
        CROSS JOIN LATERAL jsonb_array_elements(t.sesiones) e(value)
        WHERE t.id = v_tour AND e.value->>'id' = current_setting('lrg.qa_cancel_' || v_clave);

        IF (v_fila->>'cancelable')::boolean IS DISTINCT FROM true
           OR (v_fila->>'tiene_compromisos')::boolean IS DISTINCT FROM false
           OR (v_fila->>'tiene_asignaciones')::boolean IS DISTINCT FROM false
           OR COALESCE(v_fila->>'version_cancelacion', '') !~ '^[0-9a-f]{32}$'
        THEN
            RAISE EXCEPTION 'FALLO: Indicadores administrativos iniciales %', v_clave;
        END IF;

        PERFORM set_config('lrg.qa_cancel_version_' || v_clave,
            v_fila->>'version_cancelacion', true);
    END LOOP;
    RAISE NOTICE 'OK: Listado administrativo incluye elegibilidad y versiones';
END;
$test$;
RESET ROLE;

CREATE TEMP TABLE qa_cancel_limpias AS
SELECT id, to_jsonb(s) - ARRAY['estado','ventas_suspendidas'] AS datos
FROM public.sesiones_tour s
WHERE id IN (
    current_setting('lrg.qa_cancel_borrador')::uuid,
    current_setting('lrg.qa_cancel_limpia')::uuid
);

CREATE TEMP TABLE qa_cancel_inventario AS
SELECT to_jsonb(i) AS datos FROM public.inventario i
WHERE variante_id = :'variante_id'::uuid;

SET LOCAL ROLE anon;
DO $test$
BEGIN
    BEGIN
        PERFORM public.cancelar_sesion_admin(
            current_setting('lrg.qa_cancel_limpia')::uuid,
            current_setting('lrg.qa_cancel_version_limpia')
        );
        RAISE EXCEPTION 'FALLO: Cancelacion anonima autorizada';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Usuario anonimo bloqueado';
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
        PERFORM public.cancelar_sesion_admin(
            current_setting('lrg.qa_cancel_limpia')::uuid,
            current_setting('lrg.qa_cancel_version_limpia')
        );
        RAISE EXCEPTION 'FALLO: Cliente puede cancelar';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Cliente normal bloqueado';
    END;
END;
$test$;

SELECT
    set_config('request.jwt.claim.sub', :'admin_id', true) AS sub,
    set_config('request.jwt.claims',
        json_build_object('sub', :'admin_id', 'role', 'authenticated','aal','aal2','session_id',:'qa_admin_session')::text, true) AS claims
\gset

DO $test$
DECLARE
    v_tour uuid := current_setting('lrg.qa_cancel_tour')::uuid;
    v_borrador uuid := current_setting('lrg.qa_cancel_borrador')::uuid;
    v_limpia uuid := current_setting('lrg.qa_cancel_limpia')::uuid;
    v_anterior text := current_setting('lrg.qa_cancel_version_limpia');
    v_version text;
    v_fila jsonb;
    v_datos record;
BEGIN
    IF public.cancelar_sesion_admin(v_borrador, current_setting('lrg.qa_cancel_version_borrador'))
       IS DISTINCT FROM v_borrador
    THEN
        RAISE EXCEPTION 'FALLO: Cancelacion del borrador';
    END IF;
    RAISE NOTICE 'OK: Borrador sin compromisos cancelado';

    -- Cambiar el estado comercial invalida la confirmacion anterior.
    PERFORM public.configurar_ventas_sesion_admin(v_limpia, true);
    BEGIN
        PERFORM public.cancelar_sesion_admin(v_limpia, v_anterior);
        RAISE EXCEPTION 'FALLO: Version anterior aceptada';
    EXCEPTION WHEN serialization_failure THEN
        RAISE NOTICE 'OK: Version desactualizada bloqueada';
    END;

    SELECT e.value INTO STRICT v_fila
    FROM public.listar_tours_admin() t
    CROSS JOIN LATERAL jsonb_array_elements(t.sesiones) e(value)
    WHERE t.id = v_tour AND e.value->>'id' = v_limpia::text;

    v_version := v_fila->>'version_cancelacion';

    IF v_version IS NOT DISTINCT FROM v_anterior
       OR (v_fila->>'cancelable')::boolean IS DISTINCT FROM true
    THEN
        RAISE EXCEPTION 'FALLO: Version nueva o elegibilidad';
    END IF;

    IF public.cancelar_sesion_admin(v_limpia, v_version) IS DISTINCT FROM v_limpia
       OR public.cancelar_sesion_admin(v_limpia, v_version) IS DISTINCT FROM v_limpia
    THEN
        RAISE EXCEPTION 'FALLO: Cancelacion o idempotencia';
    END IF;

    SELECT * INTO STRICT v_datos FROM public.obtener_sesion_admin(v_limpia);
    IF v_datos.estado <> 'cancelada' OR v_datos.editable
       OR v_datos.capacidad <> 12 OR v_datos.disponibles <> 12
    THEN
        RAISE EXCEPTION 'FALLO: Estado de cancelacion';
    END IF;
    RAISE NOTICE 'OK: Sesion publicada y suspendida cancelada sin alterar capacidad';

    BEGIN
        PERFORM public.publicar_sesion_admin(v_limpia);
        RAISE EXCEPTION 'FALLO: Republicacion permitida';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: Republicacion bloqueada';
    END;
    BEGIN
        PERFORM public.configurar_ventas_sesion_admin(v_limpia, false);
        RAISE EXCEPTION 'FALLO: Reanudacion permitida';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: Reanudacion de sesion cancelada bloqueada';
    END;

    SELECT e.value INTO STRICT v_fila
    FROM public.listar_tours_admin() t
    CROSS JOIN LATERAL jsonb_array_elements(t.sesiones) e(value)
    WHERE t.id = v_tour AND e.value->>'id' = v_limpia::text;

    IF v_fila->>'estado' <> 'cancelada'
       OR (v_fila->>'cancelable')::boolean IS DISTINCT FROM false
       OR (v_fila->>'ventas_suspendidas')::boolean IS DISTINCT FROM false
    THEN
        RAISE EXCEPTION 'FALLO: Listado de sesion cancelada';
    END IF;
    RAISE NOTICE 'OK: Sesion cancelada permanece en listado administrativo';
END;
$test$;
RESET ROLE;

SET LOCAL ROLE anon;
DO $test$
BEGIN
    IF EXISTS (
        SELECT 1 FROM public.sesiones_tour
        WHERE id IN (
            current_setting('lrg.qa_cancel_borrador')::uuid,
            current_setting('lrg.qa_cancel_limpia')::uuid
        )
    ) OR NOT EXISTS (
        SELECT 1 FROM public.tours
        WHERE id = current_setting('lrg.qa_cancel_tour')::uuid
    ) THEN
        RAISE EXCEPTION 'FALLO: Catalogo publico de cancelacion';
    END IF;
    RAISE NOTICE 'OK: RLS oculta sesiones canceladas y conserva el tour publicado';
END;
$test$;
RESET ROLE;

-- Probar el checkout real contra la sesion cancelada.
DO $test$
DECLARE
    v_cliente uuid := current_setting('lrg.qa_cancel_cliente')::uuid;
    v_limpia uuid := current_setting('lrg.qa_cancel_limpia')::uuid;
    v_variante uuid := current_setting('lrg.qa_cancel_variante')::uuid;
BEGIN
    BEGIN
        PERFORM public.crear_pedido_reservado(
            v_cliente, gen_random_uuid(),
            jsonb_build_array(jsonb_build_object('tipo', 'tour', 'id', v_limpia::text, 'cantidad', 1))
        );
        RAISE EXCEPTION 'FALLO: Compra de sesion cancelada';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'TOUR_NO_DISPONIBLE' THEN RAISE; END IF;
        RAISE NOTICE 'OK: Compra nueva de sesion cancelada bloqueada';
    END;

    BEGIN
        PERFORM public.crear_pedido_con_recogida(
            v_cliente, gen_random_uuid(),
            jsonb_build_array(
                jsonb_build_object('tipo', 'producto', 'id', v_variante::text, 'cantidad', 1),
                jsonb_build_object('tipo', 'tour', 'id', v_limpia::text, 'cantidad', 1)
            ),
            v_limpia
        );
        RAISE EXCEPTION 'FALLO: Recogida en sesion cancelada permitida';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'TOUR_NO_DISPONIBLE' THEN RAISE; END IF;
        RAISE NOTICE 'OK: Compra con recogida bloqueada sin pedido parcial';
    END;

    IF EXISTS (
        SELECT 1 FROM public.pedidos
        WHERE usuario_id = v_cliente AND estado = 'reservado'
    ) OR (SELECT to_jsonb(i) FROM public.inventario i WHERE variante_id = v_variante)
       IS DISTINCT FROM (SELECT datos FROM qa_cancel_inventario)
    THEN
        RAISE EXCEPTION 'FALLO: Pedido o inventario parcial tras rechazo';
    END IF;
END;
$test$;

-- Una nueva reserva legitima en otra sesion impide cancelarla.
DO $test$
DECLARE
    v_pedido uuid;
BEGIN
    v_pedido := public.crear_pedido_reservado(
        current_setting('lrg.qa_cancel_cliente')::uuid,
        gen_random_uuid(),
        jsonb_build_array(
            jsonb_build_object('tipo','tour','id',current_setting('lrg.qa_cancel_reservada'),'cantidad',2)
        )
    );
    PERFORM set_config('lrg.qa_cancel_pedido', v_pedido::text, true);
END;
$test$;

-- Reusar el colaborador existente solamente en una sesion temporal.
INSERT INTO public.asignaciones_acceso_tour (sesion_tour_id, colaborador_id)
VALUES (
    current_setting('lrg.qa_cancel_asignada')::uuid,
    current_setting('lrg.qa_cancel_colaborador')::uuid
);

DO $test$
BEGIN
    BEGIN
        INSERT INTO public.asignaciones_acceso_tour (sesion_tour_id, colaborador_id)
        VALUES (
            current_setting('lrg.qa_cancel_limpia')::uuid,
            current_setting('lrg.qa_cancel_colaborador')::uuid
        );
        RAISE EXCEPTION 'FALLO: Asignacion a sesion cancelada permitida';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: Nueva asignacion a sesion cancelada bloqueada';
    END;

    BEGIN
        UPDATE public.asignaciones_acceso_tour
        SET sesion_tour_id = current_setting('lrg.qa_cancel_limpia')::uuid
        WHERE sesion_tour_id = current_setting('lrg.qa_cancel_asignada')::uuid
          AND colaborador_id = current_setting('lrg.qa_cancel_colaborador')::uuid;
        RAISE EXCEPTION 'FALLO: Traslado a sesion cancelada permitido';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: Traslado de asignacion bloqueado';
    END;
END;
$test$;

UPDATE public.sesiones_tour
SET estado = 'finalizada'
WHERE id = current_setting('lrg.qa_cancel_finalizada')::uuid;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE
    v_tour uuid := current_setting('lrg.qa_cancel_tour')::uuid;
    v_id uuid;
    v_fila jsonb;
    v_tipo text;
BEGIN
    FOREACH v_tipo IN ARRAY ARRAY['reservada', 'asignada', 'finalizada']
    LOOP
        v_id := current_setting('lrg.qa_cancel_' || v_tipo)::uuid;
        SELECT e.value INTO STRICT v_fila
        FROM public.listar_tours_admin() t
        CROSS JOIN LATERAL jsonb_array_elements(t.sesiones) e(value)
        WHERE t.id = v_tour AND e.value->>'id' = v_id::text;

        IF (v_fila->>'cancelable')::boolean IS DISTINCT FROM false
           OR (v_tipo = 'reservada' AND (v_fila->>'tiene_compromisos')::boolean IS DISTINCT FROM true)
           OR (v_tipo = 'asignada' AND (v_fila->>'tiene_asignaciones')::boolean IS DISTINCT FROM true)
        THEN
            RAISE EXCEPTION 'FALLO: Indicador de proteccion %', v_tipo;
        END IF;

        BEGIN
            PERFORM public.cancelar_sesion_admin(v_id, v_fila->>'version_cancelacion');
            RAISE EXCEPTION 'FALLO: Sesion protegida cancelada %', v_tipo;
        EXCEPTION WHEN check_violation THEN
            IF v_tipo = 'finalizada' OR SQLERRM <> 'SESION_CON_COMPROMISOS' THEN RAISE; END IF;
            RAISE NOTICE 'OK: Cancelacion bloqueada por %', v_tipo;
        WHEN invalid_parameter_value THEN
            IF v_tipo <> 'finalizada' THEN RAISE; END IF;
            RAISE NOTICE 'OK: Sesion finalizada bloqueada';
        END;
    END LOOP;
END;
$test$;
RESET ROLE;

-- Liberar la unica reserva temporal. El historial tambien debe protegerse.
DO $test$
BEGIN
    IF public.liberar_pedido_reservado(
        current_setting('lrg.qa_cancel_pedido')::uuid, 'cancelado'
    ) IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'FALLO: Reserva temporal no liberada';
    END IF;
END;
$test$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE
    v_id uuid := current_setting('lrg.qa_cancel_reservada')::uuid;
    v_tour uuid := current_setting('lrg.qa_cancel_tour')::uuid;
    v_fila jsonb;
BEGIN
    SELECT e.value INTO STRICT v_fila
    FROM public.listar_tours_admin() t
    CROSS JOIN LATERAL jsonb_array_elements(t.sesiones) e(value)
    WHERE t.id = v_tour AND e.value->>'id' = v_id::text;

    IF (v_fila->>'reservados')::integer <> 0
       OR (v_fila->>'vendidos')::integer <> 0
       OR (v_fila->>'disponibles')::integer <> 12
       OR (v_fila->>'tiene_compromisos')::boolean IS DISTINCT FROM true
       OR (v_fila->>'cancelable')::boolean IS DISTINCT FROM false
    THEN
        RAISE EXCEPTION 'FALLO: Proteccion del historial liberado';
    END IF;

    BEGIN
        PERFORM public.cancelar_sesion_admin(v_id, v_fila->>'version_cancelacion');
        RAISE EXCEPTION 'FALLO: Cancelacion con historial permitida';
    EXCEPTION WHEN check_violation THEN
        IF SQLERRM <> 'SESION_CON_COMPROMISOS' THEN RAISE; END IF;
        RAISE NOTICE 'OK: Historial de pedido cancelado protegido';
    END;
END;
$test$;
RESET ROLE;

DO $test$
DECLARE
    v_base record;
BEGIN
    SELECT * INTO STRICT v_base FROM qa_cancel_base;

    IF EXISTS (
        SELECT 1
        FROM qa_cancel_originales q
        LEFT JOIN public.sesiones_tour s ON s.id = q.id
        WHERE to_jsonb(s) IS DISTINCT FROM q.datos
    ) OR EXISTS (
        SELECT 1
        FROM qa_cancel_limpias q
        LEFT JOIN public.sesiones_tour s ON s.id = q.id
        WHERE (to_jsonb(s) - ARRAY['estado','ventas_suspendidas']) IS DISTINCT FROM q.datos
           OR s.estado <> 'cancelada'
           OR s.ventas_suspendidas
    ) THEN
        RAISE EXCEPTION 'FALLO: Alteracion de sesiones originales o datos comerciales';
    END IF;

    IF (SELECT count(*) FROM public.tours) <> v_base.tours + 1
       OR (SELECT count(*) FROM public.sesiones_tour) <> v_base.sesiones + 5
       OR (SELECT count(*) FROM public.pedidos) <> v_base.pedidos + 1
       OR (SELECT count(*) FROM public.pagos) <> v_base.pagos
       OR (SELECT count(*) FROM public.boletos_tour_prueba) <> v_base.boletos
       OR (SELECT count(*) FROM public.pedido_entregas) <> v_base.entregas
       OR (SELECT count(*) FROM public.asignaciones_acceso_tour) <> v_base.asignaciones + 1
       OR (SELECT count(*) FROM public.auditoria_administrativa a
           WHERE a.accion = 'cancelar_sesion'
             AND a.recurso = 'sesion_tour'
             AND a.recurso_id IN (
                 current_setting('lrg.qa_cancel_borrador')::uuid,
                 current_setting('lrg.qa_cancel_limpia')::uuid
             )) <> 2
       OR EXISTS (
           SELECT 1 FROM public.auditoria_administrativa a
           WHERE a.accion = 'cancelar_sesion'
             AND a.recurso_id IN (
                 current_setting('lrg.qa_cancel_reservada')::uuid,
                 current_setting('lrg.qa_cancel_asignada')::uuid,
                 current_setting('lrg.qa_cancel_finalizada')::uuid
             )
       )
    THEN
        RAISE EXCEPTION 'FALLO: Integridad de registros o auditoria';
    END IF;

    RAISE NOTICE 'OK: Fechas, precios, capacidad y sesiones anteriores conservados';
    RAISE NOTICE 'OK: Pedidos, pagos, boletos y asignaciones protegidos';
    RAISE NOTICE 'OK: Auditoria de cancelacion sin duplicados';
    RAISE NOTICE 'OK: TODAS LAS PRUEBAS FUNCIONALES DE CANCELACION SUPERADAS';
END;
$test$;

ROLLBACK;

SELECT
    (SELECT count(*) FROM public.tours) AS tours,
    (SELECT count(*) FROM public.sesiones_tour) AS sesiones,
    (SELECT count(*) FROM public.pedidos) AS pedidos,
    (SELECT count(*) FROM public.pagos) AS pagos,
    (SELECT count(*) FROM public.boletos_tour_prueba) AS boletos,
    (SELECT count(*) FROM public.asignaciones_acceso_tour) AS asignaciones,
    (SELECT count(*) FROM public.auditoria_administrativa) AS auditoria;
