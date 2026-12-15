import 'server-only';
import { providerId, amount, timestamp, verifyTestSeller, observationArgs, observationMatches } from './payment-evidence.mjs';
import { createClient } from '@/utils/supabase/server';
import { createCommerceClient } from '@/utils/supabase/commerce-client';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const API = 'https://api.mercadopago.com';
type Json = Record<string, unknown>;
function object(value: unknown): Json {
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error('MP_RESPONSE');
  return value as Json;
}
function config() {
  const token = process.env.MERCADOPAGO_ACCESS_TOKEN?.trim();
  const seller = process.env.MERCADOPAGO_TEST_SELLER_ID?.trim();
  const buyer = process.env.MERCADOPAGO_TEST_BUYER_ID?.trim();
  if (process.env.NODE_ENV !== 'development' || process.env.MERCADOPAGO_TEST_MODE !== 'true') throw new Error('DISABLED');
  if (!token || !seller || !buyer || !/^\d{1,30}$/.test(seller) || !/^\d{1,30}$/.test(buyer) || seller === buyer) throw new Error('MP_CONFIG');
  return { token, seller, buyer };
}
// Solo túneles temporales de desarrollo. No se acepta una URL del navegador.
function testNotificationUrl(): string {
  const raw = process.env.MERCADOPAGO_WEBHOOK_URL?.trim();
  if (!raw || raw.length > 248 || !/^https:\/\/[a-z0-9-]+\.trycloudflare\.com\/api\/webhooks\/mercadopago$/.test(raw)) {
    throw new Error('MP_CONFIG');
  }
  return raw;
}
async function request(url: string, token: string, body?: Json, signal?: AbortSignal): Promise<Json> {
  const response = await fetch(url, {
    method: body ? 'POST' : 'GET',
    headers: { Authorization: `Bearer ${token}`, ...(body ? { 'Content-Type': 'application/json' } : {}) },
    ...(body ? { body: JSON.stringify(body) } : {}),
    cache: 'no-store', redirect: 'error', signal: signal ? AbortSignal.any([signal, AbortSignal.timeout(12000)]) : AbortSignal.timeout(12000),
  });
  if (!response.ok) {
    console.warn('Mercado Pago demo HTTP', response.status, new URL(url).pathname);
    throw new Error(`MP_HTTP_${response.status}`);
  }
  return object(await response.json());
}
async function testSeller() {
  const { token, seller, buyer } = config();
  // No confiar en el prefijo APP_USR ni en el indicador local por sí solos.
  const me = await request('https://api.mercadolibre.com/users/me', token);
  verifyTestSeller(me, seller);
  return { token, seller, buyer };
}
async function ownOrder(id: unknown) {
  if (typeof id !== 'string' || !UUID.test(id)) throw new Error('NOT_FOUND');
  const db = await createClient();
  const auth = await db.auth.getUser();
  if (auth.error || !auth.data.user) throw new Error('AUTH_REQUIRED');
  const row = await db.from('pedidos').select('id,estado,moneda,subtotal_centavos,fecha_expiracion')
    .eq('id', id).eq('usuario_id', auth.data.user.id).maybeSingle();
  if (row.error) throw new Error('DB_ERROR');
  if (!row.data) throw new Error('NOT_FOUND');
  if (row.data.moneda !== 'MXN' || !Number.isSafeInteger(row.data.subtotal_centavos) || row.data.subtotal_centavos <= 0) throw new Error('ORDER_INVALID');
  const delivery = await db.from('pedido_entregas').select('subtotal_pedido_centavos,costo_envio_centavos,total_centavos')
    .eq('pedido_id', row.data.id).maybeSingle();
  if (delivery.error) throw new Error('DB_ERROR');
  if (!delivery.data) throw new Error('PEDIDO_LEGADO');
  const { subtotal_pedido_centavos, costo_envio_centavos, total_centavos } = delivery.data;
  if (subtotal_pedido_centavos !== row.data.subtotal_centavos || !Number.isSafeInteger(costo_envio_centavos)
    || costo_envio_centavos < 0 || !Number.isSafeInteger(total_centavos)
    || total_centavos !== row.data.subtotal_centavos + costo_envio_centavos) throw new Error('ORDER_INVALID');
  return { db, userId: auth.data.user.id, order: { ...row.data, costo_envio_centavos, total_centavos } };
}
function preferenceId(value: unknown): string {
  if (typeof value !== 'string' || !/^[a-zA-Z0-9_-]{1,200}$/.test(value)) throw new Error('MP_RESPONSE');
  return value;
}
async function rpc(name: string, args: Json): Promise<unknown> {
  const result = await createCommerceClient().rpc(name, args);
  if (result.error) throw new Error('DB_ERROR');
  return result.data;
}
function safeCheckoutUrl(raw: unknown): string {
  if (typeof raw !== 'string') throw new Error('MP_RESPONSE');
  const url = new URL(raw);
  if (url.protocol !== 'https:' || url.username || url.password || url.port || !['www.mercadopago.com.mx', 'www.mercadopago.com', 'mercadopago.com.mx', 'mercadopago.com'].includes(url.hostname)) throw new Error('MP_RESPONSE');
  return url.href;
}
export function demoError(error: unknown): string {
  const code = error instanceof Error ? error.message : '';
  if (/^MP_HTTP_[45]\d\d$/.test(code)) return code;
  return ['DISABLED','MP_CONFIG','MP_SELLER_NOT_TEST','AUTH_REQUIRED','NOT_FOUND','DB_ERROR','ORDER_INVALID','RESERVA_VENCIDA','MP_RESPONSE','PEDIDO_LEGADO','PREFERENCIA_EN_PROCESO','PREFERENCIA_INCIERTA','PREFERENCIA_FALLIDA','PAYMENT_LIMIT','PAYMENT_DISCREPANCY','PAYMENT_ALREADY_OBSERVED'].includes(code) ? code : 'UNAVAILABLE';
}
export async function createDemoPreference(id: unknown) {
  config();
  const notificationUrl = testNotificationUrl();
  const { db, order, userId } = await ownOrder(id);
  if (order.estado !== 'reservado' || Date.parse(order.fecha_expiracion) - Date.now() < 60000) throw new Error('RESERVA_VENCIDA');
  const lines = await db.from('pedido_items').select('id,nombre_es,cantidad,precio_unitario_centavos,talla').eq('pedido_id', order.id).order('id');
  if (lines.error || !lines.data?.length) throw new Error('DB_ERROR');
  let cents = 0;
  const items = lines.data.map(line => {
    if (!Number.isSafeInteger(line.cantidad) || line.cantidad < 1 || !Number.isSafeInteger(line.precio_unitario_centavos) || line.precio_unitario_centavos < 1) throw new Error('ORDER_INVALID');
    cents += line.cantidad * line.precio_unitario_centavos;
    return { id: line.id, title: `[PRUEBA] ${line.nombre_es}${line.talla ? ` - ${line.talla}` : ''}`.slice(0, 240), quantity: line.cantidad, currency_id: 'MXN', unit_price: line.precio_unitario_centavos / 100 };
  });
  if (cents !== order.subtotal_centavos) throw new Error('ORDER_INVALID');
  if (order.costo_envio_centavos > 0) items.push({ id: `shipping-${order.id}`, title: '[PRUEBA] Envío a domicilio', quantity: 1, currency_id: 'MXN', unit_price: order.costo_envio_centavos / 100 });
  const { token, seller } = await testSeller();
  // Revalidar vigencia después de las solicitudes externas.
  const latest = await ownOrder(order.id);
  if (latest.order.estado !== 'reservado' || Date.parse(latest.order.fecha_expiracion) - Date.now() < 60000) throw new Error('RESERVA_VENCIDA');
  if (latest.order.total_centavos !== order.total_centavos) throw new Error('ORDER_INVALID');
  const attempt = object(await rpc('iniciar_intento_pago', {
    p_usuario_id: userId, p_pedido_id: order.id, p_cuenta: seller,
  }));
  if (typeof attempt.id !== 'string' || !UUID.test(attempt.id) || attempt.referencia_externa !== `lrg-pay-${attempt.id}`
      || attempt.monto_esperado_centavos !== order.total_centavos || attempt.moneda !== 'MXN'
      || typeof attempt.crear !== 'boolean') throw new Error('DB_ERROR');
  const attemptId = attempt.id;
  const reference = String(attempt.referencia_externa);
  const expiration = new Date(Math.floor(Date.parse(timestamp(attempt.fecha_expiracion)) / 1000) * 1000).toISOString();
  function validatePreference(pref: Json, expected?: string) {
    const prefId = preferenceId(pref.id);
    if ((expected && prefId !== expected) || providerId(pref.collector_id) !== seller || pref.external_reference !== reference
        || !Array.isArray(pref.items) || pref.expires !== true || pref.preference_expired === true
        || Date.parse(timestamp(pref.expiration_date_to)) !== Date.parse(expiration)) throw new Error('MP_RESPONSE');
    let sum = 0;
    for (const raw of pref.items) {
      const line = object(raw);
      if (line.currency_id !== 'MXN' || typeof line.quantity !== 'number' || !Number.isSafeInteger(line.quantity) || line.quantity < 1) throw new Error('MP_RESPONSE');
      sum += amount(line.unit_price) * line.quantity;
    }
    if (sum !== order.total_centavos) throw new Error('MP_RESPONSE');
    return { prefId, url: safeCheckoutUrl(pref.init_point) };
  }
  async function ensureStillReserved() {
    const { order: current } = await ownOrder(order.id);
    if (current.estado !== 'reservado' || Date.parse(current.fecha_expiracion) <= Date.now()) throw new Error('RESERVA_VENCIDA');
  }
  if (!attempt.crear) {
    if (attempt.estado_preferencia === 'creando') throw new Error('PREFERENCIA_EN_PROCESO');
    if (attempt.estado_preferencia === 'incierta') throw new Error('PREFERENCIA_INCIERTA');
    if (attempt.estado_preferencia === 'fallida') throw new Error('PREFERENCIA_FALLIDA');
    if (attempt.estado_preferencia !== 'lista') throw new Error('DB_ERROR');
    const observed = await createCommerceClient().from('pagos').select('estado_proveedor')
      .eq('intento_id', attemptId).not('estado_proveedor', 'in', '(rejected,cancelled)').limit(1);
    if (observed.error || !observed.data) throw new Error('DB_ERROR');
    if (observed.data.length) throw new Error('PAYMENT_ALREADY_OBSERVED');
    const prefId = preferenceId(attempt.id_preferencia);
    const pref = await request(`${API}/checkout/preferences/${encodeURIComponent(prefId)}`, token);
    const validated = validatePreference(pref, prefId);
    await ensureStillReserved();
    return validated.url;
  }
  // Solamente quien obtuvo crear=true puede enviar el POST. Si es ambiguo,
  // no se genera una segunda preferencia, incluso si el registro del fallo falla.
  let validated: { prefId: string; url: string };
  try {
    if (Date.parse(expiration) - Date.now() < 60000) throw new Error('RESERVA_VENCIDA');
    const pref = await request(`${API}/checkout/preferences`, token, {
      items, external_reference: reference, expires: true,
      notification_url: notificationUrl,
      expiration_date_from: new Date().toISOString(),
      expiration_date_to: new Date(expiration).toISOString(),
      payment_methods: { excluded_payment_types: [{ id: 'ticket' }, { id: 'atm' }], installments: 1 },
    });
    if (pref.notification_url !== notificationUrl) throw new Error('MP_RESPONSE');
    validated = validatePreference(pref);
    const state = await rpc('registrar_preferencia_pago', { p_intento_id: attemptId, p_estado: 'lista', p_preferencia: validated.prefId });
    if (state !== 'lista') throw new Error('DB_ERROR');
  } catch {
    try { await rpc('registrar_preferencia_pago', { p_intento_id: attemptId, p_estado: 'incierta', p_preferencia: null }); } catch { /* No retry del POST externo. */ }
    throw new Error('PREFERENCIA_INCIERTA');
  }
  await ensureStillReserved();
  return validated.url;
}
// Confirmacion web de prueba opt-in. La ventana y las reglas transaccionales
// siguen siendo responsabilidad del RPC de la migracion 01100.
// El camino rapido solo acepta una operacion; los lotes se concilian por el worker.
type WebCandidate = { id: string; version: string; payment: string };
function webCandidate(saved: Json, args: ReturnType<typeof observationArgs>): WebCandidate | null {
  if (args.p_estado !== 'approved' || args.p_detalle !== 'accredited' || saved.evidencia !== 'registrada' ||
      typeof saved.id !== 'string' || !UUID.test(saved.id)) return null;
  return { id: saved.id, version: args.p_actualizado, payment: args.p_id_pago };
}
async function tryWebConfirmation(candidate: WebCandidate | null, reference: string, token: string,
  origin: 'consulta' | 'webhook', snapshot?: Json): Promise<'confirmado_prueba' | 'ya_confirmado' | 'revision' | null> {
  if (!candidate || process.env.NODE_ENV !== 'development' || process.env.MERCADOPAGO_TEST_MODE !== 'true' ||
      process.env.MERCADOPAGO_AUTO_CONFIRM_WEB_TEST !== 'true') return null;
  // Presupuesto adicional compartido para no alargar innecesariamente el webhook.
  // Una cancelacion HTTP no garantiza que PostgreSQL no haya hecho COMMIT.
  const signal = AbortSignal.timeout(5000);
  const db = createCommerceClient();
  try {
    const gate = await db.rpc('ventana_confirmacion_automatica_prueba').abortSignal(signal);
    if (gate.error) throw new Error('DB_ERROR');
    if (gate.data == null) return null;
    const window = object(gate.data);
    if (typeof window.desde !== 'string' || typeof window.hasta !== 'string' ||
        !Number.isFinite(Date.parse(window.desde)) || !Number.isFinite(Date.parse(window.hasta)) ||
        Date.parse(window.desde) >= Date.parse(window.hasta)) throw new Error('DB_ERROR');
    const query = new URLSearchParams({ external_reference: reference, sort: 'date_created', criteria: 'desc', limit: '10', offset: '0' });
    const result = snapshot ?? await request(`${API}/v1/payments/search?${query}`, token, undefined, signal);
    const paging = object(result.paging);
    if (paging.total !== 1 || !Array.isArray(result.results) || result.results.length !== 1) return 'revision';
    const only = object(result.results[0]);
    if (only.external_reference !== reference || providerId(only.id) !== candidate.payment || only.status !== 'approved' ||
        Date.parse(timestamp(only.date_last_updated)) !== Date.parse(candidate.version)) return 'revision';
    if (signal.aborted) throw new Error('UNAVAILABLE');
    const confirmed = await db.rpc('confirmar_venta_automatica_prueba', {
      p_pago_id: candidate.id, p_version: candidate.version,
    }).abortSignal(signal);
    if (confirmed.error) throw new Error('DB_ERROR');
    if (confirmed.data === 'confirmado_prueba' || confirmed.data === 'ya_confirmado') {
      console.info('Mercado Pago confirmacion prueba:', origin, confirmed.data, candidate.payment);
      return confirmed.data;
    }
    if (['revision_no_autorizado','revision_evidencia','revision_version','revision_datos','revision_multiple','revision_reserva_cerrada','revision_duplicado'].includes(String(confirmed.data))) return 'revision';
    throw new Error('DB_ERROR');
  } catch {
    // El registro anterior ya es persistente. El worker reconsulta y recupera
    // incluso cuando el resultado de la confirmacion fue incierto.
    console.warn('Mercado Pago confirmacion prueba: diferida a conciliacion', origin, candidate.payment);
    return 'revision';
  }
}
export async function inspectDemoPayment(id: unknown) {
  config();
  const { order } = await ownOrder(id);
  const empty = { status: 'not_found', orderId: order.id, orderState: order.estado, cents: order.total_centavos, paymentId: '', multiple: false, recorded: 0 };
  // Leer con service_role solo DESPUES de verificar propiedad con RLS.
  const db = createCommerceClient();
  const lookup = await db.from('intentos_pago').select('id,referencia_externa,monto_esperado_centavos,moneda,id_cuenta_proveedor,modo')
    .eq('pedido_id', order.id).maybeSingle();
  if (lookup.error) throw new Error('DB_ERROR');
  if (!lookup.data) return empty;
  const attempt = lookup.data;
  const { token, seller, buyer } = await testSeller();
  if (attempt.id_cuenta_proveedor !== seller || attempt.monto_esperado_centavos !== order.total_centavos || attempt.moneda !== 'MXN'
      || attempt.modo !== 'prueba' || attempt.referencia_externa !== `lrg-pay-${attempt.id}`) throw new Error('ORDER_INVALID');
  const reference = attempt.referencia_externa;
  const query = new URLSearchParams({ external_reference: reference, sort: 'date_created', criteria: 'desc', limit: '10', offset: '0' });
  const result = await request(`${API}/v1/payments/search?${query}`, token);
  if (!Array.isArray(result.results)) throw new Error('MP_RESPONSE');
  const paging = object(result.paging);
  if (typeof paging.total !== 'number' || !Number.isSafeInteger(paging.total) || paging.total < 0) throw new Error('MP_RESPONSE');
  if (paging.total > 10 || result.results.length > 10) throw new Error('PAYMENT_LIMIT');
  if (paging.total !== result.results.length) throw new Error('MP_RESPONSE');
  const ids = new Set<string>();
  let discrepancy = false;
  // Evidencia del comprador obtenida de la API en esta consulta, no del navegador.
  // El RPC conserva la evidencia antes de cualquier intento de confirmar.
  let candidate: WebCandidate | null = null;
  const evidence = new Map<string, { updated: string; status: string; liveMode: boolean; cents: number; currency: string; collector: string }>();
  for (const row of result.results) {
    const summary = object(row);
    if (summary.external_reference !== reference) throw new Error('MP_RESPONSE');
    const paymentId = providerId(summary.id);
    if (ids.has(paymentId)) continue;
    const detail = await request(`${API}/v1/payments/${paymentId}`, token);
    if (detail.external_reference !== reference || providerId(detail.id) !== paymentId) throw new Error('MP_RESPONSE');
    const args = observationArgs(detail, paymentId, reference, seller, 'consulta');
    const saved = object(await rpc('registrar_pago_con_evidencia_prueba', args));
    if (!observationMatches(saved, args, seller, buyer, order.total_centavos) || typeof args.p_live_mode !== 'boolean') {
      discrepancy = true;
    } else {
      if (result.results.length === 1) candidate = webCandidate(saved, args);
      evidence.set(paymentId, { updated: args.p_actualizado, status: args.p_estado, liveMode: args.p_live_mode, cents: args.p_monto, currency: args.p_moneda, collector: args.p_cuenta });
    }
    ids.add(paymentId);
  }
  // Leer el estado persistido, no una respuesta antigua que el RPC haya ignorado.
  const rows = await db.from('pagos').select('id_pago_proveedor,estado_proveedor,monto_observado_centavos,moneda_observada,id_cuenta_observada,live_mode_proveedor,fecha_actualizacion_proveedor')
    .eq('intento_id', attempt.id).order('fecha_actualizacion_proveedor', { ascending: false }).limit(11);
  if (rows.error || !rows.data) throw new Error('DB_ERROR');
  if (rows.data.length > 10) throw new Error('PAYMENT_LIMIT');
  const matches = rows.data.filter(p => {
    const e = evidence.get(p.id_pago_proveedor);
    return e !== undefined && p.monto_observado_centavos === order.total_centavos
      && p.monto_observado_centavos === e.cents && p.moneda_observada === 'MXN' && p.moneda_observada === e.currency
      && p.id_cuenta_observada === seller && p.id_cuenta_observada === e.collector
      && p.live_mode_proveedor === e.liveMode && p.estado_proveedor === e.status
      && Date.parse(p.fecha_actualizacion_proveedor) === Date.parse(e.updated);
  });
  if (rows.data.length !== ids.size || rows.data.some(p => !ids.has(p.id_pago_proveedor))) throw new Error('MP_RESPONSE');
  if (discrepancy || matches.length !== rows.data.length) throw new Error('PAYMENT_DISCREPANCY');
  const approved = matches.filter(p => p.estado_proveedor === 'approved');
  const selected = approved[0] ?? matches[0];
  if (order.estado === 'reservado' && matches.length === 1 && approved.length === 1) {
    await tryWebConfirmation(candidate, reference, token, 'consulta', result);
  }
  const latest = await ownOrder(order.id);
  return { ...empty, orderState: latest.order.estado, status: selected?.estado_proveedor ?? 'not_found', paymentId: selected?.id_pago_proveedor ?? '', multiple: approved.length > 1, recorded: ids.size };
}

// Solo invocado por el route handler tras verificar la firma. No requiere
// cookies ni sesión de cliente: se correlaciona con una referencia local.
// No crea preferencias. Solo confirma con opt-in y ventana SQL activa.
export async function observeDemoWebhook(id: string): Promise<'registrado' | 'revision' | 'ignorado' | 'confirmado_prueba' | 'ya_confirmado'> {
  config();
  const paymentId = providerId(id);
  const { token, seller, buyer } = await testSeller();
  const detail = await request(`${API}/v1/payments/${paymentId}`, token);
  if (providerId(detail.id) !== paymentId) throw new Error('MP_RESPONSE');
  const reference = detail.external_reference;
  if (typeof reference !== 'string' || !reference.startsWith('lrg-pay-') || !UUID.test(reference.slice(8))) return 'ignorado';
  const db = createCommerceClient();
  const lookup = await db.from('intentos_pago').select('id,referencia_externa,monto_esperado_centavos,moneda,id_cuenta_proveedor,modo')
    .eq('referencia_externa', reference).maybeSingle();
  if (lookup.error) throw new Error('DB_ERROR');
  if (!lookup.data) return 'ignorado';
  const attempt = lookup.data;
  if (attempt.modo !== 'prueba' || attempt.id_cuenta_proveedor !== seller || attempt.referencia_externa !== `lrg-pay-${attempt.id}` || attempt.referencia_externa !== reference || attempt.moneda !== 'MXN') throw new Error('ORDER_INVALID');
  const args = observationArgs(detail, paymentId, reference, seller, 'webhook');
  const saved = object(await rpc('registrar_pago_con_evidencia_prueba', args));
  if (saved.estado_aplicacion !== 'sin_aplicar' && saved.estado_aplicacion !== 'aplicado_prueba') throw new Error('DB_ERROR');
  if (saved.resultado === 'antiguo' || saved.resultado === 'conflicto') return 'revision';
  if (!['nuevo', 'actualizado', 'duplicado'].includes(String(saved.resultado))) throw new Error('DB_ERROR');
  if (!observationMatches(saved, args, seller, buyer, attempt.monto_esperado_centavos)) return 'revision';
  const confirmed = await tryWebConfirmation(webCandidate(saved, args), reference, token, 'webhook');
  return confirmed ?? 'registrado';
}
