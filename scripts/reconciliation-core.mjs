import { isLocalTestPayments } from '../src/lib/local-test-environment.mjs';
import { providerId as pid, verifyTestSeller, observationArgs, observationMatches } from '../src/lib/payment-evidence.mjs';
// Conciliacion de desarrollo: GET al proveedor y registro de observaciones.
// Solo confirma mediante callback explicito para un pedido autorizado de prueba.
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const ID = /^\d{1,30}$/;
export const MAX_ATTEMPTS = 50;
export const MAX_PAYMENTS = 10;
export const WINDOW_DAYS = 7;
function fail(code) { throw new Error(code); }
function obj(x) { if (!x || typeof x !== 'object' || Array.isArray(x)) fail('MP_RESPONSE'); return x; }
export function readConfig(env) {
  const seller = env.MERCADOPAGO_TEST_SELLER_ID?.trim();
  const buyer = env.MERCADOPAGO_TEST_BUYER_ID?.trim();
  const token = env.MERCADOPAGO_ACCESS_TOKEN?.trim();
  if (!isLocalTestPayments(env) || !seller || !buyer || !ID.test(seller) || !ID.test(buyer) || seller === buyer || !token) fail('TEST_CONFIG');
  return { seller, buyer, token };
}
export function safeError(e) {
  const code = e instanceof Error ? e.message : '';
  return /^(?:TEST_CONFIG|MP_RESPONSE|MP_SELLER_NOT_TEST|ATTEMPT_INVALID|ATTEMPT_LIMIT|PAYMENT_LIMIT|AUTO_CONFIRM_DISABLED|DB_ERROR|MP_HTTP_[45]\d\d)$/.test(code) ? code : 'UNAVAILABLE';
}
export async function reconcile({ seller, buyer, listAttempts, get, record, confirm, strictAuto = false, onEvent = () => {}, shouldStop = () => false }) {
  const me = obj(await get('/users/me'));
  verifyTestSeller(me, seller);
  const attempts = await listAttempts();
  if (!Array.isArray(attempts)) fail('DB_ERROR');
  if (attempts.length > MAX_ATTEMPTS) fail('ATTEMPT_LIMIT');
  const stats = { attempts: 0, withoutPayments: 0, new: 0, updated: 0, duplicate: 0, review: 0, errors: 0, stopped: false };
  if (confirm) Object.assign(stats, { confirmed: 0, alreadyConfirmed: 0, confirmationReview: 0 });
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
      let candidate = null;
      let approved = 0;
      let hasReview = false;
      let unresolvedOther = false;
      for (const id of ids) {
        if (shouldStop()) { stats.stopped = true; break; }
        const d = obj(await get(`/v1/payments/${id}`));
        const args = observationArgs(d, id, a.referencia_externa, seller, 'conciliacion');
        const saved = obj(await record(args));
        if (!['sin_aplicar','aplicado_prueba'].includes(saved.estado_aplicacion) || !['nuevo','actualizado','duplicado','antiguo','conflicto'].includes(saved.resultado)) fail('DB_ERROR');
        if (saved.resultado === 'nuevo') stats.new++;
        if (saved.resultado === 'actualizado') stats.updated++;
        if (saved.resultado === 'duplicado') stats.duplicate++;
        const review = !observationMatches(saved, args, seller, buyer, a.monto_esperado_centavos);
        if (review) { stats.review++; hasReview = true; }
        if (strictAuto && !['approved','rejected','cancelled'].includes(args.p_estado)) unresolvedOther = true;
        if (args.p_estado === 'approved') {
          approved++;
          if (!review && args.p_detalle === 'accredited' && saved.evidencia === 'registrada') {
            if (confirm && (typeof saved.id !== 'string' || !UUID.test(saved.id))) fail('DB_ERROR');
            candidate = { id: saved.id, version: args.p_actualizado, payment: id };
          }
        }
        onEvent({ kind: review ? 'revision' : 'observacion', payment: id, result: saved.resultado });
      }
      if (stats.stopped) break;
      // Primero observar TODA la lista. Nunca confirmar durante el bucle de registro.
      if (confirm && approved > 0 && !shouldStop()) {
        if (approved !== 1 || hasReview || unresolvedOther || !candidate) {
          stats.confirmationReview++;
          onEvent({ kind: 'confirmacion_revision', attempt: a.id, result: 'lote_no_elegible' });
        } else {
          const result = await confirm(candidate);
          if (result === 'confirmado_prueba') stats.confirmed++;
          else if (result === 'ya_confirmado') stats.alreadyConfirmed++;
          else if (['revision_no_autorizado','revision_evidencia','revision_version','revision_datos','revision_multiple','revision_reserva_cerrada','revision_duplicado'].includes(result)) stats.confirmationReview++;
          else fail('DB_ERROR');
          onEvent({ kind: 'confirmacion', payment: candidate.payment, result });
        }
      }
    } catch (e) {
      stats.errors++;
      const code = safeError(e);
      onEvent({ kind: 'error', attempt: a?.id && UUID.test(a.id) ? a.id : 'invalido', code });
      if (code === 'MP_HTTP_429' || code === 'MP_HTTP_401' || code === 'MP_HTTP_403') { stats.stopped = true; break; }
    }
  }
  return stats;
}
