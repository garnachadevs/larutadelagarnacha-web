// Isolated checks of the real server actions: no network, secrets or database.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createContext, runInContext } from 'node:vm';
import ts from 'typescript';

function load(relative, bindings) {
  const source = readFileSync(new URL('../' + relative, import.meta.url), 'utf8');
  const compiled = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
    reportDiagnostics: true,
  });
  assert.equal(compiled.diagnostics?.filter(d => d.category === ts.DiagnosticCategory.Error).length, 0);
  const exports = {};
  runInContext(compiled.outputText, createContext({ exports, ...bindings }), { filename: relative });
  return exports;
}

const id = '00000000-0000-4000-8000-000000000001';
const other = '00000000-0000-4000-8000-000000000002';
const c = { enroll: 0, verify: 0, discard: 0 };
let authorized = true, aal = 'aal1', claimSub = id, factors = [], failList = false, invalidCode = false;
let approved = false, policyError = false;
const mock = {
  rpc: async () => ({ data: approved, error: policyError ? {} : null }),
  auth: {
    getClaims: async () => ({ data: { claims: { sub: claimSub, aal } }, error: null }),
    mfa: {
      listFactors: async () => ({ data: failList ? null : { all: factors }, error: failList ? {} : null }),
      enroll: async () => {
        c.enroll++;
        return { data: { id, type: 'totp', totp: { uri: 'otpauth://totp/mock', secret: 'NEVER_RETURN' } }, error: null };
      },
      challengeAndVerify: async () => {
        c.verify++;
        return { data: { access_token: 'NEVER_RETURN' }, error: invalidCode ? {} : null };
      },
      unenroll: async () => { c.discard++; return { error: null }; },
    },
  },
};
const reader = load('src/lib/admin-mfa.ts', { require(name) {
  if (name === 'server-only') return {};
  if (name === '@/lib/admin-auth') return { requireAdminIdentity: async () => {
    if (!authorized) throw new Error('NOT_AUTHORIZED');
    return { supabase: mock, user: { id } };
  } };
  throw new Error(name);
} });
const actions = load('src/app/actions/admin-mfa.ts', { require(name) {
  assert.equal(name, '@/lib/admin-mfa'); return reader;
} });
const enroll = () => actions.enrollAdminTotp('es');
const verify = (factor = id, code = '012345') => actions.verifyAdminTotp('es', factor, code);
const discard = (factor = id) => actions.discardPendingAdminTotp('es', factor);
const check = (result, reason) => {
  assert.equal(result.ok, false); assert.equal(result.error, reason);
};
const make = (status, factor = id, type = 'totp') => ({ id: factor, status, factor_type: type });
let n = 0;
authorized = false;
await assert.rejects(enroll(), /NOT_AUTHORIZED/);
await assert.rejects(verify(), /NOT_AUTHORIZED/);
await assert.rejects(discard(), /NOT_AUTHORIZED/);
assert.deepEqual(c, { enroll: 0, verify: 0, discard: 0 }); n += 3;
authorized = true; claimSub = other; check(await enroll(), 'unavailable'); n++;
claimSub = id; failList = true; check(await verify(), 'unavailable'); n++;
failList = false; aal = 'unknown'; check(await enroll(), 'unavailable'); n++;
aal = 'aal1';
const registered = await enroll();
assert.equal(registered.ok, true); assert.equal(registered.uri, 'otpauth://totp/mock');
assert.equal(Object.keys(registered).sort().join(','), 'id,ok,uri'); n++;
factors = [make('unverified')];
check(await enroll(), 'existing'); n++;
check(await verify(other), 'invalid'); n++;
check(await verify(id, '12345'), 'invalid'); n++;
check(await verify(id, 123456), 'invalid'); n++;
invalidCode = true; check(await verify(), 'verificationFailed'); n++;
invalidCode = false; const confirmed = await verify();
assert.equal(confirmed.ok, true); assert.equal(Object.keys(confirmed).join(','), 'ok'); n++;
assert.equal((await discard()).ok, true); n++;
factors = [make('verified')];
check(await enroll(), 'existing'); n++;
check(await discard(), 'invalid'); n++;
assert.equal((await verify()).ok, true); n++;
factors = [make('verified'), make('unverified', other)];
check(await verify(other), 'invalid'); n++;
check(await discard(other), 'invalid'); n++;
factors = [make('unverified')]; aal = 'aal2';
check(await discard(), 'invalid'); n++;
check(await enroll(), 'existing'); n++;
aal = 'aal1'; factors = [make('verified', other, 'phone')];
check(await enroll(), 'existing'); n++;
check(await discard(), 'invalid'); n++;
assert.deepEqual(c, { enroll: 1, verify: 3, discard: 1 });
aal = 'aal2'; factors = [make('verified')];
assert.equal((await reader.readAdminMfa('es')).approvedSession, false); n++;
approved = true;
assert.equal((await reader.readAdminMfa('es')).approvedSession, true); n++;
aal = 'aal1';
assert.equal((await reader.readAdminMfa('es')).approvedSession, false); n++;
policyError = true; assert.equal(await reader.readAdminMfa('es'), null); n++;
policyError = false;
let local = true, signedIn = true, member = true, allowed = false, rpcError = false;
const calls = [];
const client = {
  auth: { getUser: async () => ({ data: { user: signedIn ? { id } : null }, error: null }) },
  rpc: async name => {
    calls.push(name);
    if (name === 'es_administrador_panel_identidad') return { data: member, error: null };
    assert.equal(name, 'es_administrador_panel_mfa');
    return { data: allowed, error: rpcError ? {} : null };
  },
};
const guard = load('src/lib/admin-auth.ts', { require(name) {
  if (name === 'server-only') return {};
  if (name === 'next/navigation') return {
    notFound: () => { throw new Error('NOT_FOUND'); },
    redirect: path => { throw new Error('REDIRECT ' + path); },
  };
  if (name === '@/utils/supabase/server') return { createClient: async () => client };
  if (name === '@/lib/auth-captcha') return { isLocalAuthTest: () => local };
  throw new Error(name);
} });
local = false; await assert.rejects(guard.requireAdminPanel('es'), /NOT_FOUND/); n++;
assert.equal(calls.length, 0);
local = true; signedIn = false;
await assert.rejects(guard.requireAdminPanel('en'), /REDIRECT \/en\/login/); n++;
signedIn = true; member = false;
await assert.rejects(guard.requireAdminPanel('es'), /NOT_FOUND/); n++;
assert.deepEqual(calls, ['es_administrador_panel_identidad']);
member = true; calls.length = 0;
assert.equal((await guard.requireAdminIdentity('es')).user.id, id); n++;
assert.deepEqual(calls, ['es_administrador_panel_identidad']);
await assert.rejects(guard.requireAdminPanel('es'), /REDIRECT \/es\/admin\/seguridad/); n++;
await assert.rejects(guard.requireAdminPanel('en'), /REDIRECT \/en\/admin\/seguridad/); n++;
allowed = true; rpcError = true;
await assert.rejects(guard.requireAdminPanel('es'), /NOT_FOUND/); n++;
rpcError = false;
assert.equal((await guard.requireAdminPanel('es')).user.id, id); n++;
console.log(`OK: ${n} escenarios aislados de configuracion, verificacion y proteccion MFA.`);
