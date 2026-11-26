-- v1.5: receiver acceptance, reserved deliveries, agent receipts. No historical data rewrite.
create table integrity_private.deliveries (
 id uuid primary key, business_id uuid not null references public.businesses(id),
 product_id uuid not null references public.products(id), quantity bigint not null check(quantity>0),
 from_location text not null, to_location text not null, kind text not null check(kind in ('stock','damage')),
 status text not null default 'pending' check(status in ('pending','accepted','rejected')),
 note text not null default '', created_by uuid not null references auth.users(id),
 created_at timestamptz not null default now(), resolved_at timestamptz, resolved_by uuid references auth.users(id),
 resolution_note text, check(from_location<>to_location), check(kind<>'damage' or to_location='store')
);
create index integrity_deliveries_pending on integrity_private.deliveries(business_id,from_location,product_id) where status='pending';
create index integrity_deliveries_receiver on integrity_private.deliveries(business_id,to_location,status);
alter table integrity_private.deliveries enable row level security;
revoke all on integrity_private.deliveries from public,anon,authenticated;
create table integrity_private.receipt_counters(business_id uuid references public.businesses(id),prefix text, last_number bigint not null, primary key(business_id,prefix));
alter table integrity_private.receipt_counters enable row level security;
revoke all on integrity_private.receipt_counters from public,anon,authenticated;

CREATE OR REPLACE FUNCTION integrity_private.stock_entry(b uuid, op uuid, p uuid, loc text, q bigint, c bigint, typ text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare member uuid;have bigint;
begin
 member:=integrity_private.location(b,loc);
 if not exists(select 1 from public.products where business_id=b and id=p and is_active) then raise exception 'Product is unavailable.';end if;
 select coalesce(sum(quantity_change),0) into have from public.stock_movements where business_id=b and product_id=p and custodian_member_id is not distinct from member;
 if q=0 or abs(q)>2147483647 then raise exception 'Enter a valid stock quantity.';end if;
 if q<0 then select have-coalesce(sum(quantity),0) into have from integrity_private.deliveries where business_id=b and product_id=p and from_location=loc and status='pending'; end if;
 if have+q<0 then raise exception 'Not enough stock at this location. Review the pending transaction.';end if;
 insert into public.stock_movements(business_id,product_id,movement_type,quantity_change,unit_cost,exact_cost,custodian_member_id,reference_id,operation_id,created_by) values(b,p,typ,q,abs(c::numeric/q)/100,c/100.0,member,op,op,auth.uid());
end $function$;

CREATE OR REPLACE FUNCTION integrity_private.snapshot(b uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare m public.business_members;result jsonb;ev jsonb;agents jsonb;products jsonb;settings jsonb;rev bigint;
begin
 perform 1 from public.businesses where id=b for share;
 m:=integrity_private.member(b);
 select jsonb_build_object('name',business_name,'phone',coalesce(phone,''),'address',coalesce(address,''),'footer',receipt_footer),sync_revision into settings,rev from public.businesses where id=b;
 select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.product_name,'sku',p.sku,'price',round(p.selling_price*100)::bigint,'low',p.minimum_stock,'revision',p.sync_revision,'active',p.is_active) order by p.product_name,p.id),'[]') into products from public.products p where p.business_id=b;
 select coalesce(jsonb_agg(jsonb_build_object('id',x.id,'name',p.full_name,'phone',coalesce(p.phone,''),'active',x.is_active,'role',x.role) order by x.created_at,x.id),'[]') into agents from public.business_members x join public.profiles p on p.id=x.user_id where x.business_id=b and (m.role<>'sales_agent' or x.id=m.id) and (x.role='sales_agent' or exists(select 1 from public.stock_movements s where s.business_id=b and s.custodian_member_id=x.id) or exists(select 1 from public.financial_accounts f where f.business_id=b and f.account_code='agent:'||x.id));
 select coalesce(jsonb_agg(t.result_data->'event' order by (t.result_data->>'revision')::bigint),'[]') into ev from public.transaction_operations t where t.business_id=b and t.operation_type='integrity_command' and t.operation_status='completed' and t.result_data ? 'event';
 if m.role='sales_agent' then
  select coalesce(jsonb_agg((e-'lines'-'cost')||jsonb_build_object('lines',(select jsonb_agg(line-'cost') from jsonb_array_elements(e->'lines') line))),'[]') into ev from jsonb_array_elements(ev) e where (e->>'location'=m.id::text or e->>'agent'=m.id::text or e->>'from'=m.id::text or e->>'to'=m.id::text or e->>'from'='agent:'||m.id::text or e->>'to'='agent:'||m.id::text);
 end if;
 result:=jsonb_build_object('version',1,'seq',rev,'revision',rev,'settings',settings,'products',products,'agents',agents,'events',ev,'role',m.role,'member_id',m.id,'confirmed_ids',(select coalesce(jsonb_agg(t.operation_key),'[]') from public.transaction_operations t where t.business_id=b and t.created_by=auth.uid() and t.operation_type='integrity_command' and t.operation_status='completed'));
 if m.role='sales_agent' then result:=result||jsonb_build_object('available',(select coalesce(jsonb_object_agg(p.id,coalesce(s.qty,0)-coalesce((select sum(d.quantity) from integrity_private.deliveries d where d.business_id=b and d.product_id=p.id and d.from_location=m.id::text and d.status='pending'),0)),'{}') from public.products p left join(select product_id,sum(quantity_change) qty from public.stock_movements where business_id=b and custodian_member_id=m.id group by product_id)s on s.product_id=p.id where p.business_id=b));end if;
 result:=result||jsonb_build_object('deliveries',(
 select coalesce(jsonb_agg(jsonb_build_object('id',d.id,'product',d.product_id,'qty',d.quantity,'from',d.from_location,'to',d.to_location,'kind',d.kind,'status',d.status,'note',d.note,'created_at',d.created_at,'resolution_note',d.resolution_note) order by d.created_at,d.id),'[]')
 from integrity_private.deliveries d where d.business_id=b and (m.role<>'sales_agent' or d.from_location=m.id::text or d.to_location=m.id::text)),
 'recipients',(select coalesce(jsonb_agg(jsonb_build_object('id',x.id,'name',p.full_name) order by p.full_name,x.id),'[]') from public.business_members x join public.profiles p on p.id=x.user_id where x.business_id=b and x.role='sales_agent' and x.is_active and p.is_active),
 'held_balance',case when m.role='sales_agent' then (select round(coalesce(sum(case t.direction when 'in' then t.amount else -t.amount end),0)*100)::bigint from public.financial_transactions t join public.financial_accounts a on a.id=t.account_id where t.business_id=b and a.account_code='agent:'||m.id::text) else 0 end);
 return result;
end $function$;

CREATE OR REPLACE FUNCTION integrity_private.command(b uuid, op uuid, body jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare m public.business_members;old public.transaction_operations;hash text;kind text;typ text;e jsonb;x jsonb;lines jsonb:='[]';product public.products;v_id uuid;v_account uuid;other_account uuid;v_supplier uuid;v_category uuid;q bigint;price bigint;discount bigint;cost bigint;amount bigint;total bigint:=0;gross bigint:=0;discounts bigint:=0;revision bigint;r jsonb;sale jsonb;target uuid;sm record;ft record;settings jsonb;delivery integrity_private.deliveries;receipt_prefix text;receipt_sequence bigint;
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
 if m.role='sales_agent' and (kind<>'delivery' and (kind is distinct from 'event' or body#>>'{payload,type}' is distinct from 'sale')) then raise sqlstate '42501' using message='Sales agents can only post their own sales.';end if;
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
     insert into public.expenses(id,business_id,expense_number,category_id,description,amount,account_id,payment_method,expense_status,created_by,expense_date) values(op,b,op::text,v_category,coalesce(nullif(e->>'note',''),e->>'category'),amount/100.0,v_account,'other','paid',auth.uid(),(now() at time zone 'Africa/Blantyre')::date);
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
    if e->>'phone' !~ '^[1-9][0-9]{7,14}$' or length(trim(e->>'note'))=0 then raise exception 'Enter a valid customer phone number and a note.';end if;
   end if;
   if e->>'account' like 'agent:%' and e->>'account'<>'agent:'||(e->>'location') then raise exception 'Held money must belong to the selling agent.';end if;
   if jsonb_typeof(e->'lines') is distinct from 'array' or jsonb_array_length(e->'lines') not between 1 and 100 then raise exception 'Add one to 100 sale lines.';end if;
   if (select count(distinct line->>'product') from jsonb_array_elements(e->'lines') line)<>jsonb_array_length(e->'lines') then raise exception 'Combine repeated products into one line.';end if;
   for x in select value from jsonb_array_elements(e->'lines') loop
    select * into product from public.products where business_id=b and id=(x->>'product')::uuid and is_active;
    if not found then raise exception 'Product is unavailable.';end if;
    q:=integrity_private.whole(x->'qty',1);price:=integrity_private.whole(x->'price');discount:=integrity_private.whole(x->'discount');
    if m.role='sales_agent' and price<>round(product.selling_price*100)::bigint then raise exception 'Selling price changed. Refresh and review this sale.';end if;
    if m.role='sales_agent' and discount<>0 then raise exception 'An administrator must authorize discounts.';end if;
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
    insert into integrity_private.receipt_counters(business_id,prefix,last_number) values(b,receipt_prefix,1) on conflict(business_id,prefix) do update set last_number=integrity_private.receipt_counters.last_number+1 returning last_number into receipt_sequence;
    e:=e||jsonb_build_object('receipt','IE-'||receipt_prefix||lpad(receipt_sequence::text,greatest(5,length(receipt_sequence::text)),'0'));
   else e:=e||jsonb_build_object('receipt','IE-'||lpad(revision::text,6,'0'));end if;
   e:=e||jsonb_build_object('lines',lines,'total',total,'business',settings);
   insert into public.sales(id,business_id,sale_number,sales_agent_id,subtotal,discount,sale_status,payment_status,created_by) values(op,b,e->>'receipt',integrity_private.location(b,e->>'location'),gross/100.0,discounts/100.0,'completed','paid',auth.uid());
   update public.sales set customer_name=coalesce(e->>'customer',''),customer_phone=e->>'phone',notes=e->>'note' where id=op and business_id=b;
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

