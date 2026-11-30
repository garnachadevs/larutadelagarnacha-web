
BEGIN;

-- ==========================================
-- 1. FUNCION PUBLICA DE DISPONIBILIDAD
-- ==========================================

CREATE FUNCTION public.obtener_disponibilidad()
RETURNS TABLE (
    variante_id uuid,
    disponible boolean
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT
        v.id AS variante_id,

        COALESCE(
            i.disponibles > 0,
            false
        ) AS disponible

    FROM public.variantes_producto AS v

    JOIN public.productos AS p
        ON p.id = v.producto_id

    LEFT JOIN public.inventario AS i
        ON i.variante_id = v.id

    WHERE p.estado = 'publicado'
    AND v.activo = true;
$$;


-- ==========================================
-- 2. RESTRINGIR PERMISOS PREDETERMINADOS
-- ==========================================

REVOKE ALL PRIVILEGES
ON FUNCTION public.obtener_disponibilidad()
FROM PUBLIC, anon, authenticated, service_role;


-- ==========================================
-- 3. AUTORIZAR CONSULTA DE DISPONIBILIDAD
-- ==========================================

GRANT EXECUTE
ON FUNCTION public.obtener_disponibilidad()
TO anon, authenticated, service_role;

COMMIT;
