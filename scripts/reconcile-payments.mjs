// Ejecutar exclusivamente en WSL/entorno de prueba, no en produccion.
import { setTimeout as sleep } from 'node:timers/promises';
import { createClient } from '@supabase/supabase-js';
import { readConfig, reconcile, safeError, MAX_ATTEMPTS, WINDOW_DAYS } from './reconciliation-core.mjs';
const mode = process.argv[2];
const order = process.argv[3];
const scoped = mode === '--confirm-test';
const automatic = ['--auto-confirm-test','--watch-confirm-test'].includes(mode);
const watch = ['--watch','--watch-confirm-test'].includes(mode);
if (scoped ? process.argv.length !== 4 || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(order ?? '') : process.argv.length !== 3 || !['--once','--watch','--auto-confirm-test','--watch-confirm-test'].includes(mode)) {
  console.error('Uso: NODE_ENV=development node --env-file=.env.local scripts/reconcile-payments.mjs --once | --watch | --confirm-test PEDIDO_UUID | --auto-confirm-test | --watch-confirm-test');
  process.exit(1);
}
let stop = false;
const controller = new AbortController();
for (const signal of ['SIGINT','SIGTERM']) process.once(signal, () => { stop = true; controller.abort(); });
async function main() {
  const { seller, buyer, token } = readConfig(process.env);
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.SUPABASE_SECRET_KEY;
  if (!url || !key) throw new Error('TEST_CONFIG');
  const db = createClient(url, key, { auth: { persistSession:false, autoRefreshToken:false, detectSessionInUrl:false }, global: { fetch: (input, init) => fetch(input, { ...init, signal: AbortSignal.timeout(12000) }) } });
  async function get(path) {
    const host = path === '/users/me' ? 'https://api.mercadolibre.com' : 'https://api.mercadopago.com';
    const response = await fetch(`${host}${path}`, { headers: { Authorization: `Bearer ${token}` }, cache:'no-store', redirect:'error', signal: AbortSignal.timeout(12000) });
    if (!response.ok) throw new Error(`MP_HTTP_${response.status}`);
    return response.json();
  }
  async function listAttempts() {
    let query = db.from('intentos_pago').select('id,referencia_externa,monto_esperado_centavos,moneda,id_cuenta_proveedor,modo').eq('modo','prueba').eq('id_cuenta_proveedor',seller).gte('fecha_creacion',new Date(Date.now()-WINDOW_DAYS*86400000).toISOString()).order('fecha_creacion',{ascending:false}).order('id').limit(MAX_ATTEMPTS+1);
    if (scoped) query = query.eq('pedido_id', order);
    if (automatic) {
      const { data: gate, error: gateError } = await db.rpc('ventana_confirmacion_automatica_prueba');
      if (gateError) throw new Error('DB_ERROR');
      if (gate == null) throw new Error('AUTO_CONFIRM_DISABLED');
      if (typeof gate.desde !== 'string' || typeof gate.hasta !== 'string' || !Number.isFinite(Date.parse(gate.desde)) || !Number.isFinite(Date.parse(gate.hasta)) || Date.parse(gate.desde)>=Date.parse(gate.hasta)) throw new Error('DB_ERROR');
      query = query.gte('fecha_creacion',gate.desde).lt('fecha_creacion',gate.hasta);
    }
    const { data, error } = await query;
    if (error || !data) throw new Error('DB_ERROR');
    if (scoped && data.length !== 1) throw new Error('ATTEMPT_INVALID');
    return data;
  }
  async function record(args) {
    const { data, error } = await db.rpc('registrar_pago_con_evidencia_prueba', args);
    if (error || !data) throw new Error('DB_ERROR');
    return data;
  }
  async function confirm(candidate) {
    const args = { p_pago_id: candidate.id, p_version: candidate.version };
    const { data, error } = automatic
      ? await db.rpc('confirmar_venta_automatica_prueba', args)
      : await db.rpc('confirmar_venta_autorizada_prueba', { ...args, p_pedido_id: order });
    if (error || typeof data !== 'string') throw new Error('DB_ERROR');
    return data;
  }
  do {
    try {
      const stats = await reconcile({ seller, buyer, listAttempts, get, record, confirm: scoped || automatic ? confirm : undefined, strictAuto: automatic, shouldStop: () => stop, onEvent: e => console.log('Conciliacion prueba:', JSON.stringify(e)) });
      console.log('Resumen:', JSON.stringify(stats));
      if (stats.errors || stats.review || stats.confirmationReview || stats.stopped || (scoped && !stats.confirmed && !stats.alreadyConfirmed)) process.exitCode = 1;
      else process.exitCode = 0;
    } catch (e) {
      console.error('Conciliacion detenida:', safeError(e));
      process.exitCode = 1;
      // Configuracion/identidad incorrecta o lote excesivo: no repetir automaticamente.
      if (['TEST_CONFIG','MP_SELLER_NOT_TEST','ATTEMPT_LIMIT','AUTO_CONFIRM_DISABLED'].includes(safeError(e))) return;
    }
    if (!watch || stop) break;
    try { await sleep(60000, undefined, { signal: controller.signal }); } catch { if (!stop) throw new Error('UNAVAILABLE'); }
  } while (!stop);
}
main().catch(e => { console.error('Conciliacion detenida:',safeError(e)); process.exitCode = 1; });
