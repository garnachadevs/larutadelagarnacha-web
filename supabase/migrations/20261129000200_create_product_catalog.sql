
BEGIN;

-- ==========================================
-- 1. PRODUCTOS
-- ==========================================

CREATE TABLE public.productos (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

    slug text NOT NULL UNIQUE,

    nombre_es text NOT NULL,
    nombre_en text,

    descripcion_es text,
    descripcion_en text,

    categoria text NOT NULL DEFAULT 'merch',

    etiqueta_es text,
    etiqueta_en text,

    estado text NOT NULL DEFAULT 'borrador',

    fecha_creacion timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT productos_slug_check
        CHECK (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),

    CONSTRAINT productos_nombre_check
        CHECK (length(trim(nombre_es)) > 0),

    CONSTRAINT productos_estado_check
        CHECK (
            estado IN (
                'borrador',
                'publicado',
                'archivado'
            )
        )
);


-- ==========================================
-- 2. VARIANTES DE PRODUCTOS
-- ==========================================

CREATE TABLE public.variantes_producto (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

    producto_id uuid NOT NULL
        REFERENCES public.productos(id)
        ON DELETE RESTRICT,

    sku text NOT NULL UNIQUE,

    talla text NOT NULL DEFAULT 'unica',

    color text NOT NULL DEFAULT 'sin_color',

    precio_centavos integer NOT NULL,

    activo boolean NOT NULL DEFAULT true,

    fecha_creacion timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT variantes_precio_check
        CHECK (precio_centavos > 0),

    CONSTRAINT variantes_sku_check
        CHECK (length(trim(sku)) > 0),

    CONSTRAINT variantes_combinacion_unique
        UNIQUE (producto_id, talla, color)
);


-- ==========================================
-- 3. IMÁGENES DE PRODUCTOS
-- ==========================================

CREATE TABLE public.imagenes_producto (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

    producto_id uuid NOT NULL
        REFERENCES public.productos(id)
        ON DELETE CASCADE,

    ruta text NOT NULL,

    alt_es text,
    alt_en text,

    orden integer NOT NULL DEFAULT 0,

    fecha_creacion timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT imagenes_orden_check
        CHECK (orden >= 0),

    CONSTRAINT imagenes_ruta_check
        CHECK (length(trim(ruta)) > 0),

    CONSTRAINT imagenes_ruta_unique
        UNIQUE (producto_id, ruta)
);


-- ==========================================
-- 4. ÍNDICES
-- ==========================================

CREATE INDEX productos_estado_idx
ON public.productos (estado);

CREATE INDEX imagenes_producto_orden_idx
ON public.imagenes_producto (producto_id, orden);


-- ==========================================
-- 5. ACTIVAR SEGURIDAD RLS
-- ==========================================

ALTER TABLE public.productos
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.variantes_producto
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.imagenes_producto
ENABLE ROW LEVEL SECURITY;


-- ==========================================
-- 6. REVOCAR PERMISOS PREDETERMINADOS
-- ==========================================

REVOKE ALL PRIVILEGES
ON TABLE
    public.productos,
    public.variantes_producto,
    public.imagenes_producto
FROM PUBLIC, anon, authenticated;


-- ==========================================
-- 7. PERMITIR ÚNICAMENTE CONSULTAS
-- ==========================================

GRANT SELECT
ON TABLE
    public.productos,
    public.variantes_producto,
    public.imagenes_producto
TO anon, authenticated;


-- ==========================================
-- 8. PERMISOS DEL SERVIDOR
-- ==========================================

GRANT SELECT, INSERT, UPDATE, DELETE
ON TABLE
    public.productos,
    public.variantes_producto,
    public.imagenes_producto
TO service_role;


-- ==========================================
-- 9. POLÍTICA DE PRODUCTOS PUBLICADOS
-- ==========================================

CREATE POLICY productos_lectura_publica
ON public.productos
FOR SELECT
TO anon, authenticated
USING (
    estado = 'publicado'
);


-- ==========================================
-- 10. POLÍTICA DE VARIANTES ACTIVAS
-- ==========================================

CREATE POLICY variantes_lectura_publica
ON public.variantes_producto
FOR SELECT
TO anon, authenticated
USING (
    activo = true

    AND EXISTS (
        SELECT 1
        FROM public.productos AS p
        WHERE p.id = variantes_producto.producto_id
        AND p.estado = 'publicado'
    )
);


-- ==========================================
-- 11. POLÍTICA DE IMÁGENES PUBLICADAS
-- ==========================================

CREATE POLICY imagenes_lectura_publica
ON public.imagenes_producto
FOR SELECT
TO anon, authenticated
USING (
    EXISTS (
        SELECT 1
        FROM public.productos AS p
        WHERE p.id = imagenes_producto.producto_id
        AND p.estado = 'publicado'
    )
);

COMMIT;
