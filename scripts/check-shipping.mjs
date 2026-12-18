// Isolated checks: no calls to Supabase or Mercado Pago, no credentials needed.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createContext, runInContext } from 'node:vm';
import ts from 'typescript';
import * as sharedEvidence from '../src/lib/payment-evidence.mjs';
import * as localEnvironment from '../src/lib/local-test-environment.mjs';

function load(relative, bindings = {}) {
  const source = readFileSync(new URL(`../${relative}`, import.meta.url), 'utf8');
  const compiled = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 }, reportDiagnostics: true });
  assert.equal(compiled.diagnostics?.filter(d => d.category === ts.DiagnosticCategory.Error).length, 0);
  const exports = {};
  const context = createContext({ exports, ...bindings });
  runInContext(compiled.outputText, context, { filename: relative });
  return exports;
}
const { estimateShipping, remainingForFreeShipping } = load('src/lib/shipping-display.ts');
const rule = { tarifa_centavos: 18000, umbral_gratis_centavos: 100000, envio_gratis_habilitado: true };
for (const [merch, expected] of [[0,0],[42000,18000],[84000,18000],[99999,18000],[100000,18000],[100001,0],[126000,0]]) {
  assert.equal(estimateShipping(merch, rule), expected);
}
assert.equal(estimateShipping(126000, { ...rule, envio_gratis_habilitado: false }), 18000);
assert.equal(remainingForFreeShipping(100000, rule), 1);
assert.equal(remainingForFreeShipping(84000, rule), 16001);
assert.equal(remainingForFreeShipping(126000, rule), 0);
console.log('OK: 11 checks of shipping estimates and strict threshold.');

// Isolated integration of the payment adapter and the RPC contract.
const id = '00000000-0000-4000-8000-000000000001';
const owner = '00000000-0000-4000-8000-000000000002';
const attemptId = '00000000-0000-4000-8000-000000000003';
const reference = `lrg-pay-${attemptId}`;
const webhookUrl = 'https://test-tunnel.trycloudflare.com/api/webhooks/mercadopago';
let order, delivery, lines, preference, attempt, payments, observed, failPost, sellerTags, env;
let calls = 0, posts = 0, wrongNotificationUrl = false, applicationState = 'sin_aplicar';
const savedId = '00000000-0000-4000-8000-000000000004';
let gate, gateCalls, confirmationCalls, confirmationOutcome, searchOverride, confirmError;
function reset(quant, tours, cost, total) {
  lines = [];
  if (quant) lines.push({ id: 'prod', nombre_es: 'Prueba', cantidad: quant, precio_unitario_centavos: 42000, talla: 'M' });
  if (tours) lines.push({ id: 'tour', nombre_es: 'Tour', cantidad: tours, precio_unitario_centavos: 155000, talla: null });
  order = { id, estado: 'reservado', moneda: 'MXN', subtotal_centavos: quant*42000+tours*155000, fecha_expiracion: new Date(Date.now()+600000).toISOString() };
  delivery = { subtotal_pedido_centavos: order.subtotal_centavos, costo_envio_centavos: cost, total_centavos: total };
  preference = null; attempt = null; payments = []; observed = new Map(); failPost = false; sellerTags = ['test_user'];
  env = { NODE_ENV: 'development', NEXT_PUBLIC_SUPABASE_URL: 'http://127.0.0.1:54321', MERCADOPAGO_TEST_MODE: 'true', MERCADOPAGO_ACCESS_TOKEN: 'mock-only', MERCADOPAGO_TEST_SELLER_ID: '99', MERCADOPAGO_TEST_BUYER_ID: '88', MERCADOPAGO_WEBHOOK_URL: webhookUrl };
  calls = 0; posts = 0; wrongNotificationUrl = false; applicationState = 'sin_aplicar';
  gate = null; gateCalls = 0; confirmationCalls = 0; confirmationOutcome = null; searchOverride = null; confirmError = false;
}
const db = {
  auth: { getUser: async () => ({ data: { user: { id: owner } }, error: null }) },
  from(table) {
    const builder = {
      select() { return builder; }, eq() { return builder; },
      async maybeSingle() { return { data: table === 'pedidos' ? order : delivery, error: null }; },
      async order() { return { data: lines, error: null }; },
    };
    return builder;
  },
};
const admin = {
  from(table) {
    let exclude = false;
    const builder = {
      select() { return builder; }, eq() { return builder; }, order() { return builder; },
      not() { exclude = true; return builder; },
      async maybeSingle() { assert.equal(table, 'intentos_pago'); return { data: attempt, error: null }; },
      async limit(n) { assert.equal(table, 'pagos'); return { data: [...observed.values()].filter(p => !exclude || !['rejected','cancelled'].includes(p.estado_proveedor)).slice(0,n), error: null }; },
    }; return builder;
  },
  rpc(name, a) {
    if (name === 'ventana_confirmacion_automatica_prueba') {
      return { abortSignal: async signal => { assert.ok(signal instanceof AbortSignal); gateCalls++; return { data: gate, error: null }; } };
    }
    if (name === 'confirmar_venta_automatica_prueba') {
      return { abortSignal: async signal => {
        assert.ok(signal instanceof AbortSignal); confirmationCalls++;
        assert.equal(a.p_pago_id, savedId); assert.equal(a.p_version, observed.get('123').fecha_actualizacion_proveedor);
        if (confirmError) return { data: null, error: { message: 'simulated' } };
        if (confirmationOutcome) return { data: confirmationOutcome, error: null };
        const result = order.estado === 'confirmado_prueba' ? 'ya_confirmado' : 'confirmado_prueba';
        order.estado = 'confirmado_prueba'; applicationState = 'aplicado_prueba';
        return { data: result, error: null };
      } };
    }
    return admin.recordRpc(name, a);
  },
  async recordRpc(name, a) {
    if (name === 'iniciar_intento_pago') {
      assert.equal(a.p_usuario_id, owner); assert.equal(a.p_pedido_id, id); assert.equal(a.p_cuenta, '99');
      if (attempt) return { data: { ...attempt, crear: false }, error: null };
      attempt = { id: attemptId, referencia_externa: reference, monto_esperado_centavos: delivery.total_centavos, moneda: 'MXN', estado_preferencia: 'creando', id_preferencia: null, fecha_expiracion: order.fecha_expiracion, id_cuenta_proveedor: '99', modo: 'prueba' };
      return { data: { ...attempt, crear: true }, error: null };
    }
    if (name === 'registrar_preferencia_pago') {
      assert.equal(a.p_intento_id, attemptId); attempt.estado_preferencia = a.p_estado; attempt.id_preferencia = a.p_preferencia;
      return { data: a.p_estado, error: null };
    }
    if (name === 'registrar_pago_con_evidencia_prueba') {
      assert.equal(a.p_vendedor_verificado, '99'); assert.ok(['consulta','webhook'].includes(a.p_origen));
      assert.ok(a.p_comprador_observado === null || typeof a.p_comprador_observado === 'string');
      assert.equal(a.p_referencia, reference); assert.equal(typeof a.p_actualizado, 'string');
      const prev = observed.get(a.p_id_pago);
      if (!prev || Date.parse(a.p_actualizado) >= Date.parse(prev.updated)) observed.set(a.p_id_pago, { id_pago_proveedor: a.p_id_pago, estado_proveedor: a.p_estado, monto_observado_centavos: a.p_monto, moneda_observada: a.p_moneda, id_cuenta_observada: a.p_cuenta, live_mode_proveedor: a.p_live_mode, updated: a.p_actualizado, fecha_actualizacion_proveedor: a.p_actualizado });
      const row = observed.get(a.p_id_pago);
      return { data: { id: savedId, estado_aplicacion: applicationState, evidencia: a.p_comprador_observado === '88' && a.p_cuenta === '99' && a.p_moneda === 'MXN' && a.p_monto === attempt.monto_esperado_centavos && typeof a.p_live_mode === 'boolean' && a.p_estado === 'approved' && a.p_detalle === 'accredited' ? 'registrada' : 'revision', resultado: !prev ? 'nuevo' : Date.parse(a.p_actualizado) < Date.parse(prev.updated) ? 'antiguo' : Date.parse(a.p_actualizado) === Date.parse(prev.updated) ? 'duplicado' : 'actualizado', importe_coincide: row.monto_observado_centavos === attempt.monto_esperado_centavos, moneda_coincide: row.moneda_observada === 'MXN', cuenta_coincide: row.id_cuenta_observada === '99' }, error: null };
    }
    throw new Error(`Unexpected RPC ${name}`);
  },
};
const fakeFetch = async (raw, options) => {
  calls++;
  const url = new URL(raw);
  let result;
  if (url.pathname === '/users/me') result = { id: 99, country_id: 'MX', tags: sellerTags };
  else if (url.pathname === '/checkout/preferences' && options.method === 'POST') {
    posts++; if (failPost) throw new Error('simulated timeout');
    const body = JSON.parse(options.body);
    preference = { ...body, id: '99-test-id', collector_id: 99, init_point: 'https://www.mercadopago.com.mx/checkout/test', items: body.items.map(i => ({ ...i, unit_price: i.unit_price.toFixed(2) })) };
    if (wrongNotificationUrl) preference.notification_url = null;
    result = preference;
  } else if (url.pathname === '/checkout/preferences/99-test-id') result = preference;
  else if (url.pathname === '/v1/payments/search') {
    assert.equal(url.searchParams.get('external_reference'), reference);
    result = searchOverride ?? { results: payments, paging: { total: payments.length } };
  } else if (/^\/v1\/payments\/\d+$/.test(url.pathname)) result = payments.find(p => String(p.id) === url.pathname.split('/').at(-1));
  else throw new Error('Unexpected mock URL');
  return { ok: true, json: async () => result };
};
const mp = load('src/lib/mercadopago-demo.ts', {
  require: name => {
    if (name === 'server-only') return {};
    if (name === './payment-evidence.mjs') return sharedEvidence;
    if (name === './local-test-environment.mjs') return localEnvironment;
    if (name === '@/utils/supabase/server') return { createClient: async () => db };
    if (name === '@/utils/supabase/commerce-client') return { createCommerceClient: () => admin };
    throw new Error(`Unexpected import: ${name}`);
  },
  process: { get env() { return env; } }, fetch: fakeFetch, URL, URLSearchParams, AbortSignal, console,
});
const payment = (total, extra = {}) => ({ id: 123, collector_id: 99, payer: { id: '88' }, currency_id: 'MXN', external_reference: reference, transaction_amount: total/100, status: 'approved', status_detail: 'accredited', live_mode: false, date_last_updated: '2026-12-11T04:00:00.000Z', date_approved: '2026-12-11T04:00:00.000Z', ...extra });
for (const [quant, tours, cost, total] of [[1,0,18000,60000],[3,0,0,126000],[0,1,0,155000],[1,1,18000,215000],[1,1,0,197000]]) {
  reset(quant,tours,cost,total);
  await mp.createDemoPreference(id);
  assert.equal(preference.items.reduce((sum, item) => sum + Math.round(Number(item.unit_price)*100)*item.quantity, 0), total);
  assert.equal(preference.items.filter(item => item.id.startsWith('shipping-')).length, cost ? 1 : 0);
  assert.equal(preference.external_reference, reference);
  assert.equal(preference.notification_url, webhookUrl);
  assert.equal(attempt.estado_preferencia, 'lista');
  await mp.createDemoPreference(id); assert.equal(posts, 1);
  payments = [payment(total)];
  const verified = await mp.inspectDemoPayment(id);
  assert.equal(verified.status, 'approved'); assert.equal(verified.cents, total); assert.equal(observed.size,1);
  await mp.inspectDemoPayment(id); assert.equal(observed.size,1);
  await assert.rejects(mp.createDemoPreference(id), /PAYMENT_ALREADY_OBSERVED/);
  order.estado = 'expirado';
  assert.equal((await mp.inspectDemoPayment(id)).orderState, 'expirado');
}
console.log('OK: 5 checkout totals, preference reuse, payment observation and late lookup.');
reset(1,0,18000,60000);
await mp.createDemoPreference(id); payments = [payment(59999)];
await assert.rejects(mp.inspectDemoPayment(id), /PAYMENT_DISCREPANCY/); assert.equal(observed.size,1);
reset(1,0,18000,60000);
await mp.createDemoPreference(id); payments = [payment(60000,{live_mode:true})];
assert.equal((await mp.inspectDemoPayment(id)).status,'approved'); assert.equal(observed.size,1); assert.equal(observed.get('123').live_mode_proveedor,true);
reset(1,0,18000,60000);
await mp.createDemoPreference(id); payments = [payment(60000,{id:123}),payment(60000,{id:124})];
assert.equal((await mp.inspectDemoPayment(id)).multiple,true); assert.equal(observed.size,2);
reset(1,0,18000,60000);
failPost = true; await assert.rejects(mp.createDemoPreference(id), /PREFERENCIA_INCIERTA/);
assert.equal(attempt.estado_preferencia, 'incierta'); failPost=false;
await assert.rejects(mp.createDemoPreference(id), /PREFERENCIA_INCIERTA/); assert.equal(posts,1);
reset(1,0,18000,60000);
const parallel = await Promise.allSettled([mp.createDemoPreference(id),mp.createDemoPreference(id)]);
assert.equal(posts,1); assert.ok(parallel.some(p => p.status==='fulfilled'));
reset(1,0,18000,60000); sellerTags=[];
await assert.rejects(mp.createDemoPreference(id), /MP_SELLER_NOT_TEST/); assert.equal(posts,0);
reset(1,0,18000,60000); env.NODE_ENV='production';
await assert.rejects(mp.createDemoPreference(id), /DISABLED/); assert.equal(calls,0);
reset(1,0,18000,60000); delivery=null;
await assert.rejects(mp.createDemoPreference(id), /PEDIDO_LEGADO/); assert.equal(calls,0);
reset(1,0,18000,60000); delivery.total_centavos=42000;
await assert.rejects(mp.createDemoPreference(id), /ORDER_INVALID/); assert.equal(calls,0);
reset(1,0,18000,60000); order=null;
await assert.rejects(mp.createDemoPreference(id), /NOT_FOUND/); assert.equal(calls,0);
console.log('OK: 10 additional mocked scenarios (discrepancies, multiple approvals, uncertainty, concurrency, environment, legacy, inconsistent and missing orders).');

// Only the explicitly authorized test buyer is accepted, irrespective of live_mode.
for (const extra of [{payer:{id:'77'},live_mode:true},{payer:{id:'77'},live_mode:false},{payer:null},{payer:{}},{live_mode:null},{collector_id:77},{currency_id:'USD'}]) {
  reset(1,0,18000,60000); await mp.createDemoPreference(id); payments=[payment(60000,extra)];
  await assert.rejects(mp.inspectDemoPayment(id), /PAYMENT_DISCREPANCY/); assert.equal(observed.size,1);
}
reset(1,0,18000,60000); delete env.MERCADOPAGO_TEST_BUYER_ID;
await assert.rejects(mp.createDemoPreference(id), /MP_CONFIG/); assert.equal(calls,0);
reset(1,0,18000,60000); env.MERCADOPAGO_TEST_BUYER_ID='99';
await assert.rejects(mp.createDemoPreference(id), /MP_CONFIG/); assert.equal(calls,0);
reset(1,0,18000,60000); await mp.createDemoPreference(id); payments=[payment(60000)]; await mp.inspectDemoPayment(id);
payments=[payment(60000,{date_last_updated:'2026-12-11T03:00:00.000Z'})];
await assert.rejects(mp.inspectDemoPayment(id), /PAYMENT_DISCREPANCY/);
console.log('OK: 10 additional test-account and stale-response checks.');

// Receptor real y firma real; API y RPC simulados, sin llamadas externas.
const crypto = await import('node:crypto');
const sig = load('src/lib/mercadopago-webhook-signature.ts', {
  require: name => { assert.equal(name, 'node:crypto'); return crypto; }, Buffer,
});
const secret = 'local-test-secret';
const now = Date.now();
const path = 'http://localhost/api/webhooks/mercadopago?data.id=123&type=payment';
const reqId = 'test-request-1';
function signed(ts = String(Math.floor(now / 1000)), id = '123', requestId = reqId) {
  const hash = crypto.createHmac('sha256', secret).update(`id:${id};request-id:${requestId};ts:${ts};`).digest('hex');
  return new Headers({ 'x-signature': `ts=${ts},v1=${hash}`, 'x-request-id': requestId });
}
assert.equal(sig.verifyWebhookSignature(new URL(path), signed(), secret, now), '123');
assert.equal(sig.verifyWebhookSignature(new URL(path), signed(String(now)), secret, now), '123');
for (const [url, headers, key] of [
  [path, new Headers(), secret], [path, signed(), 'wrong-secret'],
  [path.replace('123','124'), signed(), secret], [path+'&data.id=123', signed(), secret],
  [path.replace('payment','merchant_order'), signed(), secret],
  [path, signed(String(Math.floor((now-660000)/1000))), secret],
  [path, signed(String(Math.floor((now+660000)/1000))), secret],
  [path, new Headers({'x-signature': signed().get('x-signature')+',ts=123','x-request-id':reqId}), secret],
  [path, new Headers({'x-signature':signed().get('x-signature'),'x-request-id':'different'}), secret],
]) assert.equal(sig.verifyWebhookSignature(new URL(url), headers, key, now), null);
console.log('OK: 11 webhook signature checks (seconds, milliseconds and rejected tampering).');
const logs = [];
const route = load('src/app/api/webhooks/mercadopago/route.ts', {
  require: name => name === '@/lib/local-test-environment.mjs' ? localEnvironment : name === '@/lib/mercadopago-webhook-signature' ? sig : name === '@/lib/mercadopago-demo' ? mp : (()=>{throw new Error(name)})(),
  process: { get env() { return env; } }, URL, Response,
  console: { info: (...a)=>logs.push(a.at(-1)), warn: (...a)=>logs.push(a.at(-1)) },
});
const post = (headers = signed(), url = path) => route.POST(new Request(url, { method: 'POST', headers, body: '{"data":{"id":"999"}}' }));
for (const target of [undefined, 'https://example.invalid', 'http://127.0.0.1:54321/extra', 'http://localhost:54321']) {
  reset(1,0,18000,60000);
  env.NEXT_PUBLIC_SUPABASE_URL = target;
  env.MERCADOPAGO_WEBHOOK_SECRET = secret;
  await assert.rejects(mp.createDemoPreference(id), /DISABLED/);
  await assert.rejects(mp.inspectDemoPayment(id), /DISABLED/);
  await assert.rejects(mp.observeDemoWebhook('123'), /DISABLED/);
  assert.equal((await post()).status, 503);
  assert.equal(calls, 0); assert.equal(posts, 0); assert.equal(attempt, null);
}
console.log('OK: 16 entrypoint checks reject non-local targets before provider calls.');

// Server actions must reject remote/disabled environments before reading authentication.
let forbiddenClientCalls = 0;
const forbiddenClient = () => { forbiddenClientCalls++; throw new Error('Unexpected Supabase call'); };
const orderActions = load('src/app/actions/orders.ts', {
  require: name => {
    if (name === '@/lib/local-test-environment.mjs') return localEnvironment;
    if (name === '@/utils/supabase/server') return { createClient: forbiddenClient };
    if (name === '@/utils/supabase/commerce-client') return { createCommerceClient: forbiddenClient };
    throw new Error(name);
  },
  process: { get env() { return env; } },
});
for (const overrides of [
  { NEXT_PUBLIC_SUPABASE_URL: 'https://example.invalid' },
  { NEXT_PUBLIC_SUPABASE_URL: undefined },
  { NODE_ENV: 'production' },
  { NODE_ENV: undefined },
]) {
  reset(1,0,18000,60000);
  Object.assign(env, overrides);
  const reserved = await orderActions.reserveOrder(id, [], {});
  const cancelled = await orderActions.cancelOrder(id);
  assert.equal(reserved.ok, false); assert.equal(reserved.code, 'DISABLED');
  assert.equal(cancelled.ok, false); assert.equal(cancelled.code, 'DISABLED');
}
assert.equal(forbiddenClientCalls, 0);
console.log('OK: 8 reserve/cancel checks reject unsafe environments before Supabase access.');
reset(1,0,18000,60000); await mp.createDemoPreference(id);
env.MERCADOPAGO_WEBHOOK_SECRET=secret;
payments=[payment(60000,{live_mode:true})];
order.estado='expirado';
const before=calls; assert.equal((await post(new Headers())).status,401); assert.equal(calls,before);
assert.equal((await post()).status,200); assert.equal(logs.at(-1),'registrado'); assert.equal(observed.size,1);
assert.equal((await post()).status,200); assert.equal(observed.size,1);
assert.equal(order.estado,'expirado');
payments=[payment(60000,{payer:{id:'77'},live_mode:true})];
assert.equal((await post()).status,200); assert.equal(logs.at(-1),'revision');
payments=[payment(59999,{date_last_updated:'2026-12-11T04:01:00Z'})];
assert.equal((await post()).status,200); assert.equal(logs.at(-1),'revision');
payments=[payment(60000,{external_reference:'lrg-demo-legacy'})];
assert.equal((await post()).status,200); assert.equal(logs.at(-1),'ignorado');
payments=[payment(60000)]; attempt=null;
assert.equal((await post()).status,200); assert.equal(logs.at(-1),'ignorado');
sellerTags=[]; assert.equal((await post()).status,503);
env.NODE_ENV='production'; const beforeDisabled=calls; assert.equal((await post()).status,503); assert.equal(calls,beforeDisabled);
env.NODE_ENV='development'; delete env.MERCADOPAGO_WEBHOOK_SECRET; assert.equal((await post()).status,503);
console.log('OK: 10 webhook handler scenarios (registration, replay, discrepancies, unknown references and disabled mode).');

// La URL se valida antes de reservar un intento o llamar al proveedor.
for (const invalidUrl of [undefined, 'http://test-tunnel.trycloudflare.com/api/webhooks/mercadopago', 'https://localhost/api/webhooks/mercadopago', 'https://test-tunnel.trycloudflare.com.evil.example/api/webhooks/mercadopago', webhookUrl + '?secret=x', webhookUrl.replace('/mercadopago','/otro')]) {
  reset(1,0,18000,60000); env.MERCADOPAGO_WEBHOOK_URL = invalidUrl;
  await assert.rejects(mp.createDemoPreference(id), /MP_CONFIG/);
  assert.equal(calls,0); assert.equal(attempt,null);
}
reset(1,0,18000,60000); wrongNotificationUrl = true;
await assert.rejects(mp.createDemoPreference(id), /PREFERENCIA_INCIERTA/);
assert.equal(attempt.estado_preferencia,'incierta'); assert.equal(posts,1);
await assert.rejects(mp.createDemoPreference(id), /PREFERENCIA_INCIERTA/); assert.equal(posts,1);
reset(1,0,18000,60000); await mp.createDemoPreference(id); payments=[payment(60000)];
delete env.MERCADOPAGO_WEBHOOK_URL;
assert.equal((await mp.inspectDemoPayment(id)).status,'approved');
console.log('OK: 8 notification URL scenarios (validation, uncertain response, independent verification).');

// Estado historico aplicado: no se crea otra preferencia ni se invoca confirmacion.
reset(1,0,18000,60000); await mp.createDemoPreference(id);
env.MERCADOPAGO_WEBHOOK_SECRET=secret;
payments=[payment(60000)]; await mp.inspectDemoPayment(id);
order.estado='confirmado_prueba'; applicationState='aplicado_prueba';
assert.equal((await mp.inspectDemoPayment(id)).orderState,'confirmado_prueba');
assert.equal((await mp.inspectDemoPayment(id)).status,'approved');
assert.equal((await post()).status,200); assert.equal(logs.at(-1),'registrado');
assert.equal(observed.size,1); assert.equal(posts,1);
await assert.rejects(mp.createDemoPreference(id), /RESERVA_VENCIDA/); assert.equal(posts,1);
payments=[payment(60000,{status:'refunded',status_detail:'refunded',date_last_updated:'2026-12-11T04:02:00Z'})];
assert.equal((await post()).status,200); assert.equal(logs.at(-1),'revision');
await assert.rejects(mp.inspectDemoPayment(id),/PAYMENT_DISCREPANCY/);
assert.equal(observed.get('123').estado_proveedor,'refunded'); assert.equal(order.estado,'confirmado_prueba');
applicationState='desconocido'; assert.equal((await post()).status,503);
console.log('OK: 7 escenarios de compatibilidad con ventas de prueba aplicadas (consulta, webhook, nueva preferencia, reembolso y estado desconocido).');


// Confirmacion opt-in web: simula RPC, no inventario real ni red.
async function setupWeb() {
  reset(1,0,18000,60000); await mp.createDemoPreference(id);
  env.MERCADOPAGO_WEBHOOK_SECRET=secret;
  env.MERCADOPAGO_AUTO_CONFIRM_WEB_TEST='true';
  gate={desde:new Date(Date.now()-60000).toISOString(),hasta:new Date(Date.now()+600000).toISOString()};
  payments=[payment(60000)];
}
await setupWeb(); delete env.MERCADOPAGO_AUTO_CONFIRM_WEB_TEST;
assert.equal(await mp.observeDemoWebhook('123'),'registrado'); assert.equal(gateCalls,0); assert.equal(confirmationCalls,0);
await setupWeb(); gate=null;
assert.equal(await mp.observeDemoWebhook('123'),'registrado'); assert.equal(gateCalls,1); assert.equal(confirmationCalls,0);
await setupWeb(); assert.equal((await post(new Headers())).status,401); assert.equal(confirmationCalls,0); assert.equal(observed.size,0);
await setupWeb(); assert.equal(await mp.observeDemoWebhook('123'),'confirmado_prueba'); assert.equal(confirmationCalls,1);
assert.equal(await mp.observeDemoWebhook('123'),'ya_confirmado'); assert.equal(confirmationCalls,2); assert.equal(observed.size,1);
await setupWeb(); assert.equal((await mp.inspectDemoPayment(id)).orderState,'confirmado_prueba'); assert.equal(confirmationCalls,1);
await setupWeb(); delete env.MERCADOPAGO_AUTO_CONFIRM_WEB_TEST;
assert.equal((await mp.inspectDemoPayment(id)).orderState,'reservado'); assert.equal(gateCalls,0);
await setupWeb(); payments=[payment(60000,{status:'pending',status_detail:'pending_contingency'})];
assert.equal(await mp.observeDemoWebhook('123'),'registrado'); assert.equal(confirmationCalls,0);
await setupWeb(); payments=[payment(60000,{payer:{id:'77'}})];
assert.equal(await mp.observeDemoWebhook('123'),'revision'); assert.equal(confirmationCalls,0);
await setupWeb(); payments.push(payment(60000,{id:124,status:'pending'}));
assert.equal(await mp.observeDemoWebhook('123'),'revision'); assert.equal(confirmationCalls,0);
await setupWeb(); payments.push(payment(60000,{id:124}));
assert.equal((await mp.inspectDemoPayment(id)).multiple,true); assert.equal(confirmationCalls,0);
await setupWeb(); searchOverride={paging:{total:0},results:[]};
assert.equal(await mp.observeDemoWebhook('123'),'revision'); assert.equal(confirmationCalls,0);
await setupWeb(); searchOverride={paging:{total:2},results:payments};
assert.equal(await mp.observeDemoWebhook('123'),'revision'); assert.equal(confirmationCalls,0);
await setupWeb(); searchOverride={paging:{total:1},results:[payment(60000,{date_last_updated:'2026-12-11T04:01:00Z'})]};
assert.equal(await mp.observeDemoWebhook('123'),'revision'); assert.equal(confirmationCalls,0);
await setupWeb(); confirmationOutcome='revision_no_autorizado';
assert.equal(await mp.observeDemoWebhook('123'),'revision'); assert.equal(confirmationCalls,1); assert.equal(order.estado,'reservado');
await setupWeb(); confirmError=true;
assert.equal((await post()).status,200); assert.equal(observed.size,1); assert.equal(confirmationCalls,1); assert.equal(order.estado,'reservado');
await setupWeb(); env.NODE_ENV='production';
await assert.rejects(mp.observeDemoWebhook('123'),/DISABLED/); assert.equal(confirmationCalls,0);
await setupWeb(); assert.equal((await post()).status,200); assert.equal(logs.at(-1),'confirmado_prueba'); assert.equal(confirmationCalls,1);
await setupWeb(); gate=null;
assert.equal((await mp.inspectDemoPayment(id)).orderState,'reservado'); assert.equal(gateCalls,1); assert.equal(confirmationCalls,0);
console.log('OK: 18/18 escenarios adicionales de confirmacion web de prueba.');
