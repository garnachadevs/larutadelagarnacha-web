import assert from 'node:assert/strict';
import { reconcile, readConfig, MAX_ATTEMPTS } from './reconciliation-core.mjs';
const seller='99', buyer='88', aid='00000000-0000-4000-8000-000000000001', ref=`lrg-pay-${aid}`;
const attempt={ id:aid, referencia_externa:ref, modo:'prueba', id_cuenta_proveedor:seller, moneda:'MXN', monto_esperado_centavos:60000 };
const base={ id:'123', external_reference:ref, collector_id:99, payer:{id:88}, transaction_amount:600, currency_id:'MXN', status:'approved', status_detail:'accredited', live_mode:true, date_last_updated:'2026-12-11T02:00:00Z', date_approved:'2026-12-11T02:00:00Z' };
let cases=0;
function setup(opts={}) {
  let writes=0; const seen=new Set();
  const events=[];
  const run=()=>reconcile({seller,buyer,listAttempts:async()=>opts.attempts??[attempt],get:async path=>{
    if(path==='/users/me')return opts.me??{id:99,country_id:'MX',tags:['test_user']};
    if(path.startsWith('/v1/payments/search?')){assert.equal(new URLSearchParams(path.split('?')[1]).get('external_reference'),ref); if(opts.searchError)throw new Error(opts.searchError); return opts.search??{paging:{total:1},results:[base]};}
    assert.equal(path,'/v1/payments/123'); return {...base,...opts.detail};
  },record:async args=>{writes++; assert.equal(args.p_referencia,ref); assert.equal(args.p_id_pago,'123'); assert.equal(args.p_vendedor_verificado,seller); assert.equal(args.p_origen,'conciliacion'); const result=seen.has(args.p_id_pago)?'duplicado':'nuevo'; seen.add(args.p_id_pago); return {resultado:result,estado_aplicacion:'sin_aplicar',evidencia:args.p_comprador_observado===buyer && args.p_monto===60000 && args.p_estado==='approved' && typeof args.p_live_mode==='boolean'?'registrada':'revision',importe_coincide:args.p_monto===60000,moneda_coincide:args.p_moneda==='MXN',cuenta_coincide:args.p_cuenta===seller,...opts.saved};},onEvent:e=>events.push(e),shouldStop:opts.shouldStop});
  return {run,events,writes:()=>writes};
}
let x=setup(); assert.equal((await x.run()).new,1); assert.equal((await x.run()).duplicate,1); assert.equal(x.writes(),2); cases++;
x=setup({search:{paging:{total:0},results:[]}}); assert.equal((await x.run()).withoutPayments,1); assert.equal(x.writes(),0); cases++;
x=setup({me:{id:99,country_id:'MX',tags:[]}}); await assert.rejects(x.run,/MP_SELLER_NOT_TEST/); assert.equal(x.writes(),0); cases++;
x=setup({attempts:Array(MAX_ATTEMPTS+1).fill(attempt)}); await assert.rejects(x.run,/ATTEMPT_LIMIT/); cases++;
x=setup({search:{paging:{total:11},results:[base]}}); assert.equal((await x.run()).errors,1); assert.equal(x.writes(),0); cases++;
x=setup({search:{paging:{total:2},results:[base,base]}}); assert.equal((await x.run()).errors,1); assert.equal(x.writes(),0); cases++;
x=setup({detail:{external_reference:'other'}}); assert.equal((await x.run()).errors,1); assert.equal(x.writes(),0); cases++;
x=setup({detail:{payer:{id:77}}}); assert.equal((await x.run()).review,1); assert.equal(x.writes(),1); cases++;
x=setup({detail:{transaction_amount:601}}); assert.equal((await x.run()).review,1); cases++;
x=setup({detail:{live_mode:null}}); assert.equal((await x.run()).review,1); cases++;
x=setup({saved:{resultado:'antiguo'}}); assert.equal((await x.run()).review,1); cases++;
x=setup({searchError:'MP_HTTP_429',attempts:[attempt,attempt]}); assert.equal((await x.run()).stopped,true); assert.equal(x.events.length,1); cases++;
x=setup({shouldStop:()=>true}); assert.equal((await x.run()).stopped,true); assert.equal(x.writes(),0); cases++;
assert.throws(()=>readConfig({NODE_ENV:'production',MERCADOPAGO_TEST_MODE:'true',MERCADOPAGO_TEST_SELLER_ID:seller,MERCADOPAGO_TEST_BUYER_ID:buyer,MERCADOPAGO_ACCESS_TOKEN:'fake'}),/TEST_CONFIG/); cases++;
assert.throws(()=>readConfig({MERCADOPAGO_TEST_MODE:'true',MERCADOPAGO_TEST_SELLER_ID:seller,MERCADOPAGO_TEST_BUYER_ID:seller,MERCADOPAGO_ACCESS_TOKEN:'fake'}),/TEST_CONFIG/); cases++;
console.log(`OK: ${cases}/${cases} escenarios simulados de conciliacion.`);

// La misma construccion de argumentos y la misma regla de evidencia que Next.js.
let additional=0;
x=setup({me:{id:99,country_id:'AR',tags:['test_user']}}); await assert.rejects(x.run,/MP_SELLER_NOT_TEST/); assert.equal(x.writes(),0); additional++;
x=setup({saved:{evidencia:'revision'}}); assert.equal((await x.run()).review,1); additional++;
x=setup({saved:{resultado:'conflicto',evidencia:'revision'}}); assert.equal((await x.run()).review,1); additional++;
x=setup({saved:{evidencia:undefined}}); assert.equal((await x.run()).review,1); additional++;
x=setup({detail:{status:'pending',status_detail:'pending_waiting_payment'},saved:{evidencia:'revision'}}); assert.equal((await x.run()).review,0); additional++;
console.log(`OK: ${additional}/${additional} comprobaciones adicionales de evidencia compartida.`);

let applied=0;
x=setup({saved:{estado_aplicacion:'aplicado_prueba'}}); assert.equal((await x.run()).review,0); const repeat=await x.run(); assert.equal(repeat.duplicate,1); assert.equal(repeat.errors,0); applied++;
x=setup({detail:{status:'refunded',status_detail:'refunded'},saved:{estado_aplicacion:'aplicado_prueba'}}); const refunded=await x.run(); assert.equal(refunded.review,1); assert.equal(refunded.errors,0); applied++;
x=setup({detail:{status:'pending'},saved:{estado_aplicacion:'aplicado_prueba'}}); assert.equal((await x.run()).review,1); applied++;
x=setup({saved:{estado_aplicacion:'aplicado_prueba',evidencia:'revision'}}); assert.equal((await x.run()).review,1); applied++;
x=setup({saved:{estado_aplicacion:'desconocido'}}); assert.equal((await x.run()).errors,1); applied++;
console.log(`OK: ${applied}/${applied} escenarios de conciliacion de pagos aplicados.`);
