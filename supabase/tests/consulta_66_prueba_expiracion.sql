-- Solo desarrollo. Requiere dos perfiles de prueba sin pedidos activos.
-- No deja pedidos ni cambios de stock persistentes.
BEGIN;
CREATE TEMP TABLE prueba_expiracion (prueba text, resultado boolean) ON COMMIT DROP;
DO $test$
DECLARE
    u1 uuid;
    u2 uuid;
    v_variante uuid;
    v_sesion uuid := '31834dfc-bfe0-59e3-8b30-c8ed8415942d';
    v_vencido uuid;
    v_vigente uuid;
    v_items jsonb;
    v_stock integer;
    v_cupos integer;
    v_reservadas integer;
    v_reservados integer;
    v_liberados integer;
BEGIN
    IF EXISTS (SELECT 1 FROM public.pedidos WHERE estado = 'reservado') THEN
        RAISE EXCEPTION 'Ejecutar solo sin reservas activas en desarrollo';
    END IF;
    SELECT id INTO u1 FROM public.perfiles WHERE rol = 'cliente' ORDER BY id LIMIT 1;
    SELECT id INTO u2 FROM public.perfiles WHERE rol = 'cliente' AND id <> u1 ORDER BY id LIMIT 1;
    IF u1 IS NULL OR u2 IS NULL THEN RAISE EXCEPTION 'Se requieren dos perfiles de prueba'; END IF;
    SELECT i.variante_id, i.disponibles, i.reservadas
      INTO v_variante, v_stock, v_reservadas
      FROM public.inventario i
      JOIN public.variantes_producto v ON v.id = i.variante_id
      JOIN public.productos p ON p.id = v.producto_id
      WHERE i.disponibles >= 2 AND v.activo AND p.estado = 'publicado'
      ORDER BY i.variante_id LIMIT 1;
    IF NOT FOUND THEN RAISE EXCEPTION 'Se requieren dos unidades disponibles'; END IF;
    SELECT s.disponibles, s.reservados INTO v_cupos, v_reservados
      FROM public.sesiones_tour s JOIN public.tours t ON t.id = s.tour_id
      WHERE s.id = v_sesion AND s.estado = 'programada' AND t.estado = 'publicado'
        AND s.disponibles >= 2 AND s.ventas_desde <= clock_timestamp()
        AND s.ventas_hasta > clock_timestamp() + interval '10 minutes';
    IF NOT FOUND THEN RAISE EXCEPTION 'Se requiere la sesion demo de Centro Historico con ventas abiertas'; END IF;
    v_items := jsonb_build_array(
        jsonb_build_object('tipo','producto','id',v_variante,'cantidad',1),
        jsonb_build_object('tipo','tour','id',v_sesion,'cantidad',1));
    v_vencido := public.crear_pedido_reservado(u1,gen_random_uuid(),v_items);
    v_vigente := public.crear_pedido_reservado(u2,gen_random_uuid(),v_items);
    UPDATE public.pedidos
       SET fecha_creacion = clock_timestamp() - interval '11 minutes',
           fecha_expiracion = clock_timestamp() - interval '1 minute'
     WHERE id = v_vencido;
    v_liberados := public.expirar_pedidos_vencidos();
    INSERT INTO prueba_expiracion VALUES
      ('01_libera_un_pedido', v_liberados = 1),
      ('02_pedido_vencido_cerrado', EXISTS(SELECT 1 FROM public.pedidos WHERE id = v_vencido AND estado = 'expirado' AND fecha_cierre IS NOT NULL)),
      ('03_pedido_vigente_intacto', EXISTS(SELECT 1 FROM public.pedidos WHERE id = v_vigente AND estado = 'reservado' AND fecha_cierre IS NULL)),
      ('04_devuelve_solo_stock_vencido', (SELECT disponibles = v_stock - 1 AND reservadas = v_reservadas + 1 FROM public.inventario WHERE variante_id = v_variante)),
      ('05_devuelve_solo_cupo_vencido', (SELECT disponibles = v_cupos - 1 AND reservados = v_reservados + 1 FROM public.sesiones_tour WHERE id = v_sesion));
    v_liberados := public.expirar_pedidos_vencidos();
    INSERT INTO prueba_expiracion VALUES
      ('06_no_libera_dos_veces', v_liberados = 0
        AND (SELECT disponibles = v_stock - 1 FROM public.inventario WHERE variante_id = v_variante)
        AND (SELECT disponibles = v_cupos - 1 FROM public.sesiones_tour WHERE id = v_sesion));
    IF EXISTS (SELECT 1 FROM prueba_expiracion WHERE resultado IS DISTINCT FROM true) THEN
        RAISE EXCEPTION 'Al menos una prueba de expiracion fallo';
    END IF;
END;
$test$;
SELECT * FROM prueba_expiracion ORDER BY prueba;
ROLLBACK;
