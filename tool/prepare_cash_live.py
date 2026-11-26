"""Generate new, rollback-only fixtures. No existing account is impersonated."""
from pathlib import Path
import uuid,json
U=lambda:str(uuid.uuid4())
business=U();users={str(i):U() for i in (1,2,3,4)};sessions={i:U() for i in users};members={i:U() for i in users};product=U()
q='begin;\n'
for n,u in users.items():
 q+=f"insert into auth.users(id,aud,role,email,created_at,updated_at) values('{u}','authenticated','authenticated','qa161_{u}@username.integrity.invalid',now(),now());\ninsert into public.profiles(id,username,full_name,is_active,must_change_password) values('{u}','qa161_{u.replace('-','')}','Disposable QA',true,false) on conflict(id) do update set username=excluded.username,full_name=excluded.full_name,is_active=true,must_change_password=false;\ninsert into auth.sessions(id,user_id,created_at,updated_at) values('{sessions[n]}','{u}',now(),now());\n"
q+=f"insert into public.businesses(id,business_name,is_active) values('{business}','Disposable cash rollback fixture',true);\n"
for n,u in users.items():q+=f"insert into public.business_members(id,business_id,user_id,role) values('{members[n]}','{business}','{u}','{ {'1':'owner','2':'sales_agent','3':'accountant','4':'sales_agent'}[n]}');\n"
q+="""create function pg_temp.assert_true(ok bool,message text) returns void language plpgsql as $$begin if ok is distinct from true then raise exception '%',message;end if;end$$;
create function pg_temp.reject(statement text,needle text) returns void language plpgsql as $$declare rejected bool:=false;begin begin execute statement;exception when others then if position(needle in sqlerrm)=0 then raise;end if;rejected:=true;end;if not rejected then raise exception 'Expected rejection: %',needle;end if;end$$;
"""
q+=f"create function pg_temp.c15(op integer,kind text,payload jsonb) returns jsonb language sql as $$select public.integrity_command('{business}',('dddddddd-dddd-4ddd-8ddd-'||lpad((5000+op)::text,12,'0'))::uuid,jsonb_build_object('kind',kind,'payload',payload,'created_at','2026-11-18T12:00:00Z'))$$;\ncreate function pg_temp.s15() returns jsonb language sql as $$select public.integrity_snapshot('{business}')$$;\n"
cases=' '.join(f"when '{n}' then '{json.dumps({'sub':u,'session_id':sessions[n]})}'" for n,u in users.items())
q+=f"create function pg_temp.login15(n text) returns text language sql as $$select set_config('request.jwt.claims',case n {cases} end,false)$$;\n"
cases=' '.join(f"when '{n}' then '{u}'::uuid" for n,u in users.items())
q+=f"create function pg_temp.manager152(n text) returns uuid language sql as $$select case n {cases} end$$;\n"
scases=' '.join(f"when '{n}' then '{u}'::uuid" for n,u in sessions.items())
q+=f"create function pg_temp.location152(n text,name text,abbr text,id uuid default null) returns uuid language sql as $$select public.integrity_save_location(pg_temp.manager152(n),'{business}',case n {scases} end,id,name,abbr)$$;\n"
q+="select pg_temp.login15('1');set local role authenticated;\n"
def call(i,k,p):return f"select pg_temp.c15({i},'{k}','{json.dumps(p)}');\n"
q+=call(80,'event',{'type':'capital','amount':2500,'account':'cash'})+call(81,'event',{'type':'transfer','from':'cash','to':'agent:'+members['4'],'amount':2500})+call(82,'product',{'id':product,'name':'Disposable QA product','price':1000,'low':1,'revision':0})+call(83,'event',{'type':'opening','product':product,'qty':1,'unitCost':500})
q+='reset role;\n'
test=Path('validation/auth-sync/cash-v161-tests.sql').read_text()
replacements={'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5':business}
for n,u in users.items():
 old=n*8+'-'+n*4+'-4'+n*3+'-8'+n*3+'-'+n*12
 replacements[old]=u;replacements['ffffffff-ffff-4fff-8fff-fffffffffff'+n]=sessions[n];replacements['aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaa5'+n]=members[n]
for a,b in replacements.items():test=test.replace(a,b)
q+=test.replace('set role authenticated','set local role authenticated')
q+="\nrollback;select 'passed' as cash_acceptance,'all fixtures rolled back' as cleanup;\n"
Path('validation/auth-sync/live-cash-v161.sql').write_text(q)
Path('validation/auth-sync/live-cash-fixtures.json').write_text(json.dumps({'business':business,'users':list(users.values()),'rollback_only':True},indent=2))
print('Prepared rollback-only cash acceptance.')
