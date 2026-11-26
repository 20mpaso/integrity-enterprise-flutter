-- READ ONLY. Run in SQL Editor, export the single JSON result and share it.
-- Definitions/permissions only; no customer, sale, balance or auth-user records.
select jsonb_pretty(jsonb_build_object(
  'columns', (select jsonb_agg(to_jsonb(c) order by c.table_name,c.ordinal_position)
    from (select table_name,ordinal_position,column_name,data_type,udt_name,is_nullable,column_default,is_generated,generation_expression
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
  'realtime_tables', (select jsonb_agg(to_jsonb(r)) from pg_publication_tables r where pubname='supabase_realtime')
)) as schema_inventory;
