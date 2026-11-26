-- Run in Supabase SQL Editor as the project owner.
-- Synthetic counter only. Does not change any business table, membership or policy.
-- Anonymous test access expires 48 hours after running this script.
begin;
create table if not exists public.integrity_connection_probe (
  id smallint primary key check (id = 1),
  revision bigint not null default 0 check (revision between 0 and 10000),
  last_device text not null default 'SETUP' check (last_device = 'SETUP' or last_device ~ '^[A-F0-9]{8}$'),
  updated_at timestamptz not null default now(),
  enabled_until timestamptz not null
);
alter table public.integrity_connection_probe enable row level security;
revoke all on public.integrity_connection_probe from public, anon, authenticated;
grant select on public.integrity_connection_probe to anon, authenticated;
drop policy if exists "Read active connectivity test" on public.integrity_connection_probe;
create policy "Read active connectivity test" on public.integrity_connection_probe
  for select to anon, authenticated using (id = 1 and enabled_until > now());
insert into public.integrity_connection_probe (id, enabled_until)
values (1, now() + interval '48 hours')
on conflict (id) do update set enabled_until = excluded.enabled_until;

create or replace function public.integrity_bump_probe(p_device text)
returns setof public.integrity_connection_probe
language plpgsql security definer set search_path = '' as $$
begin
  if p_device is null or p_device !~ '^[A-F0-9]{8}$' then
    raise exception 'Invalid test device code' using errcode = '22023';
  end if;
  return query update public.integrity_connection_probe
    set revision = revision + 1, last_device = p_device, updated_at = now()
    where id = 1 and enabled_until > now() and revision < 10000
    returning *;
  if not found then
    raise exception 'Test expired, absent or reached 10000 updates. Run setup again or clean up.' using errcode = 'P0001';
  end if;
end;
$$;
revoke all on function public.integrity_bump_probe(text) from public;
grant execute on function public.integrity_bump_probe(text) to anon, authenticated;
-- Enabling replication is separate from API permissions and RLS.
do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    raise exception 'supabase_realtime publication is missing; enable Realtime in this project.';
  end if;
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime'
    and schemaname='public' and tablename='integrity_connection_probe') then
    alter publication supabase_realtime add table public.integrity_connection_probe;
  end if;
end $$;
notify pgrst, 'reload schema';
commit;
select id, revision, enabled_until from public.integrity_connection_probe;
