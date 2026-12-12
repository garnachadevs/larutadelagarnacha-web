// Puente local de desarrollo: no expone Next.js completo ni usa credenciales.
import { createServer } from 'node:http';
const path = '/api/webhooks/mercadopago';
let active = 0;
const server = createServer(async (req, res) => {
  const start = Date.now();
  let webhook = false;
  const finish = status => {
    res.writeHead(status, { 'Cache-Control': 'no-store' }); res.end();
    if (webhook) console.info(`Gateway webhook: HTTP ${status} (${Date.now() - start} ms)`);
  };
  let url;
  try { url = new URL(req.url ?? '/', 'http://127.0.0.1:8787'); } catch { finish(400); return; }
  if (url.pathname !== path || req.method !== 'POST') { req.resume(); finish(404); return; }
  webhook = true;
  if (active >= 8) { req.resume(); finish(503); return; }
  active++;
  try {
    let bytes = 0;
    for await (const chunk of req) {
      bytes += chunk.length;
      if (bytes > 16384) { finish(413); return; }
    }
    const headers = {};
    for (const name of ['x-signature', 'x-request-id']) {
      if (typeof req.headers[name] === 'string') headers[name] = req.headers[name];
    }
    const upstream = await fetch(`http://127.0.0.1:3000${path}${url.search}`, {
      method: 'POST', headers, redirect: 'manual', signal: AbortSignal.timeout(20000),
    });
    finish([200, 401, 503].includes(upstream.status) ? upstream.status : 503);
    await upstream.body?.cancel();
  } catch { if (!res.headersSent) finish(503); }
  finally { active--; }
});
server.requestTimeout = 10000;
server.headersTimeout = 5000;
server.setTimeout(22000, socket => socket.destroy());
server.listen(8787, '127.0.0.1', () => console.log('Gateway: http://127.0.0.1:8787 (solo POST webhook)'));
