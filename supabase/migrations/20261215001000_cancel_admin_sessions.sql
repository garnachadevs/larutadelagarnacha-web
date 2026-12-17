BEGIN;

-- La cancelacion inicial se limita a sesiones futuras SIN historial
-- de pedidos, entregas ni asignaciones de control de acceso.
-- No elimina registros, libera inventario, cobra ni reembolsa.

CREATE FUNCTION public.cancelar_sesion_admin(
    p_sesion_id uuid,
    p_version text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_tour_id uuid;
    v_estado_tour text;
    v_sesion public.sesiones_tour%ROWTYPE;
    v_actual record;
    v_version text;
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING
            ERRCODE = '42501',
            MESSAGE = 'Acceso administrativo requerido';
    END IF;

    IF p_sesion_id IS NULL
       OR p_version IS NULL
       OR p_version !~ '^[0-9a-f]{32}$'
    THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'Solicitud de cancelacion invalida';
    END IF;

    -- Las comprobaciones posteriores a los bloqueos deben usar una
    -- instantanea actual, tambien cuando otra transaccion acaba de
    -- insertar una asignacion sin modificar la fila de la sesion.
    IF current_setting('transaction_isolation') <> 'read committed' THEN
        RAISE EXCEPTION USING
            ERRCODE = '25001',
            MESSAGE = 'La cancelacion requiere READ COMMITTED';
    END IF;

    SELECT s.tour_id INTO v_tour_id
    FROM public.sesiones_tour s
    WHERE s.id = p_sesion_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'Sesion inexistente';
    END IF;

    -- Mismo orden que las operaciones administrativas existentes.
    -- NOWAIT evita esperar un bloqueo mientras retenemos el anterior.
    SELECT t.estado INTO v_estado_tour
    FROM public.tours t
    WHERE t.id = v_tour_id
    FOR UPDATE NOWAIT;

    IF NOT FOUND THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'Tour inexistente';
    END IF;

    SELECT s.* INTO v_sesion
    FROM public.sesiones_tour s
    WHERE s.id = p_sesion_id
    FOR UPDATE NOWAIT;

    IF NOT FOUND OR v_sesion.tour_id <> v_tour_id THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'Sesion no disponible';
    END IF;

    -- Repetir una cancelacion ya aplicada no duplica auditoria.
    IF v_sesion.estado = 'cancelada' THEN
        RETURN p_sesion_id;
    END IF;

    IF v_estado_tour NOT IN ('borrador', 'publicado')
       OR v_sesion.estado NOT IN ('borrador', 'programada')
       OR (v_sesion.estado = 'programada' AND v_estado_tour <> 'publicado')
       OR v_sesion.fecha_inicio <= clock_timestamp()
    THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'Sesion no disponible para cancelacion';
    END IF;

    -- Reusar la comprobacion centralizada de contadores e historial
    -- de pedidos y recogidas, incluso cancelados o expirados.
    SELECT * INTO STRICT v_actual
    FROM public.obtener_sesion_admin(p_sesion_id);

    IF v_actual.tiene_compromisos
       OR v_sesion.reservados <> 0
       OR v_sesion.vendidos <> 0
       OR EXISTS (
           SELECT 1
           FROM public.asignaciones_acceso_tour a
           WHERE a.sesion_tour_id = p_sesion_id
       )
    THEN
        RAISE EXCEPTION USING
            ERRCODE = '23514',
            MESSAGE = 'SESION_CON_COMPROMISOS';
    END IF;

    v_version := md5(
        jsonb_build_array(v_actual.version, v_sesion.ventas_suspendidas)::text
    );

    IF v_version IS DISTINCT FROM p_version THEN
        RAISE EXCEPTION USING
            ERRCODE = '40001',
            MESSAGE = 'La sesion cambio desde que se abrio el formulario';
    END IF;

    IF v_sesion.fecha_inicio <= clock_timestamp() THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'La sesion ya comenzo';
    END IF;

    -- El estado cancelada bloquea la venta en los RPC y en RLS.
    -- Limpiar la suspension manual: ya no es una pausa reversible.
    -- Se conservan el tour, precio, fechas, capacidad y contadores.
    UPDATE public.sesiones_tour
    SET estado = 'cancelada',
        ventas_suspendidas = false
    WHERE id = p_sesion_id;

    INSERT INTO public.auditoria_administrativa (
        actor_id,
        accion,
        recurso,
        recurso_id
    )
    VALUES (
        auth.uid(),
        'cancelar_sesion',
        'sesion_tour',
        p_sesion_id
    );

    RETURN p_sesion_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.cancelar_sesion_admin(uuid, text)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.cancelar_sesion_admin(uuid, text)
TO authenticated;

COMMENT ON FUNCTION public.cancelar_sesion_admin(uuid, text) IS
'Cancela una sesion futura sin compromisos, conservando registros y auditoria.';


-- Evitar que una nueva asignacion llegue a una sesion cancelada.
-- El bloqueo KEY SHARE se coordina con el FOR UPDATE de cancelacion.
-- No se cambian asignaciones existentes ni permisos de sus tablas.
CREATE FUNCTION public.proteger_asignacion_sesion_cancelada()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_estado text;
BEGIN
    SELECT s.estado INTO v_estado
    FROM public.sesiones_tour s
    WHERE s.id = NEW.sesion_tour_id
    FOR KEY SHARE;

    IF NOT FOUND OR v_estado = 'cancelada' THEN
        RAISE EXCEPTION USING
            ERRCODE = '22023',
            MESSAGE = 'Sesion no disponible para asignacion de acceso';
    END IF;

    RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.proteger_asignacion_sesion_cancelada()
FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER asignaciones_acceso_tour_proteger_cancelacion
BEFORE INSERT OR UPDATE OF sesion_tour_id
ON public.asignaciones_acceso_tour
FOR EACH ROW
EXECUTE FUNCTION public.proteger_asignacion_sesion_cancelada();


-- Ampliar exclusivamente el JSON administrativo, sin cambiar firmas,
-- permisos ni el acceso publico al catalogo.
DO $migration$
DECLARE
    v_def text;
    v_ancla text;
BEGIN
    SELECT pg_get_functiondef(
        'public.listar_tours_admin()'::regprocedure
    ) INTO v_def;

    v_ancla := '''estado'', s.estado, ''ventas_suspendidas'', s.ventas_suspendidas';

    IF v_def IS NULL
       OR (
           length(v_def) - length(replace(v_def, v_ancla, ''))
       ) <> length(v_ancla)
       OR strpos(v_def, 'version_cancelacion') <> 0
    THEN
        RAISE EXCEPTION 'Definicion de listar_tours_admin inesperada';
    END IF;

    v_def := replace(
        v_def,
        v_ancla,
        v_ancla ||
        ', ''tiene_compromisos'', c.tiene_compromisos' ||
        ', ''tiene_asignaciones'', a.tiene_asignaciones' ||
        ', ''cancelable'', (c.editable AND NOT c.tiene_compromisos AND NOT a.tiene_asignaciones)' ||
        ', ''version_cancelacion'', md5(jsonb_build_array(c.version, s.ventas_suspendidas)::text)'
    );

    v_ancla := 'FROM public.sesiones_tour s';

    IF (
        length(v_def) - length(replace(v_def, v_ancla, ''))
    ) <> length(v_ancla)
    THEN
        RAISE EXCEPTION 'Origen de sesiones del listado inesperado';
    END IF;

    v_def := replace(
        v_def,
        v_ancla,
        v_ancla ||
        ' CROSS JOIN LATERAL public.obtener_sesion_admin(s.id) c' ||
        ' CROSS JOIN LATERAL (SELECT EXISTS (' ||
        'SELECT 1 FROM public.asignaciones_acceso_tour q WHERE q.sesion_tour_id = s.id' ||
        ') AS tiene_asignaciones) a'
    );

    EXECUTE v_def;
END;
$migration$;

COMMIT;
