-- Executed ONLY by tool/validate_shared_database.mjs against disposable local PGlite.
insert into auth.users(id) values('11111111-1111-4111-8111-111111111111'),('22222222-2222-4222-8222-222222222222'),('33333333-3333-4333-8333-333333333333'),('44444444-4444-4444-8444-444444444444');
insert into public.profiles(id,username,full_name) values('11111111-1111-4111-8111-111111111111','fixture_owner','Owner'),('22222222-2222-4222-8222-222222222222','fixture_agent','Agent'),('33333333-3333-4333-8333-333333333333','fixture_accountant','Accountant'),('44444444-4444-4444-8444-444444444444','fixture_other','Other');
insert into public.businesses(id,business_name) values('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','Local fixture'),('cccccccc-cccc-4ccc-8ccc-cccccccccccc','Other fixture');
insert into public.business_members(id,business_id,user_id,role) values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','11111111-1111-4111-8111-111111111111','owner'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','22222222-2222-4222-8222-222222222222','sales_agent'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa3','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','33333333-3333-4333-8333-333333333333','accountant'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa4','cccccccc-cccc-4ccc-8ccc-cccccccccccc','44444444-4444-4444-8444-444444444444','owner');
insert into auth.sessions(id,user_id) values
 ('ffffffff-ffff-4fff-8fff-fffffffffff1','11111111-1111-4111-8111-111111111111'),
 ('ffffffff-ffff-4fff-8fff-fffffffffff2','22222222-2222-4222-8222-222222222222'),
 ('ffffffff-ffff-4fff-8fff-fffffffffff3','33333333-3333-4333-8333-333333333333');
create function pg_temp.assert_true(ok boolean,label text) returns void language plpgsql as $$begin if ok is distinct from true then raise exception 'ASSERTION FAILED: %',label;end if;end $$;
create function pg_temp.reject(sql text,pattern text) returns void language plpgsql as $$begin
 begin execute sql;exception when others then if sqlerrm ~ pattern then return;else raise;end if;end;
 raise exception 'Expected rejection: %',pattern;
end $$;
create function pg_temp.cmd(op integer,kind text,payload jsonb) returns jsonb language sql as $$select public.integrity_command('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',('dddddddd-dddd-4ddd-8ddd-'||lpad(op::text,12,'0'))::uuid,jsonb_build_object('kind',kind,'payload',payload,'created_at','2026-10-31T08:00:00Z'))$$;
select set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","session_id":"ffffffff-ffff-4fff-8fff-fffffffffff1"}',false);
set role authenticated;
select pg_temp.assert_true(not has_function_privilege('authenticated','integrity_private.money_entry(uuid,uuid,text,bigint,text)','execute'),'no direct money helper');
select pg_temp.assert_true(not has_function_privilege('anon','public.integrity_command(uuid,uuid,jsonb)','execute'),'no anonymous command');
select pg_temp.reject($q$select public.integrity_snapshot('cccccccc-cccc-4ccc-8ccc-cccccccccccc')$q$,'active business');
select pg_temp.cmd(1,'product','{"id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","name":"Rice","sku":"RICE","price":1500,"low":2,"revision":0}');
select pg_temp.cmd(2,'event','{"type":"capital","account":"cash","amount":1000000}');
select pg_temp.cmd(3,'event','{"type":"opening","product":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","qty":10,"unitCost":500}');
select pg_temp.cmd(4,'event','{"type":"purchase","product":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","qty":10,"unitCost":700,"account":"cash","supplier":"Test supplier"}');
select pg_temp.cmd(5,'event','{"type":"stockmove","product":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","qty":6,"from":"store","to":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2"}');
select pg_temp.cmd(6,'event','{"type":"sale","location":"store","account":"cash","lines":[{"product":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","qty":2,"price":1500,"discount":0}]}');
select pg_temp.assert_true((select cost_of_goods_sold=12.00 from public.sale_items where sale_id='dddddddd-dddd-4ddd-8ddd-000000000006'),'weighted average cost');
select pg_temp.cmd(6,'event','{"type":"sale","location":"store","account":"cash","lines":[{"product":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","qty":2,"price":1500,"discount":0}]}');
select pg_temp.assert_true((select count(*)=1 from public.sales),'lost response retry does not duplicate sale');
select pg_temp.reject($q$select pg_temp.cmd(6,'event','{"type":"capital","account":"cash","amount":1}')$q$,'identifier already used');
select pg_temp.reject($q$select pg_temp.cmd(7,'product','{"id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","name":"Rice","price":1600,"low":2,"revision":0}')$q$,'changed on another device');
select set_config('request.jwt.claims','{"sub":"22222222-2222-4222-8222-222222222222","session_id":"ffffffff-ffff-4fff-8fff-fffffffffff2"}',false);
select pg_temp.cmd(8,'event','{"type":"sale","location":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2","account":"agent:aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2","lines":[{"product":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","qty":2,"price":1500,"discount":0}]}');
select pg_temp.assert_true((select count(*)=0 from public.products),'agent cannot select raw costs');
select pg_temp.assert_true((select count(*)=0 from public.transaction_operations),'agent cannot select operation cost payloads');
select pg_temp.assert_true((select count(*)=1 from public.business_members),'agent cannot enumerate other members');
select pg_temp.assert_true((select count(*)=1 from public.sales),'agent sees only own sale');
select pg_temp.assert_true(public.integrity_snapshot('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb')::text not like '%"cost"%','snapshot removes every cost field');
select pg_temp.assert_true(jsonb_array_length(public.integrity_snapshot('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb')->'events')=1,'snapshot contains only own events');
select pg_temp.reject($q$select pg_temp.cmd(9,'event','{"type":"expense","account":"cash","amount":1}')$q$,'only post their own sales');
select pg_temp.reject($q$select pg_temp.cmd(9,'event','{"type":"sale","location":"store","account":"cash","lines":[]}')$q$,'only your own stock');
select pg_temp.reject($q$select pg_temp.cmd(9,'event','{"type":"sale","location":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2","account":"agent:aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2","lines":[{"product":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","qty":5,"price":1500,"discount":0}]}')$q$,'Not enough stock');
select pg_temp.assert_true((public.integrity_snapshot('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb')#>>'{available,eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee}')::int=4,'rejected sale leaves stock unchanged');
select set_config('request.jwt.claims','{"sub":"33333333-3333-4333-8333-333333333333","session_id":"ffffffff-ffff-4fff-8fff-fffffffffff3"}',false);
select pg_temp.reject($q$select pg_temp.cmd(10,'event','{"type":"capital","account":"cash","amount":1}')$q$,'Administrator access');
select pg_temp.cmd(11,'event','{"type":"expense","account":"cash","amount":1000,"category":"Transport","note":"Test"}');
select pg_temp.cmd(12,'event','{"type":"transfer","from":"cash","to":"bank","amount":10000}');
select pg_temp.assert_true((select current_balance=100 from public.financial_account_balances where account_code='bank'),'transfer credits destination');
select set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","session_id":"ffffffff-ffff-4fff-8fff-fffffffffff1"}',false);
select pg_temp.cmd(13,'event','{"type":"refund","sale":"dddddddd-dddd-4ddd-8ddd-000000000006","location":"store","account":"cash","note":"Customer return"}');
select pg_temp.reject($q$select pg_temp.cmd(14,'event','{"type":"refund","sale":"dddddddd-dddd-4ddd-8ddd-000000000006","location":"store","account":"cash","note":"Customer return"}')$q$,'already been refunded');
select pg_temp.cmd(15,'event','{"type":"damage","product":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","location":"store","qty":1,"note":"Damaged"}');
select pg_temp.reject($q$select pg_temp.cmd(16,'void','{"id":"dddddddd-dddd-4ddd-8ddd-000000000013","reason":"Wrong entry"}')$q$,'newer transaction');
select pg_temp.cmd(17,'void','{"id":"dddddddd-dddd-4ddd-8ddd-000000000015","reason":"Wrong entry"}');
select pg_temp.assert_true((select sum(quantity_change)=18 from public.stock_movements),'void restores stock');
select pg_temp.assert_true((select sum(exact_cost)=108 from public.stock_movements),'void restores exact stock value');
select pg_temp.cmd(18,'void','{"id":"dddddddd-dddd-4ddd-8ddd-000000000013","reason":"Wrong refund"}');
select pg_temp.assert_true((select sale_status='completed' from public.sales where id='dddddddd-dddd-4ddd-8ddd-000000000006'),'void refund reopens original sale');
select pg_temp.assert_true((select sum(quantity_change)=16 from public.stock_movements),'void refund reverses returned units');
select pg_temp.reject($q$select pg_temp.cmd(19,'event','{"type":"withdrawal","account":"bank","amount":10001}')$q$,'Insufficient funds');
select pg_temp.cmd(20,'event','{"type":"refund","sale":"dddddddd-dddd-4ddd-8ddd-000000000008","location":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2","account":"agent:aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2","note":"Agent customer return"}');
select pg_temp.assert_true((select sum(total_revenue)=30 from public.daily_sales_report),'owner reports include all users and net refunds');
reset role;
-- Change dates in this LOCAL fixture only to model a refund in a later month.
update public.transaction_operations set result_data=jsonb_set(result_data,'{event,date}','"2026-01-15"') where operation_key='dddddddd-dddd-4ddd-8ddd-000000000008';
update public.transaction_operations set result_data=jsonb_set(result_data,'{event,date}','"2026-02-15"') where operation_key='dddddddd-dddd-4ddd-8ddd-000000000020';
set role authenticated;
select pg_temp.assert_true((select total_revenue=30 from public.monthly_sales_report where report_month='2026-01-01'),'original sale remains in original month');
select pg_temp.assert_true((select total_revenue=-30 from public.monthly_sales_report where report_month='2026-02-01'),'refund reduces its acceptance month');
select pg_temp.cmd(21,'event','{"type":"damage","product":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","location":"store","qty":1,"note":"Damaged unit"}');
select pg_temp.assert_true((select operating_profit=2 from public.business_profit_summary where report_month=date_trunc('month',now() at time zone 'Africa/Blantyre')::date),'business profit subtracts damage');
select set_config('request.jwt.claims','{"sub":"22222222-2222-4222-8222-222222222222","session_id":"ffffffff-ffff-4fff-8fff-fffffffffff2"}',false);
select pg_temp.assert_true((select count(*)=0 from public.daily_sales_report),'agent cannot read profit report');
select pg_temp.assert_true((select count(*)=0 from public.business_profit_summary),'agent cannot read business profit');
reset role;
update public.business_members set is_active=false where user_id='22222222-2222-4222-8222-222222222222';
select set_config('request.jwt.claims','{"sub":"22222222-2222-4222-8222-222222222222","session_id":"ffffffff-ffff-4fff-8fff-fffffffffff2"}',false);
set role authenticated;
select pg_temp.reject($q$select public.integrity_snapshot('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb')$q$,'active business');
reset role;
delete from auth.sessions where user_id='11111111-1111-4111-8111-111111111111';
select set_config('request.jwt.claims','{"sub":"11111111-1111-4111-8111-111111111111","session_id":"ffffffff-ffff-4fff-8fff-fffffffffff1"}',false);
set role authenticated;
select pg_temp.reject($q$select public.integrity_snapshot('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb')$q$,'active business');
reset role;
