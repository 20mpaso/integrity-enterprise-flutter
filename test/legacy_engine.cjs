/* Integrity Enterprise 1.0. Amounts are integer tambala (MWK / 100).
   Stock is valued with perpetual weighted-average cost, across all custodians. */
(function(root){
'use strict';
const ACCOUNTS=['cash','bank','airtel','mpamba'];
const labels={cash:'Cash',bank:'Bank',airtel:'AirtelMoney',mpamba:'Mpamba'};
const money=n=>Math.round(Number(n)*100);
const sum=(xs,f)=>xs.reduce((a,x)=>a+f(x),0);
const today=()=>new Intl.DateTimeFormat('en-CA',{timeZone:'Africa/Blantyre',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date()).split('/').reverse().join('-');
function day(){const p=new Intl.DateTimeFormat('en',{timeZone:'Africa/Blantyre',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date());const v=t=>p.find(x=>x.type===t).value;return `${v('year')}-${v('month')}-${v('day')}`;}
function initial(){return {version:1,seq:0,settings:{name:'Integrity Enterprise',phone:'',address:'',footer:'Thank you for choosing Integrity Enterprise.'},products:[],agents:[],events:[]};}
function requireThat(b,m){if(!b)throw Error(m);}
function integer(n,min=0){requireThat(Number.isSafeInteger(n)&&n>=min&&n<=1e12,'Enter a valid, non-negative amount or whole quantity.');}
function accountIds(db){return [...ACCOUNTS,...db.agents.map(a=>'agent:'+a.id)];}
function accountName(db,id){return labels[id]||(db.agents.find(a=>'agent:'+a.id===id)?.name+' · held money')||id;}
function locationName(db,id){return id==='store'?'Main store':db.agents.find(a=>a.id===id)?.name||id;}
function calculate(db,until='9999-99-99'){
 const s={balances:{},stock:{},value:{},revenue:0,cogs:0,expenses:0,damage:0,purchases:0,qtySold:0};
 accountIds(db).forEach(a=>s.balances[a]=0);db.products.forEach(p=>{s.stock[p.id]={store:0};db.agents.forEach(a=>s.stock[p.id][a.id]=0);s.value[p.id]=0;});
 for(const e of db.events.filter(e=>!e.voided&&e.date<=until)){
  const bal=(a,n)=>{s.balances[a]=(s.balances[a]||0)+n;};
  const stock=(p,l,n)=>{s.stock[p][l]=(s.stock[p][l]||0)+n;};
  if(e.type==='capital')bal(e.account,e.amount);
  if(e.type==='withdrawal')bal(e.account,-e.amount);
  if(e.type==='purchase'||e.type==='opening'){stock(e.product,'store',e.qty);s.value[e.product]+=e.total;if(e.type==='purchase'){bal(e.account,-e.total);s.purchases+=e.total;}}
  if(e.type==='sale'){for(const l of e.lines){stock(l.product,e.location,-l.qty);s.value[l.product]-=l.cost;}bal(e.account,e.total);s.revenue+=e.total;s.cogs+=sum(e.lines,l=>l.cost);s.qtySold+=sum(e.lines,l=>l.qty);}
  if(e.type==='refund'){for(const l of e.lines){stock(l.product,e.location,l.qty);s.value[l.product]+=l.cost;}bal(e.account,-e.total);s.revenue-=e.total;s.cogs-=sum(e.lines,l=>l.cost);s.qtySold-=sum(e.lines,l=>l.qty);}
  if(e.type==='expense'){bal(e.account,-e.amount);s.expenses+=e.amount;}
  if(e.type==='transfer'){bal(e.from,-e.amount);bal(e.to,e.amount);}
  if(e.type==='stockmove'){stock(e.product,e.from,-e.qty);stock(e.product,e.to,e.qty);}
  if(e.type==='damage'){stock(e.product,e.location,-e.qty);s.value[e.product]-=e.cost;s.damage+=e.cost;}
 }
 s.units=sum(Object.values(s.stock),ls=>sum(Object.values(ls),n=>n));s.inventory=sum(Object.values(s.value),n=>n);s.gross=s.revenue-s.cogs;s.net=s.gross-s.expenses-s.damage;return s;
}
function quantity(s,p){return sum(Object.values(s.stock[p]),n=>n);}
function allocate(s,p,q){const total=quantity(s,p);return q===total?s.value[p]:Math.round(s.value[p]*q/total);}
function post(db,input){
 const d=JSON.parse(JSON.stringify(input)), s=calculate(db), accounts=accountIds(db);
 const ac=id=>requireThat(accounts.includes(id),'Choose an account.');
 const loc=id=>requireThat(id==='store'||db.agents.some(a=>a.id===id),'Choose a stock location.');
 const prod=id=>requireThat(db.products.some(p=>p.id===id),'Choose a product.');
 const enough=(a,v)=>{ac(a);requireThat(s.balances[a]>=v,'Insufficient funds in '+accountName(db,a)+'. Add opening funds or transfer money first.');};
 const enoughStock=(p,l,q)=>{prod(p);loc(l);integer(q,1);requireThat((s.stock[p][l]||0)>=q,'Not enough stock at '+locationName(db,l)+'.');};
 if(d.type==='capital'||d.type==='withdrawal'){ac(d.account);integer(d.amount,1);if(d.type==='withdrawal')enough(d.account,d.amount);}
 else if(d.type==='opening'||d.type==='purchase'){prod(d.product);integer(d.qty,1);integer(d.unitCost);d.total=d.qty*d.unitCost;integer(d.total);if(d.type==='purchase')enough(d.account,d.total);}
 else if(d.type==='sale'){
  ac(d.account);loc(d.location);requireThat(Array.isArray(d.lines)&&d.lines.length>0,'Add at least one product.');
  requireThat(new Set(d.lines.map(l=>l.product)).size===d.lines.length,'Combine repeated products into one line.');
  if(d.account.startsWith('agent:'))requireThat(d.account==='agent:'+d.location,'Held money must belong to the selling agent.');
  for(const l of d.lines){enoughStock(l.product,d.location,l.qty);integer(l.price);integer(l.discount);requireThat(l.discount<=l.qty*l.price,'Discount cannot exceed the line amount.');l.cost=allocate(s,l.product,l.qty);l.name=db.products.find(p=>p.id===l.product).name;l.total=l.qty*l.price-l.discount;integer(l.total);}
  d.total=sum(d.lines,l=>l.total);integer(d.total,1);d.receipt='IE-'+String(db.seq+1).padStart(6,'0');d.business=JSON.parse(JSON.stringify(db.settings));
 }
 else if(d.type==='refund'){
  const sale=db.events.find(e=>e.id===d.sale&&e.type==='sale'&&!e.voided);requireThat(sale,'Sale not found.');requireThat(!db.events.some(e=>e.type==='refund'&&e.sale===d.sale&&!e.voided),'This sale has already been refunded.');
  loc(d.location);enough(d.account,sale.total);d.total=sale.total;d.lines=JSON.parse(JSON.stringify(sale.lines));d.originalReceipt=sale.receipt;d.agent=sale.location;requireThat(String(d.note||'').trim(),'Enter the reason for the refund.');
 }
 else if(d.type==='expense'){ac(d.account);integer(d.amount,1);enough(d.account,d.amount);requireThat(String(d.category||'').trim(),'Choose an expense category.');}
 else if(d.type==='transfer'){integer(d.amount,1);ac(d.to);requireThat(d.from!==d.to,'Choose different accounts.');enough(d.from,d.amount);}
 else if(d.type==='stockmove'){loc(d.to);requireThat(d.from!==d.to,'Choose different stock locations.');enoughStock(d.product,d.from,d.qty);}
 else if(d.type==='damage'){enoughStock(d.product,d.location,d.qty);d.cost=allocate(s,d.product,d.qty);requireThat(String(d.note||'').trim(),'Enter a damage or loss reason.');}
 else throw Error('Unknown transaction.');
 requireThat(!db.events.length||day()>=db.events[db.events.length-1].date,'Your device date is earlier than the latest record. Correct the device date before posting.');
 d.id='e'+(db.seq+1);d.date=day();d.at=new Date().toISOString();db.seq++;db.events.push(d);return d;
}
function period(db,from,to){const a=calculate(db,from?previous(from):'0000-00-00'),b=calculate(db,to);const out={};for(const k of ['revenue','cogs','expenses','damage','purchases','qtySold','gross','net'])out[k]=b[k]-a[k];out.opening=a;out.closing=b;out.events=db.events.filter(e=>!e.voided&&e.date>=from&&e.date<=to);return out;}
function previous(d){const dt=new Date(d+'T12:00:00Z');dt.setUTCDate(dt.getUTCDate()-1);return dt.toISOString().slice(0,10);}
function validate(raw){
 requireThat(raw&&raw.version===1&&raw.settings&&Array.isArray(raw.products)&&Array.isArray(raw.agents)&&Array.isArray(raw.events),'This is not an Integrity Enterprise v1 backup.');
 requireThat(raw.products.length<=10000&&raw.agents.length<=10000&&raw.events.length<=100000,'Backup is too large.');
 requireThat(typeof raw.settings.name==='string'&&raw.settings.name.trim(),'Business name is missing.');
 const ids=new Set();for(const p of raw.products){requireThat(typeof p.id==='string'&&!ids.has(p.id)&&/^[a-zA-Z0-9_-]+$/.test(p.id)&&typeof p.name==='string'&&p.name.trim(),'Invalid product data.');ids.add(p.id);integer(p.price);integer(p.low);}
 const as=new Set();for(const a of raw.agents){requireThat(typeof a.id==='string'&&a.id!=='store'&&/^[a-zA-Z0-9_-]+$/.test(a.id)&&!as.has(a.id)&&typeof a.name==='string'&&a.name.trim(),'Invalid agent data.');as.add(a.id);}
 integer(raw.seq);const seen=new Set();let last='0000-00-00';
 for(const e of raw.events){requireThat(/^e\d+$/.test(e.id)&&!seen.has(e.id)&&Number(e.id.slice(1))<=raw.seq&&/^\d{4}-\d{2}-\d{2}$/.test(e.date)&&e.date>=last,'Invalid ledger order.');seen.add(e.id);last=e.date;}
 // Revalidate every financial event, including snapshot costs, before accepting a restore.
 const test={...raw,seq:0,events:[]};for(const e of raw.events){if(e.voided){test.events.push(e);test.seq=Math.max(test.seq,Number(e.id.slice(1)));continue;}test.seq=Number(e.id.slice(1))-1;const clone=post(test,e);for(const k of ['total','cost'])if(k in clone)requireThat(clone[k]===e[k],'Backup totals do not reconcile.');if(clone.lines)requireThat(clone.lines.length===e.lines.length&&clone.lines.every((l,i)=>l.cost===e.lines[i].cost&&l.total===e.lines[i].total&&typeof e.lines[i].name==='string'),'Backup line values do not reconcile.');test.events[test.events.length-1]=e;}
 const s=calculate(raw);requireThat(Object.values(s.balances).every(v=>Number.isSafeInteger(v)&&v>=0),'Backup account balances are invalid.');return raw;
}
root.IE={ACCOUNTS,labels,money,sum,day,initial,calculate,post,period,previous,validate,accountName,locationName,quantity};
if(typeof module!=='undefined')module.exports=root.IE;
})(typeof window!=='undefined'?window:globalThis);
