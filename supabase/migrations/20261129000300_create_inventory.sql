
BEGIN;

-- ==========================================
-- 1. TABLA DE INVENTARIO
-- ==========================================

CREATE TABLE public.inventario (
    variante_id uuid PRIMARY KEY
        REFERENCES public.variantes_producto(id)
        ON DELETE RESTRICT,

    existencias integer NOT NULL DEFAULT 0,

    reservadas integer NOT NULL DEFAULT 0,

    disponibles integer GENERATED ALWAYS AS (
        existencias - reservadas
    ) STORED,

    fecha_creacion timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT inventario_existencias_check
        CHECK (existencias >= 0),

    CONSTRAINT inventario_reservadas_check
        CHECK (reservadas >= 0),

    CONSTRAINT inventario_disponibilidad_check
        CHECK (reservadas <= existencias)
);


-- ==========================================
-- 2. ACTIVAR SEGURIDAD RLS
-- ==========================================

ALTER TABLE public.inventario
ENABLE ROW LEVEL SECURITY;


-- ==========================================
-- 3. RESTRINGIR ACCESO DIRECTO
-- ==========================================

REVOKE ALL PRIVILEGES
ON TABLE public.inventario
FROM PUBLIC, anon, authenticated, service_role;


-- ==========================================
-- 4. PERMISOS DEL SERVIDOR AUTORIZADO
-- ==========================================

GRANT SELECT, INSERT, UPDATE
ON TABLE public.inventario
TO service_role;


-- ==========================================
-- 5. INICIALIZAR VARIANTES EXISTENTES
-- ==========================================

INSERT INTO public.inventario (
    variante_id,
    existencias,
    reservadas
)
SELECT
    id,
    0,
    0
FROM public.variantes_producto

ON CONFLICT (variante_id) DO NOTHING;


COMMIT;
