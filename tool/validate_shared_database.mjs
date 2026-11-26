// Local-only PostgreSQL 17 fixture. Never connects to the Supabase project.
import {readFileSync,writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
const require=createRequire(process.env.INTEGRITY_SQL_TEST_PACKAGE || '/workspace/scratch/61db85cbdb30/tools/sql-validation/package.json');
const {PGlite}=require('@electric-sql/pglite');
const db=new PGlite();
const schema=JSON.parse(readFileSync('validation/auth-sync/schema-for-local-test.json','utf8'));
const quote=s=>'"'+s.replaceAll('"','""')+'"';
try {
 await db.exec(`create role anon;create role authenticated;create role service_role bypassrls;
 create schema auth;create schema extensions;create schema integrity_private;
 create table auth.users(id uuid primary key);create table auth.sessions(id uuid primary key,user_id uuid references auth.users(id),created_at timestamptz default now());
 create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'sub'$$;
 ` .replace("::jsonb->>'sub'","::jsonb->>'sub'").replace("select nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'sub'","select (nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'sub')::uuid"));
 await db.exec(`create function auth.jwt() returns jsonb language sql stable as $$select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb$$;
 create function extensions.digest(text,text) returns bytea language sql immutable as $$select sha256(convert_to($1,'UTF8'))$$;
 grant usage on schema auth,integrity_private to authenticated;set check_function_bodies=off;`);
 const tables=[...new Set(schema.columns.map(c=>c.table_name))];
 for(const table of tables){
  const columns=schema.columns.filter(c=>c.table_name===table).map(c=>{
   let type=c.type;if(c.length)type+=`(${c.length})`;else if(c.type==='numeric'&&c.precision)type+=`(${c.precision},${c.scale})`;
   return `${quote(c.column_name)} ${type}`+(c.generated==='ALWAYS'?` generated always as (${c.expression}) stored`:c.default?` default ${c.default}`:'')+(c.nullable==='NO'?' not null':'');
  });
  await db.exec(`create table public.${quote(table)}(${columns.join(',')});alter table public.${quote(table)} enable row level security;grant select on public.${quote(table)} to authenticated;`);
 }
 for(const c of schema.constraints.filter(c=>c.type!=='f'))await db.exec(`alter table public.${quote(c.table)} add constraint ${quote(c.name)} ${c.definition};`);
 const extra=JSON.parse(readFileSync('validation/auth-sync/indexes-triggers-baseline.json','utf8'));
 for(const sql of extra.indexes||[])await db.exec(sql);
 for(const c of schema.constraints.filter(c=>c.type==='f'))await db.exec(`alter table public.${quote(c.table)} add constraint ${quote(c.name)} ${c.definition};`);
 for(const f of schema.functions)await db.exec(f.definition);
 for(const sql of extra.triggers||[])await db.exec(sql);
 await db.exec(readFileSync('validation/auth-sync/catalog-baseline.sql','utf8'));
 for(const v of schema.views) await db.exec(`create view public.${quote(v.name)} with(security_invoker=true) as ${v.definition};grant select on public.${quote(v.name)} to authenticated;`);
 for(const p of schema.policies)await db.exec(`create policy ${quote(p.policyname)} on public.${quote(p.tablename)} for ${p.cmd} to ${p.roles.map(quote).join(',')}${p.qual?' using ('+p.qual+')':''}${p.with_check?' with check ('+p.with_check+')':''};`);
 await db.exec('set check_function_bodies=on;');
 await db.exec(readFileSync('supabase/migrations/20261101043745_integrity_shared_operations.sql','utf8'));
 console.log('PASS migration on local PostgreSQL', (await db.query('select version()')).rows[0].version);
 await db.exec(readFileSync('validation/auth-sync/shared-operations-tests.sql','utf8'));
 console.log('PASS transaction and permission assertions');
 writeFileSync('validation/auth-sync/shared-database-tests.txt','Local PostgreSQL fixture: migration and transaction assertions passed. Supabase Auth signatures, concurrent database connections and network delivery require separate integration checks.\n');
} catch(e){console.error('FAIL',e.message,'context:',e.where||'', 'position:',e.position||'');process.exitCode=1;}finally{await db.close();}
