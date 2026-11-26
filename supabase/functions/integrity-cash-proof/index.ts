import { createClient } from 'npm:@supabase/supabase-js@2.118.0';
const headers={'Content-Type':'application/json','Cache-Control':'no-store','Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'authorization,apikey,content-type,x-client-info','Access-Control-Allow-Methods':'POST,OPTIONS'};
const reply=(data:unknown,status=200)=>new Response(JSON.stringify(data),{status,headers});
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
Deno.serve(async req=>{
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers});
 if(req.method!=='POST')return reply({error:'Use POST.'},405);
 const client=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,{auth:{persistSession:false,autoRefreshToken:false}});
 let id='',claim='',claimed=false,deleted=false;
 try {
  const token=(req.headers.get('authorization')??'').replace(/^Bearer /i,'');
  const verified=await client.auth.getUser(token);
  if(verified.error||!verified.data.user)return reply({error:'Sign in again.'},401);
  const payload=JSON.parse(atob(token.split('.')[1].replace(/-/g,'+').replace(/_/g,'/')));
  if(!uuid.test(payload.session_id??''))return reply({error:'Sign in again.'},401);
  const raw=await req.text();if(raw.length>2000)return reply({error:'Request too large.'},413);
  const b=JSON.parse(raw);id=String(b.id??'');const business=String(b.business_id??'');
  if(!uuid.test(id)||!uuid.test(business))return reply({error:'Choose a cash record.'},400);
  claim=crypto.randomUUID();
  const lock=await client.rpc('integrity_cash_proof_claim',{p_actor:verified.data.user.id,p_business:business,p_session:payload.session_id,p_id:id,p_claim:claim});
  if(lock.error)return reply({error:'Receive this cash first. Its photo may already have been viewed or be opening on another device.'},409);
  claimed=true;
  const bucket=client.storage.from('integrity-cash-proofs'),path=lock.data as string;
  const download=await bucket.download(path);
  if(download.error){
   // A previous interrupted worker may already have removed the file.
   const status=String((download.error as any).statusCode??'');
   if(status==='404'||(download.error as any).error==='not_found'){
    deleted=true;await client.rpc('integrity_cash_proof_finish',{p_id:id,p_claim:claim,p_deleted:true});
   }
   throw new Error('download');
  }
  const bytes=new Uint8Array(await download.data.arrayBuffer());
  if(bytes.length>1048576||bytes[0]!==255||bytes[1]!==216)throw new Error('image');
  const removal=await bucket.remove([path]);if(removal.error)throw new Error('delete');
  deleted=true;
  const finished=await client.rpc('integrity_cash_proof_finish',{p_id:id,p_claim:claim,p_deleted:true});
  // Never expose bytes unless this worker still owns the claim and deletion completed.
  if(finished.error||finished.data!==true)throw new Error('finish');
  let binary='';for(let i=0;i<bytes.length;i+=8192)binary+=String.fromCharCode(...bytes.subarray(i,i+8192));
  return reply({image:btoa(binary)});
 } catch {
  if(claimed&&!deleted)await client.rpc('integrity_cash_proof_finish',{p_id:id,p_claim:claim,p_deleted:false});
  return reply({error:'Photo unavailable. Sync the cash record before trying again.'},503);
 }
});
