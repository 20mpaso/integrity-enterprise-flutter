"""Rollback-only isolated location, receipt and deletion SQL acceptance."""
from pathlib import Path
import uuid,json,re
root=Path(__file__).resolve().parents[1]
bid='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5';prod='eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee5'
users={str(n):str(uuid.uuid4()) for n in range(1,5)};sessions={n:str(uuid.uuid4()) for n in users}
def olduser(n):return n*8+'-'+n*4+'-4'+n*3+'-8'+n*3+'-'+n*12
q='begin;\n'
for n,u in users.items():
 q+=f"insert into auth.users(id,aud,role,email,created_at,updated_at) values('{u}','authenticated','authenticated','qa152_{u}@username.integrity.invalid',now(),now());\n"
 q+=f"insert into public.profiles(id,username,full_name,is_active,must_change_password) values('{u}','qa152_{u.replace('-','')}', '{'Cephas Maxwell' if n in ['2','4'] else 'QA Fixture'}',true,false) on conflict(id) do update set username=excluded.username,full_name=excluded.full_name,is_active=true,must_change_password=false;\n"
 q+=f"insert into auth.sessions(id,user_id,created_at,updated_at) values('{sessions[n]}','{u}',now(),now());\n"
q+=f"insert into public.businesses(id,business_name,is_active) values('{bid}','Disposable v152 rollback acceptance',true);\n"
for n,u in users.items():q+=f"insert into public.business_members(id,business_id,user_id,role) values('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa5{n}','{bid}','{u}','{'owner' if n=='1' else 'accountant' if n=='3' else 'sales_agent'}');\n"
q+="""create function pg_temp.assert_true(ok bool,message text) returns void language plpgsql as $$begin if ok is distinct from true then raise exception '%',message;end if;end$$;
create function pg_temp.reject(statement text,needle text) returns void language plpgsql as $$declare rejected bool:=false;begin begin execute statement;exception when others then if position(needle in sqlerrm)=0 then raise;end if;rejected:=true;end;if not rejected then raise exception 'Expected rejection: %',needle;end if;end$$;
"""
q+=f"create function pg_temp.c15(op integer,kind text,payload jsonb) returns jsonb language sql as $$select public.integrity_command('{bid}',('dddddddd-dddd-4ddd-8ddd-'||lpad((5000+op)::text,12,'0'))::uuid,jsonb_build_object('kind',kind,'payload',payload,'created_at','2026-11-13T08:00:00Z'))$$;\n"
q+=f"create function pg_temp.s15() returns jsonb language sql as $$select public.integrity_snapshot('{bid}')$$;\n"
cases=' '.join(f"when '{n}' then '{json.dumps({'sub':users[n],'session_id':sessions[n]})}'" for n in users)
q+=f"create function pg_temp.login15(n text) returns text language sql as $$select set_config('request.jwt.claims',case n {cases} end,false)$$;\n"
q+="select pg_temp.login15('1');set local role authenticated;\n"
def call(i,k,v):return f"select pg_temp.c15({i},'{k}','{json.dumps(v)}');\n"
q+=call(40,'product',{'id':prod,'name':'Disposable QA product','price':1500,'low':1,'revision':0})
q+=call(41,'event',{'type':'opening','product':prod,'qty':20,'unitCost':500})
for i,n in [(42,'4'),(44,'2')]:
 q+="select pg_temp.login15('1');\n"
 q+=call(i,'delivery',{'action':'send','kind':'stock','product':prod,'qty':2,'from':'store','to':'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa5'+n})
 q+=f"select pg_temp.login15('{n}');\n"
 q+=call(i+1,'delivery',{'action':'accept','delivery_id':'dddddddd-dddd-4ddd-8ddd-'+str(5000+i).zfill(12)})
q+='reset role;\n'
tests=(root/'validation/auth-sync/agent-v152-tests.sql').read_text()
tests=re.sub(r'create function pg_temp.manager152.*?;\n','',tests,count=1)
tests=re.sub(r'create function pg_temp.location152.*?;\n','',tests,count=1)
cases=' '.join(f"when '{n}' then '{u}'::uuid" for n,u in users.items())
q+=f"create function pg_temp.manager152(n text) returns uuid language sql as $$select case n {cases} end$$;\n"
cases=' '.join(f"when '{n}' then '{s}'::uuid" for n,s in sessions.items())
q+=f"create function pg_temp.location152(n text,name text,abbr text,id uuid default null) returns uuid language sql as $$select public.integrity_save_location(pg_temp.manager152(n),'{bid}',case n {cases} end,id,name,abbr)$$;\n"
q+=tests
# Randomize every fixed UUID, except deliberately invalid IDs, and user/session IDs already generated.
fixed=set(re.findall(r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}',q))
mapping={x:str(uuid.uuid4()) for x in fixed if x not in set(users.values())|set(sessions.values()) and x!='00000000-0000-4000-8000-000000000000'}
for n,u in users.items():mapping[olduser(n)]=u;mapping['ffffffff-ffff-4fff-8fff-fffffffffff'+n]=sessions[n]
# Use one random prefix for operations whose IDs are generated in c15.
op_prefix=str(uuid.uuid4())[:24]
for x in list(mapping):
 if x.startswith('dddddddd-dddd-4ddd-8ddd-'):mapping[x]=op_prefix+x[-12:]
for old,new in mapping.items():q=q.replace(old,new)
q=q.replace('dddddddd-dddd-4ddd-8ddd-',op_prefix).replace('set role authenticated','set local role authenticated')
q+="\nrollback;\nselect 'passed' as acceptance,'all fixtures rolled back' as cleanup;\n"
(root/'validation/auth-sync/live-agent-v152.sql').write_text(q)
(root/'validation/auth-sync/live-agent-v152-fixtures.json').write_text(json.dumps({'business':mapping[bid],'users':list(users.values())+[mapping['99999999-9999-4999-8999-99999999999'+str(i)] for i in range(1,4)],'rollback_only':True},indent=2))
print('Prepared rollback-only acceptance transaction.')
