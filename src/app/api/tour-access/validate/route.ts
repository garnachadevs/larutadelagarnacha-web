import { NextResponse } from 'next/server';
import { createClient } from '@/utils/supabase/server';
import { isLocalAuthTest } from '@/lib/auth-captcha';

export const dynamic = 'force-dynamic';

const UUID =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const QR = /^[0-9a-f]{64}$/;

const RESULTS = new Set([
  'acceso_autorizado',
  'ya_utilizado',
  'codigo_invalido',
  'fuera_de_horario',
  'sin_autorizacion',
  'acceso_suspendido',
]);

function reply(resultado: string, status = 200) {
  return NextResponse.json(
    { resultado },
    {
      status,
      headers: {
        'Cache-Control': 'private, no-store, max-age=0',
        'X-Content-Type-Options': 'nosniff',
      },
    }
  );
}

export async function POST(request: Request) {
  if (!isLocalAuthTest()) {
    return reply('no_disponible', 404);
  }

  // Permitir exclusivamente los origenes locales autorizados.
  const allowedOrigins = new Set([
    'http://127.0.0.1:3000',
    'http://localhost:3000',
  ]);

  // HTTPS privado para pruebas moviles mediante Tailscale.
  const mobileOrigin = process.env.LRG_MOBILE_TEST_ORIGIN;

  if (
    mobileOrigin &&
    /^https:\/\/[a-z0-9-]+(?:\.[a-z0-9-]+)+\.ts\.net$/.test(mobileOrigin)
  ) {
    allowedOrigins.add(mobileOrigin);
  }

  const origin = request.headers.get('origin');

  if (!origin || !allowedOrigins.has(origin)) {
    return reply('origen_no_permitido', 403);
  }

  if (
    !request.headers.get('content-type')
      ?.startsWith('application/json')
  ) {
    return reply('codigo_invalido', 400);
  }

  const length = Number(
    request.headers.get('content-length') || 0
  );

  if (length > 1024) {
    return reply('codigo_invalido', 413);
  }

  try {
    const supabase = await createClient();

    const { data: auth, error: authError } =
      await supabase.auth.getUser();

    if (authError || !auth.user) {
      return reply('sin_autorizacion', 401);
    }

    const text = await request.text();

    if (text.length > 1024) {
      return reply('codigo_invalido', 413);
    }

    const body = JSON.parse(text);

    if (
      !body ||
      typeof body.sessionId !== 'string' ||
      !UUID.test(body.sessionId) ||
      typeof body.code !== 'string' ||
      !QR.test(body.code)
    ) {
      return reply('codigo_invalido', 400);
    }

    const { data, error } = await supabase.rpc(
      'validar_boleto_tour_prueba',
      {
        p_sesion_tour_id: body.sessionId,
        p_codigo_qr: body.code,
      }
    );

    if (
      error ||
      !data ||
      typeof data.resultado !== 'string' ||
      !RESULTS.has(data.resultado)
    ) {
      return reply('error_validacion', 503);
    }

    return reply(data.resultado);

  } catch {
    // Nunca registrar credenciales QR ni cuerpos HTTP.
    return reply('error_validacion', 503);
  }
}
