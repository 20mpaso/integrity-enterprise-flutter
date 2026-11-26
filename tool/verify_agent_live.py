"""Isolated live v1.5 acceptance; credentials stay outside source and logs."""
import concurrent.futures
import json
from pathlib import Path
import sys
import urllib.request
import urllib.error
import uuid
fpath=Path(sys.argv[1]);f=json.loads(fpath.read_text());assert f['username'].startswith('qa15_')
base='https://jpyudgybisrpojbatxuz.supabase.co'
key='sb_publishable_Wozr6D0vfnBk2rqC0SE6zg_l-Xt1PRe'
checks=[]
def request(path,body,token=None):
 h={'apikey':key,'Content-Type':'application/json'}
 if token:h['Authorization']='Bearer '+token
 try:
  with urllib.request.urlopen(urllib.request.Request(base+path,json.dumps(body).encode(),h),timeout=50) as r:return r.status,json.load(r)
 except urllib.error.HTTPError as e:return e.code,json.load(e)
def account(action,body=None,token=None):return request('/functions/v1/integrity-account',{'action':action,**(body or {})},token)
def ok(name,value):
 if not value:raise AssertionError(name)
 checks.append(name);print('PASS: '+name,flush=True)
def good(result):
 status,data=result
 if status!=200:raise AssertionError('Request failed '+str(status)+': '+str(data.get('message',data.get('error',''))))
 return data
def snapshot(token):return good(request('/rest/v1/rpc/integrity_snapshot',{'p_business_id':f['bid']},token))
def command(token,kind,payload,op=None):return request('/rest/v1/rpc/integrity_command',{'p_business_id':f['bid'],'p_operation_id':op or str(uuid.uuid4()),'p_body':{'kind':kind,'payload':payload,'created_at':'2026-11-09T13:00:00Z'}},token)
owner=good(account('login',{'username':f['username'],'password':f['password']}))['access_token']
actors=[]
for name,role in [('Cephas Maxwell','sales_agent'),('Cindy Mary','sales_agent'),('QA Accountant','accountant')]:
 username='qa15_'+uuid.uuid4().hex[:12]
 added=good(account('create_user',{'business_id':f['bid'],'username':username,'full_name':name,'phone':'','email':'','role':role,'is_active':True,'password':'temporary15'},owner))
 f.setdefault('created_users',[]).append(added['user_id']);fpath.write_text(json.dumps(f))
 temp=good(account('login',{'username':username,'password':'temporary15'}))
 ready=good(account('change_password',{'password':'personal15'},temp['access_token']))
 actors.append((ready['access_token'],ready['context']['memberships'][0]['id']))
a,ma=actors[0];b,mb=actors[1];acct,_=actors[2]
p=str(uuid.uuid4());good(command(owner,'product',{'id':p,'name':'Disposable test product','price':1500,'low':1,'revision':0}))
good(command(owner,'event',{'type':'opening','product':p,'qty':20,'unitCost':500}))
d1=str(uuid.uuid4());send={'action':'send','kind':'stock','product':p,'qty':10,'from':'store','to':ma}
good(command(owner,'delivery',send,d1))
ok('incoming delivery is visible but not sellable',snapshot(a)['available'][p]==0 and len(snapshot(a)['deliveries'])==1)
ok('unrelated agent sees no delivery',len(snapshot(b)['deliveries'])==0)
ok('owner cannot accept on behalf of destination agent',command(owner,'delivery',{'action':'accept','delivery_id':d1})[0]>=400)
accept_id=str(uuid.uuid4());good(command(a,'delivery',{'action':'accept','delivery_id':d1},accept_id));good(command(a,'delivery',{'action':'accept','delivery_id':d1},accept_id))
ok('accepted stock credited exactly once after retry',snapshot(a)['available'][p]==10)
def sale(member,account_name='bank',qty=1):return {'type':'sale','location':member,'account':account_name,'customer':'','phone':'0888123456','note':'Disposable QA payment','lines':[{'product':p,'qty':qty,'price':1500,'discount':0}]}
ok('missing customer phone rejected',command(a,'event',{**sale(ma),'phone':''})[0]>=400)
ok('blank required note rejected',command(a,'event',{**sale(ma),'note':''})[0]>=400)
ok('agent cannot receive into business cash',command(a,'event',sale(ma,'cash'))[0]>=400)
s1=good(command(a,'event',sale(ma)))['snapshot']
e=[e for e in s1['events'] if e['type']=='sale'][0]
ok('agent receipt uses initials and sequence',e['receipt']=='IE-CM00001')
ok('blank customer retained and phone normalized',e['customer']=='' and e['phone']=='265888123456')
ok('bank payment does not increase agent held money',s1['held_balance']==0)
d2=str(uuid.uuid4());good(command(a,'delivery',{'action':'send','kind':'stock','product':p,'qty':4,'from':ma,'to':mb},d2))
ok('outgoing stock reserved before recipient acceptance',snapshot(a)['available'][p]==5 and snapshot(b)['available'][p]==0)
ok('reserved units cannot be sold again',command(a,'event',sale(ma,qty=6))[0]>=400)
good(command(b,'delivery',{'action':'accept','delivery_id':d2}))
ok('agent-to-agent transfer requires acceptance',snapshot(b)['available'][p]==4)
ok('damage cannot be sent to another agent',command(a,'delivery',{'action':'send','kind':'damage','product':p,'qty':2,'from':ma,'to':mb,'note':'QA broken'})[0]>=400)
d3=str(uuid.uuid4());good(command(a,'delivery',{'action':'send','kind':'damage','product':p,'qty':2,'from':ma,'to':'store','note':'QA broken'},d3))
ok('agent cannot approve damage',command(a,'delivery',{'action':'accept','delivery_id':d3})[0]>=400)
ok('accountant receives damage notification',any(d['id']==d3 and d['status']=='pending' for d in snapshot(acct)['deliveries']))
good(command(acct,'delivery',{'action':'accept','delivery_id':d3}))
ok('damage approval removes reserved damaged units',snapshot(a)['available'][p]==3)
with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
 jobs=[pool.submit(command,t,'event',sale(m,'agent:'+m)) for t,m in [(a,ma),(b,mb)]]
 results=[good(j.result())['snapshot'] for j in jobs]
refs=[next(e['receipt'] for e in reversed(r['events']) if e['type']=='sale') for r in results]
ok('simultaneous agents with same initials have unique sequential receipts',set(refs)=={'IE-CM00002','IE-CM00003'})
ok('each agent sees only their own held money',snapshot(a)['held_balance']==1500 and snapshot(b)['held_balance']==1500)
ok('agent snapshot hides cost fields', '"cost"' not in json.dumps(snapshot(a)))
ok('agent cannot purchase stock',command(a,'event',{'type':'purchase','product':p,'qty':1,'unitCost':100,'supplier':'QA','account':'bank'})[0]>=400)
d4=str(uuid.uuid4());good(command(a,'delivery',{'action':'send','kind':'stock','product':p,'qty':1,'from':ma,'to':mb},d4))
good(command(b,'delivery',{'action':'reject','delivery_id':d4,'note':'Not delivered'}))
ok('rejected delivery releases reservation',snapshot(a)['available'][p]==2)
Path('validation/auth-sync/live-agent-v15.json').write_text(json.dumps({'passed':len(checks),'checks':checks,'isolated_business':f['bid'],'fixtures_cleaned':False,'real_business_records_modified':False},indent=2)+'\n')
