BEGIN;
SET LOCAL statement_timeout = '30s';
SET LOCAL lock_timeout = '5s';

-- Use a real local AAL2 session, without reading tokens or TOTP secrets.
-- All changes to the approval table are rolled back.
DO $test$
BEGIN
    IF EXISTS (SELECT 1 FROM public.administradores_factores_mfa) THEN
        RAISE EXCEPTION 'Ensayo inicial: la tabla de aprobaciones debe estar vacia';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM auth.sessions s
        JOIN auth.mfa_factors f ON f.id=s.factor_id AND f.user_id=s.user_id
        JOIN public.administradores_panel a ON a.usuario_id=s.user_id AND a.activo
        WHERE s.aal='aal2' AND f.factor_type='totp' AND f.status='verified'
          AND (s.not_after IS NULL OR s.not_after>statement_timestamp())
    ) THEN
        RAISE EXCEPTION 'No existe una sesion administrativa AAL2 vigente con factor asociado. Completar MFA local primero.';
    END IF;
    IF has_table_privilege('authenticated','public.administradores_factores_mfa','SELECT')
       OR has_table_privilege('authenticated','public.administradores_factores_mfa','INSERT')
       OR has_table_privilege('authenticated','public.administradores_factores_mfa','UPDATE')
       OR has_table_privilege('authenticated','public.administradores_factores_mfa','DELETE')
       OR has_table_privilege('anon','public.administradores_factores_mfa','SELECT')
       OR has_table_privilege('service_role','public.administradores_factores_mfa','INSERT')
       OR has_function_privilege('anon','public.es_administrador_panel_identidad()','EXECUTE')
       OR has_function_privilege('anon','public.es_administrador_panel_mfa()','EXECUTE')
       OR has_function_privilege('service_role','public.es_administrador_panel_mfa()','EXECUTE')
       OR NOT has_function_privilege('authenticated','public.es_administrador_panel_identidad()','EXECUTE')
       OR NOT has_function_privilege('authenticated','public.es_administrador_panel_mfa()','EXECUTE')
    THEN RAISE EXCEPTION 'FALLO: Permisos de MFA'; END IF;
    RAISE NOTICE 'OK: Permisos y sesion real local comprobados';
END;
$test$;

SELECT s.id AS sesion_id, s.user_id AS admin_id, s.factor_id AS factor_id
FROM auth.sessions s
JOIN auth.mfa_factors f ON f.id=s.factor_id AND f.user_id=s.user_id
JOIN public.administradores_panel a ON a.usuario_id=s.user_id AND a.activo
WHERE s.aal='aal2' AND f.factor_type='totp' AND f.status='verified'
AND (s.not_after IS NULL OR s.not_after>statement_timestamp())
ORDER BY s.updated_at DESC NULLS LAST, s.id LIMIT 1
\gset
SELECT usuario_id AS inactivo_id
FROM public.administradores_panel WHERE NOT activo ORDER BY usuario_id LIMIT 1
\gset

-- Claims are simulated only by postgres inside this rollback test.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',:'admin_id',true) AS sub,
set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',:'sesion_id')::text,true) AS claims
\gset
DO $test$ BEGIN
    IF public.es_administrador_panel_identidad() IS DISTINCT FROM true
       OR public.es_administrador_panel_mfa() IS DISTINCT FROM false THEN
        RAISE EXCEPTION 'FALLO: factor no aprobado autorizado';
    END IF;
    -- Existing central permission is intentionally unchanged at this stage.
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'FALLO: permiso anterior modificado prematuramente';
    END IF;
    RAISE NOTICE 'OK: AAL2 sin factor aprobado bloqueado; permiso previo intacto';
END; $test$;
RESET ROLE;

INSERT INTO public.administradores_factores_mfa(factor_id,usuario_id)
VALUES (:'factor_id'::uuid,:'admin_id'::uuid);

SET LOCAL ROLE authenticated;
DO $test$ BEGIN
    IF public.es_administrador_panel_mfa() IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'FALLO: sesion AAL2 aprobada bloqueada';
    END IF;
    RAISE NOTICE 'OK: Sesion AAL2 con factor aprobado autorizada';
END; $test$;

SELECT set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal1','session_id',:'sesion_id')::text,true) AS claims
\gset
DO $test$ BEGIN
    IF public.es_administrador_panel_mfa() IS DISTINCT FROM false THEN RAISE EXCEPTION 'FALLO: AAL1 autorizado'; END IF;
    RAISE NOTICE 'OK: AAL1 bloqueado aunque la sesion haya alcanzado AAL2';
END; $test$;

SELECT set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id','invalido')::text,true) AS claims
\gset
DO $test$ BEGIN
    IF public.es_administrador_panel_mfa() IS DISTINCT FROM false THEN RAISE EXCEPTION 'FALLO: sesion invalida autorizada'; END IF;
    RAISE NOTICE 'OK: Identificador de sesion invalido bloqueado';
END; $test$;

SELECT set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',gen_random_uuid())::text,true) AS claims
\gset
DO $test$ BEGIN
    IF public.es_administrador_panel_mfa() IS DISTINCT FROM false THEN RAISE EXCEPTION 'FALLO: sesion inexistente autorizada'; END IF;
    RAISE NOTICE 'OK: Sesion inexistente bloqueada';
END; $test$;

SELECT set_config('request.jwt.claim.sub',:'inactivo_id',true) AS sub,
set_config('request.jwt.claims',json_build_object('sub',:'inactivo_id','role','authenticated','aal','aal2','session_id',:'sesion_id')::text,true) AS claims
\gset
DO $test$ BEGIN
    IF public.es_administrador_panel_identidad() IS DISTINCT FROM false
       OR public.es_administrador_panel_mfa() IS DISTINCT FROM false THEN
        RAISE EXCEPTION 'FALLO: administrador inactivo autorizado';
    END IF;
    RAISE NOTICE 'OK: Administrador inactivo y sesion ajena bloqueados';
END; $test$;

-- Other identities must not inherit an approved session.
SELECT set_config('request.jwt.claim.sub','',true) AS sub,
set_config('request.jwt.claims','{}',true) AS claims
\gset
DO $test$ BEGIN
    IF public.es_administrador_panel_identidad() IS DISTINCT FROM false
       OR public.es_administrador_panel_mfa() IS DISTINCT FROM false THEN RAISE EXCEPTION 'FALLO: identidad ausente autorizada'; END IF;
    RAISE NOTICE 'OK: Sin identidad bloqueado';
END; $test$;
RESET ROLE;

UPDATE public.administradores_factores_mfa
SET fecha_revocacion=clock_timestamp() WHERE factor_id=:'factor_id'::uuid;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',:'admin_id',true) AS sub,
set_config('request.jwt.claims',json_build_object('sub',:'admin_id','role','authenticated','aal','aal2','session_id',:'sesion_id')::text,true) AS claims
\gset
DO $test$ BEGIN
    IF public.es_administrador_panel_mfa() IS DISTINCT FROM false THEN RAISE EXCEPTION 'FALLO: factor revocado autorizado'; END IF;
    RAISE NOTICE 'OK: Revocacion inmediata del factor aprobado';
END; $test$;
RESET ROLE;

ROLLBACK;
\echo OK: ENSAYO DE POLITICA MFA REVERTIDO
