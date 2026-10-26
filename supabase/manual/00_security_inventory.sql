-- FINDIPRO: run FIRST in the hosted project's Supabase SQL Editor.
-- READ ONLY. Returns schema/security metadata, never user rows or credentials.
-- Save the result before applying changes. It is also the baseline for rollback.
begin transaction read only;
set local statement_timeout = '30s';

select jsonb_pretty(jsonb_build_object(
  'database_version', current_setting('server_version'),
  'tables', (select coalesce(jsonb_agg(to_jsonb(t)), '[]') from (
    select n.nspname as schema_name, c.relname as table_name,
      c.relrowsecurity as rls_enabled, c.relforcerowsecurity as rls_forced,
      c.reltuples::bigint as estimated_rows, pg_relation_size(c.oid) as table_bytes
    from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relkind in ('r','p') order by c.relname
  ) t),
  'columns', (select coalesce(jsonb_agg(to_jsonb(t)), '[]') from (
    select table_name,column_name,data_type,udt_name,is_nullable,column_default
    from information_schema.columns where table_schema='public'
    order by table_name,ordinal_position
  ) t),
  'policies', (select coalesce(jsonb_agg(to_jsonb(t)), '[]') from (
    select schemaname,tablename,policyname,permissive,roles,cmd,qual,with_check
    from pg_policies where schemaname in ('public','storage')
    order by schemaname,tablename,policyname
  ) t),
  'client_grants', (select coalesce(jsonb_agg(to_jsonb(t)), '[]') from (
    select table_schema,table_name,grantee,privilege_type
    from information_schema.table_privileges
    where table_schema in ('public','storage') and grantee in ('anon','authenticated','PUBLIC')
    order by table_schema,table_name,grantee,privilege_type
  ) t),
  'functions', (select coalesce(jsonb_agg(to_jsonb(t)), '[]') from (
    select n.nspname as schema_name,p.proname as function_name,
      pg_get_function_identity_arguments(p.oid) as arguments,
      p.prosecdef as security_definer,p.proconfig as settings,
      has_function_privilege('anon',p.oid,'execute') as anon_execute,
      has_function_privilege('authenticated',p.oid,'execute') as authenticated_execute
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname in ('public','private') order by n.nspname,p.proname,p.oid
  ) t),
  'triggers', (select coalesce(jsonb_agg(to_jsonb(t)), '[]') from (
    select n.nspname as schema_name,c.relname as table_name,t.tgname as trigger_name,
      t.tgenabled as enabled,pg_get_triggerdef(t.oid) as definition
    from pg_trigger t join pg_class c on c.oid=t.tgrelid
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and not t.tgisinternal order by c.relname,t.tgname
  ) t),
  'constraints', (select coalesce(jsonb_agg(to_jsonb(t)), '[]') from (
    select c.relname as table_name,k.conname,k.contype,k.convalidated,
      pg_get_constraintdef(k.oid) as definition
    from pg_constraint k join pg_class c on c.oid=k.conrelid
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' order by c.relname,k.conname
  ) t),
  'indexes', (select coalesce(jsonb_agg(to_jsonb(t)), '[]') from (
    select i.tablename,i.indexname,i.indexdef,x.indisvalid,x.indisready
    from pg_indexes i join pg_namespace n on n.nspname=i.schemaname
    join pg_class c on c.relnamespace=n.oid and c.relname=i.indexname
    join pg_index x on x.indexrelid=c.oid
    where i.schemaname='public' order by i.tablename,i.indexname
  ) t),
  'storage_buckets', (select coalesce(jsonb_agg(to_jsonb(t)), '[]') from (
    select id,public from storage.buckets order by id
  ) t)
)) as security_inventory;

commit;
