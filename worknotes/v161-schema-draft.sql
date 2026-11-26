-- v1.6.1 cash submissions, view-once evidence, full report ledgers.
create table integrity_private.cash_submissions(
 id uuid primary key, business_id uuid not null references public.businesses(id),
 agent_id uuid not null, amount bigint not null check(amount>0 and amount<=1000000000000),
 destination text not null check(destination in ('bank','airtel','mpamba')),
 proof_path text not null unique, status text not null default 'pending' check(status in ('pending','received')),
 sent_at timestamptz not null default now(), created_by uuid not null references public.profiles(id),
 received_at timestamptz, received_by uuid references public.profiles(id),
 proof_state text not null default 'available' check(proof_state in ('available','processing','consumed')),
 proof_claim uuid, proof_claimed_at timestamptz, proof_viewed_by uuid references public.profiles(id), proof_deleted_at timestamptz,
 foreign key(business_id,agent_id) references public.business_members(business_id,id)
);
create index integrity_cash_business on integrity_private.cash_submissions(business_id,status,sent_at);
alter table integrity_private.cash_submissions enable row level security;
revoke all on integrity_private.cash_submissions from public,anon,authenticated;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('integrity-cash-proofs','integrity-cash-proofs',false,1048576,array['image/jpeg']);
create function integrity_private.cash_upload_access(path text,writing boolean) returns boolean language plpgsql stable security definer set search_path='' as $$
begin
 if not integrity_private.proof_access(path,true) then return false;end if;
 if not exists(select 1 from public.business_members where business_id=split_part(path,'/',1)::uuid and user_id=auth.uid() and role='sales_agent' and is_active) then return false;end if;
 return not writing or not exists(select 1 from integrity_private.cash_submissions where proof_path=path);
end $$;
revoke all on function integrity_private.cash_upload_access(text,boolean) from public,anon;
grant execute on function integrity_private.cash_upload_access(text,boolean) to authenticated;
create policy integrity_cash_proof_insert on storage.objects for insert to authenticated with check(bucket_id='integrity-cash-proofs' and integrity_private.cash_upload_access(name,true));
create policy integrity_cash_proof_own_read on storage.objects for select to authenticated using(bucket_id='integrity-cash-proofs' and integrity_private.cash_upload_access(name,false));
-- Managers can obtain cash images only through the one-time authenticated edge endpoint.
alter function integrity_private.account(uuid,text) rename to account_v160_core;
revoke all on function integrity_private.account_v160_core(uuid,text) from public,anon,authenticated;
create function integrity_private.account(b uuid,code text) returns uuid language plpgsql security definer set search_path='' as $$
declare a uuid;
begin
 if code<>'in_transit' then return integrity_private.account_v160_core(b,code);end if;
 insert into public.financial_accounts(business_id,account_code,account_name,account_type,created_by) values(b,code,'Cash awaiting receipt','other',auth.uid()) on conflict(business_id,account_code) do nothing;
 select id into strict a from public.financial_accounts where business_id=b and account_code=code;return a;
end $$;
revoke all on function integrity_private.account(uuid,text) from public,anon,authenticated;
alter function integrity_private.snapshot(uuid) rename to snapshot_v160_core;
revoke all on function integrity_private.snapshot_v160_core(uuid) from public,anon,authenticated;
create function integrity_private.snapshot(b uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare m public.business_members;r jsonb;
begin
 perform 1 from public.businesses where id=b for share;m:=integrity_private.member(b);r:=integrity_private.snapshot_v160_core(b);
 r:=r||jsonb_build_object('cash_version',1,'cash_submissions',(select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'agent',c.agent_id,'amount',c.amount,'destination',c.destination,'status',c.status,'sent_at',c.sent_at,'received_at',c.received_at,'received_by',c.received_by,'proof_state',c.proof_state,'proof_deleted_at',c.proof_deleted_at) order by c.sent_at,c.id),'[]') from integrity_private.cash_submissions c where c.business_id=b and (m.role in ('owner','accountant') or c.agent_id=m.id)));
 if m.role in ('owner','accountant') then
 r:=r||jsonb_build_object(
 'report_stock',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'at',created_at,'product',product_id,'member',custodian_member_id,'delta',quantity_change,'type',movement_type,'cost',round(coalesce(exact_cost,quantity_change*unit_cost)*100)::bigint) order by created_at,id),'[]') from public.stock_movements where business_id=b),
 'report_cash',(select coalesce(jsonb_agg(jsonb_build_object('id',t.id,'at',t.created_at,'account',a.account_code,'delta',round(case t.direction when 'in' then t.amount else -t.amount end*100)::bigint,'type',t.transaction_type) order by t.created_at,t.id),'[]') from public.financial_transactions t join public.financial_accounts a on a.id=t.account_id where t.business_id=b),
 'report_accounts',(select coalesce(jsonb_agg(jsonb_build_object('code',account_code,'opening',round(opening_balance*100)::bigint,'date',opening_balance_date)),'[]') from public.financial_accounts where business_id=b));
 end if;return r;
end $$;
revoke all on function integrity_private.snapshot(uuid) from public,anon;
grant execute on function integrity_private.snapshot(uuid) to authenticated;
alter function integrity_private.command(uuid,uuid,jsonb) rename to command_v160_core;
revoke all on function integrity_private.command_v160_core(uuid,uuid,jsonb) from public,anon,authenticated;
create function integrity_private.command(b uuid,op uuid,body jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare m public.business_members;p jsonb;h text;old public.transaction_operations;c integrity_private.cash_submissions;amt bigint;e jsonb;rev bigint;src uuid;dest uuid;
begin
 perform 1 from public.businesses where id=b for update;m:=integrity_private.member(b);
 if body->>'kind'<>'cash' then
  if body->>'kind'='event' and (body#>>'{payload,from}'='in_transit' or body#>>'{payload,to}'='in_transit' or body#>>'{payload,account}'='in_transit') then raise exception 'Use cash receipt notifications for cash in transit.';end if;
  if body->>'kind'='void' and exists(select 1 from public.transaction_operations where business_id=b and operation_key=(body#>>'{payload,id}')::uuid and result_data#>>'{event,type}' in ('cash_sent','cash_received')) then raise exception 'Cash submissions and receipts are permanent records.';end if;
  return integrity_private.command_v160_core(b,op,body);
 end if;
 if op is null or body is null or jsonb_typeof(body)<>'object' or octet_length(body::text)>100000 then raise exception 'Invalid operation.';end if;
 h:=encode(extensions.digest(body::text,'sha256'),'hex');
 select * into old from public.transaction_operations where business_id=b and operation_key=op;
 if found then
  if old.created_by<>auth.uid() or old.request_hash<>h or old.operation_type<>'integrity_command' or old.operation_status<>'completed' then raise exception 'Operation identifier already used.';end if;
  return jsonb_build_object('operation_id',op,'snapshot',integrity_private.snapshot(b));
 end if;
 p:=body->'payload';if jsonb_typeof(p) is distinct from 'object' then raise exception 'Invalid cash submission.';end if;
 if p->>'action'='send' then
  if m.role<>'sales_agent' then raise sqlstate '42501' using message='Sales agent access required.';end if;
  amt:=integrity_private.whole(p->'amount',1);
  if coalesce(p->>'destination','') not in ('bank','airtel','mpamba') then raise exception 'Choose Bank, Airtel Money or Mpamba.';end if;
  if coalesce(p->>'cash_proof_path','')='' or not integrity_private.cash_upload_access(p->>'cash_proof_path',true) or not exists(select 1 from storage.objects where bucket_id='integrity-cash-proofs' and name=p->>'cash_proof_path' and coalesce((metadata->>'size')::bigint,0) between 1 and 1048576 and metadata->>'mimetype'='image/jpeg') then raise exception 'Upload your cash proof photo before sending.';end if;
  src:=integrity_private.money_entry(b,op,'agent:'||m.id,-amt,'transfer');dest:=integrity_private.money_entry(b,op,'in_transit',amt,'transfer');
  insert into integrity_private.cash_submissions(id,business_id,agent_id,amount,destination,proof_path,created_by) values(op,b,m.id,amt,p->>'destination',p->>'cash_proof_path',auth.uid());
  e:=jsonb_build_object('type','cash_sent','agent',m.id,'from','agent:'||m.id,'to','in_transit','destination',p->>'destination','amount',amt,'cash_id',op);
 elsif p->>'action'='receive' then
  if m.role not in ('owner','accountant') then raise sqlstate '42501' using message='Owner or Accountant access required.';end if;
  select * into c from integrity_private.cash_submissions where business_id=b and id=(p->>'cash_id')::uuid for update;
  if not found or c.status<>'pending' then raise exception 'Cash submission has already been received or is unavailable.';end if;
  amt:=c.amount;src:=integrity_private.money_entry(b,op,'in_transit',-amt,'transfer');dest:=integrity_private.money_entry(b,op,c.destination,amt,'transfer');
  update integrity_private.cash_submissions set status='received',received_at=now(),received_by=auth.uid() where id=c.id;
  e:=jsonb_build_object('type','cash_received','agent',c.agent_id,'from','in_transit','to',c.destination,'amount',amt,'cash_id',c.id);
 else raise exception 'Unknown cash action.';end if;
 insert into public.account_transfers(id,business_id,transfer_number,source_account_id,destination_account_id,amount,received_amount,transfer_status,created_by) values(op,b,op::text,src,dest,amt/100.0,amt/100.0,'completed',auth.uid());
 update public.businesses set sync_revision=sync_revision+1 where id=b returning sync_revision into rev;
 e:=e||jsonb_build_object('id',op,'date',to_char(now() at time zone 'Africa/Blantyre','YYYY-MM-DD'),'at',now(),'recorded_at',body->>'created_at','note','');
 insert into public.transaction_operations(business_id,operation_key,operation_type,request_hash,operation_status,reference_id,result_data,created_by) values(b,op,'integrity_command',h,'completed',op,jsonb_build_object('revision',rev,'event',e),auth.uid());
 return jsonb_build_object('operation_id',op,'snapshot',integrity_private.snapshot(b));
end $$;
revoke all on function integrity_private.command(uuid,uuid,jsonb) from public,anon;
grant execute on function integrity_private.command(uuid,uuid,jsonb) to authenticated;
-- Service-only claim/finalization for the authenticated edge function.
create function public.integrity_cash_proof_claim(p_actor uuid,p_business uuid,p_session uuid,p_id uuid,p_claim uuid) returns text language plpgsql security definer set search_path='' as $$
declare c integrity_private.cash_submissions;
begin
 perform 1 from public.businesses where id=p_business for update;
 perform integrity_private.require_manager(p_actor,p_business,p_session,array['owner','accountant']);
 if p_claim is null then raise exception 'Invalid proof claim.';end if;
 select * into c from integrity_private.cash_submissions where business_id=p_business and id=p_id for update;
 if not found or c.status<>'received' then raise exception 'Receive this cash submission before opening its photo.';end if;
 if c.proof_state='consumed' then raise exception 'This photo has already been opened and deleted.';end if;
 if c.proof_state='processing' and c.proof_claimed_at>now()-interval '5 minutes' then raise exception 'This photo is being opened. Try again later.';end if;
 update integrity_private.cash_submissions set proof_state='processing',proof_claim=p_claim,proof_claimed_at=now(),proof_viewed_by=p_actor where id=p_id;
 return c.proof_path;
end $$;
create function public.integrity_cash_proof_finish(p_id uuid,p_claim uuid,p_deleted boolean) returns boolean language plpgsql security definer set search_path='' as $$
declare b uuid;
begin
 select business_id into b from integrity_private.cash_submissions where id=p_id;
 perform 1 from public.businesses where id=b for update;
 update integrity_private.cash_submissions set proof_state=case when p_deleted then 'consumed' else 'available' end,proof_deleted_at=case when p_deleted then now() else null end,proof_claim=null,proof_claimed_at=null,proof_viewed_by=case when p_deleted then proof_viewed_by else null end where id=p_id and proof_claim=p_claim and proof_state='processing';
 if not found then return false;end if;
 update public.businesses set sync_revision=sync_revision+1 where id=b;return true;
end $$;
revoke all on function public.integrity_cash_proof_claim(uuid,uuid,uuid,uuid,uuid),public.integrity_cash_proof_finish(uuid,uuid,boolean) from public,anon,authenticated;
grant execute on function public.integrity_cash_proof_claim(uuid,uuid,uuid,uuid,uuid),public.integrity_cash_proof_finish(uuid,uuid,boolean) to service_role;

create or replace function integrity_private.list_locations(a uuid,b uuid,s uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
begin
 perform integrity_private.require_manager(a,b,s,array['owner']);
 return coalesce((select jsonb_agg(jsonb_build_object('id',id,'district_name',district_name,'abbreviation',abbreviation) order by district_name,id) from integrity_private.business_locations where business_id=b),'[]'::jsonb);
end $$;
create or replace function integrity_private.save_location(a uuid,b uuid,s uuid,l uuid,n text,abbr text) returns uuid
language plpgsql security definer set search_path='' as $$
declare result uuid;
begin
 perform 1 from public.businesses where id=b for update;
 perform integrity_private.require_manager(a,b,s,array['owner']);
 n:=trim(n);abbr:=upper(trim(abbr));
 if n is null or length(n) not between 1 and 100 or abbr is null or abbr !~ '^[A-Z]{1,6}$' then raise exception 'Enter district name and abbreviation.';end if;
 if l is null then
  insert into integrity_private.business_locations(business_id,district_name,abbreviation,created_by) values(b,n,abbr,a) returning id into result;
 else
  update integrity_private.business_locations set district_name=n,abbreviation=abbr,updated_at=now() where id=l and business_id=b returning id into result;
  if result is null then raise exception 'Location unavailable.';end if;
 end if;
 return result;
end $$;
