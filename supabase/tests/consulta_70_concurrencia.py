#!/usr/bin/env python3
"""Prueba de concurrencia LRG. SOLO en la base de desarrollo, sin trafico.
Usa psql, TLS verify-full y ~/.pgpass. No requiere paquetes Python externos.
"""
import json
import os
import subprocess
import sys
import time
import uuid

PSQL = ['psql', '-X', '-w', '-qAt', '-v', 'ON_ERROR_STOP=1', '-P', 'pager=off']
SESSION = '31834dfc-bfe0-59e3-8b30-c8ed8415942d'


def literal(value):
    return "'" + str(value).replace("'", "''") + "'"


def sql(query):
    result = subprocess.run(PSQL + ['-c', query], text=True,
                            capture_output=True, timeout=30)
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or 'psql fallo')
    return result.stdout.strip()


def read_json(query):
    return json.loads(sql(query))


def check(condition, message):
    if not condition:
        raise RuntimeError(message)


def request(user, key, items):
    return (f'SELECT public.crear_pedido_reservado({literal(user)}::uuid, '
            f'{literal(key)}::uuid, {literal(json.dumps(items))}::jsonb);')


def item(kind, identifier, quantity):
    return {'tipo': kind, 'id': identifier, 'cantidad': quantity}


def wait_for(query, processes, seconds=20):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if any(p.poll() is not None for p in processes):
            raise RuntimeError('Una conexion termino antes de observar el bloqueo')
        if sql(query) == 't':
            return
        time.sleep(0.3)
    raise RuntimeError('No se observo el bloqueo esperado dentro del limite')


def snapshot(variant):
    return read_json(f"""
        SELECT json_build_object(
          'stock', (SELECT disponibles FROM public.inventario WHERE variante_id={literal(variant)}),
          'stock_reservado', (SELECT reservadas FROM public.inventario WHERE variante_id={literal(variant)}),
          'cupos', (SELECT disponibles FROM public.sesiones_tour WHERE id={literal(SESSION)}),
          'cupos_reservados', (SELECT reservados FROM public.sesiones_tour WHERE id={literal(SESSION)})
        );""")


def run_case(name, users, variant, items_a, items_b, expected, stock_delta, cupos_delta):
    key_a, key_b = str(uuid.uuid4()), str(uuid.uuid4())
    tag = 'lrg_test_' + uuid.uuid4().hex[:20]
    app_a, app_b = tag + '_a', tag + '_b'
    target = (f"(usuario_id={literal(users[0])}::uuid AND clave_idempotencia={literal(key_a)}::uuid) OR "
              f"(usuario_id={literal(users[1])}::uuid AND clave_idempotencia={literal(key_b)}::uuid)")
    baseline = snapshot(variant)
    a = b = None
    print(f'\n{name}: claves de prueba {key_a} / {key_b}', flush=True)
    try:
        # A conserva la transaccion abierta hasta observar que B espera su bloqueo.
        a = subprocess.Popen(PSQL, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, text=True)
        a.stdin.write(f"SET application_name={literal(app_a)};\n"
                      "SET statement_timeout='45s';\n"
                      "SET idle_in_transaction_session_timeout='90s';\n"
                      "BEGIN ISOLATION LEVEL READ COMMITTED;\n"
                      + request(users[0], key_a, items_a) + '\n')
        a.stdin.flush()
        wait_for(f"""SELECT EXISTS(SELECT 1 FROM pg_stat_activity
          WHERE application_name={literal(app_a)} AND state='idle in transaction'
            AND query LIKE '%crear_pedido_reservado%');""", [a])
        b = subprocess.Popen(PSQL + ['-c', f"SET application_name={literal(app_b)};",
                                      '-c', "SET statement_timeout='60s';",
                                      '-c', request(users[1], key_b, items_b)],
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        wait_for(f"""SELECT EXISTS(SELECT 1 FROM pg_stat_activity b
          JOIN pg_stat_activity a ON a.pid = ANY(pg_blocking_pids(b.pid))
          WHERE b.application_name={literal(app_b)} AND a.application_name={literal(app_a)}
            AND b.wait_event_type='Lock' AND a.pid<>b.pid);""", [a, b])
        print('  OK: B espera un bloqueo real de A', flush=True)
        a.stdin.write('COMMIT;\n\\q\n')
        a.stdin.flush()
        # No mas entradas; comunicar espera la salida y conserva stderr.
        out_a, err_a = a.communicate(timeout=20)
        check(a.returncode == 0, 'A fallo: ' + err_a.strip())
        out_b, err_b = b.communicate(timeout=65)
        check(b.returncode != 0 and expected in err_b,
              'B no fue rechazado por la causa esperada: ' + (err_b or out_b).strip())
        print('  OK: A confirmo la reserva; B rechazo por ' + expected, flush=True)
        rows = read_json(f"""SELECT json_build_object(
          'total',count(*), 'a',count(*) FILTER(WHERE clave_idempotencia={literal(key_a)}::uuid AND estado='reservado'),
          'b',count(*) FILTER(WHERE clave_idempotencia={literal(key_b)}::uuid))
          FROM public.pedidos WHERE {target};""")
        check(rows == {'total': 1, 'a': 1, 'b': 0}, 'Pedidos de prueba inconsistentes: ' + str(rows))
        after = snapshot(variant)
        wanted = dict(baseline)
        wanted['stock'] -= stock_delta
        wanted['stock_reservado'] += stock_delta
        wanted['cupos'] -= cupos_delta
        wanted['cupos_reservados'] += cupos_delta
        check(after == wanted, f'Inventario incorrecto: {after}; esperado {wanted}')
        print('  OK: disponibilidad correcta y sin pedido parcial de B', flush=True)
    finally:
        # Cerrar transacciones abiertas antes de limpiar. Nunca borrar otros pedidos.
        for proc in (b, a):
            if proc is not None and proc.poll() is None:
                proc.kill()
                proc.communicate(timeout=10)
        try:
            sql(f"""BEGIN;
                SET LOCAL lock_timeout='10s';
                SET LOCAL statement_timeout='20s';
                SELECT public.liberar_pedido_reservado(id,'cancelado')
                FROM public.pedidos WHERE ({target}) AND estado='reservado';
                DELETE FROM public.pedido_items WHERE pedido_id IN (
                    SELECT id FROM public.pedidos WHERE ({target}) AND estado IN ('cancelado','expirado'));
                DELETE FROM public.pedidos WHERE ({target}) AND estado IN ('cancelado','expirado');
                COMMIT;""")
            check(sql(f'SELECT count(*) FROM public.pedidos WHERE {target};') == '0',
                  'Quedaron pedidos de esta prueba')
            check(snapshot(variant) == baseline, 'La disponibilidad no volvio a su valor inicial')
            print('  OK: reserva cancelada; registros de esta prueba eliminados; stock restaurado', flush=True)
        except Exception as error:
            print('ERROR DE LIMPIEZA: ' + str(error), file=sys.stderr, flush=True)
            print('Conserva las claves de prueba impresas; no borres pedidos manualmente.', file=sys.stderr)
            raise


def main():
    check('--desarrollo' in sys.argv, 'Ejecuta con --desarrollo solo en la base de pruebas.')
    check(os.environ.get('PGSSLMODE') == 'verify-full', 'PGSSLMODE debe ser verify-full.')
    check(sql('SELECT count(*) FROM public.pedidos;') == '0',
          'Se requiere la base de desarrollo sin pedidos. No se modifico nada.')
    users = read_json("""SELECT coalesce(json_agg(id),'[]'::json) FROM
      (SELECT id FROM public.perfiles WHERE rol='cliente' ORDER BY id LIMIT 2) s;""")
    check(len(users) == 2, 'Se requieren dos perfiles de prueba.')
    check(sql(f"""SELECT EXISTS(SELECT 1 FROM public.sesiones_tour s
        JOIN public.tours t ON t.id=s.tour_id
        WHERE s.id={literal(SESSION)} AND s.capacidad=7 AND s.disponibles=7
        AND s.reservados=0 AND s.vendidos=0 AND s.estado='programada' AND t.estado='publicado'
        AND s.ventas_desde<=clock_timestamp()
        AND s.ventas_hasta>clock_timestamp()+interval '15 minutes');""") == 't',
          'Se requiere la sesion demo Centro Historico con siete lugares y ventas abiertas.')
    product = read_json("""SELECT coalesce((SELECT json_build_object('id',v.id,'stock',i.disponibles)
      FROM public.inventario i JOIN public.variantes_producto v ON v.id=i.variante_id
      JOIN public.productos p ON p.id=v.producto_id
      WHERE v.activo AND p.estado='publicado' AND i.reservadas=0 AND i.disponibles BETWEEN 5 AND 19
      ORDER BY i.disponibles,v.id LIMIT 1),'{}'::json);""")
    check(bool(product), 'Se requiere una variante demo con 5 a 19 unidades disponibles.')
    variant = product['id']
    quantity = product['stock']//2+1
    original = snapshot(variant)
    print(f'Variante de prueba: {variant}; stock {product["stock"]}; cada cliente solicita {quantity}.', flush=True)
    tour = item('tour', SESSION, 5)
    physical = item('producto', variant, quantity)
    run_case('01_TOURS', users, variant, [tour], [tour], 'LUGARES_INSUFICIENTES', 0, 5)
    run_case('02_PRODUCTOS', users, variant, [physical], [physical], 'INVENTARIO_INSUFICIENTE', quantity, 0)
    run_case('03_PEDIDO_MIXTO', users, variant, [tour], [item('producto',variant,1),tour], 'LUGARES_INSUFICIENTES', 0, 5)
    check(snapshot(variant) == original, 'El inventario final no coincide.')
    check(sql('SELECT count(*) FROM public.pedidos;') == '0', 'Quedaron pedidos en la base de prueba.')
    print('\nRESULTADO: 3/3 escenarios de concurrencia aprobados; base de pruebas restaurada.', flush=True)


if __name__ == '__main__':
    try:
        main()
    except (Exception, KeyboardInterrupt) as exc:
        print('PRUEBA NO APROBADA: ' + str(exc), file=sys.stderr)
        sys.exit(1)
