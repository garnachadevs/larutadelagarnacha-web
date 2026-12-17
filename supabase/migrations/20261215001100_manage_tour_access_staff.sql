BEGIN;

-- Los permisos de escaneo son independientes del rol general del
-- perfil y de las autorizaciones del panel administrativo.
CREATE TABLE public.colaboradores_acceso_tour (
    usuario_id uuid PRIMARY KEY REFERENCES public.perfiles(id) ON DELETE RESTRICT,
    activo boolean NOT NULL DEFAULT true,
    fecha_alta timestamptz NOT NULL DEFAULT clock_timestamp(),
    fecha_cambio timestamptz NOT NULL DEFAULT clock_timestamp()
);

ALTER TABLE public.colaboradores_acceso_tour ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.colaboradores_acceso_tour
FROM PUBLIC, anon, authenticated, service_role;

-- Preservar exactamente las autorizaciones de escaneo existentes.
INSERT INTO public.colaboradores_acceso_tour (usuario_id, activo, fecha_alta)
SELECT colaborador_id, bool_or(activo), min(fecha_asignacion)
FROM public.asignaciones_acceso_tour
GROUP BY colaborador_id;

-- Registrar ambos identificadores de cada asignacion en auditoria.
ALTER TABLE public.auditoria_administrativa
ADD COLUMN detalle jsonb NOT NULL DEFAULT '{}'::jsonb
CHECK (jsonb_typeof(detalle) = 'object');

CREATE INDEX asignaciones_acceso_tour_colaborador_sesion_idx
ON public.asignaciones_acceso_tour (colaborador_id, sesion_tour_id);


-- El registro de personal no concede por si mismo acceso a sesiones.
-- Solo se aceptan cuentas existentes con correo confirmado.
-- Una inscripcion existente no se reactiva implicitamente.
CREATE FUNCTION public.registrar_colaborador_tour_admin(p_email text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_email text := NULLIF(lower(btrim(p_email)), '');
    v_id uuid;
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Acceso administrativo requerido';
    END IF;

    IF v_email IS NULL OR char_length(v_email) > 254 THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Correo invalido';
    END IF;

    BEGIN
        SELECT p.id INTO STRICT v_id
        FROM auth.users u
        JOIN public.perfiles p ON p.id = u.id
        WHERE lower(u.email) = v_email
          AND u.email_confirmed_at IS NOT NULL;
    EXCEPTION WHEN no_data_found OR too_many_rows THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Cuenta confirmada no encontrada';
    END;

    INSERT INTO public.colaboradores_acceso_tour (usuario_id)
    VALUES (v_id)
    ON CONFLICT (usuario_id) DO NOTHING;

    IF FOUND THEN
        INSERT INTO public.auditoria_administrativa (actor_id, accion, recurso, recurso_id)
        VALUES (auth.uid(), 'registrar_colaborador', 'colaborador_tour', v_id);
    END IF;

    RETURN v_id;
END;
$function$;


-- Listar exclusivamente las cuentas incluidas en el registro de
-- colaboradores; nunca exportar el directorio completo de clientes.
CREATE FUNCTION public.listar_colaboradores_tour_admin()
RETURNS TABLE (
    usuario_id uuid,
    nombre text,
    apellido text,
    email text,
    activo boolean,
    fecha_alta timestamptz,
    fecha_cambio timestamptz,
    asignaciones jsonb
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Acceso administrativo requerido';
    END IF;

    RETURN QUERY
    SELECT c.usuario_id, p.nombre::text, p.apellido::text, u.email::text,
           c.activo, c.fecha_alta, c.fecha_cambio,
           COALESCE((
               SELECT jsonb_agg(
                   jsonb_build_object(
                       'sesion_id', s.id,
                       'tour_id', t.id,
                       'nombre_es', t.nombre_es,
                       'nombre_en', t.nombre_en,
                       'fecha_inicio', s.fecha_inicio,
                       'fecha_fin', s.fecha_fin,
                       'estado_sesion', s.estado,
                       'activo', a.activo,
                       'fecha_asignacion', a.fecha_asignacion
                   ) ORDER BY s.fecha_inicio, s.id
               )
               FROM public.asignaciones_acceso_tour a
               JOIN public.sesiones_tour s ON s.id = a.sesion_tour_id
               JOIN public.tours t ON t.id = s.tour_id
               WHERE a.colaborador_id = c.usuario_id
           ), '[]'::jsonb)
    FROM public.colaboradores_acceso_tour c
    JOIN public.perfiles p ON p.id = c.usuario_id
    JOIN auth.users u ON u.id = c.usuario_id
    ORDER BY c.activo DESC, lower(u.email), c.usuario_id;
END;
$function$;


-- La desactivacion global revoca todas las asignaciones activas.
-- Una reactivacion global NO restaura asignaciones anteriores.
CREATE FUNCTION public.configurar_colaborador_tour_admin(
    p_usuario_id uuid,
    p_activo boolean
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_actual boolean;
    v_asignacion record;
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Acceso administrativo requerido';
    END IF;

    IF p_usuario_id IS NULL OR p_activo IS NULL THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Solicitud invalida';
    END IF;

    SELECT c.activo INTO v_actual
    FROM public.colaboradores_acceso_tour c
    WHERE c.usuario_id = p_usuario_id
    FOR UPDATE NOWAIT;

    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Colaborador no registrado';
    END IF;

    IF p_activo AND NOT EXISTS (
        SELECT 1 FROM auth.users u
        WHERE u.id = p_usuario_id AND u.email_confirmed_at IS NOT NULL
    ) THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Cuenta confirmada requerida';
    END IF;

    IF v_actual IS NOT DISTINCT FROM p_activo THEN
        RETURN p_usuario_id;
    END IF;

    IF NOT p_activo THEN
        -- No esperar mientras se mantiene un bloqueo de colaborador.
        -- El scanner toma FOR SHARE en la asignacion antes del boleto.
        FOR v_asignacion IN
            SELECT a.sesion_tour_id
            FROM public.asignaciones_acceso_tour a
            WHERE a.colaborador_id = p_usuario_id AND a.activo
            ORDER BY a.sesion_tour_id
            FOR UPDATE NOWAIT
        LOOP
            UPDATE public.asignaciones_acceso_tour
            SET activo = false
            WHERE sesion_tour_id = v_asignacion.sesion_tour_id
              AND colaborador_id = p_usuario_id;

            INSERT INTO public.auditoria_administrativa
                (actor_id, accion, recurso, recurso_id, detalle)
            VALUES (
                auth.uid(), 'revocar_asignacion', 'sesion_tour',
                v_asignacion.sesion_tour_id,
                jsonb_build_object('colaborador_id', p_usuario_id, 'motivo', 'desactivacion_global')
            );
        END LOOP;
    END IF;

    UPDATE public.colaboradores_acceso_tour
    SET activo = p_activo, fecha_cambio = clock_timestamp()
    WHERE usuario_id = p_usuario_id;

    INSERT INTO public.auditoria_administrativa (actor_id, accion, recurso, recurso_id)
    VALUES (auth.uid(),
            CASE WHEN p_activo THEN 'reactivar_colaborador' ELSE 'desactivar_colaborador' END,
            'colaborador_tour', p_usuario_id);

    RETURN p_usuario_id;
END;
$function$;


-- Cambio explicito e idempotente de una asignacion individual.
CREATE FUNCTION public.configurar_asignacion_tour_admin(
    p_sesion_id uuid,
    p_colaborador_id uuid,
    p_activo boolean
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_colaborador_activo boolean;
    v_estado_tour text;
    v_tour_id uuid;
    v_sesion public.sesiones_tour%ROWTYPE;
    v_asignacion_activa boolean;
    v_existe boolean;
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'Acceso administrativo requerido';
    END IF;

    IF p_sesion_id IS NULL OR p_colaborador_id IS NULL OR p_activo IS NULL THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Solicitud invalida';
    END IF;

    -- El mismo bloqueo utilizado por la desactivacion global.
    SELECT c.activo INTO v_colaborador_activo
    FROM public.colaboradores_acceso_tour c
    WHERE c.usuario_id = p_colaborador_id
    FOR UPDATE NOWAIT;

    IF NOT FOUND OR (p_activo AND NOT v_colaborador_activo) THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Colaborador no habilitado';
    END IF;

    IF p_activo AND NOT EXISTS (
        SELECT 1 FROM auth.users u
        WHERE u.id = p_colaborador_id AND u.email_confirmed_at IS NOT NULL
    ) THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Cuenta confirmada requerida';
    END IF;

    SELECT s.tour_id INTO v_tour_id
    FROM public.sesiones_tour s WHERE s.id = p_sesion_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Sesion inexistente';
    END IF;

    SELECT t.estado INTO v_estado_tour
    FROM public.tours t WHERE t.id = v_tour_id
    FOR SHARE NOWAIT;

    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Tour inexistente';
    END IF;

    SELECT s.* INTO v_sesion
    FROM public.sesiones_tour s WHERE s.id = p_sesion_id
    FOR UPDATE NOWAIT;

    IF NOT FOUND OR v_sesion.tour_id <> v_tour_id THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Sesion inexistente';
    END IF;

    -- Se puede revocar incluso una asignacion historica, pero
    -- no conceder acceso a borradores, sesiones canceladas o terminadas.
    IF p_activo AND (
        v_estado_tour <> 'publicado'
        OR v_sesion.estado <> 'programada'
        OR v_sesion.fecha_fin <= clock_timestamp()
    ) THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Sesion no asignable';
    END IF;

    SELECT a.activo INTO v_asignacion_activa
    FROM public.asignaciones_acceso_tour a
    WHERE a.sesion_tour_id = p_sesion_id
      AND a.colaborador_id = p_colaborador_id
    FOR UPDATE NOWAIT;

    v_existe := FOUND;

    IF (v_existe AND v_asignacion_activa IS NOT DISTINCT FROM p_activo)
       OR (NOT v_existe AND NOT p_activo)
    THEN
        RETURN p_sesion_id;
    END IF;

    IF v_existe THEN
        UPDATE public.asignaciones_acceso_tour
        SET activo = p_activo
        WHERE sesion_tour_id = p_sesion_id AND colaborador_id = p_colaborador_id;
    ELSE
        INSERT INTO public.asignaciones_acceso_tour (sesion_tour_id, colaborador_id, activo)
        VALUES (p_sesion_id, p_colaborador_id, true);
    END IF;

    INSERT INTO public.auditoria_administrativa (actor_id, accion, recurso, recurso_id, detalle)
    VALUES (
        auth.uid(),
        CASE WHEN p_activo THEN 'asignar_colaborador' ELSE 'revocar_asignacion' END,
        'sesion_tour', p_sesion_id,
        jsonb_build_object('colaborador_id', p_colaborador_id)
    );

    RETURN p_sesion_id;
END;
$function$;


-- Proteger tambien nuevas escrituras privilegiadas sobre asignaciones.
-- Una asignacion inactiva puede conservarse como historial.
CREATE FUNCTION public.proteger_colaborador_asignado()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_activo boolean;
BEGIN
    IF NEW.activo THEN
        SELECT c.activo INTO v_activo
        FROM public.colaboradores_acceso_tour c
        WHERE c.usuario_id = NEW.colaborador_id
        FOR SHARE NOWAIT;

        IF NOT FOUND OR v_activo IS DISTINCT FROM true THEN
            RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'Colaborador no habilitado';
        END IF;
    END IF;
    RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.proteger_colaborador_asignado()
FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER asignaciones_acceso_tour_validar_colaborador
BEFORE INSERT OR UPDATE OF colaborador_id, sesion_tour_id, activo
ON public.asignaciones_acceso_tour
FOR EACH ROW EXECUTE FUNCTION public.proteger_colaborador_asignado();


-- Incorporar la autorizacion global sin reemplazar las reglas
-- financieras, de horario ni de consumo unico de los boletos.
DO $migration$
DECLARE
    v_def text;
    v_ancla text;
    v_adicion text;
BEGIN
    SELECT pg_get_functiondef('public.mis_sesiones_acceso_tour()'::regprocedure)
    INTO v_def;

    v_ancla := 'AND a.activo';

    IF v_def IS NULL
       OR length(v_def) - length(replace(v_def, v_ancla, '')) <> length(v_ancla)
       OR strpos(v_def, 'public.colaboradores_acceso_tour') <> 0
    THEN
        RAISE EXCEPTION 'Definicion de mis_sesiones_acceso_tour inesperada';
    END IF;

    EXECUTE replace(v_def, v_ancla, v_ancla ||
        ' AND EXISTS (SELECT 1 FROM public.colaboradores_acceso_tour c' ||
        ' WHERE c.usuario_id = a.colaborador_id AND c.activo)');

    SELECT pg_get_functiondef('public.validar_boleto_tour_prueba(uuid,text)'::regprocedure)
    INTO v_def;

    v_ancla := 'AND activo';
    v_adicion := ' AND EXISTS (SELECT 1 FROM public.colaboradores_acceso_tour c' ||
                  ' WHERE c.usuario_id = v_colaborador AND c.activo)';

    -- Debe aparecer en las dos verificaciones originales:
    -- previa a buscar el QR y posterior a los bloqueos financieros.
    IF v_def IS NULL
       OR length(v_def) - length(replace(v_def, v_ancla, '')) <> 2 * length(v_ancla)
       OR strpos(v_def, 'public.colaboradores_acceso_tour') <> 0
    THEN
        RAISE EXCEPTION 'Definicion de validar_boleto_tour_prueba inesperada';
    END IF;

    EXECUTE replace(v_def, v_ancla, v_ancla || v_adicion);
END;
$migration$;


REVOKE ALL ON FUNCTION public.registrar_colaborador_tour_admin(text)
FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.listar_colaboradores_tour_admin()
FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.configurar_colaborador_tour_admin(uuid,boolean)
FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.configurar_asignacion_tour_admin(uuid,uuid,boolean)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.registrar_colaborador_tour_admin(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.listar_colaboradores_tour_admin() TO authenticated;
GRANT EXECUTE ON FUNCTION public.configurar_colaborador_tour_admin(uuid,boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.configurar_asignacion_tour_admin(uuid,uuid,boolean) TO authenticated;

COMMENT ON TABLE public.colaboradores_acceso_tour IS
'Registro de personal autorizado para asignaciones de escaneo, independiente de perfiles y administradores.';

COMMIT;
