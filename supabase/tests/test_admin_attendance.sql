\set ON_ERROR_STOP on
\if :{?qa_admin_id}
\else
  \echo ERROR: Ejecutar mediante scripts/qa-admin-mfa-recovery.mjs --regression
  \quit 1
\endif
BEGIN READ ONLY;
SET LOCAL statement_timeout='15s';
DO $$
DECLARE f regprocedure:='public.consultar_asistencias_admin(uuid,integer,integer)'::regprocedure;
BEGIN
 IF has_function_privilege('anon',f,'EXECUTE') OR has_function_privilege('service_role',f,'EXECUTE')
 OR NOT has_function_privilege('authenticated',f,'EXECUTE') THEN RAISE EXCEPTION 'Permisos incorrectos'; END IF;
END $$;
-- Identidad temporal creada por el runner; nunca seleccionar el administrador real.
SELECT u.id AS admin, s.id AS qa_admin_session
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
SELECT id AS cliente FROM auth.users u WHERE NOT EXISTS(SELECT FROM public.administradores_panel a WHERE a.usuario_id=u.id AND a.activo) LIMIT 1
\gset
SELECT i.sesion_tour_id AS sesion,count(*) AS usados FROM public.boletos_tour_prueba b JOIN public.pedido_items i ON i.id=b.pedido_item_id WHERE b.estado='usado' AND i.tipo='tour' GROUP BY 1 ORDER BY 2 DESC LIMIT 1
\gset
SELECT count(*) AS sesiones FROM public.sesiones_tour
\gset
SELECT set_config('qa.sesion',:'sesion',true) AS s,set_config('qa.usados',:'usados',true) AS n,set_config('qa.sesiones',:'sesiones',true)
\gset qa_
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',:'cliente',true) AS sub,set_config('request.jwt.claims',json_build_object('sub',:'cliente','role','authenticated')::text,true) AS claims
\gset
DO $$
BEGIN
 BEGIN
  PERFORM public.consultar_asistencias_admin();
  RAISE EXCEPTION 'Acceso indebido';
 EXCEPTION WHEN insufficient_privilege THEN RAISE NOTICE 'OK: cuenta sin permisos bloqueada'; END;
END $$;
SELECT set_config('request.jwt.claim.sub',:'admin',true) AS sub,set_config('request.jwt.claims',json_build_object('sub',:'admin','role','authenticated','aal','aal2','session_id',:'qa_admin_session')::text,true) AS claims
\gset
DO $$
DECLARE s uuid:=current_setting('qa.sesion')::uuid; n int:=current_setting('qa.usados')::int; r jsonb; a jsonb;
BEGIN
 r:=public.consultar_asistencias_admin(NULL,100,0);
 IF (r->>'total')::int IS DISTINCT FROM current_setting('qa.sesiones')::int THEN RAISE EXCEPTION 'Total incorrecto'; END IF;
 FOR a IN SELECT jsonb_array_elements(r->'sesiones') LOOP
   IF (a->>'emitidos')::int <> (a->>'asistencias')::int+(a->>'activos')::int+(a->>'cancelados')::int
   OR ((a->>'id')::uuid=s AND (a->>'asistencias')::int<>n) THEN RAISE EXCEPTION 'Conteo incorrecto'; END IF;
 END LOOP;
 r:=public.consultar_asistencias_admin(s,1,0);
 a:=r->'accesos'->0;
 IF (r->>'total')::int IS DISTINCT FROM n OR jsonb_array_length(r->'accesos')<>1
 OR (a - ARRAY['boleto_id','numero','fecha_validacion','validado_por']) IS DISTINCT FROM '{}'::jsonb
 OR a->>'validado_por' IS NULL OR a->>'fecha_validacion' IS NULL THEN RAISE EXCEPTION 'Historial incorrecto'; END IF;
 r:=public.consultar_asistencias_admin(s,1,n);
 IF r->'accesos' IS DISTINCT FROM '[]'::jsonb OR (r->>'total')::int IS DISTINCT FROM n THEN RAISE EXCEPTION 'Pagina vacia incorrecta'; END IF;
 BEGIN
  PERFORM public.consultar_asistencias_admin(NULL,101,0);
  RAISE EXCEPTION 'Limite aceptado';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 RAISE NOTICE 'OK: resumen, historial, campos permitidos y paginacion';
END $$;
ROLLBACK;
\echo OK: PRUEBAS DE CONSULTA DE ASISTENCIAS SUPERADAS
