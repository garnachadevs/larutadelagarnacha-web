// Isolated checks: no calls to Supabase or Mercado Pago, no credentials needed.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createContext, runInContext } from 'node:vm';
import ts from 'typescript';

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

const id = '00000000-0000-4000-8000-000000000001';
const owner = '00000000-0000-4000-8000-000000000002';
let order, delivery, lines, preference, payment;
let calls = 0;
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
const fakeFetch = async (raw, options) => {
  calls++;
  const url = new URL(raw);
  let result;
  if (url.pathname === '/users/me') result = { id: 99, tags: ['test_user'] };
  else if (url.pathname === '/checkout/preferences') {
    preference = JSON.parse(options.body);
    result = { collector_id: 99, external_reference: preference.external_reference, init_point: 'https://www.mercadopago.com.mx/checkout/test' };
  } else if (url.pathname === '/v1/payments/search') result = { results: [payment] };
  else if (url.pathname === '/v1/payments/123') result = payment;
  else throw new Error('Unexpected mock URL');
  return { ok: true, json: async () => result };
};
const mp = load('src/lib/mercadopago-demo.ts', {
  require: name => {
    if (name === 'server-only') return {};
    if (name === '@/utils/supabase/server') return { createClient: async () => db };
    throw new Error(`Unexpected import: ${name}`);
  },
  process: { env: { NODE_ENV: 'development', MERCADOPAGO_TEST_MODE: 'true', MERCADOPAGO_ACCESS_TOKEN: 'mock-only', MERCADOPAGO_TEST_SELLER_ID: '99' } },
  fetch: fakeFetch, URL, URLSearchParams, AbortSignal, console,
});
for (const [quant, tours, cost, total] of [[1,0,18000,60000],[3,0,0,126000],[0,1,0,155000],[1,1,18000,215000],[1,1,0,197000]]) {
  lines = [];
  if (quant) lines.push({ id: 'prod', nombre_es: 'Prueba', cantidad: quant, precio_unitario_centavos: 42000, talla: 'M' });
  if (tours) lines.push({ id: 'tour', nombre_es: 'Tour', cantidad: tours, precio_unitario_centavos: 155000, talla: null });
  order = { id, estado: 'reservado', moneda: 'MXN', subtotal_centavos: quant*42000+tours*155000, fecha_expiracion: new Date(Date.now()+600000).toISOString() };
  delivery = { subtotal_pedido_centavos: order.subtotal_centavos, costo_envio_centavos: cost, total_centavos: total };
  await mp.createDemoPreference(id);
  assert.equal(preference.items.reduce((sum, item) => sum + Math.round(item.unit_price*100)*item.quantity, 0), total);
  assert.equal(preference.items.filter(item => item.id.startsWith('shipping-')).length, cost ? 1 : 0);
  assert.equal(preference.external_reference, `lrg-demo-${id}`);
  payment = { id: 123, collector_id: 99, currency_id: 'MXN', external_reference: preference.external_reference, transaction_amount: total/100, status: 'approved' };
  const verified = await mp.inspectDemoPayment(id);
  assert.equal(verified.status, 'approved');
  assert.equal(verified.cents, total);
  payment = { ...payment, transaction_amount: (total-1)/100 };
  assert.equal((await mp.inspectDemoPayment(id)).status, 'not_found');
}
const before = calls;
delivery = null;
await assert.rejects(mp.createDemoPreference(id), /PEDIDO_LEGADO/);
assert.equal(calls, before);
delivery = { subtotal_pedido_centavos: order.subtotal_centavos, costo_envio_centavos: 18000, total_centavos: order.subtotal_centavos };
await assert.rejects(mp.createDemoPreference(id), /ORDER_INVALID/);
assert.equal(calls, before);
console.log('OK: 5 mocked payment scenarios, wrong amounts rejected, legacy and inconsistent orders blocked.');
