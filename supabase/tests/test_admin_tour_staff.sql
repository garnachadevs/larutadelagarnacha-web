\set ON_ERROR_STOP on
\if :{?qa_admin_id}
\else
  \echo ERROR: Ejecutar mediante scripts/qa-admin-mfa-recovery.mjs --regression
  \quit 1
\endif

BEGIN ISOLATION LEVEL READ COMMITTED;
SET LOCAL statement_timeout = '40s';
SET LOCAL lock_timeout = '5s';

-- Guardar huella de datos originales sin mostrar correos ni QR.
SELECT md5(jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.perfiles p),
    (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.usuario_id) FROM public.colaboradores_acceso_tour c),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.sesion_tour_id, a.colaborador_id) FROM public.asignaciones_acceso_tour a),
    (SELECT jsonb_agg(to_jsonb(b) ORDER BY b.id) FROM public.boletos_tour_prueba b),
    (SELECT count(*) FROM public.tours),
    (SELECT count(*) FROM public.sesiones_tour),
    (SELECT count(*) FROM public.pedidos),
    (SELECT count(*) FROM public.pagos),
    (SELECT count(*) FROM public.auditoria_administrativa)
)::text) AS huella_original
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

-- Cliente de prueba, con correo confirmado, aun no registrado como personal.
SELECT p.id AS cliente_id, u.email AS cliente_email
FROM public.perfiles p
JOIN auth.users u ON u.id = p.id
WHERE u.email IS NOT NULL AND u.email_confirmed_at IS NOT NULL
AND NOT EXISTS (
    SELECT 1 FROM public.administradores_panel a WHERE a.usuario_id = p.id AND a.activo
)
AND NOT EXISTS (
    SELECT 1 FROM public.colaboradores_acceso_tour c WHERE c.usuario_id = p.id
)
ORDER BY p.id LIMIT 1
\gset

-- Un boleto YA USADO, de una sesion con colaborador activo.
-- Nunca imprimir el codigo, ni registrar nuevas asistencias.
SELECT a.colaborador_id AS anterior_id,
       a.sesion_tour_id AS anterior_sesion,
       b.codigo_qr AS anterior_codigo
FROM public.asignaciones_acceso_tour a
JOIN public.colaboradores_acceso_tour c ON c.usuario_id = a.colaborador_id
JOIN public.pedido_items i ON i.sesion_tour_id = a.sesion_tour_id
JOIN public.boletos_tour_prueba b ON b.pedido_item_id = i.id
WHERE a.activo AND c.activo AND b.estado = 'usado'
ORDER BY a.sesion_tour_id, b.id LIMIT 1
\gset

SELECT
    set_config('lrg.qa_staff_cliente', :'cliente_id', true) AS c,
    set_config('lrg.qa_staff_email', :'cliente_email', true) AS e,
    set_config('lrg.qa_staff_anterior', :'anterior_id', true) AS a,
    set_config('lrg.qa_staff_anterior_sesion', :'anterior_sesion', true) AS s,
    set_config('lrg.qa_staff_codigo', :'anterior_codigo', true) AS q
\gset

CREATE TEMP TABLE qa_staff_perfiles AS SELECT id, to_jsonb(p) AS datos FROM public.perfiles p;
CREATE TEMP TABLE qa_staff_boletos AS SELECT id, to_jsonb(b) AS datos FROM public.boletos_tour_prueba b;
CREATE TEMP TABLE qa_staff_conteos AS
SELECT
    (SELECT count(*) FROM public.tours) AS tours,
    (SELECT count(*) FROM public.sesiones_tour) AS sesiones,
    (SELECT count(*) FROM public.pedidos) AS pedidos,
    (SELECT count(*) FROM public.pagos) AS pagos,
    (SELECT count(*) FROM public.boletos_tour_prueba) AS boletos,
    (SELECT count(*) FROM public.colaboradores_acceso_tour) AS colaboradores,
    (SELECT count(*) FROM public.asignaciones_acceso_tour) AS asignaciones,
    (SELECT count(*) FROM public.asignaciones_acceso_tour a
        WHERE a.colaborador_id = :'anterior_id'::uuid AND a.activo) AS anteriores_activas;

DO $test$
DECLARE
    v_rol text;
    v_funcion text;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_class
        WHERE oid = 'public.colaboradores_acceso_tour'::regclass AND relrowsecurity
    ) THEN
        RAISE EXCEPTION 'FALLO: RLS del registro de colaboradores';
    END IF;

    FOREACH v_rol IN ARRAY ARRAY['anon','authenticated','service_role']
    LOOP
        IF has_table_privilege(v_rol, 'public.colaboradores_acceso_tour',
            'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
           OR has_table_privilege(v_rol, 'public.asignaciones_acceso_tour',
            'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
        THEN
            RAISE EXCEPTION 'FALLO: Permisos directos para %', v_rol;
        END IF;
    END LOOP;

    IF has_column_privilege('authenticated','public.perfiles','rol','UPDATE') THEN
        RAISE EXCEPTION 'FALLO: Elevacion directa del perfil';
    END IF;

    FOREACH v_funcion IN ARRAY ARRAY[
        'public.registrar_colaborador_tour_admin(text)',
        'public.listar_colaboradores_tour_admin()',
        'public.configurar_colaborador_tour_admin(uuid,boolean)',
        'public.configurar_asignacion_tour_admin(uuid,uuid,boolean)'
    ]
    LOOP
        IF has_function_privilege('anon',v_funcion,'EXECUTE')
           OR has_function_privilege('service_role',v_funcion,'EXECUTE')
           OR NOT has_function_privilege('authenticated',v_funcion,'EXECUTE')
        THEN
            RAISE EXCEPTION 'FALLO: Permisos de %', v_funcion;
        END IF;
    END LOOP;

    IF EXISTS (
        SELECT 1 FROM public.asignaciones_acceso_tour a
        LEFT JOIN public.colaboradores_acceso_tour c ON c.usuario_id = a.colaborador_id
        WHERE c.usuario_id IS NULL OR (a.activo AND NOT c.activo)
    ) THEN
        RAISE EXCEPTION 'FALLO: Autorizaciones originales no conservadas';
    END IF;

    RAISE NOTICE 'OK: RLS, permisos y asignaciones anteriores correctos';
END;
$test$;

SET LOCAL ROLE anon;
DO $test$
BEGIN
    BEGIN
        PERFORM public.listar_colaboradores_tour_admin();
        RAISE EXCEPTION 'FALLO: Listado anonimo';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Anonimo sin acceso al registro administrativo';
    END;
END;
$test$;
RESET ROLE;

-- Verificar las autorizaciones QR heredadas, en una cuenta real local.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', :'anterior_id', true) AS sub,
       set_config('request.jwt.claims', json_build_object('sub', :'anterior_id', 'role','authenticated')::text, true) AS claims
\gset
DO $test$
DECLARE v_resultado text;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.mis_sesiones_acceso_tour()
        WHERE sesion_tour_id = current_setting('lrg.qa_staff_anterior_sesion')::uuid
    ) THEN
        RAISE EXCEPTION 'FALLO: Sesion original no visible';
    END IF;

    v_resultado := public.validar_boleto_tour_prueba(
        current_setting('lrg.qa_staff_anterior_sesion')::uuid,
        current_setting('lrg.qa_staff_codigo')
    )->>'resultado';

    IF v_resultado IS DISTINCT FROM 'ya_utilizado' THEN
        RAISE EXCEPTION 'FALLO: Validacion original no conservada (%).', v_resultado;
    END IF;
    RAISE NOTICE 'OK: Escaner anterior conserva su autorizacion y detecta boleto usado';
END;
$test$;
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', :'cliente_id', true) AS sub,
       set_config('request.jwt.claims', json_build_object('sub', :'cliente_id', 'role','authenticated')::text, true) AS claims
\gset
DO $test$
DECLARE
    v_id uuid := current_setting('lrg.qa_staff_cliente')::uuid;
    v_sesion uuid := current_setting('lrg.qa_staff_anterior_sesion')::uuid;
BEGIN
    BEGIN
        PERFORM public.registrar_colaborador_tour_admin(current_setting('lrg.qa_staff_email'));
        RAISE EXCEPTION 'FALLO: Autoinscripcion permitida';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Cliente no puede hacerse colaborador';
    END;
    BEGIN
        PERFORM public.listar_colaboradores_tour_admin();
        RAISE EXCEPTION 'FALLO: Lectura de cuentas permitida';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Cliente no puede listar colaboradores';
    END;
    BEGIN
        PERFORM public.configurar_colaborador_tour_admin(v_id, true);
        RAISE EXCEPTION 'FALLO: Autoactivacion permitida';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Cliente no puede autoactivarse';
    END;
    BEGIN
        PERFORM public.configurar_asignacion_tour_admin(v_sesion, v_id, true);
        RAISE EXCEPTION 'FALLO: Autoasignacion permitida';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'OK: Cliente no puede autoasignarse';
    END;

    IF public.es_administrador_panel() IS DISTINCT FROM false
       OR EXISTS (SELECT 1 FROM public.mis_sesiones_acceso_tour())
       OR public.validar_boleto_tour_prueba(v_sesion, current_setting('lrg.qa_staff_codigo'))->>'resultado'
          IS DISTINCT FROM 'sin_autorizacion'
    THEN
        RAISE EXCEPTION 'FALLO: Cliente tiene permisos de escaneo o administracion';
    END IF;
    RAISE NOTICE 'OK: Cliente sin autorizacion QR';
END;
$test$;
RESET ROLE;

-- Crear un tour de prueba y tres sesiones; dos publicadas y un borrador.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', :'admin_id', true) AS sub,
       set_config('request.jwt.claims', json_build_object('sub', :'admin_id', 'role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text, true) AS claims
\gset
SELECT public.crear_tour_admin(
    'qa-personal-' || gen_random_uuid()::text,
    'Tour temporal de colaboradores QA', NULL, NULL, NULL, 'CDMX', 3
) AS tour_id
\gset
SELECT set_config('lrg.qa_staff_tour', :'tour_id', true) AS tour
\gset

DO $test$
DECLARE
    v_tour uuid := current_setting('lrg.qa_staff_tour')::uuid;
    v_clave text;
    v_id uuid;
    v_inicio timestamp;
    v_indice integer := 0;
BEGIN
    FOREACH v_clave IN ARRAY ARRAY['uno','dos','borrador']
    LOOP
        v_indice := v_indice + 1;
        v_inicio := date_trunc('minute', clock_timestamp() AT TIME ZONE 'America/Mexico_City')
            + interval '15 days' + v_indice * interval '1 day';
        v_id := public.crear_sesion_tour_admin(
            v_tour, v_inicio, v_inicio + interval '3 hours',
            v_inicio - interval '10 days', v_inicio - interval '1 hour',
            95000, 12, true
        );
        PERFORM set_config('lrg.qa_staff_' || v_clave, v_id::text, true);
        IF v_clave <> 'borrador' THEN
            PERFORM public.publicar_sesion_admin(v_id);
        END IF;
    END LOOP;
    RAISE NOTICE 'OK: Tres sesiones temporales preparadas';
END;
$test$;
RESET ROLE;

-- Un INSERT privilegiado tampoco debe eludir el registro global.
DO $test$
BEGIN
    BEGIN
        INSERT INTO public.asignaciones_acceso_tour (sesion_tour_id,colaborador_id)
        VALUES (
            current_setting('lrg.qa_staff_uno')::uuid,
            current_setting('lrg.qa_staff_cliente')::uuid
        );
        RAISE EXCEPTION 'FALLO: Asignacion sin registro global';
    EXCEPTION WHEN invalid_parameter_value THEN
        IF SQLERRM <> 'Colaborador no habilitado' THEN RAISE; END IF;
        RAISE NOTICE 'OK: Trigger bloquea asignacion a cuenta no habilitada';
    END;
END;
$test$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE v_id uuid := current_setting('lrg.qa_staff_cliente')::uuid;
BEGIN
    IF public.registrar_colaborador_tour_admin(current_setting('lrg.qa_staff_email')) IS DISTINCT FROM v_id
       OR public.registrar_colaborador_tour_admin(current_setting('lrg.qa_staff_email')) IS DISTINCT FROM v_id
    THEN
        RAISE EXCEPTION 'FALLO: Registro o idempotencia';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM public.listar_colaboradores_tour_admin()
        WHERE usuario_id = v_id AND activo AND asignaciones = '[]'::jsonb
    ) THEN
        RAISE EXCEPTION 'FALLO: Alta sin asignaciones';
    END IF;
    BEGIN
        PERFORM public.configurar_asignacion_tour_admin(
            current_setting('lrg.qa_staff_borrador')::uuid, v_id, true
        );
        RAISE EXCEPTION 'FALLO: Asignacion a borrador';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: Asignacion a borrador bloqueada';
    END;
    BEGIN
        PERFORM public.configurar_asignacion_tour_admin(
            'e1c8428e-ef8c-435c-87c7-123a2c93df60'::uuid, v_id, true
        );
        RAISE EXCEPTION 'FALLO: Asignacion a sesion cancelada';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: Asignacion a sesion cancelada bloqueada';
    END;
    RAISE NOTICE 'OK: Alta idempotente, sin conceder sesiones automaticamente';
END;
$test$;
RESET ROLE;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', :'cliente_id', true) AS sub,
       set_config('request.jwt.claims', json_build_object('sub', :'cliente_id', 'role','authenticated')::text, true) AS claims
\gset
DO $test$
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM false
       OR EXISTS (SELECT 1 FROM public.mis_sesiones_acceso_tour())
       OR public.validar_boleto_tour_prueba(current_setting('lrg.qa_staff_uno')::uuid,'qr-invalido')->>'resultado'
          IS DISTINCT FROM 'sin_autorizacion'
    THEN
        RAISE EXCEPTION 'FALLO: Alta global concede privilegios indebidos';
    END IF;
    RAISE NOTICE 'OK: Colaborador registrado no es administrador ni puede escanear sin asignacion';
END;
$test$;

SELECT set_config('request.jwt.claim.sub', :'admin_id', true) AS sub,
       set_config('request.jwt.claims', json_build_object('sub', :'admin_id', 'role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text, true) AS claims
\gset
DO $test$
DECLARE
    v_id uuid := current_setting('lrg.qa_staff_cliente')::uuid;
    v_uno uuid := current_setting('lrg.qa_staff_uno')::uuid;
    v_dos uuid := current_setting('lrg.qa_staff_dos')::uuid;
    v_asignaciones jsonb;
BEGIN
    PERFORM public.configurar_asignacion_tour_admin(v_uno,v_id,true);
    PERFORM public.configurar_asignacion_tour_admin(v_uno,v_id,true);
    PERFORM public.configurar_asignacion_tour_admin(v_dos,v_id,true);

    SELECT asignaciones INTO STRICT v_asignaciones
    FROM public.listar_colaboradores_tour_admin() WHERE usuario_id = v_id;

    IF jsonb_array_length(v_asignaciones) <> 2 OR (
        SELECT count(*) FROM jsonb_array_elements(v_asignaciones) e(value)
        WHERE (e.value->>'activo')::boolean
    ) <> 2 THEN
        RAISE EXCEPTION 'FALLO: Asignaciones administrativas';
    END IF;
    RAISE NOTICE 'OK: Dos asignaciones activadas sin duplicados';
END;
$test$;

SELECT set_config('request.jwt.claim.sub', :'cliente_id', true) AS sub,
       set_config('request.jwt.claims', json_build_object('sub', :'cliente_id', 'role','authenticated')::text, true) AS claims
\gset
DO $test$
DECLARE v_uno uuid := current_setting('lrg.qa_staff_uno')::uuid;
BEGIN
    IF (SELECT count(*) FROM public.mis_sesiones_acceso_tour()) <> 2
       OR NOT EXISTS (SELECT 1 FROM public.mis_sesiones_acceso_tour() WHERE sesion_tour_id = v_uno)
       OR NOT EXISTS (SELECT 1 FROM public.mis_sesiones_acceso_tour() WHERE sesion_tour_id = current_setting('lrg.qa_staff_dos')::uuid)
       OR public.validar_boleto_tour_prueba(v_uno, 'qr-invalido')->>'resultado' IS DISTINCT FROM 'codigo_invalido'
       OR public.validar_boleto_tour_prueba(v_uno, current_setting('lrg.qa_staff_codigo'))->>'resultado' IS DISTINCT FROM 'codigo_invalido'
       OR public.validar_boleto_tour_prueba(current_setting('lrg.qa_staff_anterior_sesion')::uuid,current_setting('lrg.qa_staff_codigo'))->>'resultado'
          IS DISTINCT FROM 'sin_autorizacion'
    THEN
        RAISE EXCEPTION 'FALLO: Autorizacion individual o aislamiento QR';
    END IF;
    RAISE NOTICE 'OK: Solo sesiones asignadas visibles; QR de otra sesion no revela datos';
END;
$test$;

SELECT set_config('request.jwt.claim.sub', :'admin_id', true) AS sub,
       set_config('request.jwt.claims', json_build_object('sub', :'admin_id', 'role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text, true) AS claims
\gset
DO $test$
DECLARE v_id uuid := current_setting('lrg.qa_staff_cliente')::uuid;
        v_uno uuid := current_setting('lrg.qa_staff_uno')::uuid;
BEGIN
    PERFORM public.configurar_asignacion_tour_admin(v_uno,v_id,false);
    PERFORM public.configurar_asignacion_tour_admin(v_uno,v_id,false);
END;
$test$;

SELECT set_config('request.jwt.claim.sub', :'cliente_id', true) AS sub,
       set_config('request.jwt.claims', json_build_object('sub', :'cliente_id', 'role','authenticated')::text, true) AS claims
\gset
DO $test$
BEGIN
    IF (SELECT count(*) FROM public.mis_sesiones_acceso_tour()) <> 1
       OR NOT EXISTS (SELECT 1 FROM public.mis_sesiones_acceso_tour() WHERE sesion_tour_id = current_setting('lrg.qa_staff_dos')::uuid)
       OR public.validar_boleto_tour_prueba(current_setting('lrg.qa_staff_uno')::uuid,'qr-invalido')->>'resultado' IS DISTINCT FROM 'sin_autorizacion'
    THEN
        RAISE EXCEPTION 'FALLO: Revocacion individual';
    END IF;
    RAISE NOTICE 'OK: Revocacion individual inmediata y otras asignaciones conservadas';
END;
$test$;

SELECT set_config('request.jwt.claim.sub', :'admin_id', true) AS sub,
       set_config('request.jwt.claims', json_build_object('sub', :'admin_id', 'role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text, true) AS claims
\gset
DO $test$
DECLARE v_id uuid := current_setting('lrg.qa_staff_cliente')::uuid;
BEGIN
    PERFORM public.configurar_colaborador_tour_admin(v_id,false);
    PERFORM public.configurar_colaborador_tour_admin(v_id,false);
    PERFORM public.registrar_colaborador_tour_admin(current_setting('lrg.qa_staff_email'));
    IF NOT EXISTS (SELECT 1 FROM public.listar_colaboradores_tour_admin()
                   WHERE usuario_id = v_id AND NOT activo) THEN
        RAISE EXCEPTION 'FALLO: Alta repetida reactivo una cuenta';
    END IF;
    BEGIN
        PERFORM public.configurar_asignacion_tour_admin(
            current_setting('lrg.qa_staff_uno')::uuid,v_id,true);
        RAISE EXCEPTION 'FALLO: Asignacion a personal desactivado';
    EXCEPTION WHEN invalid_parameter_value THEN
        RAISE NOTICE 'OK: Personal desactivado no admite nuevas asignaciones';
    END;
END;
$test$;

SELECT set_config('request.jwt.claim.sub', :'cliente_id', true) AS sub,
       set_config('request.jwt.claims', json_build_object('sub', :'cliente_id', 'role','authenticated')::text, true) AS claims
\gset
DO $test$
BEGIN
    IF EXISTS (SELECT 1 FROM public.mis_sesiones_acceso_tour())
       OR public.validar_boleto_tour_prueba(current_setting('lrg.qa_staff_dos')::uuid,'qr-invalido')->>'resultado' IS DISTINCT FROM 'sin_autorizacion'
    THEN
        RAISE EXCEPTION 'FALLO: Desactivacion global';
    END IF;
    RAISE NOTICE 'OK: Desactivacion global retira todas las sesiones y bloquea el escaner';
END;
$test$;

SELECT set_config('request.jwt.claim.sub', :'admin_id', true) AS sub,
       set_config('request.jwt.claims', json_build_object('sub', :'admin_id', 'role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text, true) AS claims
\gset
DO $test$
DECLARE v_id uuid := current_setting('lrg.qa_staff_cliente')::uuid;
        v_asignaciones jsonb;
BEGIN
    PERFORM public.configurar_colaborador_tour_admin(v_id,true);
    SELECT asignaciones INTO STRICT v_asignaciones
    FROM public.listar_colaboradores_tour_admin() WHERE usuario_id = v_id AND activo;
    IF EXISTS (
        SELECT 1 FROM jsonb_array_elements(v_asignaciones) e(value)
        WHERE (e.value->>'activo')::boolean
    ) OR jsonb_array_length(v_asignaciones) <> 2 THEN
        RAISE EXCEPTION 'FALLO: Reactivacion restauro permisos o perdio historia';
    END IF;
    PERFORM public.configurar_asignacion_tour_admin(current_setting('lrg.qa_staff_uno')::uuid,v_id,true);
    RAISE NOTICE 'OK: Reactivacion global no restaura asignaciones antiguas';
    -- Desactivar el colaborador original solo dentro del ROLLBACK.
    PERFORM public.configurar_colaborador_tour_admin(current_setting('lrg.qa_staff_anterior')::uuid,false);
END;
$test$;

SELECT set_config('request.jwt.claim.sub', :'anterior_id', true) AS sub,
       set_config('request.jwt.claims', json_build_object('sub', :'anterior_id', 'role','authenticated')::text, true) AS claims
\gset
DO $test$
BEGIN
    IF EXISTS (SELECT 1 FROM public.mis_sesiones_acceso_tour())
       OR public.validar_boleto_tour_prueba(
           current_setting('lrg.qa_staff_anterior_sesion')::uuid,
           current_setting('lrg.qa_staff_codigo')
       )->>'resultado' IS DISTINCT FROM 'sin_autorizacion'
    THEN
        RAISE EXCEPTION 'FALLO: Escaner anterior sigue habilitado despues de revocacion';
    END IF;
    RAISE NOTICE 'OK: QR real previamente autorizado queda bloqueado al revocar';
END;
$test$;
RESET ROLE;

DO $test$
DECLARE
    v_id uuid := current_setting('lrg.qa_staff_cliente')::uuid;
    v_base record;
BEGIN
    SELECT * INTO STRICT v_base FROM qa_staff_conteos;
    IF EXISTS (
        SELECT 1 FROM qa_staff_perfiles q LEFT JOIN public.perfiles p ON p.id = q.id
        WHERE to_jsonb(p) IS DISTINCT FROM q.datos
    ) OR EXISTS (
        SELECT 1 FROM qa_staff_boletos q LEFT JOIN public.boletos_tour_prueba b ON b.id = q.id
        WHERE to_jsonb(b) IS DISTINCT FROM q.datos
    ) OR (SELECT count(*) FROM public.tours) <> v_base.tours+1
       OR (SELECT count(*) FROM public.sesiones_tour) <> v_base.sesiones+3
       OR (SELECT count(*) FROM public.pedidos) <> v_base.pedidos
       OR (SELECT count(*) FROM public.pagos) <> v_base.pagos
       OR (SELECT count(*) FROM public.boletos_tour_prueba) <> v_base.boletos
       OR (SELECT count(*) FROM public.colaboradores_acceso_tour) <> v_base.colaboradores+1
       OR (SELECT count(*) FROM public.asignaciones_acceso_tour) <> v_base.asignaciones+2
    THEN
        RAISE EXCEPTION 'FALLO: Integridad de perfiles, boletos o registros';
    END IF;

    IF (SELECT count(*) FROM public.auditoria_administrativa
        WHERE recurso_id = v_id AND accion = 'registrar_colaborador') <> 1
       OR (SELECT count(*) FROM public.auditoria_administrativa
        WHERE recurso_id = v_id AND accion IN ('desactivar_colaborador','reactivar_colaborador')) <> 2
       OR (SELECT count(*) FROM public.auditoria_administrativa
        WHERE detalle->>'colaborador_id' = v_id::text AND accion = 'asignar_colaborador') <> 3
       OR (SELECT count(*) FROM public.auditoria_administrativa
        WHERE detalle->>'colaborador_id' = v_id::text AND accion = 'revocar_asignacion') <> 2
       OR (SELECT count(*) FROM public.auditoria_administrativa
        WHERE detalle->>'colaborador_id' = current_setting('lrg.qa_staff_anterior')
          AND accion = 'revocar_asignacion') <> v_base.anteriores_activas
    THEN
        RAISE EXCEPTION 'FALLO: Auditoria ausente o duplicada';
    END IF;
    RAISE NOTICE 'OK: Perfiles y boletos originales intactos; pedidos y pagos conservados';
    RAISE NOTICE 'OK: Auditoria individual y global sin duplicados';
    RAISE NOTICE 'OK: TODAS LAS PRUEBAS FUNCIONALES DE COLABORADORES SUPERADAS';
END;
$test$;

ROLLBACK;

SELECT md5(jsonb_build_array(
    (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM public.perfiles p),
    (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.usuario_id) FROM public.colaboradores_acceso_tour c),
    (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.sesion_tour_id, a.colaborador_id) FROM public.asignaciones_acceso_tour a),
    (SELECT jsonb_agg(to_jsonb(b) ORDER BY b.id) FROM public.boletos_tour_prueba b),
    (SELECT count(*) FROM public.tours),
    (SELECT count(*) FROM public.sesiones_tour),
    (SELECT count(*) FROM public.pedidos),
    (SELECT count(*) FROM public.pagos),
    (SELECT count(*) FROM public.auditoria_administrativa)
)::text) = :'huella_original' AS estado_original
\gset

\if :estado_original
\echo OK: Huella de los datos originales coincide despues del ROLLBACK
\else
DO $test$ BEGIN RAISE EXCEPTION 'FALLO: Huella original diferente'; END; $test$;
\endif

SELECT
    (SELECT count(*) FROM public.perfiles) AS perfiles,
    (SELECT count(*) FROM public.colaboradores_acceso_tour) AS colaboradores,
    (SELECT count(*) FROM public.asignaciones_acceso_tour) AS asignaciones,
    (SELECT count(*) FROM public.tours) AS tours,
    (SELECT count(*) FROM public.sesiones_tour) AS sesiones,
    (SELECT count(*) FROM public.pedidos) AS pedidos,
    (SELECT count(*) FROM public.pagos) AS pagos,
    (SELECT count(*) FROM public.boletos_tour_prueba) AS boletos,
    (SELECT count(*) FROM public.auditoria_administrativa) AS auditoria;
