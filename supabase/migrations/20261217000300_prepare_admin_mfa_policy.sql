BEGIN;

-- Explicit approval of an already verified TOTP factor by the infrastructure
-- operator. No automatic approval of enrolled factors, no secret storage.
CREATE TABLE public.administradores_factores_mfa (
    factor_id uuid PRIMARY KEY,
    usuario_id uuid NOT NULL REFERENCES public.administradores_panel(usuario_id) ON DELETE RESTRICT,
    fecha_aprobacion timestamptz NOT NULL DEFAULT clock_timestamp(),
    fecha_revocacion timestamptz,
    CONSTRAINT administradores_factores_mfa_fechas CHECK (
        fecha_revocacion IS NULL OR fecha_revocacion >= fecha_aprobacion
    )
);

ALTER TABLE public.administradores_factores_mfa ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.administradores_factores_mfa FROM PUBLIC, anon, authenticated, service_role;

-- Membership alone, only for the MFA challenge/recovery screen. Never use
-- this helper to authorize administrative data or mutations.
CREATE FUNCTION public.es_administrador_panel_identidad()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
    SELECT EXISTS (
        SELECT 1 FROM public.administradores_panel a
        WHERE a.usuario_id = auth.uid() AND a.activo
    );
$fn$;

REVOKE ALL ON FUNCTION public.es_administrador_panel_identidad() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.es_administrador_panel_identidad() TO authenticated;

-- Preview only, until the live session and the regression tests are verified.
-- Requires a signed AAL2 claim, existing live AAL2 session and the exact
-- operator-approved verified TOTP factor associated with that session.
CREATE FUNCTION public.es_administrador_panel_mfa()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
    SELECT COALESCE(auth.jwt()->>'aal' = 'aal2', false)
      AND EXISTS (
        SELECT 1
        FROM public.administradores_panel a
        JOIN auth.sessions s ON s.user_id = a.usuario_id
        JOIN auth.mfa_factors f ON f.id = s.factor_id AND f.user_id = a.usuario_id
        JOIN public.administradores_factores_mfa m
          ON m.factor_id = f.id AND m.usuario_id = a.usuario_id
        WHERE a.usuario_id = auth.uid()
          AND a.activo
          AND s.id = CASE
              WHEN auth.jwt()->>'session_id' ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
              THEN (auth.jwt()->>'session_id')::uuid
              ELSE NULL::uuid END
          AND s.aal = 'aal2'
          AND (s.not_after IS NULL OR s.not_after > statement_timestamp())
          AND f.factor_type = 'totp'
          AND f.status = 'verified'
          AND m.fecha_revocacion IS NULL
      );
$fn$;

REVOKE ALL ON FUNCTION public.es_administrador_panel_mfa() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.es_administrador_panel_mfa() TO authenticated;

COMMENT ON TABLE public.administradores_factores_mfa IS
'Factores aprobados explicitamente por operador. No contiene secretos TOTP.';
COMMENT ON FUNCTION public.es_administrador_panel_identidad() IS
'Identidad administrativa activa para el flujo MFA, no autorizacion de operaciones.';
COMMENT ON FUNCTION public.es_administrador_panel_mfa() IS
'Comprueba AAL2, sesion vigente y factor TOTP verificado y aprobado. Preparacion; no sustituye aun el permiso administrativo.';

COMMIT;
