\set ON_ERROR_STOP on
BEGIN READ ONLY;
SET LOCAL statement_timeout='30s';
SET LOCAL lock_timeout='5s';

-- Audit the actually installed functions and grants, not just migration files.
DO $audit$
DECLARE f record; t text; r text; n integer;
BEGIN
    SELECT count(*) INTO n FROM pg_proc p JOIN pg_namespace ns ON ns.oid=p.pronamespace
    WHERE ns.nspname='public' AND p.proname LIKE '%\_admin' ESCAPE '\';
    IF n < 47 THEN RAISE EXCEPTION 'RPC administrativas faltantes: %', n; END IF;
    FOR f IN
      SELECT p.oid, p.proname, p.prosecdef, p.prosrc, p.proconfig
      FROM pg_proc p JOIN pg_namespace ns ON ns.oid=p.pronamespace
      WHERE ns.nspname='public' AND (
          p.proname LIKE '%\_admin' ESCAPE '\' OR
          p.proname IN ('es_administrador_panel','es_administrador_panel_identidad','es_administrador_panel_mfa')
      )
    LOOP
      IF NOT f.prosecdef OR NOT COALESCE(f.proconfig,ARRAY[]::text[]) @> ARRAY['search_path=""'] THEN
        RAISE EXCEPTION 'FALLO: SECURITY DEFINER o search_path: %', f.proname;
      END IF;
      IF has_function_privilege('anon',f.oid,'EXECUTE')
         OR has_function_privilege('service_role',f.oid,'EXECUTE')
         OR NOT has_function_privilege('authenticated',f.oid,'EXECUTE') THEN
        RAISE EXCEPTION 'FALLO: permisos RPC: %', f.proname;
      END IF;
      IF f.proname LIKE '%\_admin' ESCAPE '\'
         AND strpos(f.prosrc,'public.es_administrador_panel()')=0 THEN
        RAISE EXCEPTION 'FALLO: control MFA no encontrado: %', f.proname;
      END IF;
      IF f.proname='es_administrador_panel'
         AND strpos(f.prosrc,'public.es_administrador_panel_mfa()')=0 THEN
        RAISE EXCEPTION 'FALLO: permiso central no exige MFA';
      END IF;
    END LOOP;
    RAISE NOTICE 'OK: % RPC administrativas y permisos centrales comprobados',n;

    FOREACH t IN ARRAY ARRAY[
      'administradores_panel','administradores_factores_mfa','auditoria_administrativa',
      'movimientos_inventario_admin','seguimiento_envios_admin','historial_envios_admin',
      'bajas_imagenes_producto','cargas_imagenes_producto',
      'colaboradores_acceso_tour','asignaciones_acceso_tour'
    ] LOOP
      IF NOT EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace ns ON ns.oid=c.relnamespace
          WHERE ns.nspname='public' AND c.relname=t AND c.relrowsecurity) THEN
        RAISE EXCEPTION 'FALLO: RLS ausente en %',t;
      END IF;
      FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
        IF has_table_privilege(r,'public.'||t,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
           OR has_any_column_privilege(r,'public.'||t,'SELECT,INSERT,UPDATE,REFERENCES') THEN
          RAISE EXCEPTION 'FALLO: acceso directo % a %',r,t;
        END IF;
      END LOOP;
    END LOOP;
    RAISE NOTICE 'OK: RLS y accesos directos restringidos en 10 tablas privadas';

    IF (SELECT count(*) FROM public.administradores_panel WHERE activo) <> 1 THEN
      RAISE EXCEPTION 'FALLO: Se esperaba un solo administrador activo en este laboratorio';
    END IF;
    IF (SELECT count(*) FROM public.administradores_factores_mfa WHERE fecha_revocacion IS NULL) <> 1
       OR NOT EXISTS (SELECT 1 FROM public.administradores_factores_mfa m
         JOIN public.administradores_panel a ON a.usuario_id=m.usuario_id AND a.activo
         JOIN auth.mfa_factors mf ON mf.id=m.factor_id AND mf.user_id=m.usuario_id
         WHERE m.fecha_revocacion IS NULL AND mf.status='verified' AND mf.factor_type='totp') THEN
      RAISE EXCEPTION 'FALLO: Aprobacion activa de MFA inesperada';
    END IF;
    IF EXISTS (SELECT 1 FROM auth.users WHERE email LIKE 'mfa-recovery-qa-%@example.com') THEN
      RAISE EXCEPTION 'FALLO: identidad QA pendiente de retirar';
    END IF;
    RAISE NOTICE 'OK: un administrador activo, un factor aprobado y sin identidades QA temporales';
END;
$audit$;
ROLLBACK;
\echo OK: AUDITORIA ADMINISTRATIVA LOCAL SUPERADA
