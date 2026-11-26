alter table public.profiles add column if not exists password_reset_at timestamptz;
revoke update(password_reset_at) on public.profiles from public,anon,authenticated;
create or replace function public.integrity_session_alive(p_user uuid,p_session uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from auth.sessions s join public.profiles p on p.id=s.user_id
 where s.id=p_session and s.user_id=p_user and (p.password_reset_at is null or s.created_at>p.password_reset_at));
$$;
revoke all on function public.integrity_session_alive(uuid,uuid) from public,anon,authenticated;
grant execute on function public.integrity_session_alive(uuid,uuid) to service_role;
create or replace function public.integrity_prepare_password_reset(p_actor uuid,p_business uuid,p_user uuid)
returns void language plpgsql security definer set search_path='' as $$
begin
 perform 1 from public.business_members m join public.profiles p on p.id=m.user_id join public.businesses b on b.id=m.business_id
 where m.business_id=p_business and m.user_id=p_actor and m.role='owner' and m.is_active and p.is_active
 and not p.must_change_password and b.is_active for update of m;
 if not found or p_actor=p_user then raise exception 'Owner access required' using errcode='42501'; end if;
 perform 1 from public.business_members where business_id=p_business and user_id=p_user and role in('accountant','sales_agent') for update;
 if not found or exists(select 1 from public.business_members where user_id=p_user and business_id<>p_business)
 then raise exception 'User cannot be reset here' using errcode='42501'; end if;
 update public.profiles set must_change_password=true,password_reset_at=clock_timestamp(),updated_at=now() where id=p_user;
end $$;
revoke all on function public.integrity_prepare_password_reset(uuid,uuid,uuid) from public,anon,authenticated;
grant execute on function public.integrity_prepare_password_reset(uuid,uuid,uuid) to service_role;

