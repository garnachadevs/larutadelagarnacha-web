#!/usr/bin/env node
// Prueba de retirada de galeria. Solo entorno local LRG; sin --run no escribe nada.
import { execFileSync, spawn } from 'node:child_process';
import { createClient } from '@supabase/supabase-js';
import { randomUUID, createHash } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join, resolve } from 'node:path';

const BUCKET = 'productos';
const LIMIT = 2 * 1024 * 1024;
const TYPES = ['image/webp'];
const ORIGIN = 'http://127.0.0.1:54321';
const qaAdminId = process.env.LRG_QA_STORAGE_ADMIN_ID || '';
function checkQaIdentity() {
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(qaAdminId)) {
    fail('Ejecutar con el runner MFA --storage-regression.');
  }
  if (process.env.DOCKER_HOST || process.env.DOCKER_CONTEXT ||
      execFileSync('docker', ['context', 'show'], {encoding:'utf8', timeout:5000}).trim() !== 'default') {
    fail('Contexto Docker no autorizado.');
  }
  const query = `SELECT EXISTS (
    SELECT 1 FROM auth.users u
    JOIN public.administradores_panel a ON a.usuario_id=u.id AND a.activo
    JOIN auth.sessions s ON s.user_id=u.id AND s.aal='aal2'
    JOIN auth.mfa_factors f ON f.id=s.factor_id AND f.user_id=u.id
    JOIN public.administradores_factores_mfa m ON m.factor_id=f.id AND m.usuario_id=u.id
    WHERE u.id='${qaAdminId}'::uuid AND u.email LIKE 'mfa-recovery-qa-%@example.com'
      AND f.factor_type='totp' AND f.status='verified' AND m.fecha_revocacion IS NULL
      AND (s.not_after IS NULL OR s.not_after>statement_timestamp())
  );`;
  const result = execFileSync('docker',['--context','default','exec','supabase_db_lrg-supabase-local',
    'psql','-X','-Atq','-U','postgres','-d','postgres','-v','ON_ERROR_STOP=1','-c',query],
    {encoding:'utf8', timeout:15000, stdio:['ignore','pipe','pipe']});
  if (result.trim() !== 't') fail('Identidad temporal MFA no aprobada.');
}

function fail(message) {
  throw new Error(message);
}

function jwtRole(token, expected) {
  if (!token) return false;
  try {
    const parts = token.split('.');
    return parts.length === 3 &&
      JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8')).role === expected;
  } catch {
    return false;
  }
}

// Nunca se muestran las claves, incluso cuando falla el CLI.
function localCredentials(dbRoot) {
  let output;
  try {
    output = execFileSync('npx', ['supabase@3.6.0', 'status', '-o', 'env'], {
      cwd: dbRoot, encoding: 'utf8', timeout: 90000,
      stdio: ['ignore', 'pipe', 'pipe'],
    });
  } catch {
    fail('No se pudo consultar el estado de Supabase local.');
  }
  const env = {};
  for (const line of output.split(/\r?\n/)) {
    const match = /^([A-Z][A-Z0-9_]*)=(?:"([^"]*)"|'([^']*)'|([^\s]+))$/.exec(line.trim());
    if (match) env[match[1]] = match[2] ?? match[3] ?? match[4];
  }
  let localUrl;
  try { localUrl = new URL(env.API_URL); } catch { fail('API_URL local no disponible.'); }
  if (localUrl.protocol !== 'http:' ||
      localUrl.hostname !== '127.0.0.1' ||
      localUrl.port !== '54321' || localUrl.pathname !== '/' ||
      localUrl.username || localUrl.password || localUrl.search || localUrl.hash) {
    fail('El destino no coincide con el entorno local autorizado.');
  }
  if (!jwtRole(env.SERVICE_ROLE_KEY, 'service_role') || !jwtRole(env.ANON_KEY, 'anon')) {
    fail('No se encontraron las claves locales esperadas. No se modifico Storage.');
  }
  return { service: env.SERVICE_ROLE_KEY, anon: env.ANON_KEY };
}

function localFetch(input, init) {
  const url = new URL(typeof input === 'string' ? input : input instanceof URL ? input.href : input.url);
  if (url.origin !== ORIGIN || !url.pathname.startsWith('/storage/v1/')) {
    fail('Solicitud fuera de Storage local bloqueada.');
  }
  return fetch(input, { ...init, redirect: 'error', signal: AbortSignal.timeout(15000) });
}

function correctBucket(bucket) {
  return bucket?.id === BUCKET && bucket.name === BUCKET && bucket.public === true &&
    Number(bucket.file_size_limit) === LIMIT &&
    Array.isArray(bucket.allowed_mime_types) && bucket.allowed_mime_types.length === 1 &&
    bucket.allowed_mime_types[0] === TYPES[0];
}

function deadline(promise, ms, message) {
  let timer;
  return Promise.race([
    promise,
    new Promise((_, reject) => { timer = setTimeout(() => reject(new Error(message)), ms); }),
  ]).finally(() => clearTimeout(timer));
}

async function publicRead(files, path) {
  const {data} = files.getPublicUrl(path);
  const response = await localFetch(data.publicUrl, {cache: 'no-store'});
  return {status: response.status, bytes: Buffer.from(await response.arrayBuffer())};
}

async function runPhases(sql, producto, rutas, files, webp) {
  const phases = sql.toString('utf8').split('\n-- LRG_STORAGE_PHASE\n');
  if (phases.length !== 2 || !phases[0].includes("SELECT 'LRG_QA_READY_STORAGE';") ||
      !phases[1].includes('ROLLBACK;')) fail('Fases de prueba inesperadas.');

  const child = spawn('docker', [
    '--context', 'default', 'exec', '-i', 'supabase_db_lrg-supabase-local',
    'psql', '-X', '-q', '-A', '-t', '-P', 'pager=off', '-U', 'postgres', '-d', 'postgres',
    '-v', 'ON_ERROR_STOP=1', '-v', 'qa_admin_id=' + qaAdminId, '-v', 'qa_producto=' + producto,
    '-v', 'qa_rutas=' + JSON.stringify(rutas),
  ], {stdio: ['pipe', 'pipe', 'inherit']});

  let resolveReady;
  const ready = new Promise(resolvePromise => { resolveReady = resolvePromise; });
  let output = '';
  let completed = false;
  const closed = new Promise(resolvePromise => {
    child.once('error', err => resolvePromise({error: err}));
    child.once('close', (code, signal) => { completed = true; resolvePromise({code, signal}); });
  });
  child.stdin.on('error', () => { /* cierre anticipado: se comprueba closed */ });
  child.stdout.setEncoding('utf8');
  child.stdout.on('data', chunk => {
    process.stdout.write(chunk);
    output += chunk;
    let index;
    while ((index = output.indexOf('\n')) >= 0) {
      const line = output.slice(0,index).trim();
      output = output.slice(index+1);
      if (line === 'LRG_QA_READY_STORAGE') resolveReady();
    }
  });

  try {
    child.stdin.write(phases[0] + '\n');
    await deadline(Promise.race([
      ready,
      closed.then(() => fail('La fase SQL inicial termino antes de preparar la retirada.')),
    ]), 45000, 'Tiempo agotado esperando la fase de retirada.');
    console.log('OK: Retirada preparada dentro de transaccion; se comprobara eliminacion fisica real');

    // Estas dos rutas aleatorias son exclusivamente fixtures de esta prueba.
    // La segunda foto debe conservarse mientras se elimina la primera.
    const first = await publicRead(files, rutas[0]);
    if (first.status !== 200 || !first.bytes.equals(webp)) fail('El archivo de QA no estaba disponible antes de su retirada fisica.');
    const removal = await files.remove([rutas[0]]);
    if (removal.error) fail('Storage API no confirmo la eliminacion de la primera foto de QA.');
    const absent = await publicRead(files, rutas[0]);
    const other = await publicRead(files, rutas[1]);
    if (![400,404].includes(absent.status) || other.status !== 200 || !other.bytes.equals(webp)) {
      fail('La eliminacion selectiva no coincide con lo esperado.');
    }
    console.log('OK: Primera foto desaparecio de Storage; segunda foto fisica intacta');

    child.stdin.end(phases[1] + '\n');
    const result = await deadline(closed, 45000, 'Tiempo agotado en la confirmacion SQL.');
    if (result.error || result.code !== 0) fail('La fase SQL de confirmacion no termino correctamente.');
  } finally {
    if (!completed) {
      if (!child.stdin.destroyed && !child.stdin.writableEnded) child.stdin.end('ROLLBACK;\n\\q\n');
      try {
        await deadline(closed, 8000, 'Cierre de psql pendiente.');
      } catch {
        child.kill('SIGTERM');
        await deadline(closed, 8000, 'No se pudo cerrar psql; timeout local de transaccion activo.');
      }
    }
  }
}

async function main() {
  const args = process.argv.slice(2);
  if (args.length > 1 || (args.length === 1 && args[0] !== '--run')) fail('Usa --run o ningun argumento.');
  const root = process.cwd();
  const dbRoot = join(homedir(), 'workspace', 'lrg-supabase-local');
  const testPath = join(root, 'supabase', 'tests', 'test_admin_product_image_removal.sql');
  if (!existsSync(resolve(root, 'package.json')) || !existsSync(testPath)) {
    fail('Ejecutar desde la raiz web con la prueba SQL previamente instalada.');
  }
  const sql = readFileSync(testPath);
  if (createHash('sha256').update(sql).digest('hex') !== 'c16f93f1760ce3d81f3cf688d507b71d743141854b3fd6e9d0f450a899feda1e') {
    fail('La prueba SQL no coincide con la version verificada.');
  }

  const keys = localCredentials(dbRoot);
  const admin = createClient(ORIGIN, keys.service, {
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
    global: { fetch: localFetch },
  });
  const bucket = await admin.storage.getBucket(BUCKET);
  if (bucket.error || !correctBucket(bucket.data)) fail('Bucket productos no disponible con la configuracion esperada.');
  console.log('OK: Destino local, bucket e integridad de prueba verificados; claves no mostradas');
  if (!args.includes('--run')) {
    console.log('MODO VERIFICACION: sin archivos ni datos de prueba creados. Usar --run.');
    return;
  }

  checkQaIdentity();
  const producto = randomUUID();
  console.log('Carpeta QA temporal: ' + producto);
  const rutas = Array.from({length: 2}, () => producto + '/' + randomUUID() + '.webp');
  const files = admin.storage.from(BUCKET);
  const before = await files.list(producto, {limit: 100});
  if (before.error || !Array.isArray(before.data) || before.data.length !== 0) {
    fail('La carpeta temporal no esta vacia. No se modificara.');
  }
  const webp = Buffer.from('UklGRhwAAABXRUJQVlA4TBAAAAAvAUAAAAdQsv5H/wMR0f8A', 'base64');

  try {
    for (const ruta of rutas) {
      const r = await files.upload(ruta, webp, {contentType: 'image/webp', upsert: false, cacheControl: '0'});
      if (r.error) fail('No se pudo crear un objeto temporal de la prueba.');
    }
    console.log('OK: Dos archivos WebP temporales cargados mediante Storage API');
    await runPhases(sql, producto, rutas, files, webp);
  } finally {
    const removed = await files.remove(rutas);
    if (removed.error) fail('No se pudieron limpiar las rutas temporales de la carpeta ' + producto);
    const after = await files.list(producto, {limit: 100});
    if (after.error || !Array.isArray(after.data) || after.data.length !== 0) {
      fail('Revisar limpieza de la carpeta temporal ' + producto);
    }
    console.log('OK: Archivos temporales eliminados mediante Storage API');
  }
  console.log('OK: TODAS LAS PRUEBAS DE INTEGRACION DE RETIRADA SUPERADAS');
}

main().catch(err => {
  console.error('ERROR: ' + (err instanceof Error ? err.message : 'Fallo de prueba local'));
  process.exitCode = 1;
});
