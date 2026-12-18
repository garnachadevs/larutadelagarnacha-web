#!/usr/bin/env node
// Prueba de integracion de galeria. Solo entorno local LRG; sin --run no escribe nada.
import { execFileSync, spawnSync } from 'node:child_process';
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

async function main() {
  const args = process.argv.slice(2);
  if (args.length > 1 || (args.length === 1 && args[0] !== '--run')) fail('Usa --run o ningun argumento.');
  const root = process.cwd();
  const dbRoot = join(homedir(), 'workspace', 'lrg-supabase-local');
  const testPath = join(root, 'supabase', 'tests', 'test_admin_product_images.sql');
  if (!existsSync(resolve(root, 'package.json')) || !existsSync(testPath)) {
    fail('Ejecutar desde la raiz web con la prueba SQL previamente instalada.');
  }
  const sql = readFileSync(testPath);
  if (createHash('sha256').update(sql).digest('hex') !== '86e6ef4bbc60e4917c2116f30b616faaaece76fd6304563214eb1e0d868b1c7f') {
    fail('La prueba SQL no coincide con la version verificada.');
  }

  const keys = localCredentials(dbRoot);
  const admin = createClient(ORIGIN, keys.service, {
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
    global: { fetch: localFetch },
  });
  const bucket = await admin.storage.getBucket(BUCKET);
  if (bucket.error || !correctBucket(bucket.data)) fail('Bucket productos no disponible con la configuracion esperada.');
  console.log('OK: Destino local y bucket productos verificados; claves no mostradas');
  console.log('OK: Integridad de la prueba SQL');

  if (!args.includes('--run')) {
    console.log('MODO VERIFICACION: sin archivos ni datos de prueba creados. Usar --run.');
    return;
  }

  checkQaIdentity();
  const producto = randomUUID();
  console.log('Carpeta QA temporal: ' + producto);
  const rutas = Array.from({length: 9}, () => producto + '/' + randomUUID() + '.webp');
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
    console.log('OK: Nueve imagenes WebP temporales cargadas mediante Storage API');

    const result = spawnSync('docker', [
      '--context', 'default', 'exec', '-i', 'supabase_db_lrg-supabase-local',
      'psql', '-X', '-P', 'pager=off', '-U', 'postgres', '-d', 'postgres',
      '-v', 'ON_ERROR_STOP=1', '-v', 'qa_admin_id=' + qaAdminId, '-v', 'qa_producto=' + producto,
      '-v', 'qa_rutas=' + JSON.stringify(rutas),
    ], {input: sql, stdio: ['pipe', 'inherit', 'inherit'], timeout: 120000});
    if (result.error || result.status !== 0) fail('La prueba SQL no termino correctamente.');
  } finally {
    const removed = await files.remove(rutas);
    if (removed.error) fail('No se pudieron limpiar las rutas temporales de la carpeta ' + producto);
    const after = await files.list(producto, {limit: 100});
    if (after.error || !Array.isArray(after.data) || after.data.length !== 0) {
      fail('Revisar limpieza de la carpeta temporal ' + producto);
    }
    console.log('OK: Nueve archivos temporales eliminados mediante Storage API');
  }
  console.log('OK: TODAS LAS PRUEBAS DE INTEGRACION DE IMAGENES SUPERADAS');
}

main().catch(err => {
  console.error('ERROR: ' + (err instanceof Error ? err.message : 'Fallo de prueba local'));
  process.exitCode = 1;
});
