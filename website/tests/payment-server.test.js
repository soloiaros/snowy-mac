import test from 'node:test';
import assert from 'node:assert/strict';
import {Webhook} from 'standardwebhooks';
import worker,{PaymentState,ORIGIN,validateCheckout,checkoutURL} from '../server/worker.js';
import {DOWNLOADS} from '../server/downloads.js';
const ref='d15b0f1b-a942-4d07-88c0-7731e6b5bdbc';
const secret='whsec_'+Buffer.from('snowy-testing-secret-32-bytes-long').toString('base64');
function environment(status='succeeded') {
  const checkouts=[]; const objects=new Map();
  const env={POLAR_ACCESS_TOKEN:'test',POLAR_WEBHOOK_SECRET:secret,POLAR_DOWNLOAD_PRODUCT_ID:'download-product',POLAR_SUPPORT_PRODUCT_ID:'support-product',ASSETS:{fetch:()=>new Response('asset')},
    POLAR_FETCH:async(url,options)=>{
      assert.equal(options.redirect,'manual');
      if (options.method === 'POST') {
        checkouts.push(JSON.parse(options.body));
        return Response.json({id:'checkout-id',url:'https://polar.sh/checkout/test'});
      }
      const created=checkouts.at(-1);
      return Response.json({product_id:created.products[0],currency:'usd',status,amount:created.amount ?? 199});
    }};
  env.PAYMENTS={idFromName:x=>x,get(name){if(!objects.has(name)){
    const data=new Map();let queue=Promise.resolve();
    const ctx={storage:{get:async k=>data.get(k),put:async(k,v)=>data.set(k,v),setAlarm:async()=>{},deleteAll:async()=>data.clear()},blockConcurrencyWhile(fn){const p=queue.then(fn);queue=p.catch(()=>{});return p;}};
    objects.set(name,new PaymentState(ctx,env));
  }return objects.get(name);}};
  return {env,checkouts,created:()=>checkouts.length};
}
function request(value,origin=ORIGIN){return new Request(ORIGIN+'/api/checkout',{method:'POST',headers:{origin,'Content-Type':'application/json'},body:JSON.stringify(value)});}
const status=()=>new Request(`${ORIGIN}/api/payment?ref=${ref}`);
const valid={context:'download',requestId:ref};
const support={amountCents:500,context:'support',requestId:ref};
test('server rejects tampered amounts, products, redirects and request identifiers',async()=>{
 for (const value of [
   {...valid,amountCents:0}, {...valid,amountCents:199}, {...valid,amountCents:1},
   {...support,amountCents:0}, {...support,amountCents:-1}, {...support,amountCents:1.1}, {...support,amountCents:100001}, {...support,amountCents:undefined},
   {...valid,product:'evil'}, {...valid,return_url:'https://evil.test'},
   {...valid,context:'other'}, {...valid,context:'constructor'}, {...valid,context:['windows-x64']},
   {...valid,requestId:'x'}, {...valid,requestId:[ref]}, null, [], 'download',
 ]) {
   assert.equal(validateCheckout(value), false, JSON.stringify(value));
 }
 assert.equal(validateCheckout(valid),true);
 assert.equal(validateCheckout(support),true);
 assert.equal(checkoutURL('https://polar.sh.evil.test/checkout/1'),false);
 assert.equal(checkoutURL('https://name@polar.sh/checkout/1'),false);
 const {env}=environment();assert.equal((await worker.fetch(request(valid,'https://evil.test'),env)).status,403);
 assert.equal((await worker.fetch(request({...valid,padding:'x'.repeat(2000)}),env)).status,400);
 assert.equal((await worker.fetch(request({...valid,amountCents:0}),env)).status,422);
});
test('a download is a fixed-price checkout with no free bypass, and duplicates reuse one checkout',async()=>{
 const {env,created,checkouts}=environment();
 const responses=await Promise.all([worker.fetch(request(valid),env),worker.fetch(request(valid),env)]);
 for(const r of responses)assert.equal((await r.json()).url,'https://polar.sh/checkout/test');
 assert.equal(created(),1);
 assert.deepEqual(checkouts[0].products,['download-product']);
 assert.equal('amount' in checkouts[0],false,'The fixed price comes from the Polar product');
 assert.equal(checkouts[0].allow_discount_codes,false);
 assert.equal(checkouts[0].success_url, `${ORIGIN}/?payment=${ref}&for=download`);
 assert.equal(checkouts[0].return_url, `${ORIGIN}/?payment_cancelled=1&for=download`);
 assert.equal((await worker.fetch(request({...valid,context:'windows-x64'}),env)).status,409);
 assert.deepEqual(await (await worker.fetch(status(),env)).json(),
   {status:'succeeded',context:'download',amountCents:199,downloads:{download:DOWNLOADS.download}});
});
test('Windows checkout keeps the selected installer and a paid return unlocks both installers', async () => {
  for (const context of ['windows-x64', 'windows-arm64']) {
    const {env, checkouts} = environment();
    const value = {...valid, context};
    const paid = await worker.fetch(request(value), env);
    assert.equal(paid.status, 200);
    assert.equal(checkouts.length, 1);
    assert.equal(checkouts[0].success_url, `${ORIGIN}/?payment=${ref}&for=${context}`);
    assert.equal(checkouts[0].return_url, `${ORIGIN}/?payment_cancelled=1&for=${context}`);
    assert.equal(checkouts[0].metadata.snowy_context, context);
    assert.deepEqual(await (await worker.fetch(status(), env)).json(), {
      status: 'succeeded', context, amountCents: 199,
      downloads: {'windows-x64': DOWNLOADS['windows-x64'], 'windows-arm64': DOWNLOADS['windows-arm64']},
    });
    const differentBuild = context === 'windows-x64' ? 'windows-arm64' : 'windows-x64';
    const conflict = await worker.fetch(request({...value, context: differentBuild}), env);
    assert.equal(conflict.status, 409);
    assert.equal(checkouts.length, 1);
  }
});
test('support uses the custom-amount product and never returns download links',async()=>{
 const {env,checkouts}=environment();
 assert.equal((await worker.fetch(request(support),env)).status,200);
 assert.deepEqual(checkouts[0].products,['support-product']);
 assert.equal(checkouts[0].amount,500);
 assert.equal(checkouts[0].success_url, `${ORIGIN}/?payment=${ref}&for=support`);
 assert.equal((await worker.fetch(request({...support,amountCents:600}),env)).status,409);
 assert.deepEqual(await (await worker.fetch(status(),env)).json(),{status:'succeeded',context:'support',amountCents:500});
});
test('download links are withheld until Polar reports the checkout succeeded',async()=>{
 for (const state of ['open','confirmed','failed','expired']) {
   const {env}=environment(state);
   await worker.fetch(request(valid),env);
   const result=await (await worker.fetch(status(),env)).json();
   assert.equal(result.status,state);
   assert.equal('downloads' in result,false,state);
 }
});
test('an unset download product fails closed without calling Polar',async()=>{
 const {env,created}=environment();env.POLAR_DOWNLOAD_PRODUCT_ID='';
 const response=await worker.fetch(request(valid),env);
 assert.equal(response.status,503);
 assert.equal(created(),0);
 assert.equal((await worker.fetch(request(support),env)).status,200,'Support still works');
});
test('provider ambiguity cannot create a second checkout on retry',async()=>{
 const {env}=environment();let calls=0;env.POLAR_FETCH=async()=>{calls++;throw Error('timeout');};
 assert.equal((await worker.fetch(request(valid),env)).status,503);
 assert.equal((await worker.fetch(request(valid),env)).status,409);assert.equal(calls,1);
});
test('rate limit persists outside one request and does not call Polar on abuse',async()=>{
 const {env,created}=environment();for(let i=0;i<15;i++)await worker.fetch(request(valid),env);
 assert.equal(created(),1);
 assert.equal((await worker.fetch(request(valid),env)).status,429);
 assert.equal(created(),1);
});
test('only server-retrieved succeeded state confirms payment, mismatch and unknown refs fail',async()=>{
 const {env}=environment();
 assert.equal((await worker.fetch(status(),env)).status,404);
 await worker.fetch(request(valid),env);assert.equal((await(await worker.fetch(status(),env)).json()).status,'succeeded');
 for (const product_id of ['other','support-product',undefined]) {
   env.POLAR_FETCH=async()=>Response.json({product_id,currency:'usd',status:'succeeded',amount:199});
   assert.equal((await worker.fetch(status(),env)).status,409,String(product_id));
 }
 env.POLAR_FETCH=async()=>Response.json({product_id:'download-product',currency:'eur',status:'succeeded',amount:199});
 assert.equal((await worker.fetch(status(),env)).status,409);
});
test('webhook validates untouched payload, replay timestamp, signature and duplicates',async()=>{
 const {env}=environment();const raw=JSON.stringify({type:'order.paid',data:{id:'test-order'}});const now=new Date();const id='test-event';
 function signed(payload=raw,date=now){return new Request(ORIGIN+'/api/webhooks/polar',{method:'POST',headers:{'webhook-id':id,'webhook-timestamp':String(Math.floor(date.getTime()/1000)),'webhook-signature':new Webhook(secret).sign(id,date,raw)},body:payload});}
 assert.equal((await worker.fetch(signed(),env)).status,202);assert.equal((await worker.fetch(signed(),env)).status,202);
 assert.equal((await worker.fetch(signed(raw+' '),env)).status,403);
 assert.equal((await worker.fetch(signed(raw,new Date(Date.now()-600000)),env)).status,403);
 assert.equal((await worker.fetch(new Request(ORIGIN+'/api/webhooks/polar',{method:'POST',body:raw}),env)).status,403);
});
