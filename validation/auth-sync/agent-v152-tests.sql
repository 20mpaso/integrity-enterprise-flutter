-- Isolated fixture checks; follows the v1.5.1 fixture.
reset role;
create function pg_temp.manager152(n text) returns uuid language sql as $$select (repeat(n,8)||'-'||repeat(n,4)||'-4'||repeat(n,3)||'-8'||repeat(n,3)||'-'||repeat(n,12))::uuid$$;
create function pg_temp.location152(n text,name text,abbr text,id uuid default null) returns uuid language sql as $$select public.integrity_save_location(pg_temp.manager152(n),'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5',('ffffffff-ffff-4fff-8fff-fffffffffff'||n)::uuid,id,name,abbr)$$;
select pg_temp.location152('1','Lilongwe','ll');
select pg_temp.location152('3','Zomba','za');
select pg_temp.assert_true(jsonb_array_length(public.integrity_list_locations(pg_temp.manager152('3'),'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5','ffffffff-ffff-4fff-8fff-fffffffffff3'))=2,'accountant lists both districts');
select pg_temp.reject($q$select pg_temp.location152('2','Blantyre','BT')$q$,'Administrative access');
select pg_temp.reject($q$select pg_temp.location152('1','lilongwe','LX')$q$,'duplicate key');
select pg_temp.reject($q$select pg_temp.location152('1','Other District','LL')$q$,'duplicate key');
select pg_temp.reject($q$select pg_temp.location152('1','Invalid','L1')$q$,'Enter district');
select pg_temp.reject($q$select public.integrity_list_locations(pg_temp.manager152('1'),'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5','00000000-0000-4000-8000-000000000000')$q$,'Administrative access');
select pg_temp.assert_true(not has_function_privilege('authenticated','public.integrity_save_location(uuid,uuid,uuid,uuid,text,text)','execute'),'agent cannot forge manager RPC');
select pg_temp.assert_true(not has_table_privilege('authenticated','integrity_private.business_locations','select'),'private district table inaccessible');
update public.business_members set location_id=(select id from integrity_private.business_locations where abbreviation='LL') where id in ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa52','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa54');
select pg_temp.login15('1');set role authenticated;
select pg_temp.c15(60,'delivery','{"action":"send","kind":"stock","product":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee5","qty":4,"from":"store","to":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa54"}');
select pg_temp.login15('4');
select pg_temp.c15(61,'delivery','{"action":"accept","delivery_id":"dddddddd-dddd-4ddd-8ddd-000000005060"}');
select pg_temp.c15(62,'event','{"type":"sale","location":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa54","account":"bank","phone":"265888123456","meeting_place":"Test","lines":[{"product":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee5","qty":1,"price":1500,"discount":0}]}');
select pg_temp.c15(62,'event','{"type":"sale","location":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa54","account":"bank","phone":"265888123456","meeting_place":"Test","lines":[{"product":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee5","qty":1,"price":1500,"discount":0}]}');
select pg_temp.login15('2');
select pg_temp.c15(63,'event','{"type":"sale","location":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa52","account":"bank","phone":"265888123456","meeting_place":"Test","lines":[{"product":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee5","qty":1,"price":1500,"discount":0}]}');
reset role;
select pg_temp.assert_true((select sale_number='IE-LLCM0001' from public.sales where id='dddddddd-dddd-4ddd-8ddd-000000005062'),'district receipt first and retry stable');
select pg_temp.assert_true((select sale_number='IE-LLCM0002' from public.sales where id='dddddddd-dddd-4ddd-8ddd-000000005063'),'matching prefix agents share unique sequence');
select pg_temp.location152('3','Lilongwe','LW',(select id from integrity_private.business_locations where abbreviation='LL'));
select pg_temp.assert_true((select sale_number='IE-LLCM0001' from public.sales where id='dddddddd-dddd-4ddd-8ddd-000000005062'),'historical receipt unchanged by abbreviation edit');
select pg_temp.login15('4');set role authenticated;
select pg_temp.c15(64,'event','{"type":"sale","location":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa54","account":"bank","phone":"265888123456","meeting_place":"Test","lines":[{"product":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee5","qty":1,"price":1500,"discount":0}]}');
reset role;
select pg_temp.assert_true((select sale_number='IE-LWCM0001' from public.sales where id='dddddddd-dddd-4ddd-8ddd-000000005064'),'new receipt uses updated abbreviation');
select pg_temp.reject($q$select integrity_private.assert_no_user_history('44444444-4444-4444-8444-444444444444')$q$,'recorded activity');
select pg_temp.reject($q$delete from public.profiles where id='44444444-4444-4444-8444-444444444444'$q$,'recorded activity');
select pg_temp.reject($q$delete from public.business_members where id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa54'$q$,'recorded activity');

-- New account, its selected location, edits and legacy location preservation.
insert into auth.users(id) values('99999999-9999-4999-8999-999999999991'),('99999999-9999-4999-8999-999999999992'),('99999999-9999-4999-8999-999999999993');
select public.integrity_save_member_v152(pg_temp.manager152('1'),'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5','99999999-9999-4999-8999-999999999991','fixture152_clean','Clean Agent','','sales_agent',true,true,(select id from integrity_private.business_locations where abbreviation='ZA'),true,'ffffffff-ffff-4fff-8fff-fffffffffff1');
select pg_temp.assert_true((select location_id=(select id from integrity_private.business_locations where abbreviation='ZA') from public.business_members where user_id='99999999-9999-4999-8999-999999999991'),'user creation includes location');
select public.integrity_save_member_v152(pg_temp.manager152('1'),'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5','99999999-9999-4999-8999-999999999991','fixture152_clean','Clean Agent','','sales_agent',true,false,(select id from integrity_private.business_locations where abbreviation='LW'),true,'ffffffff-ffff-4fff-8fff-fffffffffff1');
select public.integrity_save_member_v152(pg_temp.manager152('1'),'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5','99999999-9999-4999-8999-999999999991','fixture152_clean','Clean Agent','','sales_agent',true,false,null,false,'ffffffff-ffff-4fff-8fff-fffffffffff1');
select pg_temp.assert_true((select location_id=(select id from integrity_private.business_locations where abbreviation='LW') from public.business_members where user_id='99999999-9999-4999-8999-999999999991'),'edit changes location; legacy updates preserve it');
select pg_temp.reject($q$select public.integrity_save_member_v152(pg_temp.manager152('1'),'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5','99999999-9999-4999-8999-999999999991','fixture152_clean','Clean Agent','','sales_agent',true,false,'00000000-0000-4000-8000-000000000000',true,'ffffffff-ffff-4fff-8fff-fffffffffff1')$q$,'Choose a location');
select pg_temp.reject($q$select public.integrity_check_delete_member(pg_temp.manager152('3'),'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5','99999999-9999-4999-8999-999999999991','ffffffff-ffff-4fff-8fff-fffffffffff3')$q$,'Administrative access');
select public.integrity_check_delete_member(pg_temp.manager152('1'),'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5','99999999-9999-4999-8999-999999999991','ffffffff-ffff-4fff-8fff-fffffffffff1');
delete from auth.users where id='99999999-9999-4999-8999-999999999991';
select pg_temp.assert_true(not exists(select 1 from public.profiles where id='99999999-9999-4999-8999-999999999991') and not exists(select 1 from public.business_members where user_id='99999999-9999-4999-8999-999999999991'),'clean account and membership removed');

-- Preflight passes, another phone sends stock, final Auth delete must refuse.
insert into public.profiles(id,username,full_name,is_active,must_change_password) values('99999999-9999-4999-8999-999999999992','fixture152_received','Recipient Agent',true,false),('99999999-9999-4999-8999-999999999993','fixture152_audit','Audit Agent',true,false);
insert into public.business_members(id,business_id,user_id,role) values('99999999-9999-4999-8999-999999999982','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5','99999999-9999-4999-8999-999999999992','sales_agent'),('99999999-9999-4999-8999-999999999983','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5','99999999-9999-4999-8999-999999999993','sales_agent');
select public.integrity_check_delete_member(pg_temp.manager152('1'),'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5','99999999-9999-4999-8999-999999999992','ffffffff-ffff-4fff-8fff-fffffffffff1');
select pg_temp.login15('1');set role authenticated;
select pg_temp.c15(65,'delivery','{"action":"send","kind":"stock","product":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee5","qty":1,"from":"store","to":"99999999-9999-4999-8999-999999999982"}');
reset role;
select pg_temp.reject($q$delete from auth.users where id='99999999-9999-4999-8999-999999999992'$q$,'recorded activity');
select pg_temp.assert_true(exists(select 1 from public.profiles where id='99999999-9999-4999-8999-999999999992'),'failed deletion preserves profile');
-- A reversed JSON-only trail is sufficient, even with zero balances and no sales.
insert into public.transaction_operations(business_id,operation_key,operation_type,request_hash,operation_status,created_by,result_data) values('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5','99999999-9999-4999-8999-999999999984','integrity_command',repeat('a',64),'completed',pg_temp.manager152('1'),'{"event":{"agent":"99999999-9999-4999-8999-999999999983","voided":true}}');
select pg_temp.reject($q$select integrity_private.assert_no_user_history('99999999-9999-4999-8999-999999999993')$q$,'recorded activity');
