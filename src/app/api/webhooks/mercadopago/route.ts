import { isLocalTestPayments } from '@/lib/local-test-environment.mjs';
import { verifyWebhookSignature } from '@/lib/mercadopago-webhook-signature';
import { observeDemoWebhook } from '@/lib/mercadopago-demo';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

function reply(status: number) {
  return new Response(null, { status, headers: { 'Cache-Control': 'no-store' } });
}

export async function POST(request: Request) {
  const secret = process.env.MERCADOPAGO_WEBHOOK_SECRET?.trim();
  if (!isLocalTestPayments(process.env) || !secret) return reply(503);
  const id = verifyWebhookSignature(new URL(request.url), request.headers, secret);
  if (!id) return reply(401);
  // El cuerpo no se usa como evidencia: solo el ID firmado de la URL.
  try {
    const result = await observeDemoWebhook(id);
    console.info('Mercado Pago webhook prueba:', result);
    return reply(200);
  } catch {
    // No imprimir payloads, credenciales ni detalles privados de PostgREST.
    console.warn('Mercado Pago webhook prueba: error de consulta o registro');
    return reply(503);
  }
}
