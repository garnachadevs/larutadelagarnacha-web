
BEGIN;

-- ==========================================
-- FASE 4: CATALOGO DE TOURS
-- ==========================================

CREATE TABLE public.tours (

    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

    slug text NOT NULL UNIQUE,

    nombre_es text NOT NULL,
    nombre_en text,

    descripcion_es text,
    descripcion_en text,

    zona text NOT NULL,

    paradas integer NOT NULL DEFAULT 0,

    incluye_es text[] NOT NULL DEFAULT '{}',
    incluye_en text[] NOT NULL DEFAULT '{}',

    imagen_url text,

    estado text NOT NULL DEFAULT 'borrador',

    fecha_creacion timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT tours_slug_check
        CHECK (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),

    CONSTRAINT tours_nombre_check
        CHECK (length(trim(nombre_es)) > 0),

    CONSTRAINT tours_zona_check
        CHECK (length(trim(zona)) > 0),

    CONSTRAINT tours_paradas_check
        CHECK (paradas >= 0),

    CONSTRAINT tours_estado_check
        CHECK (
            estado IN (
                'borrador',
                'publicado',
                'archivado'
            )
        )

);

-- ==========================================
-- SESIONES Y FECHAS DE TOURS
-- ==========================================

CREATE TABLE public.sesiones_tour (

    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),

    tour_id uuid NOT NULL
        REFERENCES public.tours(id)
        ON DELETE RESTRICT,

    fecha_inicio timestamptz NOT NULL,
    fecha_fin timestamptz NOT NULL,

    ventas_desde timestamptz NOT NULL DEFAULT now(),
    ventas_hasta timestamptz NOT NULL,

    precio_centavos integer NOT NULL,

    capacidad integer NOT NULL,

    reservados integer NOT NULL DEFAULT 0,
    vendidos integer NOT NULL DEFAULT 0,

    disponibles integer GENERATED ALWAYS AS (
        capacidad - reservados - vendidos
    ) STORED,

    entrega_merch_habilitada boolean
        NOT NULL DEFAULT false,

    estado text NOT NULL DEFAULT 'borrador',

    fecha_creacion timestamptz NOT NULL DEFAULT now(),

    CONSTRAINT sesiones_tour_fechas_check
        CHECK (fecha_fin > fecha_inicio),

    CONSTRAINT sesiones_tour_ventas_check
        CHECK (
            ventas_desde < ventas_hasta
            AND ventas_hasta <= fecha_inicio
        ),

    CONSTRAINT sesiones_tour_precio_check
        CHECK (precio_centavos > 0),

    CONSTRAINT sesiones_tour_capacidad_check
        CHECK (capacidad > 0),

    CONSTRAINT sesiones_tour_reservados_check
        CHECK (reservados >= 0),

    CONSTRAINT sesiones_tour_vendidos_check
        CHECK (vendidos >= 0),

    CONSTRAINT sesiones_tour_disponibilidad_check
        CHECK (
            reservados::bigint + vendidos <= capacidad
        ),

    CONSTRAINT sesiones_tour_estado_check
        CHECK (
            estado IN (
                'borrador',
                'programada',
                'cancelada',
                'finalizada'
            )
        )

);

-- ==========================================
-- INDICES
-- ==========================================

CREATE INDEX tours_estado_idx
    ON public.tours(estado);

CREATE INDEX sesiones_tour_tour_id_idx
    ON public.sesiones_tour(tour_id);

CREATE INDEX sesiones_tour_fecha_idx
    ON public.sesiones_tour(fecha_inicio);

CREATE INDEX sesiones_tour_publicadas_idx
    ON public.sesiones_tour(tour_id, fecha_inicio)
    WHERE estado = 'programada';

-- ==========================================
-- HABILITAR ROW LEVEL SECURITY
-- ==========================================

ALTER TABLE public.tours
    ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.sesiones_tour
    ENABLE ROW LEVEL SECURITY;

-- ==========================================
-- REVOCAR PERMISOS PREDETERMINADOS
-- ==========================================

REVOKE ALL ON TABLE public.tours
    FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON TABLE public.sesiones_tour
    FROM PUBLIC, anon, authenticated, service_role;

-- ==========================================
-- PERMISOS DE LECTURA PUBLICA
-- ==========================================

GRANT SELECT ON TABLE public.tours
    TO anon, authenticated;

-- Exponer solamente las columnas necesarias
-- para el catalogo publico de sesiones.

GRANT SELECT (
    id,
    tour_id,
    fecha_inicio,
    fecha_fin,
    ventas_desde,
    ventas_hasta,
    precio_centavos,
    disponibles,
    entrega_merch_habilitada,
    estado
)
ON TABLE public.sesiones_tour
TO anon, authenticated;

-- ==========================================
-- PERMISOS DEL SERVIDOR
-- ==========================================

GRANT SELECT, INSERT, UPDATE
ON TABLE public.tours
TO service_role;

GRANT SELECT, INSERT, UPDATE
ON TABLE public.sesiones_tour
TO service_role;

-- ==========================================
-- POLITICAS RLS: TOURS PUBLICADOS
-- ==========================================

CREATE POLICY tours_lectura_publica
ON public.tours
FOR SELECT
TO anon, authenticated
USING (
    estado = 'publicado'
);

-- ==========================================
-- POLITICAS RLS: SESIONES PUBLICADAS
-- ==========================================

CREATE POLICY sesiones_tour_lectura_publica
ON public.sesiones_tour
FOR SELECT
TO anon, authenticated
USING (

    estado = 'programada'

    AND fecha_inicio > now()

    AND EXISTS (
        SELECT 1
        FROM public.tours AS t
        WHERE t.id = sesiones_tour.tour_id
        AND t.estado = 'publicado'
    )

);

COMMIT;
