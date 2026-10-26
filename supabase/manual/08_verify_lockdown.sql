-- READ ONLY metadata check after coordinated activation of 07.
-- No app server or local database needed. Privileged SQL Editor queries are
-- NOT a substitute for requests made with real, different signed-in accounts.
begin transaction read only;
set local statement_timeout='30s';
select jsonb_pretty(jsonb_build_object(
  'private_buckets', (select jsonb_agg(jsonb_build_object('id',id,'public',public))
    from storage.buckets where id in ('documents','chat_attachments','quotations')),
  'app_tables_without_rls', (select coalesce(jsonb_agg(c.relname),'[]')
    from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relkind in ('r','p') and not c.relrowsecurity),
  'legacy_unrestricted_policies', (select coalesce(jsonb_agg(to_jsonb(p)),'[]') from (
    select tablename,policyname,cmd,qual,with_check from pg_policies
    where schemaname='public'
      and ((cmd in ('ALL','INSERT','UPDATE','DELETE') and with_check='true')
        or (cmd in ('ALL','UPDATE','DELETE') and qual='true'))
  ) p),
  'remaining_client_security_definer_rpcs', (select coalesce(jsonb_agg(to_jsonb(f)),'[]') from (
    select p.proname,pg_get_function_identity_arguments(p.oid) as arguments,
      has_function_privilege('anon',p.oid,'execute') as anon_execute,
      has_function_privilege('authenticated',p.oid,'execute') as authenticated_execute
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.prosecdef and p.prokind='f'
      and (has_function_privilege('anon',p.oid,'execute')
        or has_function_privilege('authenticated',p.oid,'execute'))
      and not exists(select 1 from pg_depend d where d.classid='pg_proc'::regclass
        and d.objid=p.oid and d.deptype='e')
  ) f),
  'storage_restrictive_guards', (select coalesce(jsonb_agg(to_jsonb(p)),'[]') from (
    select policyname,cmd,permissive,qual,with_check from pg_policies
    where schemaname='storage' and tablename='objects'
      and policyname in ('findipro_file_read_guard','findipro_file_insert_guard',
        'findipro_file_update_guard','findipro_file_delete_guard')
  ) p),
  'rate_counter_client_access', jsonb_build_object(
    'anon',case when to_regprocedure('public.consume_function_limit(text,text,integer,integer)') is not null then
      has_function_privilege('anon','public.consume_function_limit(text,text,integer,integer)','execute') end,
    'authenticated',case when to_regprocedure('public.consume_function_limit(text,text,integer,integer)') is not null then
      has_function_privilege('authenticated','public.consume_function_limit(text,text,integer,integer)','execute') end)
)) as lockdown_review;
commit;
