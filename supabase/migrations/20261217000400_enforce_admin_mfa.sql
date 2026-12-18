BEGIN;

-- All administrative RPCs that already use this central permission now
-- require an approved MFA session. Identity alone is for MFA setup only.
CREATE OR REPLACE FUNCTION public.es_administrador_panel()
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $fn$
    SELECT public.es_administrador_panel_mfa();
$fn$;

REVOKE ALL ON FUNCTION public.es_administrador_panel() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.es_administrador_panel() TO authenticated;

COMMENT ON FUNCTION public.es_administrador_panel() IS
'Autorizacion administrativa obligatoria: identidad activa y sesion con MFA aprobado.';
COMMENT ON FUNCTION public.es_administrador_panel_mfa() IS
'Comprueba AAL2, sesion vigente y factor TOTP verificado y aprobado. Politica administrativa obligatoria.';

COMMIT;
