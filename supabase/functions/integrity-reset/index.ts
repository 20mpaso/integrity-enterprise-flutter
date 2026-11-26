import {createClient} from 'npm:@supabase/supabase-js@2.118.0';
const url=Deno.env.get('SUPABASE_URL')!,key=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,anon=Deno.env.get('SUPABASE_ANON_KEY')!;
const options={auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}};
const headers={'Content-Type':'application/json','Cache-Control':'no-store','Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'authorization,apikey,content-type,x-client-info'};
const reply=(data:unknown,status=200)=>new Response(JSON.stringify(data),{status,headers});
const fail=(error:string,status=400)=>reply({error},status);
const owner='dd33f35f-ec93-4bed-8181-a099e5ba65ad';
Deno.serve(async req=>{
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers});
 if(req.method!=='POST')return fail('Use POST.',405);
 try {
  const raw=await req.text();if(raw.length>12000)return fail('Request too large.',413);
  const b=JSON.parse(raw);
  if(!/^[0-9a-f-]{36}$/.test(b.request_id??''))return fail('Reset request required.');
  if(b.confirm!=='RESET ALL BUSINESS DATA'||typeof b.password!=='string'||!b.password)return fail('Enter the admin password and confirm Reset Data.');
  const client=createClient(url,key,options), token=(req.headers.get('authorization')??'').replace(/^Bearer /,'');
  const verified=await client.auth.getUser(token);
  if(verified.error||verified.data.user?.id!==owner)return fail('Only cmulawuzi can reset this business.',403);
  let sid='';try{let p=token.split('.')[1].replaceAll('-','+').replaceAll('_','/');sid=JSON.parse(atob(p.padEnd(Math.ceil(p.length/4)*4,'='))).session_id;}catch{/* fail closed */}
  const alive=await client.rpc('integrity_session_alive',{p_user:owner,p_session:sid});
  if(alive.error||alive.data!==true)return fail('Sign in again before resetting.',401);
  const limited=await client.rpc('integrity_login_guard',{p_bucket:Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode('integrity-reset-'+owner)))).map(x=>x.toString(16).padStart(2,'0')).join(''),p_limit:5});
  if(limited.error||limited.data!==true)return fail('Too many reset attempts. Try again in 15 minutes.',429);
  const auth=createClient(url,anon,options);
  const signed=await auth.auth.signInWithPassword({email:verified.data.user.email!,password:b.password});
  if(signed.error||signed.data.user?.id!==owner)return fail('The cmulawuzi password is incorrect.',403);
  // Reauthentication session is short-lived; do not revoke the app session.
  await auth.auth.signOut({scope:'local'});
  const args={p_actor:owner,p_business:b.business_id,p_session:sid};
  const begin=await client.rpc('integrity_reset_begin',{...args,p_request:b.request_id});
  if(begin.error)return fail(begin.error.message,409);
  if(begin.data.completed)return reply({success:true,reset_epoch:begin.data.epoch});
  const job=begin.data,argsJob={...args,p_job:job.job_id};
  // Bounded execution is resumable. A retry returns the same unfinished job.
  const deadline=Date.now()+12000;
  while(Date.now()<deadline){
   const files=await client.rpc('integrity_reset_files',argsJob);
   if(files.error)throw Error('Photo cleanup is incomplete. Retry Reset Data to finish.');
   if(!files.data.length)break;
   for(const bucket of ['integrity-payment-proofs','integrity-cash-proofs']){
    const names=files.data.filter((x:any)=>x.bucket===bucket).map((x:any)=>x.path);
    if(names.length){const removed=await client.storage.from(bucket).remove(names);if(removed.error)throw Error('Photo cleanup is incomplete. Retry Reset Data to finish.');}
   }
  }
  for(const uid of job.users){
   if(Date.now()>deadline)throw Error('Cleanup is still in progress. Retry Reset Data to finish.');
   // A retry may encounter an already deleted identity.
   const existing=await client.auth.admin.getUserById(uid);
   if(existing.error && existing.error.status!==404)throw Error('User cleanup is incomplete. Retry Reset Data to finish.');
   if(existing.data?.user){const removed=await client.auth.admin.deleteUser(uid);if(removed.error)throw Error('User cleanup is incomplete. Retry Reset Data to finish.');}
  }
  const finish=await client.rpc('integrity_reset_finish',argsJob);
  if(finish.error)throw Error('Cleanup is still in progress. Retry Reset Data to finish.');
  return reply({success:true,reset_epoch:job.epoch});
 }catch(e){return fail(e instanceof Error && /cleanup|Cleanup/.test(e.message)?e.message:'Reset could not be completed. Check your connection and retry.',503);}
});
