#!/usr/bin/env python3
"""Concurrencia real, fase A: solo un pedido ya confirmado de desarrollo.
No llama a Mercado Pago, no abre la ventana ni crea pagos. Todas las sesiones
que toman locks terminan en ROLLBACK. Requiere psql y el entorno PG de lrgdb.
"""
import argparse
import json
import os
import queue
import threading
import subprocess
import sys
import time
import uuid

PSQL = ['psql', '-X', '-w', '-qAt', '-v', 'ON_ERROR_STOP=1', '-P', 'pager=off']


def require(ok, message):
    if not ok:
        raise RuntimeError(message)


def lit(value):
    return "'" + str(value).replace("'", "''") + "'"


def sql(query):
    r = subprocess.run(PSQL + ['-c', query], text=True, capture_output=True, timeout=15)
    require(r.returncode == 0, r.stderr.strip() or 'psql fallo')
    return r.stdout.strip()


def snapshot(order):
    return json.loads(sql(f"""
    SELECT json_build_object(
      'pedido', (SELECT to_jsonb(o) FROM (SELECT id, estado, fecha_cierre FROM public.pedidos WHERE id={lit(order)}::uuid) o),
      'confirmacion', (SELECT to_jsonb(c) FROM public.confirmaciones_prueba c WHERE c.pedido_id={lit(order)}::uuid),
      'pagos', (SELECT coalesce(jsonb_agg(to_jsonb(p) ORDER BY p.id),'[]'::jsonb) FROM
        (SELECT p.id,p.id_pago_proveedor,p.modo,p.estado_aplicacion,p.estado_proveedor,p.fecha_actualizacion_proveedor
         FROM public.pagos p JOIN public.intentos_pago i ON i.id=p.intento_id WHERE i.pedido_id={lit(order)}::uuid) p),
      'inventario', (SELECT coalesce(jsonb_agg(to_jsonb(s) ORDER BY s.variante_id),'[]'::jsonb) FROM
        (SELECT DISTINCT inv.variante_id,inv.existencias,inv.reservadas,inv.disponibles FROM public.inventario inv
         JOIN public.pedido_items pi ON pi.variante_id=inv.variante_id WHERE pi.pedido_id={lit(order)}::uuid) s),
      'sesiones', (SELECT coalesce(jsonb_agg(to_jsonb(s) ORDER BY s.id),'[]'::jsonb) FROM
        (SELECT DISTINCT st.id,st.reservados,st.vendidos,st.disponibles FROM public.sesiones_tour st
         JOIN public.pedido_items pi ON pi.sesion_tour_id=st.id WHERE pi.pedido_id={lit(order)}::uuid) s),
      'total_confirmaciones',(SELECT count(*) FROM public.confirmaciones_prueba),
      'total_pagos',(SELECT count(*) FROM public.pagos),
      'total_evidencias',(SELECT count(*) FROM public.evidencias_pago_prueba)
    );"""))


class Session:
    def __init__(self, tag, action):
        self.lines = queue.Queue()
        self.errors = []
        self.p = subprocess.Popen(PSQL, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE, text=True,
                                  env=dict(os.environ, PGAPPNAME=tag))
        self.threads = [threading.Thread(target=self.read_stdout, daemon=True),
                        threading.Thread(target=self.read_stderr, daemon=True)]
        for t in self.threads:
            t.start()
        try:
            self.send("BEGIN ISOLATION LEVEL READ COMMITTED;\n"
                      "SET LOCAL lock_timeout='40s';\n"
                      "SET LOCAL statement_timeout='50s';\n"
                      "SET LOCAL idle_in_transaction_session_timeout='90s';\n"
                      f"SET LOCAL application_name={lit(tag)};\n"
                      "SELECT pg_backend_pid();\n" + action + ';\n')
        except BaseException:
            self.close()
            raise

    def read_stdout(self):
        for line in self.p.stdout:
            self.lines.put(line.strip())
        self.lines.put(None)

    def read_stderr(self):
        for line in self.p.stderr:
            self.errors.append(line.strip())

    def send(self, text):
        self.p.stdin.write(text)
        self.p.stdin.flush()

    def line(self, stage, timeout=20):
        try:
            value = self.lines.get(timeout=timeout)
        except queue.Empty:
            raise RuntimeError(f'{stage}: sin respuesta de psql; stderr={self.errors!r}') from None
        if value is None:
            self.threads[1].join(timeout=2)
            raise RuntimeError(f'{stage}: sesion cerrada; stderr={self.errors!r}')
        return value

    def pid(self, stage):
        value = self.line(stage)
        require(value.isdecimal() and int(value)>0, f'{stage}: PID inesperado {value!r}')
        return int(value)

    def rollback(self):
        self.send('ROLLBACK;\n\\q\n')
        self.p.stdin.close()
        self.p.wait(timeout=55)
        for t in self.threads:
            t.join(timeout=3)
        require(self.p.returncode == 0, 'ROLLBACK: ' + repr(self.errors))
        require(self.lines.get(timeout=3) is None, 'Salida adicional de psql')

    def close(self):
        if self.p.poll() is None:
            # EOF cierra la conexion y revierte una transaccion abierta. Si hay
            # una sentencia bloqueada, terminar el cliente limita la espera.
            self.p.kill()
        if not self.p.stdin.closed:
            self.p.stdin.close()
        self.p.wait(timeout=10)
        for t in self.threads:
            t.join(timeout=2)


def race(name, action_a, expected_a, action_b, expected_b, order, baseline):
    tag = 'lrg129_' + uuid.uuid4().hex[:16]
    a = b = None
    print(f'{name}: iniciando', flush=True)
    try:
        a = Session(tag+'_a', action_a)
        pa = a.pid('A: PID dentro de la transaccion')
        ra = a.line('A: resultado de la funcion')
        require(ra == expected_a, f'A: resultado {ra!r}; esperado {expected_a!r}')
        b = Session(tag+'_b', action_b)
        pb = b.pid('B: PID dentro de la transaccion')
        require(pa != pb, 'A y B no tienen backends independientes')
        print(f'  Backends A={pa}, B={pb}; A={ra}', flush=True)
        deadline = time.monotonic() + 20
        last = None
        while time.monotonic() < deadline:
            require(a.p.poll() is None and b.p.poll() is None,
                    f'Sesion termino antes de observar bloqueo: A={a.errors!r}; B={b.errors!r}')
            last = json.loads(sql(f"""SELECT json_build_object(
                'bloqueadores',pg_blocking_pids({pb}),
                'sesiones',(SELECT coalesce(json_agg(json_build_object(
                  'pid',pid,'estado',state,'tipo_espera',wait_event_type,
                  'espera',wait_event,'aplicacion',application_name)),'[]'::json)
                  FROM pg_stat_activity WHERE pid IN ({pa},{pb})));"""))
            if pa in last['bloqueadores']:
                break
            # Si B ya respondio, no hay bloqueo que demostrar.
            if not b.lines.empty():
                rb = b.line('B: respuesta antes del bloqueo')
                raise RuntimeError(f'B respondio sin bloqueo observado: {rb!r}; diagnostico={last!r}')
            time.sleep(.25)
        else:
            raise RuntimeError(f'B no espera a A; diagnostico={last!r}; A={a.errors!r}; B={b.errors!r}')
        print(f'{name}: bloqueo real B -> A observado', flush=True)
        a.rollback()
        rb = b.line('B: resultado despues de liberar A', timeout=30)
        require(rb == expected_b, f'B: resultado {rb!r}; esperado {expected_b!r}')
        b.rollback()
        require(snapshot(order)==baseline, 'La instantanea comercial cambio')
        print(f'  OK: A={ra}; B={rb}; datos intactos', flush=True)
    finally:
        for session in (b,a):
            if session is not None:
                session.close()


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--desarrollo', action='store_true', required=True)
    parser.add_argument('--pedido', required=True, type=uuid.UUID)
    args=parser.parse_args()
    require(os.environ.get('PGSSLMODE')=='verify-full','PGSSLMODE debe ser verify-full; usa el entorno de lrgdb')
    order=str(args.pedido)
    require(sql("SELECT EXISTS(SELECT 1 FROM public.config_confirmacion_automatica_prueba WHERE unica AND desde IS NULL AND hasta IS NULL) AND NOT EXISTS(SELECT 1 FROM public.autorizaciones_confirmacion_prueba);")=='t','Cierra ventana y autorizaciones antes de probar')
    baseline=snapshot(order)
    require(baseline['pedido'] and baseline['pedido']['estado']=='confirmado_prueba','Solo se permite un pedido ya confirmado de prueba')
    require(baseline['confirmacion'] and len(baseline['pagos'])==1,'Se requiere exactamente una confirmacion y un pago')
    pago=baseline['pagos'][0]
    require(pago['modo']=='prueba' and pago['estado_proveedor']=='approved' and pago['estado_aplicacion']=='aplicado_prueba' and pago['id']==baseline['confirmacion']['pago_id'],'Pago no elegible')
    confirm=f"SELECT public.confirmar_venta_prueba_interna({lit(pago['id'])}::uuid,{lit(pago['fecha_actualizacion_proveedor'])}::timestamptz)"
    cancel=f"SELECT public.liberar_pedido_reservado({lit(order)}::uuid,'cancelado')"
    expire=f"SELECT public.liberar_pedido_reservado({lit(order)}::uuid,'expirado')"
    # Se comprueba el nucleo privado como administrador, no se altera ningun GRANT.
    cases=[('01 repeticion concurrente',confirm,'ya_confirmado',confirm,'ya_confirmado'),
           ('02 confirmacion frente a cancelacion',confirm,'ya_confirmado',cancel,'f'),
           ('03 confirmacion frente a expiracion',confirm,'ya_confirmado',expire,'f'),
           ('04 cancelacion frente a confirmacion',cancel,'f',confirm,'ya_confirmado'),
           ('05 expiracion frente a confirmacion',expire,'f',confirm,'ya_confirmado')]
    for case in cases:
        race(*case,order,baseline)
    print('RESULTADO: 5/5 carreras sobre pedido confirmado aprobadas; sin cambios persistentes.',flush=True)


if __name__=='__main__':
    try:
        main()
    except (Exception,KeyboardInterrupt) as exc:
        print('PRUEBA NO APROBADA: '+str(exc),file=sys.stderr)
        sys.exit(1)
