// Prueba local: vuelve a consultar un pago EXISTENTE; no crea ni aplica pagos.
import { isLocalTestPayments } from '../src/lib/local-test-environment.mjs';
import { createHmac, randomUUID } from 'node:crypto';
import assert from 'node:assert/strict';
const id = process.argv[2];
const secret = process.env.MERCADOPAGO_WEBHOOK_SECRET?.trim();
if (!isLocalTestPayments(process.env) || !secret || !id || !/^\d{1,30}$/.test(id)) throw new Error('Se requiere modo prueba, secreto de webhook e ID de pago existente.');
const url = `http://127.0.0.1:8787/api/webhooks/mercadopago?data.id=${id}&type=payment`;
const ts = String(Math.floor(Date.now()/1000));
const requestId = randomUUID();
const hash = createHmac('sha256',secret).update(`id:${id};request-id:${requestId};ts:${ts};`).digest('hex');
const post = async signature => {
  const r = await fetch(url, { method:'POST', headers: {'x-request-id':requestId,'x-signature':signature,'content-type':'application/json'}, body: JSON.stringify({type:'payment',data:{id}}),signal:AbortSignal.timeout(25000) });
  return r.status;
};
const invalid=await post(`ts=${ts},v1=${'0'.repeat(64)}`);
console.log('Firma inválida:',invalid); assert.equal(invalid,401);
const valid=await post(`ts=${ts},v1=${hash}`);
console.log('Firma válida:',valid); assert.equal(valid,200);
const replay=await post(`ts=${ts},v1=${hash}`);
console.log('Repetición:',replay); assert.equal(replay,200);
const blocked=await fetch('http://127.0.0.1:8787/es/mi-cuenta');
console.log('Ruta ajena:',blocked.status); assert.equal(blocked.status,404);
