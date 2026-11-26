-- Additive location management and deletion protection; never rewrite receipt history.
create table integrity_private.business_locations (
 id uuid primary key default gen_random_uuid(),
 business_id uuid not null references public.businesses(id),
 district_name text not null check(length(trim(district_name)) between 1 and 100),
 abbreviation text not null check(abbreviation ~ '^[A-Z]{1,6}$'),
 created_by uuid not null references public.profiles(id),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(business_id,id), unique(business_id,abbreviation)
);
create unique index integrity_location_district on integrity_private.business_locations(business_id,lower(trim(district_name)));
alter table integrity_private.business_locations enable row level security;
revoke all on integrity_private.business_locations from public,anon,authenticated;
alter table public.business_members add column location_id uuid;
alter table public.business_members add constraint integrity_member_district_fk foreign key(business_id,location_id) references integrity_private.business_locations(business_id,id);
create index integrity_member_district on public.business_members(business_id,location_id);

-- Only server-authenticated administrative actions may use this context.
create function integrity_private.require_manager(a uuid,b uuid,s uuid,roles text[]) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not public.integrity_session_alive(a,s) or not exists(
  select 1 from public.business_members m join public.profiles p on p.id=m.user_id
  join public.businesses biz on biz.id=m.business_id
  where m.user_id=a and m.business_id=b and m.role=any(roles) and m.is_active
  and p.is_active and not p.must_change_password and biz.is_active
 ) then raise sqlstate '42501' using message='Administrative access required.';end if;
end $$;
revoke all on function integrity_private.require_manager(uuid,uuid,uuid,text[]) from public,anon,authenticated;

create function integrity_private.list_locations(a uuid,b uuid,s uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
begin
 perform integrity_private.require_manager(a,b,s,array['owner','accountant']);
 return coalesce((select jsonb_agg(jsonb_build_object('id',id,'district_name',district_name,'abbreviation',abbreviation) order by district_name,id) from integrity_private.business_locations where business_id=b),'[]'::jsonb);
end $$;
create function integrity_private.save_location(a uuid,b uuid,s uuid,l uuid,n text,abbr text) returns uuid
language plpgsql security definer set search_path='' as $$
declare result uuid;
begin
 perform 1 from public.businesses where id=b for update;
 perform integrity_private.require_manager(a,b,s,array['owner','accountant']);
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
create function public.integrity_list_locations(p_actor uuid,p_business uuid,p_session uuid) returns jsonb language sql security invoker set search_path='' as $$select integrity_private.list_locations(p_actor,p_business,p_session)$$;
create function public.integrity_save_location(p_actor uuid,p_business uuid,p_session uuid,p_location uuid,p_name text,p_abbreviation text) returns uuid language sql security invoker set search_path='' as $$select integrity_private.save_location(p_actor,p_business,p_session,p_location,p_name,p_abbreviation)$$;
revoke all on function integrity_private.list_locations(uuid,uuid,uuid),integrity_private.save_location(uuid,uuid,uuid,uuid,text,text),public.integrity_list_locations(uuid,uuid,uuid),public.integrity_save_location(uuid,uuid,uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function integrity_private.list_locations(uuid,uuid,uuid),integrity_private.save_location(uuid,uuid,uuid,uuid,text,text),public.integrity_list_locations(uuid,uuid,uuid),public.integrity_save_location(uuid,uuid,uuid,uuid,text,text) to service_role;

create function integrity_private.save_member_location(p_actor uuid,p_business uuid,p_user uuid,p_username text,p_name text,p_phone text,p_role text,p_active boolean,p_create boolean,p_location uuid,p_location_supplied boolean,p_session uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
 perform 1 from public.businesses where id=p_business for update;
 perform integrity_private.require_manager(p_actor,p_business,p_session,array['owner']);
 if p_location_supplied and (p_location is null or not exists(select 1 from integrity_private.business_locations where id=p_location and business_id=p_business)) then raise exception 'Choose a location in this business.';end if;
 perform public.integrity_save_member(p_actor,p_business,p_user,p_username,p_name,p_phone,p_role,p_active,p_create);
 -- Older clients omit location and must not clear a previously assigned location.
 if p_location_supplied then update public.business_members set location_id=p_location where business_id=p_business and user_id=p_user;end if;
end $$;
create function public.integrity_save_member_v152(p_actor uuid,p_business uuid,p_user uuid,p_username text,p_name text,p_phone text,p_role text,p_active boolean,p_create boolean,p_location uuid,p_location_supplied boolean,p_session uuid) returns void language sql security invoker set search_path='' as $$select integrity_private.save_member_location(p_actor,p_business,p_user,p_username,p_name,p_phone,p_role,p_active,p_create,p_location,p_location_supplied,p_session)$$;
revoke all on function integrity_private.save_member_location(uuid,uuid,uuid,text,text,text,text,boolean,boolean,uuid,boolean,uuid),public.integrity_save_member_v152(uuid,uuid,uuid,text,text,text,text,boolean,boolean,uuid,boolean,uuid) from public,anon,authenticated;
grant execute on function integrity_private.save_member_location(uuid,uuid,uuid,text,text,text,text,boolean,boolean,uuid,boolean,uuid),public.integrity_save_member_v152(uuid,uuid,uuid,text,text,text,text,boolean,boolean,uuid,boolean,uuid) to service_role;

-- Check both relational references and historical JSON/text references, including
-- records created by another user for this agent. Login/setup records are not sales history.
create function integrity_private.assert_no_user_history(u uuid) returns void
language plpgsql security definer set search_path='' as $$
declare ids uuid[]; all_ids text[]; r record; hit boolean; business uuid;
begin
 for business in select distinct business_id from public.business_members where user_id=u order by business_id loop
  perform 1 from public.businesses where id=business for update;
 end loop;
 select coalesce(array_agg(id),'{}'::uuid[]) into ids from public.business_members where user_id=u;
 all_ids:=array_append(ids::text[],u::text);
 for r in
  select ns.nspname,cl.relname,src.attname,k.confrelid
  from pg_catalog.pg_constraint k
  join pg_catalog.pg_class cl on cl.oid=k.conrelid
  join pg_catalog.pg_namespace ns on ns.oid=cl.relnamespace
  cross join lateral unnest(k.conkey,k.confkey) keys(source_key,target_key)
  join pg_catalog.pg_attribute src on src.attrelid=k.conrelid and src.attnum=keys.source_key
  join pg_catalog.pg_attribute target on target.attrelid=k.confrelid and target.attnum=keys.target_key
  where k.contype='f' and ns.nspname in ('public','integrity_private')
  and k.confrelid in ('auth.users'::regclass,'public.profiles'::regclass,'public.business_members'::regclass)
  and target.attname='id' and cl.oid not in ('public.profiles'::regclass,'public.business_members'::regclass)
 loop
  execute format('select exists(select 1 from %I.%I where %I=any($1))',r.nspname,r.relname,r.attname)
    into hit using case when r.confrelid='public.business_members'::regclass then ids else array[u] end;
  if hit then raise exception 'User has recorded activity; deactivate the account instead.' using errcode='23503';end if;
 end loop;
 if exists(select 1 from integrity_private.deliveries where from_location=any(ids::text[]) or to_location=any(ids::text[]))
 or exists(select 1 from public.financial_accounts where account_code in (select 'agent:'||v from unnest(ids) v)) then
  raise exception 'User has recorded activity; deactivate the account instead.' using errcode='23503';
 end if;
 -- Cover audit payloads and operation snapshots even if an entry was reversed.
 for r in select n.nspname,c.relname,a.attname from pg_catalog.pg_attribute a
  join pg_catalog.pg_class c on c.oid=a.attrelid join pg_catalog.pg_namespace n on n.oid=c.relnamespace
  where n.nspname in ('public','integrity_private') and c.relkind='r' and a.attnum>0 and not a.attisdropped and a.atttypid in ('json'::regtype,'jsonb'::regtype)
 loop
  execute format('select exists(select 1 from %I.%I t where exists(select 1 from unnest($1) ref where t.%I::text like ''%%''||ref||''%%''))',r.nspname,r.relname,r.attname) into hit using all_ids;
  if hit then raise exception 'User has recorded activity; deactivate the account instead.' using errcode='23503';end if;
 end loop;
end $$;
revoke all on function integrity_private.assert_no_user_history(uuid) from public,anon,authenticated;

create function integrity_private.check_delete_member(a uuid,b uuid,u uuid,s uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
 perform 1 from public.businesses where id=b for update;
 perform integrity_private.require_manager(a,b,s,array['owner']);
 if u=a or not exists(select 1 from public.business_members where business_id=b and user_id=u and role in ('accountant','sales_agent'))
 or exists(select 1 from public.business_members where user_id=u and business_id<>b) then raise sqlstate '42501' using message='This user cannot be deleted here.';end if;
 perform integrity_private.assert_no_user_history(u);
end $$;
create function public.integrity_check_delete_member(p_actor uuid,p_business uuid,p_user uuid,p_session uuid) returns void language sql security invoker set search_path='' as $$select integrity_private.check_delete_member(p_actor,p_business,p_user,p_session)$$;
revoke all on function integrity_private.check_delete_member(uuid,uuid,uuid,uuid),public.integrity_check_delete_member(uuid,uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function integrity_private.check_delete_member(uuid,uuid,uuid,uuid),public.integrity_check_delete_member(uuid,uuid,uuid,uuid) to service_role;

create function integrity_private.guard_user_deletion() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_table_name='profiles' then perform integrity_private.assert_no_user_history(old.id);
 else perform integrity_private.assert_no_user_history(old.user_id);end if;
 return old;
end $$;
revoke all on function integrity_private.guard_user_deletion() from public,anon,authenticated;
create trigger integrity_profile_history_guard before delete on public.profiles for each row execute function integrity_private.guard_user_deletion();
create trigger integrity_member_history_guard before delete on public.business_members for each row execute function integrity_private.guard_user_deletion();

CREATE OR REPLACE FUNCTION integrity_private.command(b uuid, op uuid, body jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare m public.business_members;old public.transaction_operations;hash text;kind text;typ text;e jsonb;x jsonb;lines jsonb:='[]';product public.products;v_id uuid;v_account uuid;other_account uuid;v_supplier uuid;v_category uuid;q bigint;price bigint;discount bigint;cost bigint;amount bigint;total bigint:=0;gross bigint:=0;discounts bigint:=0;revision bigint;r jsonb;sale jsonb;target uuid;sm record;ft record;settings jsonb;delivery integrity_private.deliveries;receipt_prefix text;receipt_sequence bigint;district_abbreviation text;
begin
 perform 1 from public.businesses where id=b for update;
 m:=integrity_private.member(b);
 if op is null or body is null or jsonb_typeof(body)<>'object' or octet_length(body::text)>100000 then raise exception 'Invalid operation.';end if;
 hash:=encode(extensions.digest(body::text,'sha256'),'hex');
 select * into old from public.transaction_operations where business_id=b and operation_key=op;
 if found then
  if old.created_by<>auth.uid() or old.request_hash<>hash or old.operation_type<>'integrity_command' then raise exception 'Operation identifier already used.';end if;
  if old.operation_status<>'completed' then raise exception 'Operation is not complete.';end if;
  return jsonb_build_object('operation_id',op,'snapshot',integrity_private.snapshot(b));
 end if;
 kind:=body->>'kind';
 if m.role not in ('owner','admin','accountant','sales_agent') then raise sqlstate '42501' using message='Role is not authorized.';end if;
 if m.role='sales_agent' and (kind<>'delivery' and (kind is distinct from 'event' or coalesce(body#>>'{payload,type}','') not in ('sale','expense'))) then raise sqlstate '42501' using message='Sales agents can only post their own sales.';end if;
 if kind in ('settings','void') and m.role<>'owner' then raise sqlstate '42501' using message='Administrator access required.';end if;
 select sync_revision+1,jsonb_build_object('name',business_name,'phone',coalesce(phone,''),'address',coalesce(address,''),'footer',receipt_footer) into revision,settings from public.businesses where id=b;
 e:=body->'payload';
 if jsonb_typeof(e) is distinct from 'object' then raise exception 'Invalid operation payload.';end if;
 if kind='delivery' then
  if e->>'action'='send' then
   v_id:=(e->>'product')::uuid;q:=integrity_private.whole(e->'qty',1);
   if q>2147483647 then raise exception 'Quantity is too large.';end if;
   if e->>'kind' not in ('stock','damage') or e->>'kind' is null then raise exception 'Choose a delivery type.';end if;
   if m.role='sales_agent' and e->>'from' is distinct from m.id::text then raise sqlstate '42501' using message='Send only your own stock.';end if;
   perform integrity_private.location(b,e->>'from');perform integrity_private.location(b,e->>'to');
   if e->>'from'=e->>'to' or e->>'from' is null or e->>'to' is null then raise exception 'Choose different stock locations.';end if;
   if e->>'to'<>'store' and not exists(select 1 from public.business_members x join public.profiles p on p.id=x.user_id where x.business_id=b and x.id=(e->>'to')::uuid and x.role='sales_agent' and x.is_active and p.is_active) then raise exception 'Choose an active sales agent.';end if;
   if e->>'kind'='damage' and (e->>'to'<>'store' or coalesce(length(trim(e->>'note')),0)=0) then raise exception 'Send damage/loss to the main store with a reason.';end if;
   if not exists(select 1 from public.products where business_id=b and id=v_id and is_active) then raise exception 'Product is unavailable.';end if;
   select coalesce(sum(quantity_change),0) into amount from public.stock_movements where business_id=b and product_id=v_id and custodian_member_id is not distinct from integrity_private.location(b,e->>'from');
   select amount-coalesce(sum(quantity),0) into amount from integrity_private.deliveries where business_id=b and product_id=v_id and from_location=e->>'from' and status='pending';
   if amount<q then raise exception 'Not enough available stock. Pending deliveries are reserved.';end if;
   insert into integrity_private.deliveries(id,business_id,product_id,quantity,from_location,to_location,kind,note,created_by) values(op,b,v_id,q,e->>'from',e->>'to',e->>'kind',left(coalesce(e->>'note',''),1000),auth.uid());
   e:=jsonb_build_object('type',case when e->>'kind'='damage' then 'damage_sent' else 'delivery_sent' end,'delivery_id',op,'product',v_id,'qty',q,'from',e->>'from','to',e->>'to','note',e->>'note');
  elsif e->>'action' in ('accept','reject') then
   select * into delivery from integrity_private.deliveries where business_id=b and id=(e->>'delivery_id')::uuid for update;
   if not found or delivery.status<>'pending' then raise exception 'This delivery has already been resolved or is unavailable.';end if;
   if delivery.to_location='store' then
    if m.role not in ('owner','accountant') then raise sqlstate '42501' using message='Only the owner or accountant can accept main-store returns and damage.';end if;
   elsif m.id::text<>delivery.to_location then raise sqlstate '42501' using message='Only the receiving agent can accept this delivery.';end if;
   if e->>'action'='reject' and coalesce(length(trim(e->>'note')),0)=0 then raise exception 'Enter a rejection reason.';end if;
   update integrity_private.deliveries set status=case when e->>'action'='accept' then 'accepted' else 'rejected' end,resolved_at=now(),resolved_by=auth.uid(),resolution_note=left(coalesce(e->>'note',''),1000) where id=delivery.id;
   if e->>'action'='accept' then
    if delivery.kind='stock' then
     perform integrity_private.stock_entry(b,op,delivery.product_id,delivery.from_location,-delivery.quantity,0,'adjustment');
     perform integrity_private.stock_entry(b,op,delivery.product_id,delivery.to_location,delivery.quantity,0,'adjustment');
     e:=jsonb_build_object('type','stockmove','product',delivery.product_id,'qty',delivery.quantity,'from',delivery.from_location,'to',delivery.to_location,'note',delivery.note);
    else
     cost:=integrity_private.allocate_cost(b,delivery.product_id,delivery.quantity);
     perform integrity_private.stock_entry(b,op,delivery.product_id,delivery.from_location,-delivery.quantity,-cost,'damage');
     e:=jsonb_build_object('type','damage','product',delivery.product_id,'qty',delivery.quantity,'location',delivery.from_location,'cost',cost,'note',delivery.note);
    end if;
   else e:=jsonb_build_object('type','delivery_rejected','product',delivery.product_id,'qty',delivery.quantity,'from',delivery.from_location,'to',delivery.to_location,'note',e->>'note');end if;
   e:=e||jsonb_build_object('delivery_id',delivery.id);
  else raise exception 'Unknown delivery action.';end if;
  e:=e||jsonb_build_object('id',op,'date',to_char(now() at time zone 'Africa/Blantyre','YYYY-MM-DD'),'at',now(),'recorded_at',body->>'created_at');
  r:=jsonb_build_object('revision',revision,'event',e);
 elsif kind='product' then
  v_id:=(e->>'id')::uuid;
  if coalesce(length(trim(e->>'name')),0) not between 1 and 200 or length(coalesce(e->>'sku',''))>100 then raise exception 'Enter a product name and valid SKU.';end if;
  price:=integrity_private.whole(e->'price');q:=integrity_private.whole(e->'low');
  if q>2147483647 then raise exception 'Minimum stock is too large.';end if;
  select * into product from public.products where business_id=b and id=v_id;
  if found then
   if product.sync_revision<>integrity_private.whole(e->'revision') then raise exception 'This product was changed on another device. Review the pending edit.';end if;
   update public.products set product_name=trim(e->>'name'),sku=coalesce(nullif(trim(e->>'sku'),''),v_id::text),selling_price=price/100.0,minimum_stock=q,sync_revision=sync_revision+1 where business_id=b and id=v_id;
  else
   if coalesce((e->>'revision')::bigint,0)<>0 then raise exception 'Product no longer exists.';end if;
   insert into public.products(id,business_id,product_name,sku,selling_price,minimum_stock) values(v_id,b,trim(e->>'name'),coalesce(nullif(trim(e->>'sku'),''),v_id::text),price/100.0,q);
  end if;
  r:=jsonb_build_object('revision',revision);
 elsif kind='settings' then
  if integrity_private.whole(e->'revision')<>(revision-1) then raise exception 'Business details changed. Refresh and try again.';end if;
  if coalesce(length(trim(e->>'name')),0) not between 1 and 150 or length(coalesce(e->>'phone',''))>30 or length(coalesce(e->>'address',''))>1000 or length(coalesce(e->>'footer',''))>1000 then raise exception 'Business details are invalid.';end if;
  update public.businesses set business_name=trim(e->>'name'),phone=e->>'phone',address=e->>'address',receipt_footer=coalesce(e->>'footer','') where id=b;
  r:=jsonb_build_object('revision',revision);
 elsif kind='event' then
  typ:=e->>'type';
  e:=(e-array['id','date','at','recorded_at','receipt','business','total','cost','voided','voidReason','voidedAt'])||jsonb_build_object('id',op,'type',typ,'date',to_char(now() at time zone 'Africa/Blantyre','YYYY-MM-DD'),'at',now(),'recorded_at',body->>'created_at','note',left(coalesce(e->>'note',''),1000));
  if typ in ('capital','withdrawal','opening') and m.role<>'owner' then raise sqlstate '42501' using message='Administrator access required for opening balances and withdrawals.';end if;
  if m.role='sales_agent' and typ='expense' then
   if e->>'account' is distinct from 'agent:'||m.id::text or e->>'agent' is distinct from m.id::text then raise sqlstate '42501' using message='Record expenses only from your own held cash.';end if;
   if coalesce(e->>'category','') not in ('Transport','Lunch','Airtime','Other') then raise exception 'Choose Transport, Lunch, Airtime or Other.';end if;
   if e->>'category'='Other' and coalesce(length(trim(e->>'expense_detail')),0) not between 1 and 300 then raise exception 'Specify the expense.';end if;
   e:=e||jsonb_build_object('expense_detail',case when e->>'category'='Other' then trim(e->>'expense_detail') else '' end);
  end if;
  if typ in ('capital','withdrawal','expense','transfer') then
   amount:=integrity_private.whole(e->'amount',1);
   if typ='transfer' then
    if e->>'from'=e->>'to' then raise exception 'Choose different accounts.';end if;
    v_account:=integrity_private.money_entry(b,op,e->>'from',-amount,'transfer');other_account:=integrity_private.money_entry(b,op,e->>'to',amount,'transfer');
    insert into public.account_transfers(id,business_id,transfer_number,source_account_id,destination_account_id,amount,received_amount,transfer_status,created_by) values(op,b,op::text,v_account,other_account,amount/100.0,amount/100.0,'completed',auth.uid());
   else
    v_account:=integrity_private.money_entry(b,op,e->>'account',case when typ='capital' then amount else -amount end,case when typ='capital' then 'deposit' when typ='withdrawal' then 'withdrawal' else 'expense' end);
    if typ='expense' then
     if coalesce(length(trim(e->>'category')),0) not between 1 and 150 then raise exception 'Choose an expense category.';end if;
     if coalesce(e->>'agent','')<>'' then perform integrity_private.location(b,e->>'agent');end if;
     select id into v_category from public.expense_categories where business_id=b and category_name=trim(e->>'category') limit 1;
     if v_category is null then insert into public.expense_categories(business_id,category_name) values(b,trim(e->>'category')) returning id into v_category;end if;
     insert into public.expenses(id,business_id,expense_number,category_id,description,amount,account_id,payment_method,expense_status,created_by,expense_date) values(op,b,op::text,v_category,case when e->>'category'='Other' and coalesce(e->>'expense_detail','')<>'' then concat_ws(' — ',e->>'expense_detail',nullif(e->>'note','')) else coalesce(nullif(e->>'note',''),e->>'category') end,amount/100.0,v_account,case when m.role='sales_agent' then 'cash' else 'other' end,'paid',auth.uid(),(now() at time zone 'Africa/Blantyre')::date);
    end if;
   end if;
  elsif typ in ('opening','purchase') then
   v_id:=(e->>'product')::uuid;q:=integrity_private.whole(e->'qty',1);price:=integrity_private.whole(e->'unitCost');total:=q*price;perform integrity_private.whole(to_jsonb(total));
   perform integrity_private.stock_entry(b,op,v_id,'store',q,total,case when typ='opening' then 'opening_stock' else 'purchase' end);
   e:=e||jsonb_build_object('total',total);
   if typ='purchase' then
    if coalesce(length(trim(e->>'supplier')),0) not between 1 and 200 then raise exception 'Enter the supplier name.';end if;
    select s.id into v_supplier from public.suppliers s where s.business_id=b and lower(s.supplier_name)=lower(trim(e->>'supplier')) and s.is_active limit 1;
    if v_supplier is null then insert into public.suppliers(business_id,supplier_code,supplier_name) values(b,gen_random_uuid()::text,trim(e->>'supplier')) returning id into v_supplier;end if;
    v_account:=integrity_private.money_entry(b,op,e->>'account',-total,'supplier_payment');
    insert into public.purchases(id,business_id,supplier_id,purchase_number,subtotal,amount_paid,payment_status,purchase_status,created_by,purchase_date) values(op,b,v_supplier,op::text,total/100.0,total/100.0,'paid','received',auth.uid(),(now() at time zone 'Africa/Blantyre')::date);
    insert into public.purchase_items(business_id,purchase_id,product_id,quantity,unit_cost) values(b,op,v_id,q,price/100.0);
    if total>0 then insert into public.supplier_payments(business_id,purchase_id,supplier_id,payment_reference,amount,payment_method,account_id,created_by) values(b,op,v_supplier,op::text,total/100.0,'other',v_account,auth.uid());end if;
   end if;
  elsif typ='sale' then
   perform integrity_private.location(b,e->>'location');
   if m.role='sales_agent' and (e->>'location' is distinct from m.id::text or coalesce(e->>'account','') not in ('bank','airtel','mpamba','agent:'||m.id::text)) then raise sqlstate '42501' using message='Use your own stock and an allowed payment account.';end if;
   if m.role='sales_agent' then
    e:=jsonb_set(e,'{phone}',to_jsonb(regexp_replace(coalesce(e->>'phone',''),'[ ()+.-]','','g')));
    if e->>'phone' like '0%' then e:=jsonb_set(e,'{phone}',to_jsonb('265'||substring(e->>'phone' from 2)));end if;
    if e->>'phone' !~ '^[1-9][0-9]{7,14}$' then raise exception 'Enter a valid customer phone number.';end if;
    if coalesce(length(trim(e->>'meeting_place')),0) not between 1 and 300 then raise exception 'Enter the meeting place.';end if;
   end if;
   if e->>'account' like 'agent:%' and e->>'account'<>'agent:'||(e->>'location') then raise exception 'Held money must belong to the selling agent.';end if;
   if jsonb_typeof(e->'lines') is distinct from 'array' or jsonb_array_length(e->'lines') not between 1 and 100 then raise exception 'Add one to 100 sale lines.';end if;
   if (select count(distinct line->>'product') from jsonb_array_elements(e->'lines') line)<>jsonb_array_length(e->'lines') then raise exception 'Combine repeated products into one line.';end if;
   for x in select value from jsonb_array_elements(e->'lines') loop
    select * into product from public.products where business_id=b and id=(x->>'product')::uuid and is_active;
    if not found then raise exception 'Product is unavailable.';end if;
    q:=integrity_private.whole(x->'qty',1);price:=integrity_private.whole(x->'price');discount:=integrity_private.whole(x->'discount');
    if m.role='sales_agent' and price<>round(product.selling_price*100)::bigint then raise exception 'Selling price changed. Refresh and review this sale.';end if;

    if q*price<discount then raise exception 'Discount exceeds the line amount.';end if;
    cost:=integrity_private.allocate_cost(b,product.id,q);perform integrity_private.stock_entry(b,op,product.id,e->>'location',-q,-cost,'sale');
    gross:=gross+q*price;discounts:=discounts+discount;
    lines:=lines||jsonb_build_array(jsonb_build_object('product',product.id,'name',product.product_name,'qty',q,'price',price,'discount',discount,'cost',cost,'total',q*price-discount));
   end loop;
   total:=gross-discounts;perform integrity_private.whole(to_jsonb(total),1);
   v_account:=integrity_private.money_entry(b,op,e->>'account',total,'sale_payment');
   if e->>'location'<>'store' then
    select upper(string_agg(left(word,1),'' order by ord)) into receipt_prefix from public.business_members bm join public.profiles pr on pr.id=bm.user_id cross join lateral regexp_split_to_table(trim(pr.full_name),'\s+') with ordinality parts(word,ord) where bm.id=(e->>'location')::uuid and bm.business_id=b;
    receipt_prefix:=coalesce(nullif(regexp_replace(receipt_prefix,'[^A-Z]','','g'),''),'AG');
    select loc.abbreviation into district_abbreviation from public.business_members bm join integrity_private.business_locations loc on loc.business_id=bm.business_id and loc.id=bm.location_id where bm.id=(e->>'location')::uuid and bm.business_id=b;
    receipt_prefix:=coalesce(district_abbreviation,'')||receipt_prefix;
    insert into integrity_private.receipt_counters(business_id,prefix,last_number) values(b,receipt_prefix,1) on conflict(business_id,prefix) do update set last_number=integrity_private.receipt_counters.last_number+1 returning last_number into receipt_sequence;
    e:=e||jsonb_build_object('receipt','IE-'||receipt_prefix||lpad(receipt_sequence::text,greatest(case when district_abbreviation is null then 5 else 4 end,length(receipt_sequence::text)),'0'));
   else e:=e||jsonb_build_object('receipt','IE-'||lpad(revision::text,6,'0'));end if;
   e:=e||jsonb_build_object('lines',lines,'total',total,'business',settings);
   insert into public.sales(id,business_id,sale_number,sales_agent_id,subtotal,discount,sale_status,payment_status,created_by) values(op,b,e->>'receipt',integrity_private.location(b,e->>'location'),gross/100.0,discounts/100.0,'completed','paid',auth.uid());
   update public.sales set customer_name=coalesce(e->>'customer',''),customer_phone=e->>'phone',notes=e->>'note',meeting_place=left(trim(coalesce(e->>'meeting_place','')),300) where id=op and business_id=b;
   for x in select value from jsonb_array_elements(lines) loop
    insert into public.sale_items(business_id,sale_id,product_id,quantity,unit_price,discount,unit_cost,exact_cost) values(b,op,(x->>'product')::uuid,(x->>'qty')::integer,(x->>'price')::numeric/100,(x->>'discount')::numeric/100,(x->>'cost')::numeric/100/(x->>'qty')::numeric,(x->>'cost')::numeric/100);
   end loop;
   insert into public.sale_payments(business_id,sale_id,payment_reference,amount,payment_method,account_id,created_by) values(b,op,op::text,total/100.0,'other',v_account,auth.uid());
  elsif typ='refund' then
   select t.result_data->'event' into sale from public.transaction_operations t where t.business_id=b and t.operation_key=(e->>'sale')::uuid and t.operation_type='integrity_command';
   if sale is null or sale->>'type'<>'sale' or coalesce((sale->>'voided')::boolean,false) then raise exception 'Sale not found.';end if;
   if exists(select 1 from public.transaction_operations t where t.business_id=b and t.result_data#>>'{event,type}'='refund' and t.result_data#>>'{event,sale}'=e->>'sale' and not coalesce((t.result_data#>>'{event,voided}')::boolean,false)) then raise exception 'This sale has already been refunded.';end if;
   if coalesce(length(trim(e->>'note')),0)<1 then raise exception 'Enter the refund reason.';end if;
   total:=(sale->>'total')::bigint;v_account:=integrity_private.money_entry(b,op,e->>'account',-total,'refund');
   for x in select value from jsonb_array_elements(sale->'lines') loop perform integrity_private.stock_entry(b,op,(x->>'product')::uuid,e->>'location',(x->>'qty')::bigint,(x->>'cost')::bigint,'customer_return');end loop;
   e:=e||jsonb_build_object('total',total,'lines',sale->'lines','originalReceipt',sale->>'receipt','agent',sale->>'location');
   update public.sales set sale_status='refunded' where business_id=b and id=(e->>'sale')::uuid;
  elsif typ in ('stockmove','damage') then
   v_id:=(e->>'product')::uuid;q:=integrity_private.whole(e->'qty',1);
   if typ='stockmove' then
    raise exception 'Update to v1.5 and send stock for receiver acceptance.';
    if e->>'from'=e->>'to' then raise exception 'Choose different stock locations.';end if;
    perform integrity_private.stock_entry(b,op,v_id,e->>'from',-q,0,'adjustment');perform integrity_private.stock_entry(b,op,v_id,e->>'to',q,0,'adjustment');
   else
    if coalesce(length(trim(e->>'note')),0)<1 then raise exception 'Enter the damage reason.';end if;
    cost:=integrity_private.allocate_cost(b,v_id,q);perform integrity_private.stock_entry(b,op,v_id,e->>'location',-q,-cost,'damage');e:=e||jsonb_build_object('cost',cost);
   end if;
  else raise exception 'Unknown transaction type.';end if;
  r:=jsonb_build_object('revision',revision,'event',e);
 elsif kind='void' then
  select t.operation_key,t.result_data->'event' into target,sale from public.transaction_operations t where t.business_id=b and t.operation_type='integrity_command' and t.result_data ? 'event' and not coalesce((t.result_data#>>'{event,voided}')::boolean,false) order by (t.result_data->>'revision')::bigint desc limit 1;
  if target is null or target is distinct from (e->>'id')::uuid then raise exception 'A newer transaction exists. Only the latest transaction can be corrected.';end if;
  if sale ? 'delivery_id' then raise exception 'Delivery decisions cannot be undone. Send a new return delivery instead.';end if;
  if coalesce(length(trim(e->>'reason')),0)<1 then raise exception 'Enter a correction reason.';end if;
  for sm in select * from public.stock_movements where business_id=b and operation_id=target loop perform integrity_private.stock_entry(b,op,sm.product_id,coalesce(sm.custodian_member_id::text,'store'),-sm.quantity_change,-round(coalesce(sm.exact_cost,sm.quantity_change*sm.unit_cost)*100)::bigint,'adjustment');end loop;
  for ft in select t.*,a.account_code from public.financial_transactions t join public.financial_accounts a on a.id=t.account_id where t.business_id=b and t.operation_id=target loop perform integrity_private.money_entry(b,op,ft.account_code,case when ft.direction='in' then -round(ft.amount*100)::bigint else round(ft.amount*100)::bigint end,'other');end loop;
  update public.sales set sale_status='cancelled' where business_id=b and id=target;
  update public.purchases set purchase_status='cancelled' where business_id=b and id=target;
  update public.expenses set expense_status='cancelled' where business_id=b and id=target;
  update public.account_transfers set transfer_status='cancelled' where business_id=b and id=target;
  if sale->>'type'='refund' then update public.sales set sale_status='completed' where business_id=b and id=(sale->>'sale')::uuid;end if;
  update public.transaction_operations set result_data=jsonb_set(result_data,'{event}',sale||jsonb_build_object('voided',true,'voidReason',e->>'reason','voidedAt',now())) where business_id=b and operation_key=target;
  r:=jsonb_build_object('revision',revision,'voided',target);
 else raise exception 'Unknown operation.';end if;
 update public.businesses set sync_revision=revision where id=b;
 insert into public.transaction_operations(business_id,operation_key,operation_type,request_hash,operation_status,reference_id,result_data,created_by) values(b,op,'integrity_command',hash,'completed',op,r,auth.uid());
 return jsonb_build_object('operation_id',op,'snapshot',integrity_private.snapshot(b));
end $function$;
