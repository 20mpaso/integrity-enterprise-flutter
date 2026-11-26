-- Integrity Enterprise: verified existing schema, additive auth and least-privilege API.
create schema if not exists integrity_private;
revoke all on schema integrity_private from public, anon, authenticated;
grant usage on schema integrity_private to service_role;
alter table public.profiles add column if not exists must_change_password boolean not null default false;
-- Existing lower(username) unique index retained. New accounts are normalized server-side.
create table if not exists integrity_private.login_limits (
  bucket text primary key, started_at timestamptz not null, attempts integer not null
);
alter table integrity_private.login_limits enable row level security;
grant all on integrity_private.login_limits to service_role;
create or replace function public.integrity_login_guard(p_bucket text, p_limit integer)
returns boolean language plpgsql security invoker set search_path='' as $$
declare n integer;
begin
 if length(p_bucket)<>64 or p_limit not between 1 and 1000 then return false; end if;
 insert into integrity_private.login_limits as l(bucket,started_at,attempts)
 values(p_bucket,now(),1)
 on conflict(bucket) do update set
 attempts=case when l.started_at<now()-interval '15 minutes' then 1 else l.attempts+1 end,
 started_at=case when l.started_at<now()-interval '15 minutes' then now() else l.started_at end
 returning attempts into n;
 delete from integrity_private.login_limits where started_at<now()-interval '1 day';
 return n<=p_limit;
end $$;
revoke all on function public.integrity_login_guard(text,integer) from public,anon,authenticated;
grant execute on function public.integrity_login_guard(text,integer) to service_role;

create or replace function public.integrity_session_alive(p_user uuid,p_session uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from auth.sessions where id=p_session and user_id=p_user);
$$;
revoke all on function public.integrity_session_alive(uuid,uuid) from public,anon,authenticated;
grant execute on function public.integrity_session_alive(uuid,uuid) to service_role;

create or replace function public.is_business_member(p_business_id uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.business_members m
 join public.profiles p on p.id=m.user_id join public.businesses b on b.id=m.business_id
 where m.business_id=p_business_id and m.user_id=(select auth.uid())
 and m.is_active and p.is_active and b.is_active and not p.must_change_password
 and public.integrity_session_alive(m.user_id, nullif(auth.jwt()->>'session_id','')::uuid));
$$;
revoke execute on function public.is_business_member(uuid) from public,anon;
revoke execute on function public.has_business_role(uuid,text[]) from public,anon;
revoke execute on function public.get_my_business_member_id(uuid) from public,anon;
-- Preserve the existing safe name/phone-only self-edit grants.
revoke update (username,is_active,must_change_password) on public.profiles from anon,authenticated;

-- Products and line items contain confidential costs. Agents receive explicit projections.
alter policy "Members can view products" on public.products
 using(public.has_business_role(business_id,array['owner','admin','accountant']));
alter policy "Members can view stock movements" on public.stock_movements
 using(public.has_business_role(business_id,array['owner','admin','accountant']));
alter policy "Role based sale items access" on public.sale_items
 using(public.has_business_role(business_id,array['owner','admin','accountant']));
alter policy "Members can view transaction reversals" on public.transaction_reversals
 using(public.has_business_role(business_id,array['owner','admin','accountant']));

create or replace function public.integrity_save_member(
 p_actor uuid,p_business uuid,p_user uuid,p_username text,p_name text,p_phone text,p_role text,p_active boolean,p_create boolean
) returns void language plpgsql security definer set search_path='' as $$
declare member_role text;
begin
 perform 1 from public.business_members m join public.profiles p on p.id=m.user_id
 join public.businesses b on b.id=m.business_id where m.user_id=p_actor and m.business_id=p_business
 and m.role='owner' and m.is_active and p.is_active and not p.must_change_password and b.is_active for update of m;
 if not found then raise exception 'Owner access required' using errcode='42501'; end if;
 if p_user=p_actor or p_role not in ('accountant','sales_agent') or p_active is null then
 raise exception 'Invalid member operation' using errcode='22023'; end if;
 if p_username is null or p_username<>lower(trim(p_username)) or p_username !~ '^[a-z0-9][a-z0-9_.-]{2,31}$'
 or p_name is null or length(trim(p_name)) not between 1 and 150 or length(coalesce(p_phone,''))>30 then
 raise exception 'Invalid user details' using errcode='22023'; end if;
 if p_create then
  if exists(select 1 from public.profiles where id=p_user) then raise exception 'User already linked'; end if;
  insert into public.profiles(id,username,full_name,phone,is_active,must_change_password)
  values(p_user,p_username,trim(p_name),p_phone,true,true);
  insert into public.business_members(business_id,user_id,role,is_active) values(p_business,p_user,p_role,p_active);
 else
  select role into member_role from public.business_members where business_id=p_business and user_id=p_user for update;
  if member_role is null or member_role not in ('accountant','sales_agent') then raise exception 'User cannot be managed here' using errcode='42501'; end if;
  if exists(select 1 from public.business_members where user_id=p_user and business_id<>p_business) then
   raise exception 'This profile belongs to multiple businesses; contact the owner' using errcode='42501'; end if;
  update public.profiles set username=p_username,full_name=trim(p_name),phone=p_phone,updated_at=now() where id=p_user;
  update public.business_members set role=p_role,is_active=p_active where business_id=p_business and user_id=p_user;
 end if;
end $$;
revoke all on function public.integrity_save_member(uuid,uuid,uuid,text,text,text,text,boolean,boolean) from public,anon,authenticated;
grant execute on function public.integrity_save_member(uuid,uuid,uuid,text,text,text,text,boolean,boolean) to service_role;

create or replace function integrity_private.catalog(p_business uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.is_business_member(p_business) then raise exception 'Business access denied' using errcode='42501'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'product_name',p.product_name,'sku',p.sku,
 'selling_price',p.selling_price,'minimum_stock',p.minimum_stock,'is_active',p.is_active,
 'quantity',coalesce((select sum(s.quantity_change) from public.stock_movements s where s.business_id=p_business and s.product_id=p.id),0)) order by p.product_name)
 from public.products p where p.business_id=p_business),'[]'::jsonb);
end $$;
revoke all on function integrity_private.catalog(uuid) from public,anon;
grant usage on schema integrity_private to authenticated;
grant execute on function integrity_private.catalog(uuid) to authenticated;
create or replace function public.integrity_catalog(p_business uuid) returns jsonb
language sql stable security invoker set search_path='' as $$select integrity_private.catalog(p_business)$$;
revoke all on function public.integrity_catalog(uuid) from public,anon;
grant execute on function public.integrity_catalog(uuid) to authenticated;

