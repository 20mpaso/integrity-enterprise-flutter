-- Shared operations: applied atomically, no legacy phone-data import.
-- Refuse to activate a new journal over pre-existing normalized transactions.
-- An explicit reviewed import is required if data has been added since inspection.
do $$begin
 if exists(select 1 from public.stock_movements) or exists(select 1 from public.financial_transactions) or exists(select 1 from public.sales) or exists(select 1 from public.purchases) or exists(select 1 from public.expenses) or exists(select 1 from public.financial_accounts where opening_balance<>0) then
  raise exception 'Existing business transactions require a reviewed import before activating shared operations.';
 end if;
end $$;

alter table public.businesses add column receipt_footer text not null default 'Thank you for choosing Integrity Enterprise.';
alter table public.businesses add column sync_revision bigint not null default 0;
alter table public.products add column sync_revision bigint not null default 1;
alter table public.stock_movements add column custodian_member_id uuid;
alter table public.stock_movements add constraint integrity_stock_member_fk foreign key(business_id,custodian_member_id) references public.business_members(business_id,id);
alter table public.stock_movements add column exact_cost numeric(18,2);
alter table public.stock_movements add column operation_id uuid;
alter table public.financial_transactions add column operation_id uuid;
alter table public.sale_items add column exact_cost numeric(18,2) check(exact_cost>=0);
alter table public.sale_items alter column cost_of_goods_sold set expression as (coalesce(exact_cost,quantity*unit_cost));
alter table public.sale_items alter column gross_profit set expression as (quantity*unit_price-discount-coalesce(exact_cost,quantity*unit_cost));
create index integrity_stock_location on public.stock_movements(business_id,product_id,custodian_member_id);
create index integrity_stock_operation on public.stock_movements(business_id,operation_id);
create index integrity_finance_operation on public.financial_transactions(business_id,operation_id);
alter table public.transaction_operations drop constraint transaction_operations_operation_type_check;
alter table public.transaction_operations add constraint transaction_operations_operation_type_check check(operation_type in ('complete_sale','sale_payment','supplier_payment','post_expense','account_transfer','purchase_receipt','transaction_reversal','integrity_command'));
alter policy "Users can view their own operations" on public.transaction_operations using(public.has_business_role(business_id,array['owner','admin','accountant']));
alter policy "Members can view business memberships" on public.business_members using(public.has_business_role(business_id,array['owner','admin','accountant']) or (user_id=(select auth.uid()) and public.is_business_member(business_id)));

create function integrity_private.member(b uuid) returns public.business_members language plpgsql security definer set search_path='' as $$
declare m public.business_members;
begin
 if auth.uid() is null or not public.is_business_member(b) then raise sqlstate '42501' using message='Sign in with an active business account.'; end if;
 select * into strict m from public.business_members where business_id=b and user_id=auth.uid() and is_active; return m;
end $$;
create function integrity_private.whole(v jsonb,minimum bigint default 0) returns bigint language plpgsql immutable set search_path='' as $$
declare n numeric;
begin
 if v is null or jsonb_typeof(v)<>'number' then raise exception 'Enter a valid whole quantity or amount.'; end if;
 n:=v::numeric;
 if n<>trunc(n) or n<minimum or n>1000000000000 then raise exception 'Enter a valid whole quantity or amount.'; end if;
 return n::bigint;
end $$;
create function integrity_private.location(b uuid,loc text) returns uuid language plpgsql security definer set search_path='' as $$
declare m uuid;
begin
 if loc='store' then return null; end if;
 select id into m from public.business_members where business_id=b and id=loc::uuid;
 if m is null then raise exception 'Choose a valid stock location.'; end if; return m;
end $$;
create function integrity_private.account(b uuid,code text) returns uuid language plpgsql security definer set search_path='' as $$
declare a uuid; n text; k text;
begin
 if code in ('cash','bank','airtel','mpamba') then n:=case code when 'cash' then 'Cash' when 'bank' then 'Bank' when 'airtel' then 'AirtelMoney' else 'Mpamba' end;k:=case when code='cash' then 'cash' when code='bank' then 'bank' else 'mobile_money' end;
 elsif code like 'agent:%' then select p.full_name||' · held money' into n from public.business_members m join public.profiles p on p.id=m.user_id where m.business_id=b and m.id=substring(code from 7)::uuid;k:='other';end if;
 if n is null then raise exception 'Choose a valid account.';end if;
 insert into public.financial_accounts(business_id,account_code,account_name,account_type,created_by) values(b,code,n,k,auth.uid()) on conflict(business_id,account_code) do nothing;
 select id into a from public.financial_accounts where business_id=b and account_code=code and is_active;
 if a is null then raise exception 'This account is inactive.';end if;return a;
end $$;
create function integrity_private.money_entry(b uuid,op uuid,code text,n bigint,typ text) returns uuid language plpgsql security definer set search_path='' as $$
declare a uuid; bal numeric;
begin
 a:=integrity_private.account(b,code);if n=0 then return a;end if;
 select f.opening_balance+coalesce((select sum(case t.direction when 'in' then t.amount else -t.amount end) from public.financial_transactions t where t.business_id=b and t.account_id=a),0) into bal from public.financial_accounts f where f.id=a;
 if n<0 and bal*100 < -n then raise exception 'Insufficient funds. Review the pending transaction.';end if;
 insert into public.financial_transactions(business_id,account_id,transaction_number,transaction_type,direction,amount,reference_type,reference_id,operation_id,created_by) values(b,a,gen_random_uuid()::text,typ,case when n>0 then 'in' else 'out' end,abs(n)/100.0,'integrity_command',op,op,auth.uid());return a;
end $$;
create function integrity_private.stock_entry(b uuid,op uuid,p uuid,loc text,q bigint,c bigint,typ text) returns void language plpgsql security definer set search_path='' as $$
declare member uuid;have bigint;
begin
 member:=integrity_private.location(b,loc);
 if not exists(select 1 from public.products where business_id=b and id=p and is_active) then raise exception 'Product is unavailable.';end if;
 select coalesce(sum(quantity_change),0) into have from public.stock_movements where business_id=b and product_id=p and custodian_member_id is not distinct from member;
 if q=0 or abs(q)>2147483647 then raise exception 'Enter a valid stock quantity.';end if;
 if have+q<0 then raise exception 'Not enough stock at this location. Review the pending transaction.';end if;
 insert into public.stock_movements(business_id,product_id,movement_type,quantity_change,unit_cost,exact_cost,custodian_member_id,reference_id,operation_id,created_by) values(b,p,typ,q,abs(c::numeric/q)/100,c/100.0,member,op,op,auth.uid());
end $$;
create function integrity_private.allocate_cost(b uuid,p uuid,q bigint) returns bigint language plpgsql security definer set search_path='' as $$
declare qty bigint;cost numeric;
begin
 select coalesce(sum(quantity_change),0),coalesce(sum(coalesce(exact_cost,quantity_change*unit_cost)),0)*100 into qty,cost from public.stock_movements where business_id=b and product_id=p;
 if qty<q or q<1 then raise exception 'Not enough stock.';end if;
 if qty=q then return round(cost)::bigint;end if;return round(cost*q/qty)::bigint;
end $$;

create function integrity_private.snapshot(b uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare m public.business_members;result jsonb;ev jsonb;agents jsonb;products jsonb;settings jsonb;rev bigint;
begin
 perform 1 from public.businesses where id=b for share;
 m:=integrity_private.member(b);
 select jsonb_build_object('name',business_name,'phone',coalesce(phone,''),'address',coalesce(address,''),'footer',receipt_footer),sync_revision into settings,rev from public.businesses where id=b;
 select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'name',p.product_name,'sku',p.sku,'price',round(p.selling_price*100)::bigint,'low',p.minimum_stock,'revision',p.sync_revision,'active',p.is_active) order by p.product_name,p.id),'[]') into products from public.products p where p.business_id=b;
 select coalesce(jsonb_agg(jsonb_build_object('id',x.id,'name',p.full_name,'phone',coalesce(p.phone,''),'active',x.is_active,'role',x.role) order by x.created_at,x.id),'[]') into agents from public.business_members x join public.profiles p on p.id=x.user_id where x.business_id=b and (m.role<>'sales_agent' or x.id=m.id) and (x.role='sales_agent' or exists(select 1 from public.stock_movements s where s.business_id=b and s.custodian_member_id=x.id) or exists(select 1 from public.financial_accounts f where f.business_id=b and f.account_code='agent:'||x.id));
 select coalesce(jsonb_agg(t.result_data->'event' order by (t.result_data->>'revision')::bigint),'[]') into ev from public.transaction_operations t where t.business_id=b and t.operation_type='integrity_command' and t.operation_status='completed' and t.result_data ? 'event';
 if m.role='sales_agent' then
  select coalesce(jsonb_agg((e-'lines'-'cost')||jsonb_build_object('lines',(select jsonb_agg(line-'cost') from jsonb_array_elements(e->'lines') line))),'[]') into ev from jsonb_array_elements(ev) e where e->>'type' in ('sale','refund') and (e->>'location'=m.id::text or e->>'agent'=m.id::text);
 end if;
 result:=jsonb_build_object('version',1,'seq',rev,'revision',rev,'settings',settings,'products',products,'agents',agents,'events',ev,'role',m.role,'member_id',m.id,'confirmed_ids',(select coalesce(jsonb_agg(t.operation_key),'[]') from public.transaction_operations t where t.business_id=b and t.created_by=auth.uid() and t.operation_type='integrity_command' and t.operation_status='completed'));
 if m.role='sales_agent' then result:=result||jsonb_build_object('available',(select coalesce(jsonb_object_agg(p.id,coalesce(s.qty,0)),'{}') from public.products p left join(select product_id,sum(quantity_change) qty from public.stock_movements where business_id=b and custodian_member_id=m.id group by product_id)s on s.product_id=p.id where p.business_id=b));end if;
 return result;
end $$;
create function public.integrity_snapshot(p_business_id uuid) returns jsonb language sql security invoker set search_path='' as $$select integrity_private.snapshot(p_business_id)$$;
create function integrity_private.command(b uuid,op uuid,body jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare m public.business_members;old public.transaction_operations;hash text;kind text;typ text;e jsonb;x jsonb;lines jsonb:='[]';product public.products;v_id uuid;v_account uuid;other_account uuid;v_supplier uuid;v_category uuid;q bigint;price bigint;discount bigint;cost bigint;amount bigint;total bigint:=0;gross bigint:=0;discounts bigint:=0;revision bigint;r jsonb;sale jsonb;target uuid;sm record;ft record;settings jsonb;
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
 if m.role='sales_agent' and (kind is distinct from 'event' or body#>>'{payload,type}' is distinct from 'sale') then raise sqlstate '42501' using message='Sales agents can only post their own sales.';end if;
 if kind in ('settings','void') and m.role<>'owner' then raise sqlstate '42501' using message='Administrator access required.';end if;
 select sync_revision+1,jsonb_build_object('name',business_name,'phone',coalesce(phone,''),'address',coalesce(address,''),'footer',receipt_footer) into revision,settings from public.businesses where id=b;
 e:=body->'payload';
 if jsonb_typeof(e) is distinct from 'object' then raise exception 'Invalid operation payload.';end if;
 if kind='product' then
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
   if m.role='sales_agent' and (e->>'location' is distinct from m.id::text or e->>'account' is distinct from 'agent:'||m.id::text) then raise sqlstate '42501' using message='Post only your own stock and held money.';end if;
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
   e:=e||jsonb_build_object('lines',lines,'total',total,'receipt','IE-'||lpad(revision::text,6,'0'),'business',settings);
   insert into public.sales(id,business_id,sale_number,sales_agent_id,subtotal,discount,sale_status,payment_status,created_by) values(op,b,e->>'receipt',integrity_private.location(b,e->>'location'),gross/100.0,discounts/100.0,'completed','paid',auth.uid());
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
end $$;
create function public.integrity_command(p_business_id uuid,p_operation_id uuid,p_body jsonb) returns jsonb language sql security invoker set search_path='' as $$select integrity_private.command(p_business_id,p_operation_id,p_body)$$;
revoke all on all functions in schema integrity_private from public,anon,authenticated;
grant execute on function integrity_private.catalog(uuid),integrity_private.snapshot(uuid),integrity_private.command(uuid,uuid,jsonb) to authenticated;
revoke all on function public.integrity_snapshot(uuid),public.integrity_command(uuid,uuid,jsonb) from public,anon;
grant execute on function public.integrity_snapshot(uuid),public.integrity_command(uuid,uuid,jsonb) to authenticated;
do $$declare f record;begin for f in select oid::regprocedure signature from pg_proc where pronamespace='public'::regnamespace and proname in ('complete_sale','post_business_expense','post_sale_payment','post_supplier_payment','post_account_transfer') loop execute format('revoke execute on function %s from public,anon,authenticated',f.signature);end loop;end $$;

-- Realtime is a refresh hint; every snapshot and command rechecks access.
do $$begin if exists(select 1 from pg_publication where pubname='supabase_realtime') and not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='businesses') then alter publication supabase_realtime add table public.businesses;end if;end $$;

-- Reports follow the immutable acceptance-date journal: a later refund belongs
-- to its own reporting day instead of erasing revenue from the original month.
create or replace view public.daily_sales_report with(security_invoker=true) as
with events as (
 select t.business_id,t.result_data->'event' e from public.transaction_operations t
 where t.operation_type='integrity_command' and t.operation_status='completed'
 and public.has_business_role(t.business_id,array['owner','admin','accountant'])
), amounts as (
 select business_id,(e->>'date')::date sale_day,
 case when e->>'type'='sale' then 1 else -1 end sign,
 (e->>'total')::numeric/100 revenue,
 (select coalesce(sum((x->>'cost')::numeric),0)/100 from jsonb_array_elements(e->'lines') x) cost
 from events where e->>'type' in ('sale','refund') and not coalesce((e->>'voided')::boolean,false)
)
select business_id,sale_day,sum(sign)::bigint total_sales,
 sum(sign*revenue)::numeric(18,2) total_revenue,
 sum(sign*cost)::numeric(18,2) total_cost_of_goods,
 sum(sign*(revenue-cost))::numeric(18,2) gross_profit
from amounts group by business_id,sale_day;

create or replace view public.sales_agent_performance with(security_invoker=true) as
with events as (
 select t.business_id,t.result_data->'event' e from public.transaction_operations t
 where t.operation_type='integrity_command' and t.operation_status='completed'
 and public.has_business_role(t.business_id,array['owner','admin','accountant'])
), amounts as (
 select business_id,nullif(case when e->>'type'='sale' then e->>'location' else e->>'agent' end,'store')::uuid sales_agent_id,
 case when e->>'type'='sale' then 1 else -1 end sign,
 (e->>'total')::numeric/100 revenue,
 (select coalesce(sum((x->>'cost')::numeric),0)/100 from jsonb_array_elements(e->'lines') x) cost
 from events where e->>'type' in ('sale','refund') and not coalesce((e->>'voided')::boolean,false)
)
select business_id,sales_agent_id,sum(sign)::bigint total_sales,
 sum(sign*revenue)::numeric(18,2) total_revenue,
 sum(sign*cost)::numeric(18,2) total_cost_of_goods,
 sum(sign*(revenue-cost))::numeric(18,2) gross_profit
from amounts group by business_id,sales_agent_id;

create or replace view public.business_profit_summary with(security_invoker=true) as
with damages as (
 select business_id,date_trunc('month',(result_data#>>'{event,date}')::date)::date report_month,
 sum((result_data#>>'{event,cost}')::numeric)/100 damage_cost
 from public.transaction_operations where operation_type='integrity_command' and operation_status='completed'
 and result_data#>>'{event,type}'='damage' and not coalesce((result_data#>>'{event,voided}')::boolean,false)
 and public.has_business_role(business_id,array['owner','admin','accountant'])
 group by business_id,date_trunc('month',(result_data#>>'{event,date}')::date)::date
), months as (
 select business_id,report_month from public.monthly_sales_report
 union select business_id,report_month from public.monthly_expense_report
 union select business_id,report_month from damages
)
select m.business_id,m.report_month,
 coalesce(s.total_revenue,0)::numeric(18,2) total_revenue,
 coalesce(s.total_cost_of_goods,0)::numeric(18,2) cost_of_goods_sold,
 coalesce(s.gross_profit,0)::numeric(18,2) gross_profit,
 coalesce(e.total_expense_amount,0)::numeric(18,2) operating_expenses,
 (coalesce(s.gross_profit,0)-coalesce(e.total_expense_amount,0)-coalesce(d.damage_cost,0))::numeric(18,2) operating_profit
from months m left join public.monthly_sales_report s using(business_id,report_month)
left join public.monthly_expense_report e using(business_id,report_month)
left join damages d using(business_id,report_month);
