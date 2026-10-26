begin;
create table private.account_deletions (
  subject_hash text primary key, profile_id text, legacy_files jsonb not null default '[]',
  storage_done boolean not null default false, purged boolean not null default false,
  complete boolean not null default false, started_at timestamptz not null default now(),completed_at timestamptz
);
create or replace function public.account_deletion_status(p_uid text) returns jsonb
language sql stable security definer set search_path=pg_catalog,public as $$
  select to_jsonb(d) from private.account_deletions d where subject_hash=md5(p_uid)
$$;
create or replace function public.begin_account_deletion(p_uid text) returns jsonb
language plpgsql security definer set search_path=pg_catalog,public as $$
declare pid text; files jsonb:='[]'; result jsonb;
begin
  perform pg_advisory_xact_lock(hashtextextended('delete:'||p_uid,0));
  select to_jsonb(d) into result from private.account_deletions d where subject_hash=md5(p_uid);
  if result is not null then return result; end if;
  select id::text into pid from public.profiles where firebase_uid=p_uid for update;
  if pid is null then raise exception 'Account profile not found'; end if;
  if to_regclass('public.quotations') is not null then
    execute 'select coalesce(jsonb_agg(jsonb_build_object(''quotation_id'',id::text,''reference'',to_jsonb(t)->>''attachment_url'')),''[]''::jsonb)
      from public.quotations t where to_jsonb(t)->>''provider_id'' in ($1,$2)' into files using p_uid,pid;
  end if;
  update public.profiles set is_blocked=true where id::text=pid;
  insert into private.account_deletions(subject_hash,profile_id,legacy_files) values(md5(p_uid),pid,files)
    returning to_jsonb(account_deletions) into result;
  return result;
end $$;
create or replace function public.mark_deletion_storage_done(p_uid text) returns void
language sql security definer set search_path=pg_catalog,public as $$
  update private.account_deletions set storage_done=true where subject_hash=md5(p_uid)
$$;

create or replace function private.scrub_records(p_table text,p_keys text[],p_ids text[],p_values jsonb) returns void
language plpgsql set search_path=pg_catalog,public as $$
declare cols text;
begin
  select string_agg(format('%I',column_name),',') into cols from information_schema.columns
    where table_schema='public' and table_name=p_table and p_values ? column_name;
  if cols is null then return; end if;
  execute format('update public.%I t set (%s)=(select %s from jsonb_populate_record(null::public.%I,$2))
    where exists(select 1 from unnest($3) k where to_jsonb(t)->>k=any($1))',p_table,cols,cols,p_table)
    using p_ids,p_values,p_keys;
end $$;
revoke all on function private.scrub_records(text,text[],text[],jsonb) from public,anon,authenticated;

create or replace function public.purge_account_contributions(p_uid text) returns void
language plpgsql security definer set search_path=pg_catalog,public as $$
declare job private.account_deletions; t text; keys text[]; ids text[]; p record;
  scrub jsonb:=jsonb_build_object('full_name','Deleted User','name','Deleted User','display_name','Deleted User',
    'email','','phone','','avatar_url',null,'photo_url',null,'firebase_uid',null,'uid',null,
    'bio','','about','','location','','address','','city','','latitude',null,'longitude',null,
    'business_name','Closed Provider','images','[]'::jsonb,'portfolio_images','[]'::jsonb,'skills','[]'::jsonb,
    'verified',false,'is_verified',false,'verification_status','unverified','is_admin',false,
    'is_online',false,'is_blocked',true,'is_approved',false,'available',false,'fcm_token',null,
    'role','deleted','plan','basic','premium',false,'is_premium',false,'subscription_status','inactive');
begin
  select * into job from private.account_deletions where subject_hash=md5(p_uid) for update;
  if not found or not job.storage_done then raise exception 'Private-file cleanup must finish first'; end if;
  if job.purged or job.complete then return; end if;
  ids:=array[p_uid,job.profile_id];
  -- Remove authored contributions and account-scoped metadata before parents.
  foreach t in array array['messages','reviews','feedback_requests','notifications','user_device_tokens',
    'verification_requests','saved_providers','favorites','reports','blocked_users','analytics_events','locations'] loop
    if to_regclass('public.'||t) is null then continue; end if;
    keys:=case t when 'messages' then array['sender_id'] when 'reviews' then array['customer_id','client_id']
      when 'reports' then array['reporter_id'] when 'verification_requests' then array['provider_id','user_id']
      else array['user_id','owner_id'] end;
    execute format('delete from public.%I t where exists(select 1 from unnest($2) k where to_jsonb(t)->>k=any($1))',t) using ids,keys;
  end loop;
  -- Remove the user's quote requests/authored quotations where FK constraints
  -- allow it. Otherwise erase the departing party's identifying contribution.
  if to_regclass('public.quotations') is not null then
    begin
      execute 'delete from public.quotations t where to_jsonb(t)->>''client_id''=any($1) or to_jsonb(t)->>''provider_id''=any($1)' using ids;
    exception when foreign_key_violation then
      perform private.scrub_records('quotations',array['client_id'],ids,jsonb_build_object('client_name','Deleted User','client_phone','','client_address','','description','','title','Deleted request','notes',''));
      perform private.scrub_records('quotations',array['provider_id'],ids,jsonb_build_object('provider_name','Deleted User','provider_phone','','provider_email','','provider_address','','provider_logo_url',null,'attachment_url',null,'description','','notes',''));
    end;
  end if;
  -- A counterparty may own a received message or a completed transaction. Keep
  -- only a non-contactable tombstone when referential integrity requires it.
  perform private.scrub_records('bookings',array['client_id','customer_id'],ids,jsonb_build_object(
    'client_name','Deleted User','client_phone','','location','','notes','','description','','request_payload',null));
  perform private.scrub_records('bookings',array['provider_id'],ids,jsonb_build_object('provider_name','Deleted User'));
  perform private.scrub_records('jobs',array['client_id','customer_id'],ids,jsonb_build_object('title','Deleted request','description','','address','','location',''));
  foreach t in array array['services','provider_services','businesses','providers'] loop
    if to_regclass('public.'||t) is null then continue; end if;
    keys:=case when t='providers' then array['id','user_id'] else array['provider_id','owner_id','user_id'] end;
    begin
      execute format('delete from public.%I t where exists(select 1 from unnest($2) k where to_jsonb(t)->>k=any($1))',t) using ids,keys;
    exception when foreign_key_violation then
      perform private.scrub_records(t,keys,ids,scrub||jsonb_build_object('name','Deleted service','description','','is_active',false));
    end;
  end loop;
  perform private.scrub_records('profiles',array['id'],ids,scrub);
  update private.account_deletions set purged=true,legacy_files='[]' where subject_hash=md5(p_uid);
end $$;
create or replace function public.finish_account_deletion(p_uid text) returns void
language plpgsql security definer set search_path=pg_catalog,public as $$
begin
  update private.account_deletions set complete=true,completed_at=now(),profile_id=null,legacy_files='[]'
    where subject_hash=md5(p_uid) and storage_done and purged;
  if not found then raise exception 'Deletion has unfinished steps'; end if;
end $$;
revoke all on function public.account_deletion_status(text),public.begin_account_deletion(text),public.mark_deletion_storage_done(text),
  public.purge_account_contributions(text),public.finish_account_deletion(text) from public,anon,authenticated;
grant execute on function public.account_deletion_status(text),public.begin_account_deletion(text),public.mark_deletion_storage_done(text),
  public.purge_account_contributions(text),public.finish_account_deletion(text) to service_role;
commit;
