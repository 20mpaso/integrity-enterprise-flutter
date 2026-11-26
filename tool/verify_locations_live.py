"""Disposable v1.5.2 HTTP acceptance; credentials must stay outside source."""
import concurrent.futures,json,sys,urllib.request,urllib.error,uuid
from pathlib import Path
path=Path(sys.argv[1]);f=json.loads(path.read_text());assert f['username'].startswith('qa152_')
base='https://jpyudgybisrpojbatxuz.supabase.co';key='sb_publishable_Wozr6D0vfnBk2rqC0SE6zg_l-Xt1PRe';checks=[]
def request(route,body,token=None):
 h={'apikey':key,'Content-Type':'application/json'}
 if token:h['Authorization']='Bearer '+token
 try:
  with urllib.request.urlopen(urllib.request.Request(base+route,json.dumps(body).encode(),h),timeout=45) as r:return r.status,json.load(r)
 except urllib.error.HTTPError as e:return e.code,json.load(e)
def call(action,body=None,token=None):return request('/functions/v1/integrity-account',{'action':action,**(body or {})},token)
def good(result):
 status,data=result
 if status!=200:raise AssertionError('Request failed '+str(status)+': '+str(data.get('message',data.get('error',''))))
 return data
def ok(name,value):
 if not value:raise AssertionError(name)
 checks.append(name);print('PASS: '+name,flush=True)
def command(token,kind,payload,op=None):return request('/rest/v1/rpc/integrity_command',{'p_business_id':f['bid'],'p_operation_id':op or str(uuid.uuid4()),'p_body':{'kind':kind,'payload':payload,'created_at':'2026-11-13T08:00:00Z'}},token)
owner=good(call('login',{'username':f['username'],'password':f['password']}))['access_token'];b={'business_id':f['bid']}
loc=good(call('save_location',{**b,'district_name':'Lilongwe','abbreviation':'ll'},owner))['location_id']
ok('owner creates normalized location',good(call('list_locations',b,owner))['locations'][0]['abbreviation']=='LL')
ok('duplicate abbreviation refused',call('save_location',{**b,'district_name':'Different district','abbreviation':'LL'},owner)[0]>=400)
actors=[]
for name,role in [('Cephas Maxwell','sales_agent'),('Cindy Mary','sales_agent'),('QA Accountant','accountant'),('Unused User','sales_agent')]:
 username='qa152_'+uuid.uuid4().hex[:12];details={**b,'username':username,'full_name':name,'phone':'','email':'','role':role,'is_active':True,'password':'temporary152','location_id':loc}
 uid=good(call('create_user',details,owner))['user_id'];f.setdefault('created_users',[]).append(uid);path.write_text(json.dumps(f))
 if name=='Unused User':actors.append((None,None,uid,details));continue
 temp=good(call('login',{'username':username,'password':'temporary152'}));ready=good(call('change_password',{'password':'personal152'},temp['access_token']))
 actors.append((ready['access_token'],ready['context']['memberships'][0]['id'],uid,details))
a,ma,ua,da=actors[0];agent_b,mb,ub,db=actors[1];acct,_,uc,_=actors[2];_,_,unused,du=actors[3]
ok('created users retain chosen location',all(u['location_id']==loc for u in good(call('list_users',b,owner))['users'] if u['user_id']!=f['uid']))
loc2=good(call('save_location',{**b,'district_name':'Zomba','abbreviation':'ZA'},acct))['location_id']
ok('accountant can manage locations',len(good(call('list_locations',b,acct))['locations'])==2)
ok('agent cannot list or create locations',call('list_locations',b,a)[0]==403 and call('save_location',{**b,'district_name':'Blantyre','abbreviation':'BT'},a)[0]==403)
ok('accountant cannot manage or delete users',call('list_users',b,acct)[0]==403 and call('delete_user',{**b,'user_id':unused},acct)[0]==403)
good(call('update_user',{**du,'user_id':unused,'location_id':loc2},owner))
ok('editing a user updates location',next(u for u in good(call('list_users',b,owner))['users'] if u['user_id']==unused)['location_id']==loc2)
good(call('delete_user',{**b,'user_id':unused},owner))
ok('unused user deleted through Auth and disappears from list',not any(u['user_id']==unused for u in good(call('list_users',b,owner))['users']))
ok('deleted account can no longer sign in',call('login',{'username':du['username'],'password':'temporary152'})[0]>=400)
ok('owner cannot delete self',call('delete_user',{**b,'user_id':f['uid']},owner)[0]>=400)
p=str(uuid.uuid4());good(command(owner,'product',{'id':p,'name':'Disposable QA stock','price':1500,'low':1,'revision':0}));good(command(owner,'event',{'type':'opening','product':p,'qty':20,'unitCost':500}))
for token,member,uid,_ in actors[:2]:
 delivery=str(uuid.uuid4());good(command(owner,'delivery',{'action':'send','kind':'stock','product':p,'qty':5,'from':'store','to':member},delivery))
 ok('pending delivery blocks deletion '+('A' if uid==ua else 'B'),call('delete_user',{**b,'user_id':uid},owner)[0]==409)
 good(command(token,'delivery',{'action':'accept','delivery_id':delivery}))
def sale(member):return {'type':'sale','location':member,'account':'agent:'+member,'phone':'265888123456','meeting_place':'Test store','note':'','lines':[{'product':p,'qty':1,'price':1500,'discount':0}]}
with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
 results=list(pool.map(lambda x:good(command(x[0],'event',sale(x[1])))['snapshot'],[(a,ma),(agent_b,mb)]))
refs={next(e['receipt'] for e in reversed(r['events']) if e['type']=='sale') for r in results}
ok('simultaneous same-prefix agents receive distinct receipts',refs=={'IE-LLCM0001','IE-LLCM0002'})
ok('sales history refuses deletion',call('delete_user',{**b,'user_id':ua},owner)[0]==409)
good(call('update_user',{**da,'user_id':ua,'location_id':loc2},owner))
r=good(command(a,'event',sale(ma)))['snapshot'];sales=[e for e in r['events'] if e['type']=='sale']
ok('new location affects new receipts only',sales[-1]['receipt']=='IE-ZACM0001' and sales[0]['receipt'] in refs)
good(call('save_location',{**b,'location_id':loc2,'district_name':'Zomba','abbreviation':'ZO'},acct))
r=good(command(a,'event',sale(ma)))['snapshot'];sales=[e for e in r['events'] if e['type']=='sale']
ok('district edit keeps prior receipts and changes next prefix',sales[-1]['receipt']=='IE-ZOCM0001' and sales[-2]['receipt']=='IE-ZACM0001')
ok('creator of location has retained activity trail',call('delete_user',{**b,'user_id':uc},owner)[0]==409)
Path('validation/auth-sync/live-http-v152.json').write_text(json.dumps({'passed':len(checks),'checks':checks,'isolated_business':f['bid'],'fixtures_cleaned':False,'real_business_records_modified':False},indent=2)+'\n')
