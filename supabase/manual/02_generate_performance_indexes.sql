-- FINDIPRO: read-only SQL GENERATOR. It does not create or change indexes.
-- Run in hosted SQL Editor; copy each create_sql result into a NEW query and
-- execute ONE statement at a time, without BEGIN/COMMIT. CONCURRENTLY reduces
-- write blocking and cannot run inside a transaction block.
-- Only proposes indexes for existing ordinary tables and existing columns.
-- Skips valid full btree indexes already covering the same leading columns.
-- These improve lookup/pagination paths; they do not enforce authorization.

with candidates(table_name,index_name,column_names) as (values
  ('profiles','findipro_profiles_firebase_uid_idx',array['firebase_uid']),
  ('providers','findipro_providers_user_id_idx',array['user_id']),
  ('providers','findipro_providers_country_id_idx',array['country_code','id']),
  ('bookings','findipro_bookings_client_created_idx',array['client_id','created_at']),
  ('bookings','findipro_bookings_customer_created_idx',array['customer_id','created_at']),
  ('bookings','findipro_bookings_provider_created_idx',array['provider_id','created_at']),
  ('jobs','findipro_jobs_customer_created_idx',array['customer_id','created_at']),
  ('jobs','findipro_jobs_client_created_idx',array['client_id','created_at']),
  ('jobs','findipro_jobs_provider_created_idx',array['provider_id','created_at']),
  ('job_assignments','findipro_assignments_job_idx',array['job_id']),
  ('job_assignments','findipro_assignments_provider_idx',array['provider_id']),
  ('messages','findipro_messages_sender_created_idx',array['sender_id','created_at']),
  ('messages','findipro_messages_receiver_created_idx',array['receiver_id','created_at']),
  ('messages','findipro_messages_conversation_created_idx',array['conversation_id','created_at']),
  ('notifications','findipro_notifications_user_created_idx',array['user_id','created_at']),
  ('user_device_tokens','findipro_device_tokens_user_idx',array['user_id']),
  ('quotations','findipro_quotations_client_created_idx',array['client_id','created_at']),
  ('quotations','findipro_quotations_provider_created_idx',array['provider_id','created_at']),
  ('verification_requests','findipro_verification_provider_created_idx',array['provider_id','created_at']),
  ('provider_subscriptions','findipro_subscriptions_provider_idx',array['provider_id']),
  ('reviews','findipro_reviews_provider_created_idx',array['provider_id','created_at']),
  ('services','findipro_services_provider_idx',array['provider_id']),
  ('provider_services','findipro_provider_services_provider_idx',array['provider_id'])
), present as (
  select w.*,c.oid as table_oid,
    (select array_agg(a.attnum order by u.ordinality)
     from unnest(w.column_names) with ordinality u(column_name,ordinality)
     join pg_attribute a on a.attrelid=c.oid and a.attname=u.column_name
       and a.attnum>0 and not a.attisdropped) as attribute_numbers
  from candidates w join pg_namespace n on n.nspname='public'
  join pg_class c on c.relnamespace=n.oid and c.relname=w.table_name and c.relkind='r'
), needed as (
  select w.* from present w
  where cardinality(w.attribute_numbers)=cardinality(w.column_names)
    and not exists (
      select 1 from pg_index i join pg_class ic on ic.oid=i.indexrelid
      join pg_am am on am.oid=ic.relam
      where i.indrelid=w.table_oid and i.indisvalid and i.indisready
        and i.indpred is null and am.amname='btree'
        and i.indnkeyatts>=cardinality(w.column_names)
        and (select array_agg(k.attnum order by k.ordinality)
             from unnest(i.indkey::smallint[]) with ordinality k(attnum,ordinality)
             where k.ordinality<=cardinality(w.column_names))=w.attribute_numbers
    )
)
select table_name,
  pg_size_pretty(pg_relation_size(table_oid)) as table_size,
  case when to_regclass(format('public.%I',index_name)) is not null
    then 'Name already exists: inspect that index before running any replacement.'
    else 'Run create_sql separately; optional performance improvement.' end as instruction,
  case when to_regclass(format('public.%I',index_name)) is null then
    format('CREATE INDEX CONCURRENTLY %I ON public.%I (%s);',index_name,table_name,
      (select string_agg(format('%I',col),', ' order by ord)
       from unnest(column_names) with ordinality u(col,ord))) end as create_sql,
  format('DROP INDEX CONCURRENTLY IF EXISTS public.%I;',index_name) as rollback_sql
from needed order by table_name,index_name;

-- If an interrupted concurrent build leaves an invalid index, inspect it with
-- 00 before dropping just that new index and retrying. Do not drop existing
-- production indexes or create every overlapping candidate without reviewing
-- the app's active queries; extra indexes also increase write/storage costs.
