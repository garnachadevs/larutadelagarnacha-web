import 'server-only';
import { createClient } from '@/utils/supabase/server';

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
  if (process.env.NODE_ENV !== 'development' || process.env.MERCADOPAGO_TEST_MODE !== 'true') throw new Error('DISABLED');
  if (!token || !seller || !/^\d+$/.test(seller)) throw new Error('MP_CONFIG');
  return { token, seller };
}
async function request(url: string, token: string, body?: Json): Promise<Json> {
  const response = await fetch(url, {
    method: body ? 'POST' : 'GET',
    headers: { Authorization: `Bearer ${token}`, ...(body ? { 'Content-Type': 'application/json' } : {}) },
    ...(body ? { body: JSON.stringify(body) } : {}),
    cache: 'no-store', redirect: 'error', signal: AbortSignal.timeout(12000),
  });
  if (!response.ok) {
    console.warn('Mercado Pago demo HTTP', response.status, new URL(url).pathname);
    throw new Error(`MP_HTTP_${response.status}`);
  }
  return object(await response.json());
}
async function testSeller() {
  const { token, seller } = config();
  // No confiar en el prefijo APP_USR ni en el indicador local por sí solos.
  const me = await request('https://api.mercadolibre.com/users/me', token);
  if (String(me.id) !== seller || !Array.isArray(me.tags) || !me.tags.includes('test_user')) {
    throw new Error('MP_SELLER_NOT_TEST');
  }
  return { token, seller };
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
  return { db, order: { ...row.data, costo_envio_centavos, total_centavos } };
}
function reference(id: string) { return `lrg-demo-${id}`; }
function safeCheckoutUrl(raw: unknown): string {
  if (typeof raw !== 'string') throw new Error('MP_RESPONSE');
  const url = new URL(raw);
  if (url.protocol !== 'https:' || url.username || url.password || url.port || !['www.mercadopago.com.mx', 'www.mercadopago.com', 'mercadopago.com.mx', 'mercadopago.com'].includes(url.hostname)) throw new Error('MP_RESPONSE');
  return url.href;
}
export function demoError(error: unknown): string {
  const code = error instanceof Error ? error.message : '';
  if (/^MP_HTTP_[45]\d\d$/.test(code)) return code;
  return ['DISABLED','MP_CONFIG','MP_SELLER_NOT_TEST','AUTH_REQUIRED','NOT_FOUND','DB_ERROR','ORDER_INVALID','RESERVA_VENCIDA','MP_RESPONSE','PEDIDO_LEGADO'].includes(code) ? code : 'UNAVAILABLE';
}
export async function createDemoPreference(id: unknown) {
  config();
  const { db, order } = await ownOrder(id);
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
  const pref = await request(`${API}/checkout/preferences`, token, {
    items, external_reference: reference(order.id), expires: true,
    expiration_date_from: new Date().toISOString(),
    expiration_date_to: new Date(order.fecha_expiracion).toISOString(),
    payment_methods: { excluded_payment_types: [{ id: 'ticket' }, { id: 'atm' }], installments: 1 },
    // Sin back_urls: la demo local conserva la pestaña original para verificar.
  });
  if (String(pref.collector_id) !== seller || pref.external_reference !== reference(order.id)) throw new Error('MP_RESPONSE');
  return safeCheckoutUrl(pref.init_point);
}
export async function inspectDemoPayment(id: unknown) {
  config();
  const { order } = await ownOrder(id);
  const { token, seller } = await testSeller();
  const query = new URLSearchParams({ external_reference: reference(order.id), sort: 'date_created', criteria: 'desc', limit: '50' });
  const result = await request(`${API}/v1/payments/search?${query}`, token);
  if (!Array.isArray(result.results)) throw new Error('MP_RESPONSE');
  const matches = result.results.map(object).filter(p => p.external_reference === reference(order.id) && String(p.collector_id) === seller && p.currency_id === 'MXN' && typeof p.transaction_amount === 'number' && Math.round(p.transaction_amount * 100) === order.total_centavos);
  const approved = matches.filter(p => p.status === 'approved');
  const selected = approved[0] ?? matches[0];
  if (!selected) return { status: 'not_found', orderId: order.id, orderState: order.estado, cents: order.total_centavos, paymentId: '', multiple: false };
  const paymentId = String(selected.id);
  if (!/^\d+$/.test(paymentId)) throw new Error('MP_RESPONSE');
  const detail = await request(`${API}/v1/payments/${paymentId}`, token);
  if (detail.external_reference !== reference(order.id) || String(detail.collector_id) !== seller || detail.currency_id !== 'MXN' || typeof detail.transaction_amount !== 'number' || Math.round(detail.transaction_amount * 100) !== order.total_centavos || String(detail.id) !== paymentId) throw new Error('MP_RESPONSE');
  const status = typeof detail.status === 'string' ? detail.status : 'unknown';
  return { status, orderId: order.id, orderState: order.estado, cents: order.total_centavos, paymentId, multiple: approved.length > 1 };
}
