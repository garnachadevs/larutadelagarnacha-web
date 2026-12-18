#!/usr/bin/env python3

import os
import sys
import json
import subprocess
import socket

from pathlib import Path
from urllib.parse import urlsplit


ROOT = Path(__file__).resolve().parent.parent

SUPABASE_LOCAL = (
    Path.home() / "workspace/lrg-supabase-local"
)


def fail(message):
    raise SystemExit(f"ERROR: {message}")


if len(sys.argv) != 2 or sys.argv[1] not in ("check", "dev", "build"):
    fail("Usar: python3 scripts/dev-local.py check|dev|build")


BUILD = sys.argv[1] == "build"


if not (ROOT / "package.json").is_file():
    fail("No se encontro el proyecto Next.js")


if not SUPABASE_LOCAL.is_dir():
    fail("No se encontro Supabase local")


# Obtener configuracion sin imprimir credenciales.

result = subprocess.run(
    ["npx", "supabase@3.6.0", "status", "-o", "json"],
    cwd=SUPABASE_LOCAL,
    capture_output=True,
    text=True,
    timeout=60,
)

if result.returncode != 0:
    fail("No se pudo consultar Supabase local")

try:
    data = json.loads(result.stdout)
except json.JSONDecodeError:
    fail("Respuesta de Supabase no reconocida")


url = data.get("API_URL", "")
public_key = data.get("PUBLISHABLE_KEY") or data.get("ANON_KEY")
secret_key = data.get("SECRET_KEY") or data.get("SERVICE_ROLE_KEY")


if not url or not public_key or not secret_key:
    fail("Configuracion local incompleta")


# Solo aceptar la API local previamente verificada.

parsed = urlsplit(url)

if (
    parsed.scheme != "http"
    or parsed.hostname != "127.0.0.1"
    or parsed.port != 54321
    or parsed.username
    or parsed.password
    or parsed.path not in ("", "/")
    or parsed.query
    or parsed.fragment
):
    fail("Direccion de Supabase no autorizada")


try:
    with socket.create_connection(
        ("127.0.0.1", 54321),
        timeout=3
    ):
        pass
except OSError:
    fail("Supabase local no responde")


# Las variables del proceso tienen prioridad
# sobre las variables de .env.local.

env = os.environ.copy()

env.update({

    "NODE_ENV": "production" if BUILD else "development",

    "LRG_LOCAL_AUTH_TEST": "false" if BUILD else "true",

    "NEXT_PUBLIC_SUPABASE_URL": url,

    "NEXT_PUBLIC_SUPABASE_ANON_KEY": public_key,

    "NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY": public_key,

    "SUPABASE_SECRET_KEY": secret_key,

    # Bloquear operaciones externas de Mercado Pago.

    "MERCADOPAGO_TEST_MODE": "false",

    "MERCADOPAGO_AUTO_CONFIRM_WEB_TEST": "false",

    "MERCADOPAGO_ACCESS_TOKEN": "",

    "MERCADOPAGO_TEST_SELLER_ID": "",

    "MERCADOPAGO_TEST_BUYER_ID": "",

    "MERCADOPAGO_WEBHOOK_SECRET": "",

    "MERCADOPAGO_WEBHOOK_URL": "",

    # Evitar reutilizar credenciales externas.

    "NEXT_PUBLIC_YOUTUBE_API_KEY": "",

    "NEXT_PUBLIC_TURNSTILE_SITE_KEY": "",

    "NEXT_TELEMETRY_DISABLED": "1",

})


print("=== ENTORNO LRG LOCAL ===")
print("Supabase:", url)
print("Clave publica: LOCAL")
print("Clave privada: LOCAL")
print("Mercado Pago: DESACTIVADO")
print("Autenticacion local de prueba:", "DESACTIVADA" if BUILD else "HABILITADA")
print("Confirmacion automatica web: DESACTIVADA")
print("Webhooks externos: DESACTIVADOS")
print("Telemetria Next.js: DESACTIVADA")
print("Archivo .env.local: SIN MODIFICACIONES")
print(flush=True)


os.chdir(ROOT)


# Comprobar que Next.js respeta los valores
# antes de realizar cualquier consulta.

check = r"""
const assert = require('node:assert/strict');

const expected = Object.fromEntries(
  Object.keys(process.env)
    .filter(k =>
      k.includes('SUPABASE') ||
      k.startsWith('MERCADOPAGO_') ||
      k === 'NODE_ENV' ||
      k === 'LRG_LOCAL_AUTH_TEST' ||
      k === 'NEXT_PUBLIC_YOUTUBE_API_KEY' ||
      k === 'NEXT_PUBLIC_TURNSTILE_SITE_KEY'
    )
    .map(k => [k, process.env[k]])
);

require('@next/env').loadEnvConfig(
  process.cwd(),
  process.env.NODE_ENV === 'development'
);

for (const [key, value] of Object.entries(expected)) {
  assert.ok(
    process.env[key] === value,
    'Variable alterada: ' + key
  );
}

assert.equal(
  new URL(process.env.NEXT_PUBLIC_SUPABASE_URL).origin,
  'http://127.0.0.1:54321'
);

assert.equal(process.env.MERCADOPAGO_TEST_MODE, 'false');
assert.equal(process.env.LRG_LOCAL_AUTH_TEST, process.env.NODE_ENV === 'development' ? 'true' : 'false');

assert.equal(
  process.env.MERCADOPAGO_AUTO_CONFIRM_WEB_TEST,
  'false'
);

assert.equal(process.env.MERCADOPAGO_ACCESS_TOKEN, '');
assert.equal(process.env.MERCADOPAGO_WEBHOOK_SECRET, '');

console.log('OK: Variables efectivas de Next.js verificadas');

const { createClient } = require('@supabase/supabase-js');

const options = {
  auth: {
    persistSession: false,
    autoRefreshToken: false,
    detectSessionInUrl: false
  }
};

const publicClient = createClient(
  process.env.NEXT_PUBLIC_SUPABASE_URL,
  process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY,
  options
);

const privateClient = createClient(
  process.env.NEXT_PUBLIC_SUPABASE_URL,
  process.env.SUPABASE_SECRET_KEY,
  options
);

async function main() {

  const catalog = await publicClient
    .from('tours')
    .select('id')
    .limit(1);

  if (catalog.error) {
    throw new Error('No se pudo consultar el catalogo local');
  }

  console.log('OK: Cliente publico conectado');

  const denied = await publicClient
    .from('pedidos')
    .select('id')
    .limit(1);

  if (!denied.error || denied.error.code !== '42501') {
    throw new Error('Proteccion de pedidos no verificada');
  }

  console.log('OK: Cliente anonimo sin acceso a pedidos');

  const commerce = await privateClient
    .from('pedidos')
    .select('id')
    .limit(1);

  if (commerce.error) {
    throw new Error('Cliente privado sin acceso autorizado');
  }

  console.log('OK: Cliente privado conectado');

  console.log('OK: Pruebas de conexion completadas');

}

main().catch(error => {
  console.error('ERROR:', error.message);
  process.exitCode = 1;
});
"""

verification = subprocess.run(
    ["node", "-e", check],
    cwd=ROOT,
    env=env,
    timeout=60,
)

if verification.returncode != 0:
    fail("No iniciar Next.js hasta revisar la configuracion")


if sys.argv[1] == "check":
    print("OK: Entorno local preparado")
    raise SystemExit(0)


if BUILD:
    print("=== COMPILANDO NEXT.JS CON SUPABASE LOCAL ===", flush=True)
    os.execvpe("npm", ["npm", "run", "build"], env)


print("=== INICIANDO NEXT.JS LOCAL ===", flush=True)

os.execvpe(
    "npm",
    [
        "npm",
        "run",
        "dev",
        "--",
        "--hostname",
        "127.0.0.1",
        "--port",
        "3000",
    ],
    env,
)
