-- Destructive LOCAL fixture only. Never run in production.
reset role;
do $$begin if version() not like '%emcc%' then raise exception 'Local PGlite fixture only';end if;end $$;
select pg_temp.assert_true(not has_function_privilege('authenticated','public.integrity_reset_begin(uuid,uuid,uuid,uuid)','execute'),'reset service only');
select pg_temp.assert_true(not has_function_privilege('authenticated','integrity_private.command_v161_core(uuid,uuid,jsonb)','execute'),'cannot bypass epoch');
insert into auth.users(id) values('dd33f35f-ec93-4bed-8181-a099e5ba65ad'),('77777777-7777-4777-8777-777777777777'),('88888888-8888-4888-8888-888888888888');
insert into public.profiles(id,username,full_name,is_active,must_change_password) values
 ('dd33f35f-ec93-4bed-8181-a099e5ba65ad','cmulawuzi','Reset Owner',true,false),
 ('77777777-7777-4777-8777-777777777777','testagent17','Test Agent',true,false),
 ('88888888-8888-4888-8888-888888888888','otherowner17','Other Owner',true,false);
insert into auth.sessions(id,user_id) values('ffffffff-ffff-4fff-8fff-fffffffffff7','77777777-7777-4777-8777-777777777777'),('ffffffff-ffff-4fff-8fff-fffffffffff8','88888888-8888-4888-8888-888888888888'),('ffffffff-ffff-4fff-8fff-fffffffffff9','dd33f35f-ec93-4bed-8181-a099e5ba65ad');
insert into public.businesses(id,business_name) values('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7','RESET FIXTURE ONLY');
insert into public.business_members(id,business_id,user_id,role) values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa71','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7','dd33f35f-ec93-4bed-8181-a099e5ba65ad','owner'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa72','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7','88888888-8888-4888-8888-888888888888','owner'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa73','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7','77777777-7777-4777-8777-777777777777','sales_agent');
insert into integrity_private.business_locations(id,business_id,district_name,abbreviation,created_by) values('eeeeeeee-eeee-4eee-8eee-eeeeeeeeee70','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7','Assigned District','AD','dd33f35f-ec93-4bed-8181-a099e5ba65ad');
update public.business_members set location_id='eeeeeeee-eeee-4eee-8eee-eeeeeeeeee70' where id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa73';
create function pg_temp.login17(agent boolean default false) returns text language sql as $$ select set_config('request.jwt.claims',jsonb_build_object('sub',case when agent then '77777777-7777-4777-8777-777777777777' else 'dd33f35f-ec93-4bed-8181-a099e5ba65ad' end,'session_id',case when agent then 'ffffffff-ffff-4fff-8fff-fffffffffff7' else 'ffffffff-ffff-4fff-8fff-fffffffffff9' end)::text,false) $$;
create function pg_temp.c17(n int,k text,p jsonb,epoch int default 0) returns jsonb language sql as $$ select public.integrity_command('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7',('dddddddd-dddd-4ddd-8ddd-'||lpad((7000+n)::text,12,'0'))::uuid,jsonb_build_object('kind',k,'payload',p,'reset_epoch',epoch)) $$;
create function pg_temp.reset17() returns jsonb language sql as $$select public.integrity_reset_begin('dd33f35f-ec93-4bed-8181-a099e5ba65ad','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7','ffffffff-ffff-4fff-8fff-fffffffffff9','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa70')$$;
create function pg_temp.finish17() returns boolean language sql as $$select public.integrity_reset_finish('dd33f35f-ec93-4bed-8181-a099e5ba65ad','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7','ffffffff-ffff-4fff-8fff-fffffffffff9','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa70')$$;
select pg_temp.login17();set role authenticated;
select pg_temp.c17(1,'product','{"id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeee71","name":"Test product","price":1500,"low":1,"revision":0}');
select pg_temp.c17(2,'event','{"type":"opening","product":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeee71","qty":10,"unitCost":500}');
select pg_temp.c17(3,'delivery','{"action":"send","kind":"stock","product":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeee71","qty":5,"from":"store","to":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa73"}');
select pg_temp.login17(true);
create temporary table notification_test as select public.integrity_notification_register('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7') token;
select pg_temp.assert_true((select jsonb_array_length(public.integrity_notification_poll(token)->'notifications')=1 from notification_test),'agent receives own pending delivery');
select pg_temp.assert_true((public.integrity_notification_poll(repeat('x',64))->>'active')::boolean=false,'invalid credential rejected');
select pg_temp.c17(4,'delivery','{"action":"accept","delivery_id":"dddddddd-dddd-4ddd-8ddd-000000007003"}');
select pg_temp.assert_true((select jsonb_array_length(public.integrity_notification_poll(token)->'notifications')=0 from notification_test),'resolved delivery stops notifying');
select pg_temp.c17(5,'event','{"type":"sale","location":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa73","account":"agent:aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa73","phone":"0997123456","meeting_place":"Area 49","transaction_location_id":"00000000-0000-4000-8000-000000000000","lines":[{"product":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeee71","qty":1,"price":1500,"discount":0}]}');
select pg_temp.assert_true(public.integrity_snapshot('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7')->>'assigned_location_id'='eeeeeeee-eeee-4eee-8eee-eeeeeeeeee70','assigned district snapshot');
reset role;
select pg_temp.assert_true((select transaction_location_id='eeeeeeee-eeee-4eee-8eee-eeeeeeeeee70' from public.sales where id='dddddddd-dddd-4ddd-8ddd-000000007005'),'server ignores forged district');
select pg_temp.reject($q$select public.integrity_reset_begin('88888888-8888-4888-8888-888888888888','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7','ffffffff-ffff-4fff-8fff-fffffffffff8','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa70')$q$,'Only cmulawuzi');
select pg_temp.reject($q$select public.integrity_reset_begin('dd33f35f-ec93-4bed-8181-a099e5ba65ad','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7','ffffffff-ffff-4fff-8fff-fffffffffff8','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa70')$q$,'Administrative access');
select pg_temp.reset17();
select pg_temp.assert_true((select count(*)=2 from public.business_members where business_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7' and role='owner'),'both owners preserved');
select pg_temp.assert_true(not exists(select 1 from public.products where business_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7'),'products erased');
select pg_temp.assert_true(not exists(select 1 from public.sales where business_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7'),'sales erased');
select pg_temp.assert_true(not exists(select 1 from public.transaction_operations where business_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb7'),'operation history erased');
select pg_temp.assert_true(exists(select 1 from public.sales where business_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5'),'other business untouched');
select pg_temp.assert_true((select (public.integrity_notification_poll(token)->>'active')::boolean=false from notification_test),'reset revokes notification credential');
select pg_temp.login17();set role authenticated;
select pg_temp.reject($q$select pg_temp.c17(6,'event','{}',1)$q$,'reset is in progress');
reset role;
select pg_temp.reject($q$select pg_temp.finish17()$q$,'Cleanup remains');
-- Simulate Auth cascade locally. Live cleanup uses the Auth API.
delete from auth.sessions where user_id='77777777-7777-4777-8777-777777777777';
delete from auth.users where id='77777777-7777-4777-8777-777777777777';
select pg_temp.finish17();
select pg_temp.assert_true((pg_temp.reset17()->>'epoch')::int=1,'same reset request retries without another wipe');
select pg_temp.login17();set role authenticated;
select pg_temp.reject($q$select pg_temp.c17(6,'event','{}',0)$q$,'business was reset');
select pg_temp.c17(6,'product','{"id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeee72","name":"Fresh product","price":1500,"low":1,"revision":0}',1);
reset role;
