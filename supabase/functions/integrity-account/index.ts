import { createClient } from 'npm:@supabase/supabase-js@2.118.0';
const url=Deno.env.get('SUPABASE_URL')!;
const serviceKey=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const publicKey=Deno.env.get('SUPABASE_ANON_KEY')!;
const options={auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}};
const db=()=>createClient(url,serviceKey,options);
const headers={'Content-Type':'application/json','Cache-Control':'no-store','Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'authorization,apikey,content-type,x-client-info','Access-Control-Allow-Methods':'POST,OPTIONS'};
const respond=(data:unknown,status=200)=>new Response(JSON.stringify(data),{status,headers});
const fail=(message='Request could not be completed.',status=400)=>respond({error:message},status);
const validUser=/^[a-z0-9][a-z0-9_.-]{2,31}$/;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const validPassword=(value:unknown):value is string=>typeof value==='string'&&Array.from(value).length>=8;
const internalEmail=(email:string)=>email.endsWith('@username.integrity.invalid');
async function hash(s:string){return Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(s)))).map(x=>x.toString(16).padStart(2,'0')).join('');}
async function context(client:ReturnType<typeof db>,uid:string){
 const profile=await client.from('profiles').select('id,username,full_name,phone,is_active,must_change_password').eq('id',uid).maybeSingle();
 if(profile.error)throw new Error('Profile unavailable');
 if(!profile.data?.is_active)return null;
 const result=await client.from('business_members').select('id,business_id,role,businesses!inner(business_name,is_active)').eq('user_id',uid).eq('is_active',true);
 if(result.error)throw new Error('Membership unavailable');
 const memberships=(result.data??[]).filter((r:any)=>r.businesses.is_active).map((r:any)=>({id:r.id,business_id:r.business_id,role:r.role,business_name:r.businesses.business_name}));
 return memberships.length?{profile:profile.data,memberships}:null;
}
Deno.serve(async req=>{
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers});
 if(req.method!=='POST')return fail('Use POST.',405);
 const start=Date.now();
 const loginFailure=async(status=401)=>{await new Promise(r=>setTimeout(r,Math.max(0,650-(Date.now()-start))));return fail(status===429?'Too many attempts. Try again in 15 minutes.':'Unable to sign in. Check your details and account access.',status);};
 let b:any;
 try{const raw=await req.text();if(raw.length>12000)return fail('Request too large.',413);b=JSON.parse(raw);if(!b||typeof b!=='object')return fail();}catch{return fail();}
 const client=db();
 try{
  if(b.action==='login'){
   const username=String(b.username??'').trim().toLowerCase();
   const password=typeof b.password==='string'?b.password:'';
   const limits=await Promise.all([
    client.rpc('integrity_login_guard',{p_bucket:await hash('username:'+username.slice(0,64)),p_limit:10}),
    client.rpc('integrity_login_guard',{p_bucket:await hash('login-global'),p_limit:500})]);
   if(limits.some(x=>x.error))return fail('Sign-in is temporarily unavailable.',503);
   if(limits.some(x=>x.data!==true))return await loginFailure(429);
   if(!validUser.test(username)||!password)return await loginFailure();
   const found=await client.from('profiles').select('id').eq('username',username).maybeSingle();
   if(found.error)return fail('Sign-in is temporarily unavailable.',503);
   let email='unknown-'+crypto.randomUUID()+'@integrity.invalid';
   if(found.data){const user=await client.auth.admin.getUserById(found.data.id);if(!user.error&&user.data.user?.email)email=user.data.user.email;}
   const auth=createClient(url,publicKey,options);
   const signed=await auth.auth.signInWithPassword({email,password});
   if(signed.error||!signed.data.session||!found.data||signed.data.user.id!==found.data.id)return await loginFailure();
   const info=await context(client,signed.data.user.id);
   if(!info){await auth.auth.signOut({scope:'local'});return await loginFailure();}
   return respond({refresh_token:signed.data.session.refresh_token,access_token:signed.data.session.access_token,context:info});
  }
  const header=req.headers.get('authorization')??'';
  if(!header.startsWith('Bearer '))return fail('Please sign in again.',401);
  const token=header.slice(7),verified=await client.auth.getUser(token);
  if(verified.error||!verified.data.user)return fail('Please sign in again.',401);
  const uid=verified.data.user.id;
  let sid='';
  try{let part=token.split('.')[1].replaceAll('-','+').replaceAll('_','/');part=part.padEnd(Math.ceil(part.length/4)*4,'=');sid=JSON.parse(atob(part)).session_id;}catch{/* fail closed */}
  if(!uuid.test(sid))return fail('Please sign in again.',401);
  const alive=await client.rpc('integrity_session_alive',{p_user:uid,p_session:sid});
  if(alive.error)return fail('Session verification is unavailable.',503);
  if(alive.data!==true)return fail('Please sign in again.',401);
  const info=await context(client,uid);
  if(!info)return fail('Business access is disabled.',403);
  if(b.action==='session')return respond(info);
  if(b.action==='change_password'){
   if(!validPassword(b.password))return fail('Use at least 8 characters.');
   // Read the reset generation before Auth changes the password. A later owner
   // reset must never be cleared by this in-flight password change.
   const before=await client.from('profiles').select('password_reset_at').eq('id',uid).single();
   if(before.error)return fail('Password change is temporarily unavailable.',503);
   const stillAlive=await client.rpc('integrity_session_alive',{p_user:uid,p_session:sid});
   if(stillAlive.error)return fail('Session verification is unavailable.',503);
   if(stillAlive.data!==true)return fail('Your account was reset. Sign in with the latest password.',401);
   const changed=await client.auth.admin.updateUserById(uid,{password:b.password});
   if(changed.error)return fail(changed.error.code==='same_password'?'Choose a password different from your current password.':'Password could not be changed. Use at least 8 characters and try again.');
   // Auth revokes the previous sessions when the password changes. Never call
   // signOut with the now-invalid old token: that caused the v1.4 change loop.
   const auth=createClient(url,publicKey,options);
   const signed=await auth.auth.signInWithPassword({email:verified.data.user.email!,password:b.password});
   if(signed.error||!signed.data.session)return fail('Password saved. Sign in with your new password to continue.',401);
   let update=client.from('profiles').update({must_change_password:false,updated_at:new Date().toISOString()}).eq('id',uid);
   update=before.data.password_reset_at===null?update.is('password_reset_at',null):update.eq('password_reset_at',before.data.password_reset_at);
   const saved=await update.select('id');
   if(saved.error||saved.data?.length!==1){
    await auth.auth.signOut({scope:'local'});
    return fail('Account changed during this request. Sign in again; if the owner reset it, ask for the latest temporary password.',401);
   }
   const updated=await context(client,uid);
   if(!updated||updated.profile.must_change_password){await auth.auth.signOut({scope:'local'});return fail('Account access changed. Sign in again.',401);}
   return respond({success:true,refresh_token:signed.data.session.refresh_token,access_token:signed.data.session.access_token,context:updated});
  }
  if(info.profile.must_change_password)return fail('Change your temporary password first.',403);
  const business=String(b.business_id??'');
  if(['list_locations','save_location'].includes(b.action)){
   if(!uuid.test(business)||!info.memberships.some(m=>m.business_id===business&&m.role==='owner'))return fail('Owner access is required.',403);
   const args:any={p_actor:uid,p_business:business,p_session:sid};
   if(b.action==='save_location'){
    const id=b.location_id==null?null:String(b.location_id);
    if(id!==null&&!uuid.test(id))return fail('Choose a location.');
    args.p_location=id;args.p_name=String(b.district_name??'').trim();args.p_abbreviation=String(b.abbreviation??'').trim().toUpperCase();
   }
   const result=await client.rpc(b.action==='list_locations'?'integrity_list_locations':'integrity_save_location',args);
   if(result.error)return fail(result.error.code==='23505'?'That district name or abbreviation already exists.':'Locations could not be saved or loaded. Check access, district name and abbreviation.',409);
   return respond(b.action==='list_locations'?{locations:result.data}:{success:true,location_id:result.data});
  }
  if(!uuid.test(business)||!info.memberships.some(m=>m.business_id===business&&m.role==='owner'))return fail('Administrator access is required.',403);
  if(b.action==='list_users'){
   const page=Number.isInteger(b.page)&&b.page>=0?b.page:0;
   const result=await client.from('business_members').select('id,user_id,role,is_active,location_id,profiles!inner(username,full_name,phone,is_active)').eq('business_id',business).order('created_at').order('id').range(page*50,page*50+49);
   if(result.error)return fail('Users could not be loaded.',503);
   const users=await Promise.all((result.data??[]).map(async r=>{const auth=await client.auth.admin.getUserById(r.user_id);return {...r,email:internalEmail(auth.data?.user?.email??'')?'':auth.data?.user?.email??''};}));
   return respond({users,has_more:users.length===50});
  }
  if(b.action==='create_user'||b.action==='update_user'){
   const username=String(b.username??'').trim().toLowerCase(),name=String(b.full_name??'').trim(),phone=String(b.phone??'').trim();
   if(!validUser.test(username)||!name||name.length>150||phone.length>30||!['accountant','sales_agent'].includes(b.role)||typeof b.is_active!=='boolean')return fail('Check the user details.');
   const create=b.action==='create_user';let target=String(b.user_id??''),password='';
   if(create){
    const email=String(b.email??'').trim();
    if(email&&(!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)||email.length>254||internalEmail(email.toLowerCase())))return fail('Enter a valid email address.');
    const exists=await client.from('profiles').select('id').eq('username',username).maybeSingle();
    if(exists.error)return fail('Account creation is unavailable.',503);
    if(exists.data)return fail('That username is already in use.',409);
    if(!validPassword(b.password))return fail('Enter a temporary password of at least 8 characters.');
    password=b.password;
    const authEmail=email||crypto.randomUUID()+'@username.integrity.invalid';
    const added=await client.auth.admin.createUser({email:authEmail,password,email_confirm:true});
    if(added.error||!added.data.user)return fail('Unable to create the account. The email may already be in use.',409);
    target=added.data.user.id;
   }else if(!uuid.test(target))return fail('Choose a user.');
   const saved=await client.rpc('integrity_save_member_v152',{p_actor:uid,p_business:business,p_user:target,p_username:username,p_name:name,p_phone:phone,p_role:b.role,p_active:b.is_active,p_create:create,p_location:b.location_id||null,p_location_supplied:Object.hasOwn(b,'location_id'),p_session:sid});
   if(saved.error){
    if(create){const removed=await client.auth.admin.deleteUser(target);if(removed.error)return fail('Account setup is incomplete. Contact the owner before retrying.',503);}
    return fail('Details could not be saved. Check username availability and permissions.',409);
   }
   return respond({success:true,user_id:target});
  }
  if(b.action==='delete_user'){
   const target=String(b.user_id??'');
   if(!uuid.test(target)||target===uid)return fail('Choose an Accountant or Sales Agent.');
   const checked=await client.rpc('integrity_check_delete_member',{p_actor:uid,p_business:business,p_user:target,p_session:sid});
   if(checked.error)return fail(checked.error.message.includes('recorded activity')?'This user has recorded activity and cannot be deleted. Deactivate the account instead.':'This user cannot be deleted. Check permissions and business memberships.',409);
   // Database delete triggers repeat history checks under the business lock.
   // This protects the gap between preflight and Auth deletion from new activity.
   const removed=await client.auth.admin.deleteUser(target);
   if(removed.error)return fail('User could not be deleted. New activity or linked records may exist. Refresh and try again; deactivate users with history.',409);
   return respond({success:true});
  }
  if(b.action==='reset_password'){
   const target=String(b.user_id??'');if(!uuid.test(target)||target===uid)return fail('Choose an Accountant or Sales Agent.');
   if(!validPassword(b.password))return fail('Enter a temporary password of at least 8 characters.');
   // This database operation rechecks owner status and blocks all pre-reset sessions.
   const lock=await client.rpc('integrity_prepare_password_reset',{p_actor:uid,p_business:business,p_user:target});
   if(lock.error)return fail('This account cannot be reset here.',403);
   const password=b.password;
   const changed=await client.auth.admin.updateUserById(target,{password});
   if(changed.error)return fail('Reset was started but could not finish. Retry the reset.',503);
   return respond({success:true});
  }
  return fail('Unknown account action.');
 }catch{return fail('The service is temporarily unavailable. Please try again.',503);}
});
