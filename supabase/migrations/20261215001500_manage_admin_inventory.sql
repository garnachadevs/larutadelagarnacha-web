BEGIN;

-- Registro de movimientos MANUALES. El checkout y las liberaciones de
-- reservas siguen utilizando su motor existente; no se reemplaza ninguno.
CREATE TABLE public.movimientos_inventario_admin (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    variante_id uuid NOT NULL REFERENCES public.variantes_producto(id) ON DELETE RESTRICT,
    actor_id uuid NOT NULL,
    clave_idempotencia uuid NOT NULL,
    version_anterior text NOT NULL CHECK (version_anterior ~ '^[0-9a-f]{32}$'),
    sku text NOT NULL,
    talla text NOT NULL,
    color text NOT NULL,
    tipo text NOT NULL CHECK (tipo IN ('entrada','salida','ajuste')),
    cantidad integer NOT NULL CHECK (cantidad >= 0),
    motivo text NOT NULL CHECK (char_length(btrim(motivo)) BETWEEN 5 AND 500),
    existencias_anteriores integer NOT NULL CHECK (existencias_anteriores >= 0),
    existencias_nuevas integer NOT NULL CHECK (existencias_nuevas >= 0),
    reservadas integer NOT NULL CHECK (
        reservadas >= 0 AND reservadas <= existencias_anteriores AND reservadas <= existencias_nuevas
    ),
    delta integer NOT NULL CHECK (delta <> 0 AND delta = existencias_nuevas - existencias_anteriores),
    fecha timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (actor_id, clave_idempotencia),
    CHECK (
        (tipo='entrada' AND cantidad > 0 AND delta=cantidad)
        OR (tipo='salida' AND cantidad > 0 AND delta=-cantidad)
        OR (tipo='ajuste' AND cantidad=existencias_nuevas)
    )
);

CREATE INDEX movimientos_inventario_admin_variante_fecha_idx
    ON public.movimientos_inventario_admin (variante_id, fecha DESC, id DESC);

ALTER TABLE public.movimientos_inventario_admin ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.movimientos_inventario_admin
    FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public.registrar_movimiento_inventario_admin(
    p_variante_id uuid,
    p_tipo text,
    p_cantidad integer,
    p_motivo text,
    p_version text,
    p_clave_idempotencia uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
SET lock_timeout = '2s'
AS $function$
DECLARE
    v_actor uuid := auth.uid();
    v_motivo text := btrim(p_motivo);
    v_producto_id uuid;
    v_estado text;
    v_variante public.variantes_producto%ROWTYPE;
    v_inventario public.inventario%ROWTYPE;
    v_previo public.movimientos_inventario_admin%ROWTYPE;
    v_version text;
    v_nuevo bigint;
    v_delta integer;
    v_id uuid;
BEGIN
    IF v_actor IS NULL OR public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
    END IF;

    IF p_variante_id IS NULL OR p_clave_idempotencia IS NULL
       OR p_tipo IS NULL OR p_tipo NOT IN ('entrada','salida','ajuste')
       OR p_cantidad IS NULL OR p_cantidad<0
       OR (p_tipo<>'ajuste' AND p_cantidad=0)
       OR v_motivo IS NULL OR char_length(v_motivo) NOT BETWEEN 5 AND 500
       OR p_version IS NULL OR p_version !~ '^[0-9a-f]{32}$'
    THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Movimiento invalido';
    END IF;

    IF current_setting('transaction_isolation') <> 'read committed' THEN
        RAISE EXCEPTION USING ERRCODE='25001', MESSAGE='Se requiere READ COMMITTED';
    END IF;

    -- Una clave de peticion por administrador serializa incluso repeticiones
    -- que lleguen a distintas variantes. No se espera reteniendo otras filas.
    IF NOT pg_try_advisory_xact_lock(hashtextextended(
        'lrg.inventario.admin:'||v_actor::text||':'||p_clave_idempotencia::text,0
    )) THEN
        RAISE EXCEPTION USING ERRCODE='55P03', MESSAGE='Movimiento en curso';
    END IF;

    SELECT m.* INTO v_previo
    FROM public.movimientos_inventario_admin m
    WHERE m.actor_id=v_actor AND m.clave_idempotencia=p_clave_idempotencia;

    IF FOUND THEN
        IF v_previo.variante_id IS DISTINCT FROM p_variante_id
           OR v_previo.tipo IS DISTINCT FROM p_tipo
           OR v_previo.cantidad IS DISTINCT FROM p_cantidad
           OR v_previo.motivo IS DISTINCT FROM v_motivo
           OR v_previo.version_anterior IS DISTINCT FROM p_version
        THEN
            RAISE EXCEPTION USING ERRCODE='23505', MESSAGE='Clave de movimiento reutilizada con otros datos';
        END IF;
        RETURN v_previo.id;
    END IF;

    SELECT v.producto_id INTO v_producto_id
    FROM public.variantes_producto v WHERE v.id=p_variante_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Variante inexistente';
    END IF;

    -- Mismo orden administrativo que la edicion de variantes.
    -- El inventario es la fila que utiliza tambien el checkout y la liberacion.
    SELECT p.estado INTO v_estado FROM public.productos p
    WHERE p.id=v_producto_id FOR UPDATE NOWAIT;
    IF NOT FOUND OR v_estado NOT IN ('borrador','publicado') THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Producto no admite movimientos';
    END IF;

    SELECT v.* INTO v_variante FROM public.variantes_producto v
    WHERE v.id=p_variante_id FOR UPDATE NOWAIT;
    IF NOT FOUND OR v_variante.producto_id<>v_producto_id THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Variante no disponible';
    END IF;

    SELECT i.* INTO v_inventario FROM public.inventario i
    WHERE i.variante_id=p_variante_id FOR UPDATE NOWAIT;
    IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='Inventario no registrado';
    END IF;

    -- Compartir la version de contenido que ya usa el formulario de variantes.
    -- La consulta se hace despues de tomar todos los bloqueos.
    SELECT v.version INTO STRICT v_version
    FROM public.obtener_variante_admin(p_variante_id) v;
    IF v_version IS DISTINCT FROM p_version THEN
        RAISE EXCEPTION USING ERRCODE='40001', MESSAGE='La variante o su inventario cambiaron';
    END IF;

    -- Para ajuste se captura conteo fisico TOTAL, no cantidad disponible.
    -- Usar bigint antes de comprobar limites evita overflow en integer.
    v_nuevo := CASE p_tipo
        WHEN 'entrada' THEN v_inventario.existencias::bigint+p_cantidad
        WHEN 'salida' THEN v_inventario.existencias::bigint-p_cantidad
        ELSE p_cantidad::bigint
    END;

    IF v_nuevo<0 OR v_nuevo>2147483647 THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Existencias fuera de rango';
    END IF;
    IF v_nuevo<v_inventario.reservadas THEN
        RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='No se pueden descontar unidades reservadas';
    END IF;
    IF v_nuevo=v_inventario.existencias THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Ajuste sin cambio';
    END IF;

    v_delta := (v_nuevo-v_inventario.existencias)::integer;

    UPDATE public.inventario
    SET existencias=v_nuevo::integer
    WHERE variante_id=p_variante_id;

    INSERT INTO public.movimientos_inventario_admin (
        variante_id,actor_id,clave_idempotencia,version_anterior,
        sku,talla,color,tipo,cantidad,motivo,
        existencias_anteriores,existencias_nuevas,reservadas,delta
    ) VALUES (
        p_variante_id,v_actor,p_clave_idempotencia,p_version,
        v_variante.sku,v_variante.talla,v_variante.color,p_tipo,p_cantidad,v_motivo,
        v_inventario.existencias,v_nuevo::integer,v_inventario.reservadas,v_delta
    ) RETURNING id INTO v_id;

    INSERT INTO public.auditoria_administrativa (actor_id,accion,recurso,recurso_id,detalle)
    VALUES (v_actor,'movimiento_inventario','variante_producto',p_variante_id,
        jsonb_build_object('movimiento_id',v_id,'tipo',p_tipo,'motivo',v_motivo,
            'cantidad',p_cantidad,'delta',v_delta,
            'existencias_anteriores',v_inventario.existencias,'existencias_nuevas',v_nuevo,
            'reservadas',v_inventario.reservadas));

    RETURN v_id;
END;
$function$;

CREATE FUNCTION public.listar_movimientos_inventario_admin(
    p_variante_id uuid,
    p_limite integer DEFAULT 20,
    p_desplazamiento integer DEFAULT 0
)
RETURNS TABLE (
    id uuid,
    variante_id uuid,
    actor_id uuid,
    sku text,
    talla text,
    color text,
    tipo text,
    cantidad integer,
    motivo text,
    existencias_anteriores integer,
    existencias_nuevas integer,
    reservadas integer,
    delta integer,
    fecha timestamptz,
    total_movimientos bigint
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
    IF public.es_administrador_panel() IS DISTINCT FROM true THEN
        RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='Acceso administrativo requerido';
    END IF;
    IF p_variante_id IS NULL OR p_limite IS NULL OR p_limite NOT BETWEEN 1 AND 100
       OR p_desplazamiento IS NULL OR p_desplazamiento NOT BETWEEN 0 AND 100000
    THEN
        RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='Consulta de movimientos invalida';
    END IF;

    RETURN QUERY
    SELECT m.id,m.variante_id,m.actor_id,m.sku,m.talla,m.color,m.tipo,m.cantidad,m.motivo,
        m.existencias_anteriores,m.existencias_nuevas,m.reservadas,m.delta,m.fecha,
        count(*) OVER ()
    FROM public.movimientos_inventario_admin m
    WHERE m.variante_id=p_variante_id
    ORDER BY m.fecha DESC,m.id DESC
    LIMIT p_limite OFFSET p_desplazamiento;
END;
$function$;

REVOKE ALL ON FUNCTION
    public.registrar_movimiento_inventario_admin(uuid,text,integer,text,text,uuid),
    public.listar_movimientos_inventario_admin(uuid,integer,integer)
FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION
    public.registrar_movimiento_inventario_admin(uuid,text,integer,text,text,uuid),
    public.listar_movimientos_inventario_admin(uuid,integer,integer)
TO authenticated;

COMMENT ON TABLE public.movimientos_inventario_admin IS
'Historial de operaciones manuales, no incluye ventas ni liberaciones automaticas.';
COMMENT ON FUNCTION public.registrar_movimiento_inventario_admin(uuid,text,integer,text,text,uuid) IS
'Movimiento manual atomico, idempotente, con version y proteccion de reservas.';

COMMIT;
