// Local, destructive only to a freshly generated QA identity.
// No CLI option accepts an existing account, URL, token or secret.
import { execFileSync } from 'node:child_process';
import { createHmac, randomBytes, randomUUID } from 'node:crypto';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { existsSync, readFileSync } from 'node:fs';
import { createClient } from '@supabase/supabase-js';

const LOCAL = 'http://127.0.0.1:54321';
const CONTAINER = 'supabase_db_lrg-supabase-local';
const ROOT = join(homedir(), 'workspace', 'lrg-supabase-local');
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const ensure = (condition, label) => { if (!condition) throw new Error(label); };
const ok = label => console.log('OK: ' + label);
const checked = (reply, label) => { ensure(!reply.error, label); return reply.data; };
const command = (file, args, extra = {}) => execFileSync(file, args, {
  encoding: 'utf8', timeout: 60_000, stdio: ['ignore', 'pipe', 'pipe'], ...extra,
});
let stage = 'inicio';
let userId = null;
let admin = null;
let email = null;
let finished = false;

function docker(args) {
  return command('docker', ['--context', 'default', ...args]);
}
function sql(query) {
  return docker(['exec', CONTAINER, 'psql', '-X', '-Atq', '-U', 'postgres',
    '-d', 'postgres', '-v', 'ON_ERROR_STOP=1', '-c',
    "SET statement_timeout='15s'; SET lock_timeout='5s'; " + query]).trim();
}
function target() {
  ensure(UUID.test(userId ?? '') && /^mfa-recovery-qa-[0-9a-f]{32}@example\.com$/.test(email ?? ''), 'identidad QA invalida');
  return `SELECT id FROM auth.users WHERE id='${userId}'::uuid AND email='${email}'`;
}
function proofOfTarget() {
  ensure(sql(target()) === userId, 'la identidad QA no coincide en Docker y Auth');
}
function totp(secret, epoch = Date.now(), digits = 6) {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  let accumulator = 0, bits = 0;
  const bytes = [];
  for (const ch of secret.toUpperCase().replace(/=+$/, '')) {
    const index = alphabet.indexOf(ch);
    ensure(index >= 0, 'secreto TOTP no valido');
    accumulator = (accumulator << 5) | index;
    bits += 5;
    if (bits >= 8) { bits -= 8; bytes.push((accumulator >> bits) & 255); }
  }
  const counter = Buffer.alloc(8);
  counter.writeBigUInt64BE(BigInt(Math.floor(epoch / 30_000)));
  const hash = createHmac('sha1', Buffer.from(bytes)).update(counter).digest();
  const offset = hash[hash.length - 1] & 15;
  return String((hash.readUInt32BE(offset) & 0x7fffffff) % 10 ** digits).padStart(digits, '0');
}
function password() { return randomBytes(32).toString('base64url') + 'aA9!'; }

function client(key) {
  return createClient(LOCAL, key, {
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
  });
}
async function rpc(publicKey, token, name, args = {}) {
  const response = await fetch(LOCAL + '/rest/v1/rpc/' + name, {
    method: 'POST', redirect: 'error', signal: AbortSignal.timeout(15_000),
    headers: { apikey: publicKey, Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' },
    body: JSON.stringify(args),
  });
  return { status: response.status, data: await response.json() };
}
async function checkAccess(key, token, allowed, allowExpired = false) {
  const permission = await rpc(key, token, 'es_administrador_panel');
  const summary = await rpc(key, token, 'obtener_resumen_admin');
  const write = await rpc(key, token, 'guardar_envio_admin', {
    p_pedido: null, p_estado: 'preparacion', p_paqueteria: null, p_guia: null, p_version: 0,
  });
  if (allowed) {
    ensure(permission.status === 200 && permission.data === true, 'permiso aprobado rechazado');
    ensure(summary.status === 200 && Array.isArray(summary.data), 'lectura aprobada rechazada');
    ensure(write.data?.code === '22023', 'escritura no llego a validacion de entrada');
  } else {
    ensure((permission.status === 200 && permission.data === false) ||
      (allowExpired && [401, 403].includes(permission.status)), 'permiso indebido');
    for (const result of [summary, write]) {
      ensure((result.status === 403 && result.data?.code === '42501') ||
        (allowExpired && [401, 403].includes(result.status)), 'operacion administrativa indebida');
    }
  }
}
async function login(key, pass) {
  const c = client(key);
  const data = checked(await c.auth.signInWithPassword({ email, password: pass }), 'inicio de sesion QA');
  ensure(data.user?.id === userId && data.session?.access_token, 'sesion QA invalida');
  return { c, session: data.session };
}
async function enroll(c) {
  const factor = checked(await c.auth.mfa.enroll({ factorType: 'totp', friendlyName: 'LRG Recovery QA' }), 'registro TOTP QA');
  ensure(factor.type === 'totp' && UUID.test(factor.id) && typeof factor.totp?.secret === 'string', 'respuesta de registro invalida');
  const remaining = 30_000 - Date.now() % 30_000;
  if (remaining < 4000) await new Promise(resolve => setTimeout(resolve, remaining + 500));
  checked(await c.auth.mfa.challengeAndVerify({ factorId: factor.id, code: totp(factor.totp.secret) }), 'verificacion TOTP QA');
  const session = checked(await c.auth.getSession(), 'lectura de sesion QA').session;
  ensure(session?.user.id === userId && session.access_token, 'sesion AAL2 QA ausente');
  return { factorId: factor.id, session };
}
function approve(factor) {
  proofOfTarget();
  ensure(UUID.test(factor), 'factor invalido');
  const inserted = sql(`INSERT INTO public.administradores_factores_mfa(factor_id,usuario_id)
    SELECT f.id,f.user_id FROM auth.mfa_factors f
    JOIN public.administradores_panel a ON a.usuario_id=f.user_id AND a.activo
    WHERE f.id='${factor}'::uuid AND f.user_id IN (${target()})
      AND f.factor_type='totp' AND f.status='verified'
      AND NOT EXISTS (SELECT 1 FROM public.administradores_factores_mfa m
          WHERE m.usuario_id=f.user_id AND m.fecha_revocacion IS NULL)
      AND EXISTS (SELECT 1 FROM auth.sessions s WHERE s.user_id=f.user_id
          AND s.factor_id=f.id AND s.aal='aal2'
          AND (s.not_after IS NULL OR s.not_after>statement_timestamp()))
    RETURNING factor_id;`);
  ensure(inserted === factor, 'aprobacion explicita no realizada');
}

const regressionTests = [
  'test_admin_access.sql',
  'test_admin_product_listing.sql',
  'test_admin_product_write.sql',
  'test_admin_product_variant_write.sql',
  'test_admin_inventory_movements.sql',
  'test_admin_product_publication.sql',
  'test_admin_product_archive.sql',
  'test_admin_session_edit.sql',
  'test_admin_session_sales.sql',
  'test_admin_session_cancel.sql',
  'test_admin_tour_staff.sql',
  'test_admin_order_listing.sql',
  'test_admin_order_detail.sql',
  'test_admin_payment_listing.sql',
  'test_admin_shipping.sql',
  'test_admin_attendance.sql',
];
function regressions() {
  proofOfTarget();
  let passed = 0;
  for (const name of regressionTests) {
    stage = 'regresion ' + name;
    console.log('=== ' + name + ' ===');
    const input = readFileSync(new URL('../supabase/tests/' + name, import.meta.url), 'utf8');
    try {
      const output = command('docker', ['--context', 'default', 'exec', '-i', CONTAINER,
        'psql', '-X', '-q', '-P', 'pager=off', '-U', 'postgres', '-d', 'postgres',
        '-v', 'ON_ERROR_STOP=1', '-v', 'qa_admin_id=' + userId], {
        input, stdio: ['pipe', 'pipe', 'pipe'], timeout: 120_000,
      });
      // The old tests intentionally suppress fixture credentials using gset.
      // Only surface explicit test notices, not result tables or SQL context.
      for (const line of output.split('\n')) if (line.startsWith('OK:')) console.log(line);
      ok(name);
      passed++;
    } catch (err) {
      for (const line of String(err.stderr ?? '').split('\n')) {
        if (line.includes('ERROR:') || line.includes('NOTICE:')) console.error(line);
      }
      throw new Error('regresion no superada');
    }
  }
  ok(passed + '/' + regressionTests.length + ' pruebas administrativas SQL');
}

try {
  stage = 'verificacion local';
  ensure(process.argv.length === 2 || (process.argv.length === 3 && ['--run', '--regression', '--storage-regression'].includes(process.argv[2])), 'usar sin argumentos, --run, --regression o --storage-regression');
  ensure(existsSync(join(ROOT, 'supabase', 'config.jsonc')), 'laboratorio local ausente');
  ensure(!process.env.DOCKER_HOST && !process.env.DOCKER_CONTEXT, 'no se admiten contextos Docker alternos');
  ensure(command('docker', ['context', 'show']).trim() === 'default', 'contexto Docker no local');
  ensure(docker(['inspect', '--format', '{{.State.Running}}', CONTAINER]).trim() === 'true', 'PostgreSQL local no iniciado');
  const config = JSON.parse(command('npx', ['supabase@3.6.0', 'status', '-o', 'json'], { cwd: ROOT }));
  ensure(config.API_URL === LOCAL || config.API_URL === LOCAL + '/', 'URL fuera del laboratorio');
  const publicKey = config.PUBLISHABLE_KEY || config.ANON_KEY;
  const secret = config.SECRET_KEY || config.SERVICE_ROLE_KEY;
  ensure(typeof publicKey === 'string' && publicKey && typeof secret === 'string' && secret && publicKey !== secret, 'claves locales ausentes');
  ensure(sql("SELECT version FROM supabase_migrations.schema_migrations WHERE version='20261217000400'") === '20261217000400', 'migracion MFA obligatoria ausente');
  ensure(totp('GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ', 59_000, 8) === '94287082', 'vector TOTP incorrecto');
  admin = client(secret);
  ok('laboratorio local, migracion y algoritmo TOTP verificados');
  if (process.argv.length === 2) {
    console.log('Solo inspeccion. Usa --run para recuperacion, --regression para SQL o --storage-regression para Storage; usan una identidad QA nueva.');
  } else {
    stage = 'crear identidad QA';
    email = 'mfa-recovery-qa-' + randomUUID().replaceAll('-', '') + '@example.com';
    console.log('Identidad temporal: ' + email);
    const firstPassword = password();
    const result = checked(await admin.auth.admin.createUser({ email, password: firstPassword, email_confirm: true }), 'creacion de usuario QA');
    ensure(UUID.test(result.user?.id ?? '') && result.user.email === email, 'usuario creado no coincide');
    userId = result.user.id;
    proofOfTarget();
    ensure(sql(`INSERT INTO public.administradores_panel(usuario_id)
      SELECT id FROM public.perfiles WHERE id IN (${target()}) RETURNING usuario_id;`) === userId, 'alta administrativa QA');
    stage = 'factor original';
    const original = await login(publicKey, firstPassword);
    await checkAccess(publicKey, original.session.access_token, false);
    const first = await enroll(original.c);
    await checkAccess(publicKey, first.session.access_token, false);
    approve(first.factorId);
    await checkAccess(publicKey, first.session.access_token, true);
    ok('factor inicial verificado y aprobado por operador');
    if (process.argv.includes('--storage-regression')) {
      const digestQuery = "SELECT md5(COALESCE(jsonb_agg(jsonb_build_array(id,name,metadata,created_at,updated_at) ORDER BY id)::text,'[]')) FROM storage.objects WHERE bucket_id='productos';";
      const before = sql(digestQuery);
      ensure(/^[0-9a-f]{32}$/.test(before), 'huella original Storage ausente');
      const runners = ['qa-storage-gallery.mjs', 'qa-storage-removal.mjs', 'qa-storage-uploads.mjs'];
      for (const name of runners) {
        stage = 'regresion Storage ' + name;
        proofOfTarget();
        console.log('=== ' + name + ' ===');
        command(process.execPath, [fileURLToPath(new URL(name, import.meta.url)), '--run'], {
          env: { ...process.env, LRG_QA_STORAGE_ADMIN_ID: userId },
          stdio: 'inherit', timeout: 300_000,
        });
        ok(name);
      }
      await checkAccess(publicKey, first.session.access_token, true);
      ensure(sql(digestQuery) === before, 'huella de Storage diferente');
      ok('huella original de Storage conservada');
      ok('3/3 pruebas de Storage');
      finished = true;
    } else if (process.argv.includes('--regression')) {
      regressions();
      await checkAccess(publicKey, first.session.access_token, true);
      finished = true;
    } else {
      stage = 'revocar aprobacion';
      proofOfTarget();
      ensure(sql(`UPDATE public.administradores_factores_mfa SET fecha_revocacion=clock_timestamp()
        WHERE factor_id='${first.factorId}'::uuid AND usuario_id IN (${target()})
        AND fecha_revocacion IS NULL RETURNING factor_id;`) === first.factorId, 'revocacion no realizada');
      await checkAccess(publicKey, first.session.access_token, false);
      ok('token AAL2 antiguo bloqueado inmediatamente, antes de quitar factor');
      stage = 'eliminar factor perdido';
      checked(await admin.auth.admin.mfa.deleteFactor({ userId, id: first.factorId }), 'eliminacion del factor perdido');
      ensure(sql(`SELECT count(*) FROM auth.mfa_factors WHERE user_id IN (${target()});`) === '0', 'factor antiguo no eliminado');
      await checkAccess(publicKey, first.session.access_token, false, true);
      ok('factor perdido eliminado mediante API Auth');
      stage = 'rotar credenciales y cerrar sesiones';
      const nextPassword = password();
      checked(await admin.auth.admin.updateUserById(userId, { password: nextPassword }), 'rotacion de contrasena QA');
      const recovery = await login(publicKey, nextPassword);
      checked(await admin.auth.admin.signOut(recovery.session.access_token, 'global'), 'cierre global de sesiones QA');
      ensure(sql(`SELECT count(*) FROM auth.sessions WHERE user_id IN (${target()});`) === '0', 'sesiones antiguas no cerradas');
      const oldPassword = await client(publicKey).auth.signInWithPassword({ email, password: firstPassword });
      ensure(oldPassword.error?.code === 'invalid_credentials', 'contrasena antigua no rechazada explicitamente');
      const oldRefresh = await client(publicKey).auth.refreshSession({ refresh_token: first.session.refresh_token });
      ensure(['refresh_token_not_found', 'refresh_token_already_used', 'session_not_found', 'bad_jwt'].includes(oldRefresh.error?.code), 'refresh antiguo no rechazado explicitamente');
      await checkAccess(publicKey, first.session.access_token, false, true);
      ok('contrasena anterior, renovacion de sesion y acceso antiguo bloqueados');
      stage = 'nuevo factor';
      const fresh = await login(publicKey, nextPassword);
      await checkAccess(publicKey, fresh.session.access_token, false);
      const replacement = await enroll(fresh.c);
      ensure(replacement.factorId !== first.factorId, 'factor no reemplazado');
      await checkAccess(publicKey, replacement.session.access_token, false);
      ok('factor nuevo verificado pero sin permisos antes de aprobacion');
      stage = 'aprobacion de reemplazo';
      approve(replacement.factorId);
      await checkAccess(publicKey, replacement.session.access_token, true);
      await checkAccess(publicKey, fresh.session.access_token, false);
      await checkAccess(publicKey, first.session.access_token, false, true);
      ensure(sql(`SELECT count(*) FROM public.administradores_factores_mfa WHERE usuario_id IN (${target()})
        AND fecha_revocacion IS NOT NULL;`) === '1', 'historial de revocacion ausente');
      ok('solo la nueva sesion con factor aprobado recupera el acceso');
      finished = true;
    }
  }
} catch {
  // Never emit raw SDK errors, keys, tokens, QR URIs or passwords.
  console.error('ERROR: ensayo detenido en etapa: ' + stage);
  process.exitCode = 1;
} finally {
  if (email && !userId) {
    console.error('Si la creacion se interrumpio, comprueba si existe SOLO esta identidad QA: ' + email);
  }
  if (userId && admin) {
    try {
      proofOfTarget();
      // Fail closed before calling the external Auth deletion API.
      sql(`BEGIN;
        UPDATE public.administradores_panel SET activo=false WHERE usuario_id IN (${target()});
        DELETE FROM public.administradores_factores_mfa WHERE usuario_id IN (${target()});
        DELETE FROM public.administradores_panel WHERE usuario_id IN (${target()});
        COMMIT;`);
      checked(await admin.auth.admin.deleteUser(userId), 'eliminar identidad QA');
      ensure(sql(`SELECT count(*) FROM auth.users WHERE id='${userId}'::uuid;`) === '0', 'usuario QA permanece');
      ok('identidad temporal eliminada');
    } catch {
      finished = false;
      process.exitCode = 1;
      console.error('ERROR: limpieza incompleta. Revisar exclusivamente identidad QA: ' + email + ' / ' + userId);
    }
  }
  if (finished && !process.exitCode) ok(process.argv.includes('--storage-regression') ? 'REGRESION STORAGE SUPERADA' : process.argv.includes('--regression') ? 'REGRESION ADMINISTRATIVA SUPERADA' : 'RECUPERACION MFA SUPERADA');
}
