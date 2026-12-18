BEGIN;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '5s';

-- Requires an approved, current local QA session. No tokens or secrets read.
SELECT s.id AS sesion_id, s.user_id AS admin_id, s.factor_id AS factor_id
FROM auth.sessions s
JOIN auth.mfa_factors f ON f.id=s.factor_id AND f.user_id=s.user_id
JOIN public.administradores_panel a ON a.usuario_id=s.user_id AND a.activo
JOIN public.administradores_factores_mfa m ON m.factor_id=f.id AND m.usuario_id=a.usuario_id
WHERE s.aal='aal2' AND f.factor_type='totp' AND f.status='verified'
AND m.fecha_revocacion IS NULL
AND (s.not_after IS NULL OR s.not_after>statement_timestamp())
ORDER BY s.updated_at DESC NULLS LAST, s.id LIMIT 1
\gset
SELECT usuario_id AS inactivo_id FROM public.administradores_panel
WHERE NOT activo ORDER BY usuario_id LIMIT 1
\gset

SELECT set_config('lrg.qa.admin', :'admin_id', true) AS qa_admin,
       set_config('lrg.qa.sesion', :'sesion_id', true) AS qa_sesion,
       set_config('lrg.qa.inactivo', :'inactivo_id', true) AS qa_inactivo
\gset

DO $test$ BEGIN
    IF has_function_privilege('anon','public.es_administrador_panel()','EXECUTE')
       OR has_function_privilege('service_role','public.es_administrador_panel()','EXECUTE')
       OR NOT has_function_privilege('authenticated','public.es_administrador_panel()','EXECUTE')
    THEN RAISE EXCEPTION 'FALLO: Permisos del control central'; END IF;
END; $test$;

SET LOCAL ROLE authenticated;
DO $test$
DECLARE
    admin_id text := current_setting('lrg.qa.admin');
    sesion_id text := current_setting('lrg.qa.sesion');
    inactivo_id text := current_setting('lrg.qa.inactivo');
    caso record;
BEGIN
    FOR caso IN SELECT * FROM (VALUES
        ('AAL1', admin_id, 'aal1', sesion_id),
        ('AAL ausente', admin_id, NULL::text, sesion_id),
        ('sesion ausente', admin_id, 'aal2', NULL::text),
        ('sesion invalida', admin_id, 'aal2', 'invalido'),
        ('sesion inexistente', admin_id, 'aal2', gen_random_uuid()::text),
        ('administrador inactivo', inactivo_id, 'aal2', sesion_id),
        ('identidad ausente', '', 'aal2', sesion_id)
    ) AS casos(nombre, usuario, nivel, sesion)
    LOOP
        PERFORM set_config('request.jwt.claim.sub', caso.usuario, true);
        PERFORM set_config('request.jwt.claims', jsonb_strip_nulls(jsonb_build_object(
            'sub', nullif(caso.usuario,''), 'role','authenticated',
            'aal',caso.nivel,'session_id',caso.sesion))::text, true);
        IF public.es_administrador_panel() IS DISTINCT FROM false THEN
            RAISE EXCEPTION 'FALLO: permiso central concedido: %', caso.nombre;
        END IF;
        BEGIN
            PERFORM public.obtener_resumen_admin();
            RAISE EXCEPTION 'FALLO: lectura permitida: %', caso.nombre;
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;
        BEGIN
            PERFORM public.guardar_envio_admin(NULL,'preparacion',NULL,NULL,0);
            RAISE EXCEPTION 'FALLO: escritura permitida: %', caso.nombre;
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;
        IF caso.usuario=admin_id AND public.es_administrador_panel_identidad() IS DISTINCT FROM true THEN
            RAISE EXCEPTION 'FALLO: pantalla de MFA bloqueada';
        END IF;
        RAISE NOTICE 'OK: lectura y escritura bloqueadas: %', caso.nombre;
    END LOOP;
    PERFORM set_config('request.jwt.claim.sub',admin_id,true);
    PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',admin_id,
        'role','authenticated','aal','aal2','session_id',sesion_id)::text,true);
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'FALLO: sesion aprobada bloqueada';
    END IF;
    PERFORM public.obtener_resumen_admin();
    -- Validates that a write RPC passes authorization and reaches input
    -- validation, without actually changing a business record.
    BEGIN
        PERFORM public.guardar_envio_admin(NULL,'preparacion',NULL,NULL,0);
        RAISE EXCEPTION 'FALLO: entrada invalida aceptada';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    RAISE NOTICE 'OK: AAL2 aprobado permite lectura y llega a validacion de escritura';
END; $test$;
RESET ROLE;

UPDATE public.administradores_factores_mfa SET fecha_revocacion=clock_timestamp()
WHERE factor_id=:'factor_id'::uuid AND fecha_revocacion IS NULL;

SET LOCAL ROLE authenticated;
DO $test$ BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM false
       OR public.es_administrador_panel_identidad() IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'FALLO: revocacion o identidad';
    END IF;
    BEGIN
        PERFORM public.obtener_resumen_admin();
        RAISE EXCEPTION 'FALLO: lectura tras revocacion';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    BEGIN
        PERFORM public.guardar_envio_admin(NULL,'preparacion',NULL,NULL,0);
        RAISE EXCEPTION 'FALLO: escritura tras revocacion';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    RAISE NOTICE 'OK: revocacion bloquea operacion sin cerrar pantalla MFA';
END; $test$;
RESET ROLE;
ROLLBACK;
\echo OK: ENSAYO DE MFA OBLIGATORIO REVERTIDO
