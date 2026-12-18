import assert from 'node:assert/strict';
import { isLocalTestEnvironment, isLocalTestPayments } from '../src/lib/local-test-environment.mjs';
import { readConfig } from './reconciliation-core.mjs';
const local = { NODE_ENV: 'development', NEXT_PUBLIC_SUPABASE_URL: 'http://127.0.0.1:54321',
  MERCADOPAGO_TEST_MODE: 'true', MERCADOPAGO_TEST_SELLER_ID: '99',
  MERCADOPAGO_TEST_BUYER_ID: '88', MERCADOPAGO_ACCESS_TOKEN: 'fake-only' };
let scenarios = 0;
for (const url of [local.NEXT_PUBLIC_SUPABASE_URL, local.NEXT_PUBLIC_SUPABASE_URL + '/']) {
  const env = { ...local, NEXT_PUBLIC_SUPABASE_URL: url };
  assert.equal(isLocalTestEnvironment(env), true);
  assert.equal(isLocalTestPayments(env), true);
  assert.deepEqual(readConfig(env), { seller: '99', buyer: '88', token: 'fake-only' });
  scenarios++;
}
for (const url of [undefined, '', 'https://example.invalid', 'http://localhost:54321',
  'http://127.0.0.1:54322', 'https://127.0.0.1:54321', 'http://127.0.0.1:54321/extra',
  'http://127.0.0.1:54321/?x=1', 'http://127.0.0.1:54321/#x',
  'http://127.0.0.1:54321@remote.invalid', 'http://127.0.0.1:54321.evil.invalid',
  ' http://127.0.0.1:54321', 'http://[::1]:54321']) {
  const env = { ...local, NEXT_PUBLIC_SUPABASE_URL: url };
  assert.equal(isLocalTestEnvironment(env), false);
  assert.equal(isLocalTestPayments(env), false);
  assert.throws(() => readConfig(env), /TEST_CONFIG/);
  scenarios++;
}
for (const nodeEnv of [undefined, '', 'test', 'production']) {
  const env = { ...local, NODE_ENV: nodeEnv };
  assert.equal(isLocalTestEnvironment(env), false);
  assert.equal(isLocalTestPayments(env), false);
  assert.throws(() => readConfig(env), /TEST_CONFIG/);
  scenarios++;
}
for (const flag of [undefined, '', 'false', 'TRUE', '1']) {
  const env = { ...local, MERCADOPAGO_TEST_MODE: flag };
  assert.equal(isLocalTestEnvironment(env), true);
  assert.equal(isLocalTestPayments(env), false);
  assert.throws(() => readConfig(env), /TEST_CONFIG/);
  scenarios++;
}
console.log(`OK: ${scenarios} escenarios de aislamiento local y conciliacion.`);
