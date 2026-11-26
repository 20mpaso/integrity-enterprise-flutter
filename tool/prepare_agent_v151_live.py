"""Prepare rollback-only live database checks. No real accounts or records used."""
from pathlib import Path
import uuid,json
ids={}
for old in ['bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee5']+[f'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa5{n}' for n in [1,2,4]]:ids[old]=str(uuid.uuid4())
users={n:str(uuid.uuid4()) for n in [1,2,4]};sessions={n:str(uuid.uuid4()) for n in users}
operation_prefix=str(uuid.uuid4())[:24];bid=ids['bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5']
q='begin;\n'
for n,user in users.items():
 q+=f"insert into auth.users(id,aud,role,email,created_at,updated_at) values('{user}','authenticated','authenticated','qa151_{user}@username.integrity.invalid',now(),now());\n"
 q+=f"insert into public.profiles(id,username,full_name,is_active,must_change_password) values('{user}','qa151_{user.replace('-','')}','QA Cephas',true,false) on conflict(id) do update set username=excluded.username,full_name=excluded.full_name,is_active=true,must_change_password=false;\n"
 q+=f"insert into auth.sessions(id,user_id,created_at,updated_at) values('{sessions[n]}','{user}',now(),now());\n"
q+=f"insert into public.businesses(id,business_name,is_active) values('{bid}','Disposable v151 rollback acceptance',true);\n"
for n,user in users.items():q+=f"insert into public.business_members(id,business_id,user_id,role) values('{ids[f'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa5{n}']}','{bid}','{user}','{'owner' if n==1 else 'sales_agent'}');\n"
q+="""create function pg_temp.assert_true(ok bool,message text) returns void language plpgsql as $$begin if ok is distinct from true then raise exception '%',message;end if;end$$;
create function pg_temp.reject(statement text,needle text) returns void language plpgsql as $$declare rejected bool:=false;begin begin execute statement;exception when others then if position(needle in sqlerrm)=0 then raise;end if;rejected:=true;end;if not rejected then raise exception 'Expected rejection: %',needle;end if;end$$;
"""
q+=f"create function pg_temp.c15(op integer,kind text,payload jsonb) returns jsonb language sql as $$select public.integrity_command('{bid}',('{operation_prefix}'||lpad((5000+op)::text,12,'0'))::uuid,jsonb_build_object('kind',kind,'payload',payload,'created_at','2026-11-12T08:00:00Z'))$$;\n"
q+=f"create function pg_temp.s15() returns jsonb language sql as $$select public.integrity_snapshot('{bid}')$$;\n"
cases=' '.join(f"when '{n}' then '{json.dumps({'sub':users[n],'session_id':sessions[n]})}'" for n in users)
q+=f"create function pg_temp.login15(n text) returns text language sql as $$select set_config('request.jwt.claims',case n {cases} end,false)$$;\n"
p='eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee5';member='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa54'
q+="select pg_temp.login15('1');set local role authenticated;\n"
def call(i,k,v):return f"select pg_temp.c15({i},'{k}','{json.dumps(v)}');\n"
q+=call(40,'product',{'id':p,'name':'Disposable QA product','price':1500,'low':1,'revision':0})
q+=call(41,'event',{'type':'opening','product':p,'qty':10,'unitCost':500})
q+=call(42,'delivery',{'action':'send','kind':'stock','product':p,'qty':2,'from':'store','to':member})
q+="select pg_temp.login15('4');\n"
q+=call(43,'delivery',{'action':'accept','delivery_id':operation_prefix+str(5042).zfill(12)})
q+=call(50,'event',{'type':'sale','location':member,'account':'agent:'+member,'phone':'265888123456','meeting_place':'Test store','note':'','lines':[{'product':p,'qty':1,'price':1500,'discount':0}]})
q+=Path('validation/auth-sync/agent-v151-tests.sql').read_text().replace('set role authenticated','set local role authenticated')
for old,new in ids.items():q=q.replace(old,new)
q=q.replace('dddddddd-dddd-4ddd-8ddd-',operation_prefix)
q+="\nrollback;\nselect 'passed' as acceptance, 'all fixtures rolled back' as cleanup;\n"
Path('validation/auth-sync/live-agent-v151.sql').write_text(q)
Path('validation/auth-sync/live-agent-v151-fixtures.json').write_text(json.dumps({'business':bid,'users':list(users.values()),'rollback_only':True},indent=2))
print('Prepared rollback-only transaction.')
