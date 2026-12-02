-- Ejecutar como postgres en la base de desarrollo. Todos los cambios se revierten.
BEGIN;
CREATE TEMP TABLE prueba_reservas (prueba text, resultado boolean) ON COMMIT DROP;

DO $$
DECLARE
    u1 uuid;
    u2 uuid;
    variante uuid;
    sesion uuid := '31834dfc-bfe0-59e3-8b30-c8ed8415942d';
    clave uuid := gen_random_uuid();
    pedido uuid;
    repetido uuid;
    pedido_expira uuid;
    items jsonb;
    precio_producto integer;
    precio_tour integer;
    stock_antes integer;
    lugares_antes integer;
    stock_reservado_antes integer;
    lugares_reservados_antes integer;
    pedidos_antes bigint;
BEGIN
    SELECT id INTO u1 FROM public.perfiles WHERE rol = 'cliente' ORDER BY id LIMIT 1;
    SELECT id INTO u2 FROM public.perfiles WHERE rol = 'cliente' AND id <> u1 ORDER BY id LIMIT 1;
    IF u1 IS NULL OR u2 IS NULL THEN RAISE EXCEPTION 'Se requieren dos cuentas de prueba'; END IF;
    IF EXISTS (SELECT 1 FROM public.pedidos WHERE usuario_id IN (u1,u2) AND estado = 'reservado') THEN
        RAISE EXCEPTION 'Las cuentas de prueba ya tienen una reserva activa';
    END IF;
    SELECT v.id,v.precio_centavos,i.disponibles,i.reservadas
      INTO variante,precio_producto,stock_antes,stock_reservado_antes
      FROM public.variantes_producto v JOIN public.inventario i ON i.variante_id = v.id
      JOIN public.productos p ON p.id = v.producto_id
      WHERE v.activo AND p.estado = 'publicado' AND i.disponibles >= 2
      ORDER BY v.id LIMIT 1;
    IF variante IS NULL THEN RAISE EXCEPTION 'Se requiere una variante de prueba con al menos dos unidades'; END IF;
    SELECT precio_centavos,disponibles,reservados
      INTO precio_tour,lugares_antes,lugares_reservados_antes
      FROM public.sesiones_tour WHERE id = sesion AND estado = 'programada'
      AND ventas_desde <= clock_timestamp() AND ventas_hasta >= clock_timestamp() + interval '10 minutes';
    IF NOT FOUND OR lugares_antes <> 7 THEN
        RAISE EXCEPTION 'Se requiere la sesion de Centro Historico del demo con siete lugares disponibles y ventas abiertas';
    END IF;
    SELECT count(*) INTO pedidos_antes FROM public.pedidos;
    items := jsonb_build_array(
        jsonb_build_object('tipo','producto','id',variante,'cantidad',1),
        jsonb_build_object('tipo','tour','id',sesion,'cantidad',2));

    pedido := public.crear_pedido_reservado(u1,clave,items);
    INSERT INTO prueba_reservas VALUES
      ('01_pedido_mixto_y_precio_servidor', EXISTS(SELECT 1 FROM public.pedidos WHERE id = pedido AND estado = 'reservado'
          AND subtotal_centavos = precio_producto::bigint + 2::bigint * precio_tour)),
      ('02_dos_lineas', (SELECT count(*) = 2 FROM public.pedido_items WHERE pedido_id = pedido)),
      ('03_producto_reservado', (SELECT disponibles = stock_antes - 1 AND reservadas = stock_reservado_antes + 1 FROM public.inventario WHERE variante_id = variante)),
      ('04_tour_reservado', (SELECT disponibles = lugares_antes - 2 AND reservados = lugares_reservados_antes + 2 FROM public.sesiones_tour WHERE id = sesion));

    repetido := public.crear_pedido_reservado(u1,clave,jsonb_build_array(items->1,items->0));
    INSERT INTO prueba_reservas VALUES
      ('05_idempotencia', repetido = pedido AND (SELECT disponibles = stock_antes - 1 FROM public.inventario WHERE variante_id = variante)
       AND (SELECT disponibles = lugares_antes - 2 FROM public.sesiones_tour WHERE id = sesion));

    BEGIN
        PERFORM public.crear_pedido_reservado(u1,clave,jsonb_build_array(items->0));
        RAISE EXCEPTION 'ERROR_PRUEBA_CLAVE';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'CLAVE_REUTILIZADA' THEN RAISE; END IF;
        INSERT INTO prueba_reservas VALUES ('06_clave_no_reutilizable_con_otros_items',true);
    END;
    BEGIN
        PERFORM public.crear_pedido_reservado(u1,gen_random_uuid(),items);
        RAISE EXCEPTION 'ERROR_PRUEBA_RESERVA_DUPLICADA';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'RESERVA_ACTIVA_EXISTENTE' THEN RAISE; END IF;
        INSERT INTO prueba_reservas VALUES ('07_una_reserva_activa_por_usuario',true);
    END;
    BEGIN
        PERFORM public.crear_pedido_reservado(u2,gen_random_uuid(),jsonb_build_array(
            jsonb_build_object('tipo','producto','id',variante,'cantidad',1),
            jsonb_build_object('tipo','tour','id',sesion,'cantidad',7)));
        RAISE EXCEPTION 'ERROR_PRUEBA_SOBREVENTA';
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM <> 'LUGARES_INSUFICIENTES' THEN RAISE; END IF;
        INSERT INTO prueba_reservas VALUES ('08_rechaza_falta_de_lugares',true);
    END;
    INSERT INTO prueba_reservas VALUES ('09_revierte_pedido_mixto_fallido',
        (SELECT count(*) = pedidos_antes + 1 FROM public.pedidos)
        AND (SELECT disponibles = stock_antes - 1 FROM public.inventario WHERE variante_id = variante)
        AND (SELECT disponibles = lugares_antes - 2 FROM public.sesiones_tour WHERE id = sesion));

    INSERT INTO prueba_reservas VALUES ('10_no_expira_antes_de_tiempo',NOT public.liberar_pedido_reservado(pedido,'expirado'));
    INSERT INTO prueba_reservas VALUES ('11_cancelacion',public.liberar_pedido_reservado(pedido,'cancelado'));
    INSERT INTO prueba_reservas VALUES ('12_no_libera_dos_veces',NOT public.liberar_pedido_reservado(pedido,'cancelado'));
    INSERT INTO prueba_reservas VALUES ('13_stock_y_cupos_restaurados',
        (SELECT disponibles = stock_antes AND reservadas = stock_reservado_antes FROM public.inventario WHERE variante_id = variante)
        AND (SELECT disponibles = lugares_antes AND reservados = lugares_reservados_antes FROM public.sesiones_tour WHERE id = sesion));

    pedido_expira := public.crear_pedido_reservado(u1,gen_random_uuid(),items);
    -- Simular el paso del tiempo solamente en este pedido de prueba.
    UPDATE public.pedidos SET fecha_creacion = clock_timestamp() - interval '11 minutes',
        fecha_expiracion = clock_timestamp() - interval '1 minute' WHERE id = pedido_expira;
    INSERT INTO prueba_reservas VALUES ('14_expiracion',public.liberar_pedido_reservado(pedido_expira,'expirado'));
    INSERT INTO prueba_reservas VALUES ('15_expirado_y_sin_reservas_pendientes',
        EXISTS(SELECT 1 FROM public.pedidos WHERE id = pedido_expira AND estado = 'expirado')
        AND (SELECT disponibles = stock_antes AND reservadas = stock_reservado_antes FROM public.inventario WHERE variante_id = variante)
        AND (SELECT disponibles = lugares_antes AND reservados = lugares_reservados_antes FROM public.sesiones_tour WHERE id = sesion));
    IF EXISTS (SELECT 1 FROM prueba_reservas WHERE resultado IS DISTINCT FROM true) THEN
        RAISE EXCEPTION 'Al menos una comprobacion fallo';
    END IF;
END;
$$;
SELECT * FROM prueba_reservas ORDER BY prueba;
ROLLBACK;
