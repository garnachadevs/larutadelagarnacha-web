import assert from 'node:assert/strict';
import { reconcile } from './reconciliation-core.mjs';
const seller='99',buyer='88',aid='00000000-0000-4000-8000-000000000001',ref=`lrg-pay-${aid}`,pid='00000000-0000-4000-8000-000000000002';
const base={id:'123',external_reference:ref,collector_id:99,payer:{id:88},transaction_amount:600,currency_id:'MXN',status:'approved',status_detail:'accredited',live_mode:true,date_last_updated:'2026-12-11T02:00:00Z',date_approved:'2026-12-11T02:00:00Z'};
async function run({details=[base],result='confirmado_prueba',enabled=true,failRecord=false,invalid=false,stopAfter=false}={}) {
 const calls=[]; let stopped=false;
 const stats=await reconcile({seller,buyer,listAttempts:async()=>[{id:aid,referencia_externa:ref,modo:'prueba',id_cuenta_proveedor:seller,moneda:'MXN',monto_esperado_centavos:60000}],get:async path=>path==='/users/me'?{id:99,country_id:'MX',tags:['test_user']}:path.includes('/search?')?{paging:{total:details.length},results:details}:details.find(d=>path.endsWith('/'+d.id)),record:async args=>{calls.push('record:'+args.p_id_pago);if(failRecord&&args.p_id_pago==='124')throw new Error('DB_ERROR');if(stopAfter)stopped=true;return {id:pid,resultado:'duplicado',estado_aplicacion:'sin_aplicar',importe_coincide:true,moneda_coincide:true,cuenta_coincide:true,evidencia:invalid?'revision':args.p_estado==='approved'?'registrada':'revision'};},confirm:enabled?async c=>{calls.push('confirm');assert.equal(c.id,pid);assert.equal(c.version,base.date_last_updated);return result;}:undefined,shouldStop:()=>stopped});return {calls,stats};
}
let x=await run();assert.deepEqual(x.calls,['record:123','confirm']);assert.equal(x.stats.confirmed,1);
x=await run({enabled:false});assert.deepEqual(x.calls,['record:123']);
x=await run({result:'ya_confirmado'});assert.equal(x.stats.alreadyConfirmed,1);
x=await run({result:'revision_no_autorizado'});assert.equal(x.stats.confirmationReview,1);
x=await run({result:'revision_reserva_cerrada'});assert.equal(x.stats.confirmationReview,1);
x=await run({invalid:true});assert.deepEqual(x.calls,['record:123']);assert.equal(x.stats.confirmationReview,1);
x=await run({details:[base,{...base,id:'124'}]});assert.deepEqual(x.calls,['record:123','record:124']);assert.equal(x.stats.confirmationReview,1);
x=await run({details:[base,{...base,id:'124',status:'rejected',status_detail:'cc_rejected_other_reason'}]});assert.deepEqual(x.calls,['record:123','record:124','confirm']);
x=await run({details:[base,{...base,id:'124'}],failRecord:true});assert.deepEqual(x.calls,['record:123','record:124']);assert.equal(x.stats.errors,1);
x=await run({details:[{...base,status:'pending',status_detail:'pending_waiting_payment'}]});assert.deepEqual(x.calls,['record:123']);
x=await run({stopAfter:true});assert.deepEqual(x.calls,['record:123']);
x=await run({result:'unexpected'});assert.equal(x.stats.errors,1);
console.log('OK: 12/12 escenarios de confirmacion autorizada.');
