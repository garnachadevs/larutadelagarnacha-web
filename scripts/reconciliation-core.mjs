// Conciliacion de desarrollo: GET al proveedor y registro de observaciones.
// No crea pagos, preferencias, ventas ni boletos.
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const ID = /^\d{1,30}$/;
export const MAX_ATTEMPTS = 50;
export const MAX_PAYMENTS = 10;
export const WINDOW_DAYS = 7;
function fail(code) { throw new Error(code); }
function obj(x) { if (!x || typeof x !== 'object' || Array.isArray(x)) fail('MP_RESPONSE'); return x; }
function pid(x) {
  if ((typeof x !== 'string' && typeof x !== 'number') || (typeof x === 'number' && !Number.isSafeInteger(x)) || !ID.test(String(x))) fail('MP_RESPONSE');
  return String(x);
}
function timestamp(x) {
  if (typeof x !== 'string' || !Number.isFinite(Date.parse(x)) || !/(?:Z|[+-]\d{2}:?\d{2})$/i.test(x)) fail('MP_RESPONSE');
  return x;
}
function amount(x) {
  if (typeof x === 'string' && /^\d+(?:\.\d{1,2})?$/.test(x)) x = Number(x);
  if (typeof x !== 'number' || !Number.isFinite(x) || x < 0) fail('MP_RESPONSE');
  const cents = Math.round(x * 100);
  if (!Number.isSafeInteger(cents) || Math.abs(x - cents / 100) > 1e-8) fail('MP_RESPONSE');
  return cents;
}
export function readConfig(env) {
  const seller = env.MERCADOPAGO_TEST_SELLER_ID?.trim();
  const buyer = env.MERCADOPAGO_TEST_BUYER_ID?.trim();
  const token = env.MERCADOPAGO_ACCESS_TOKEN?.trim();
  if (env.NODE_ENV === 'production' || env.MERCADOPAGO_TEST_MODE !== 'true' || !seller || !buyer || !ID.test(seller) || !ID.test(buyer) || seller === buyer || !token) fail('TEST_CONFIG');
  return { seller, buyer, token };
}
export function safeError(e) {
  const code = e instanceof Error ? e.message : '';
  return /^(?:TEST_CONFIG|MP_RESPONSE|MP_SELLER_NOT_TEST|ATTEMPT_INVALID|ATTEMPT_LIMIT|PAYMENT_LIMIT|DB_ERROR|MP_HTTP_[45]\d\d)$/.test(code) ? code : 'UNAVAILABLE';
}
export async function reconcile({ seller, buyer, listAttempts, get, record, onEvent = () => {}, shouldStop = () => false }) {
  const me = obj(await get('/users/me'));
  if (pid(me.id) !== seller || me.country_id !== 'MX' || !Array.isArray(me.tags) || !me.tags.includes('test_user')) fail('MP_SELLER_NOT_TEST');
  const attempts = await listAttempts();
  if (!Array.isArray(attempts)) fail('DB_ERROR');
  if (attempts.length > MAX_ATTEMPTS) fail('ATTEMPT_LIMIT');
  const stats = { attempts: 0, withoutPayments: 0, new: 0, updated: 0, duplicate: 0, review: 0, errors: 0, stopped: false };
  for (const a of attempts) {
    if (shouldStop()) { stats.stopped = true; break; }
    stats.attempts++;
    try {
      if (!a || typeof a.id !== 'string' || !UUID.test(a.id) || a.referencia_externa !== `lrg-pay-${a.id}` || a.modo !== 'prueba' || a.id_cuenta_proveedor !== seller || a.moneda !== 'MXN' || !Number.isSafeInteger(a.monto_esperado_centavos) || a.monto_esperado_centavos <= 0) fail('ATTEMPT_INVALID');
      const query = new URLSearchParams({ external_reference: a.referencia_externa, sort: 'date_created', criteria: 'desc', limit: String(MAX_PAYMENTS), offset: '0' });
      const result = obj(await get(`/v1/payments/search?${query}`));
      const total = obj(result.paging).total;
      if (!Number.isSafeInteger(total) || total < 0 || !Array.isArray(result.results)) fail('MP_RESPONSE');
      if (total > MAX_PAYMENTS) fail('PAYMENT_LIMIT');
      if (total !== result.results.length) fail('MP_RESPONSE');
      const ids = new Set();
      for (const raw of result.results) {
        const summary = obj(raw);
        if (summary.external_reference !== a.referencia_externa) fail('MP_RESPONSE');
        const id = pid(summary.id);
        if (ids.has(id)) fail('MP_RESPONSE');
        ids.add(id);
      }
      if (!ids.size) { stats.withoutPayments++; continue; }
      // Validar la lista completa antes de escribir; volver a consultar cada pago.
      for (const id of ids) {
        if (shouldStop()) { stats.stopped = true; break; }
        const d = obj(await get(`/v1/payments/${id}`));
        if (pid(d.id) !== id || d.external_reference !== a.referencia_externa || typeof d.currency_id !== 'string' || !/^[A-Z]{3}$/.test(d.currency_id) || typeof d.status !== 'string' || !/^[a-z_]{1,60}$/.test(d.status) || (d.status_detail != null && (typeof d.status_detail !== 'string' || d.status_detail.length > 120)) || (d.live_mode != null && typeof d.live_mode !== 'boolean')) fail('MP_RESPONSE');
        const collector = pid(d.collector_id);
        const cents = amount(d.transaction_amount);
        let payer = null;
        try { payer = pid(d.payer?.id); } catch { /* sin evidencia del comprador */ }
        const saved = obj(await record({ p_referencia: a.referencia_externa, p_id_pago: id, p_cuenta: collector, p_monto: cents, p_moneda: d.currency_id, p_estado: d.status, p_detalle: d.status_detail ?? null, p_live_mode: d.live_mode ?? null, p_actualizado: timestamp(d.date_last_updated), p_aprobado: d.date_approved == null ? null : timestamp(d.date_approved) }));
        if (saved.estado_aplicacion !== 'sin_aplicar' || !['nuevo','actualizado','duplicado','antiguo'].includes(saved.resultado)) fail('DB_ERROR');
        if (saved.resultado === 'nuevo') stats.new++;
        if (saved.resultado === 'actualizado') stats.updated++;
        if (saved.resultado === 'duplicado') stats.duplicate++;
        const review = saved.resultado === 'antiguo' || saved.importe_coincide !== true || saved.moneda_coincide !== true || saved.cuenta_coincide !== true || cents !== a.monto_esperado_centavos || d.currency_id !== 'MXN' || collector !== seller || payer !== buyer || typeof d.live_mode !== 'boolean';
        if (review) stats.review++;
        onEvent({ kind: review ? 'revision' : 'observacion', payment: id, result: saved.resultado });
      }
      if (stats.stopped) break;
    } catch (e) {
      stats.errors++;
      const code = safeError(e);
      onEvent({ kind: 'error', attempt: a?.id && UUID.test(a.id) ? a.id : 'invalido', code });
      if (code === 'MP_HTTP_429' || code === 'MP_HTTP_401' || code === 'MP_HTTP_403') { stats.stopped = true; break; }
    }
  }
  return stats;
}
