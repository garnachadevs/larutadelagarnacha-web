import { createHmac, timingSafeEqual } from 'node:crypto';

// Política local: se aceptan firmas recientes, en segundos o milisegundos.
// La idempotencia persistente del RPC es la segunda protección contra replays.
export function verifyWebhookSignature(url: URL, headers: Headers, secret: string, now = Date.now()): string | null {
  const ids = url.searchParams.getAll('data.id');
  const types = url.searchParams.getAll('type');
  if (ids.length !== 1 || !/^\d{1,30}$/.test(ids[0]) || types.length !== 1 || types[0] !== 'payment') return null;
  const requestId = headers.get('x-request-id');
  const signature = headers.get('x-signature');
  if (!secret || !requestId || !/^[a-zA-Z0-9_-]{1,128}$/.test(requestId) || !signature || signature.length > 512) return null;
  const parts = new Map<string, string>();
  for (const raw of signature.split(',')) {
    const match = /^\s*(ts|v1)\s*=\s*([^\s,=]+)\s*$/.exec(raw);
    if (!match || parts.has(match[1])) return null;
    parts.set(match[1], match[2]);
  }
  const ts = parts.get('ts');
  const v1 = parts.get('v1');
  if (!ts || !/^(?:\d{10}|\d{13})$/.test(ts) || !v1 || !/^[a-fA-F0-9]{64}$/.test(v1)) return null;
  const ms = Number(ts) * (ts.length === 10 ? 1000 : 1);
  if (Math.abs(now - ms) > 10 * 60 * 1000) return null;
  const manifest = `id:${ids[0]};request-id:${requestId};ts:${ts};`;
  const expected = createHmac('sha256', secret).update(manifest).digest();
  return timingSafeEqual(expected, Buffer.from(v1, 'hex')) ? ids[0] : null;
}
