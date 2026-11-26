// Actual handler with isolated mocks; never calls live services.
import {readFileSync} from 'node:fs';import {stripTypeScriptTypes} from 'node:module';import vm from 'node:vm';import assert from 'node:assert/strict';
const source=stripTypeScriptTypes(readFileSync('supabase/functions/integrity-reset/index.ts','utf8').replace(/^import .*\n/,''));
const owner='dd33f35f-ec93-4bed-8181-a099e5ba65ad',other='77777777-7777-4777-8777-777777777777',sid='ffffffff-ffff-4fff-8fff-fffffffffff9',job='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa70';
for(const [mode,expected] of [['success',200],['wrong-owner',403],['expired-session',401],['wrong-password',403],['limited',429],['denied-begin',409],['storage-failure',503],['user-failure',503],['already-completed',200]]){
 let handler,files=0;const calls=[];
 const client={auth:{getUser:async()=>({data:{user:{id:mode==='wrong-owner'?other:owner,email:'private@example.test'}}}),signInWithPassword:async()=>{calls.push('password');return mode==='wrong-password'?{error:true}:{data:{user:{id:owner}}};},signOut:async()=>({}),admin:{getUserById:async id=>{assert.equal(id,other);return {data:{user:{id}}};},deleteUser:async id=>{assert.equal(id,other);calls.push('delete-user');return mode==='user-failure'?{error:true}:{};}}},rpc:async(name,args)=>{
  calls.push(name);
  if(name==='integrity_session_alive')return {data:mode!=='expired-session'};
  if(name==='integrity_login_guard'){assert.equal(args.p_bucket.length,64);return {data:mode!=='limited'};}
  if(name==='integrity_reset_begin')return mode==='denied-begin'?{error:{message:'Only cmulawuzi'}}:{data:{job_id:job,epoch:1,users:[other],completed:mode==='already-completed'}};
  if(name==='integrity_reset_files')return {data:files++===0?[{bucket:'integrity-payment-proofs',path:'fixture/photo.jpg'}]:[]};
  if(name==='integrity_reset_finish')return {data:true};throw Error(name);
 },storage:{from:bucket=>({remove:async paths=>{assert.equal(bucket,'integrity-payment-proofs');assert.equal(paths[0],'fixture/photo.jpg');calls.push('remove-photo');return mode==='storage-failure'?{error:true}:{};}})}};
 vm.runInContext(source,vm.createContext({Deno:{env:{get:()=>''},serve:fn=>handler=fn},createClient:()=>client,Response,Request,JSON,crypto,atob,Uint8Array,TextEncoder,Date}));
 const token='header.'+btoa(JSON.stringify({session_id:sid}))+'.sig';
 const r=await handler(new Request('https://fixture.invalid',{method:'POST',headers:{authorization:'Bearer '+token},body:JSON.stringify({business_id:job,request_id:job,confirm:'RESET ALL BUSINESS DATA',password:'private-test-password'})}));
 assert.equal(r.status,expected,mode);assert.equal(r.headers.get('cache-control'),'no-store');
 if(['wrong-owner','expired-session','wrong-password','limited'].includes(mode))assert(!calls.includes('integrity_reset_begin'));
 if(mode==='already-completed')assert(!calls.includes('remove-photo')&&!calls.includes('delete-user'));
 if(mode==='success')assert(calls.indexOf('password')<calls.indexOf('integrity_reset_begin')&&calls.at(-1)==='integrity_reset_finish');
 console.log('PASS reset Edge',mode);
}
