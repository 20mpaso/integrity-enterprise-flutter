// Exercise the actual Edge handler with isolated Auth, RPC and Storage mocks.
import {readFileSync} from 'node:fs';
import {stripTypeScriptTypes} from 'node:module';
import vm from 'node:vm';
import assert from 'node:assert/strict';
const source=stripTypeScriptTypes(readFileSync('supabase/functions/integrity-cash-proof/index.ts','utf8').replace(/^import .*\n/,''));
const id='11111111-1111-4111-8111-111111111111';
async function check(mode,expected){
 let handler;const calls=[];
 const client={auth:{getUser:async()=>mode==='auth'?{error:true,data:{}}:{data:{user:{id}}}},rpc:async(name,args)=>{
  calls.push([name,args]);if(name.endsWith('claim'))return mode==='claim'?{error:true}:{data:'private/path.jpg'};
  return {data:mode!=='stale'};
 },storage:{from:bucket=>{assert.equal(bucket,'integrity-cash-proofs');return {download:async()=>{calls.push(['download']);return mode==='download'?{error:{statusCode:'503'}}:mode==='missing'?{error:{statusCode:'404'}}:{data:new Blob([new Uint8Array([255,216,255,217])])};},remove:async paths=>{calls.push(['delete',paths]);return mode==='delete'?{error:true}:{};}}}}};
 const context=vm.createContext({Deno:{env:{get:()=>''},serve:fn=>handler=fn},createClient:()=>client,Response,Request,JSON,crypto,atob,btoa,Uint8Array,Blob});
 vm.runInContext(source,context);
 const token='header.'+btoa(JSON.stringify({session_id:id}))+'.sig';
 const r=await handler(new Request('https://fixture.invalid',{method:'POST',headers:{authorization:'Bearer '+token},body:JSON.stringify({business_id:id,id})}));
 assert.equal(r.status,expected,mode);assert.equal(r.headers.get('cache-control'),'no-store');const data=await r.json();
 if(mode==='success'){
  assert.equal(data.image,'/9j/2Q==');assert.deepEqual(calls.map(x=>x[0]),['integrity_cash_proof_claim','download','delete','integrity_cash_proof_finish']);assert.equal(calls.at(-1)[1].p_deleted,true);
 }else assert.equal(data.image,undefined);
 if(mode==='auth')assert.equal(calls.length,0);
 if(mode==='claim')assert.equal(calls.length,1);
 if(['download','delete'].includes(mode))assert.equal(calls.at(-1)[1].p_deleted,false);
 if(mode==='missing')assert.equal(calls.at(-1)[1].p_deleted,true);
 if(mode==='stale')assert.equal(calls.at(-1)[1].p_deleted,true);
 console.log('PASS Edge',mode);
}
for(const [m,status] of [['success',200],['auth',401],['claim',409],['download',503],['missing',503],['delete',503],['stale',503]])await check(m,status);
