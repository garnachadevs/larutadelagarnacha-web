
BEGIN;

CREATE TABLE public.boletos_tour_prueba (

    id uuid PRIMARY KEY
        DEFAULT gen_random_uuid(),

    pedido_item_id uuid NOT NULL
        REFERENCES public.pedido_items(id)
        ON DELETE RESTRICT,

    numero integer NOT NULL
        CHECK (numero BETWEEN 1 AND 7),

    codigo_qr text NOT NULL UNIQUE
        DEFAULT encode(
            extensions.gen_random_bytes(32),
            'hex'
        )
        CHECK (codigo_qr ~ '^[0-9a-f]{64}$'),

    estado text NOT NULL DEFAULT 'activo'
        CHECK (
            estado IN (
                'activo',
                'usado',
                'cancelado'
            )
        ),

    fecha_emision timestamptz NOT NULL
        DEFAULT clock_timestamp(),

    fecha_validacion timestamptz,

    validado_por uuid
        REFERENCES public.perfiles(id)
        ON DELETE RESTRICT,

    UNIQUE (pedido_item_id,numero),

    CHECK (
        (
            estado = 'usado'
            AND fecha_validacion IS NOT NULL
            AND validado_por IS NOT NULL
            AND fecha_validacion >= fecha_emision
        )
        OR
        (
            estado IN ('activo','cancelado')
            AND fecha_validacion IS NULL
            AND validado_por IS NULL
        )
    )

);


CREATE TABLE public.asignaciones_acceso_tour (

    sesion_tour_id uuid NOT NULL
        REFERENCES public.sesiones_tour(id)
        ON DELETE RESTRICT,

    colaborador_id uuid NOT NULL
        REFERENCES public.perfiles(id)
        ON DELETE RESTRICT,

    activo boolean NOT NULL DEFAULT true,

    fecha_asignacion timestamptz NOT NULL
        DEFAULT clock_timestamp(),

    PRIMARY KEY (
        sesion_tour_id,
        colaborador_id
    )

);


CREATE INDEX asignaciones_acceso_colaborador_idx
ON public.asignaciones_acceso_tour(
    colaborador_id,
    sesion_tour_id
)
WHERE activo;


ALTER TABLE public.boletos_tour_prueba
ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.asignaciones_acceso_tour
ENABLE ROW LEVEL SECURITY;


REVOKE ALL ON TABLE
public.boletos_tour_prueba,
public.asignaciones_acceso_tour
FROM PUBLIC,anon,authenticated,service_role;


COMMENT ON TABLE public.boletos_tour_prueba IS
'Boletos individuales de tours en modo prueba. Acceso exclusivamente mediante funciones controladas.';


COMMENT ON COLUMN
public.boletos_tour_prueba.codigo_qr IS
'Credencial privada aleatoria de 256 bits. No exponer en registros de aplicacion ni consultas publicas.';


COMMENT ON TABLE public.asignaciones_acceso_tour IS
'Permisos de control de acceso de colaboradores por sesion de tour.';


COMMIT;

