-- READ ONLY. Run as project owner in Supabase SQL Editor. Export the SINGLE JSON result.
-- Includes schema definitions and boolean/count-only readiness for pmpaso; no credentials.
-- Does not alter policies, tables, data, users or passwords.
-- Definitions/permissions only; no customer, sale, balance or auth-user records.
select jsonb_pretty(jsonb_build_object(
  'inspected_at', now(),
  'object_types', (select jsonb_agg(jsonb_build_object('name', c.relname, 'kind', c.relkind))
    from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relkind in ('r','p','v','m','f')),
  'enums', (select jsonb_agg(jsonb_build_object('schema',n.nspname,'name',t.typname,'label',e.enumlabel,'order',e.enumsortorder))
    from pg_enum e join pg_type t on t.oid=e.enumtypid join pg_namespace n on n.oid=t.typnamespace where n.nspname='public'),
  'columns', (select jsonb_agg(to_jsonb(c) order by c.table_name,c.ordinal_position)
    from (select table_name,ordinal_position,column_name,data_type,udt_name,is_nullable,column_default,is_generated,generation_expression,numeric_precision,numeric_scale,character_maximum_length
      from information_schema.columns where table_schema='public') c),
  'constraints', (select jsonb_agg(jsonb_build_object('table',r.relname,'name',c.conname,'type',c.contype,'definition',pg_get_constraintdef(c.oid)))
    from pg_constraint c join pg_class r on r.oid=c.conrelid join pg_namespace n on n.oid=r.relnamespace where n.nspname='public'),
  'policies', (select jsonb_agg(to_jsonb(p)) from pg_policies p where schemaname='public'),
  'rls', (select jsonb_agg(jsonb_build_object('table',c.relname,'enabled',c.relrowsecurity,'forced',c.relforcerowsecurity))
    from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relkind in ('r','p')),
  'grants', (select jsonb_agg(to_jsonb(g)) from information_schema.table_privileges g where table_schema='public'),
  'functions', (select jsonb_agg(jsonb_build_object('name',p.proname,'arguments',pg_get_function_identity_arguments(p.oid),
    'returns',pg_get_function_result(p.oid),'security_definer',p.prosecdef,'definition',pg_get_functiondef(p.oid),'acl',p.proacl))
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.prokind='f'),
  'triggers', (select jsonb_agg(jsonb_build_object('table',c.relname,'definition',pg_get_triggerdef(t.oid)))
    from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and not t.tgisinternal),
  'indexes', (select jsonb_agg(to_jsonb(i)) from pg_indexes i where schemaname='public'),
  'views', (select jsonb_agg(to_jsonb(v)) from information_schema.views v where table_schema='public'),
  'owner_readiness', (select jsonb_build_object(
    'matching_profiles', count(*),
    'linked_auth_users', count(u.id),
    'active_profiles', count(*) filter (where p.is_active),
    'auth_accounts_with_password', count(*) filter (where coalesce(u.encrypted_password, '') <> ''),
    'confirmed_auth_accounts', count(*) filter (where u.email_confirmed_at is not null or u.phone_confirmed_at is not null),
    'active_owner_memberships', (select count(*) from public.business_members m
      join public.profiles p2 on p2.id=m.user_id join public.businesses b on b.id=m.business_id
      join auth.users u2 on u2.id=p2.id
      where lower(trim(to_jsonb(p2)->>'username'))='pmpaso' and p2.is_active
        and m.is_active and m.role::text='owner' and b.is_active))
    from public.profiles p left join auth.users u on u.id=p.id
    where lower(trim(to_jsonb(p)->>'username'))='pmpaso'),
  'username_duplicate_groups', (select count(*) from (
    select lower(trim(to_jsonb(p)->>'username')) from public.profiles p
    where nullif(trim(to_jsonb(p)->>'username'),'') is not null
    group by 1 having count(*) > 1) d),
  'auth_triggers', (select jsonb_agg(jsonb_build_object('table',c.relname,'definition',pg_get_triggerdef(t.oid),
    'function_definition',pg_get_functiondef(t.tgfoid)))
    from pg_trigger t join pg_class c on c.oid=t.tgrelid join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='auth' and c.relname='users' and not t.tgisinternal),
  'realtime_tables', (select jsonb_agg(to_jsonb(r)) from pg_publication_tables r where pubname='supabase_realtime')
)) as schema_inventory;
