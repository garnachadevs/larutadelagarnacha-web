-- Base de pagos: no activa cobros, no importa pagos demo, no confirma ventas.
-- Ejecutar una vez en desarrollo como propietario de las tablas.
BEGIN;
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- Garantizar que el monto esperado del intento sea exactamente el snapshot
-- de entrega. La FK excluye pedidos legados sin snapshot.
ALTER TABLE public.pedido_entregas
    ADD CONSTRAINT pedido_entregas_id_total_uk UNIQUE (pedido_id, total_centavos);

CREATE TABLE public.intentos_pago (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    pedido_id uuid NOT NULL UNIQUE,
    monto_esperado_centavos bigint NOT NULL CHECK (monto_esperado_centavos > 0),
    moneda text NOT NULL DEFAULT 'MXN' CHECK (moneda = 'MXN'),
    proveedor text NOT NULL DEFAULT 'mercadopago' CHECK (proveedor = 'mercadopago'),
    modo text NOT NULL DEFAULT 'prueba',
    CONSTRAINT intentos_pago_solo_prueba CHECK (modo = 'prueba'),
    id_cuenta_proveedor text NOT NULL CHECK (id_cuenta_proveedor ~ '^[0-9]{1,30}$'),
    referencia_externa text GENERATED ALWAYS AS ('lrg-pay-' || id::text) STORED UNIQUE,
    id_preferencia text CHECK (char_length(id_preferencia) BETWEEN 1 AND 200
        AND id_preferencia = btrim(id_preferencia)),
    estado_preferencia text NOT NULL DEFAULT 'creando'
        CHECK (estado_preferencia IN ('creando','lista','incierta','fallida')),
    fecha_creacion timestamptz NOT NULL DEFAULT clock_timestamp(),
    fecha_actualizacion timestamptz NOT NULL DEFAULT clock_timestamp(),
    CONSTRAINT intentos_pago_preferencia_valida CHECK (
        (estado_preferencia = 'lista' AND id_preferencia IS NOT NULL)
        OR (estado_preferencia <> 'lista' AND id_preferencia IS NULL)),
    CONSTRAINT intentos_pago_total_fk FOREIGN KEY (pedido_id, monto_esperado_centavos)
        REFERENCES public.pedido_entregas(pedido_id, total_centavos) ON DELETE RESTRICT,
    UNIQUE (id, modo),
    UNIQUE (modo, id_preferencia)
);

-- Una preferencia puede tener varios pagos externos. No guardar PAN, CVV,
-- access tokens, datos del pagador ni respuestas JSON completas.
CREATE TABLE public.pagos (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    intento_id uuid NOT NULL,
    modo text NOT NULL DEFAULT 'prueba',
    id_pago_proveedor text NOT NULL CHECK (id_pago_proveedor ~ '^[0-9]{1,30}$'),
    id_cuenta_observada text NOT NULL CHECK (id_cuenta_observada ~ '^[0-9]{1,30}$'),
    referencia_observada text NOT NULL CHECK (char_length(referencia_observada) BETWEEN 1 AND 200),
    monto_observado_centavos bigint NOT NULL CHECK (monto_observado_centavos >= 0),
    moneda_observada text NOT NULL CHECK (moneda_observada ~ '^[A-Z]{3}$'),
    estado_proveedor text NOT NULL CHECK (estado_proveedor ~ '^[a-z_]{1,60}$'),
    detalle_proveedor text CHECK (char_length(detalle_proveedor) <= 120),
    live_mode_proveedor boolean,
    fecha_actualizacion_proveedor timestamptz NOT NULL,
    fecha_aprobacion_proveedor timestamptz,
    fecha_primera_observacion timestamptz NOT NULL DEFAULT clock_timestamp(),
    fecha_ultima_observacion timestamptz NOT NULL DEFAULT clock_timestamp(),
    estado_aplicacion text NOT NULL DEFAULT 'sin_aplicar',
    -- La futura migracion transaccional ampliara este CHECK. Un registro
    -- approved aqui NO constituye una venta ni habilita boletos o entregas.
    CONSTRAINT pagos_aun_no_aplicables CHECK (estado_aplicacion = 'sin_aplicar'),
    CONSTRAINT pagos_intento_modo_fk FOREIGN KEY (intento_id, modo)
        REFERENCES public.intentos_pago(id, modo) ON DELETE RESTRICT,
    UNIQUE (modo, id_pago_proveedor)
);
CREATE INDEX pagos_intento_idx ON public.pagos(intento_id);

ALTER TABLE public.intentos_pago ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pagos ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.intentos_pago, public.pagos FROM PUBLIC, anon, authenticated, service_role;
-- El backend de confianza podra leer, pero no escribir directamente.
-- Sin politicas para clientes: el historial futuro expondra un resumen separado.
GRANT SELECT ON public.intentos_pago, public.pagos TO service_role;
COMMIT;
