-- STAGING FIRST. Requires the Firebase third-party provider to be configured.
-- Does not change ID column types or delete/backfill existing application rows.
begin;
create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to anon, authenticated, service_role;

-- Fail before installing policies against an unknown identity schema.
do $$ begin
  if to_regclass('public.profiles') is null or to_regclass('public.providers') is null then
    raise exception 'Import and verify the existing profiles/providers schema first';
  end if;
end $$;

alter table public.profiles add column if not exists firebase_uid text;
alter table public.profiles add column if not exists is_blocked boolean default false;
alter table public.profiles add column if not exists is_admin boolean default false;
alter table public.profiles add column if not exists country_code text;
alter table public.providers add column if not exists country_code text;
alter table public.providers add column if not exists service_radius_km numeric;
alter table public.providers add column if not exists available boolean default true;
alter table public.providers add column if not exists is_approved boolean default true;
alter table public.providers add column if not exists is_blocked boolean default false;

create or replace function private.firebase_uid() returns text
language sql stable set search_path = pg_catalog, public as $$
  select case when
    current_setting('request.jwt.claims', true)::jsonb ->> 'iss' = 'https://securetoken.google.com/findipro-7fe13'
    and current_setting('request.jwt.claims', true)::jsonb ->> 'aud' = 'findipro-7fe13'
  then nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', '') end
$$;

create or replace function private.actor_id() returns text
language sql stable security definer set search_path = pg_catalog, public as $$
  select p.id::text from public.profiles p
  where p.firebase_uid = private.firebase_uid() and not coalesce(p.is_blocked, false)
$$;
create or replace function private.is_actor(value text) returns boolean
language sql stable set search_path = pg_catalog, public as $$
  select private.actor_id() is not null and value in (private.actor_id(), private.firebase_uid())
$$;
create or replace function private.is_admin() returns boolean
language sql stable security definer set search_path = pg_catalog, public as $$
  select exists(select 1 from public.profiles p where p.id::text = private.actor_id()
    and p.role = 'admin' and not coalesce(p.is_blocked, false))
$$;

-- Match existing TEXT and UUID foreign keys without rewriting stored IDs.
create or replace function private.participant(row_data jsonb, keys text[]) returns boolean
language sql stable set search_path = pg_catalog, public as $$
  select private.is_admin() or exists(select 1 from unnest(keys) k where private.is_actor(row_data ->> k))
$$;

create or replace function private.protect_profile() returns trigger
language plpgsql set search_path = pg_catalog, public as $$
declare protected text[] := array['id','firebase_uid','is_admin','is_blocked','is_approved',
  'verified','is_verified','verification_status','plan','premium','is_premium',
  'subscription_status','subscription_expires_at','subscription_currency','subscription_region'];
begin
  if coalesce(current_setting('request.jwt.claims', true), '{}')::jsonb ->> 'role' = 'service_role'
      or private.is_admin() then return new; end if;
  if private.firebase_uid() is null then raise exception 'Authentication required' using errcode='42501'; end if;
  if tg_op = 'INSERT' then
    if new.firebase_uid is distinct from private.firebase_uid() or new.role not in ('customer','provider','technician') then
      raise exception 'Invalid profile identity or role' using errcode='42501';
    end if;
    -- Promotion is an entitlement rule, never proof of identity or payment.
    new := jsonb_populate_record(new, jsonb_build_object('is_admin',false,'is_blocked',false,
      'verified',false,'is_verified',false,'verification_status','unverified',
      'plan','basic','premium',false,'is_premium',false,'subscription_status','inactive'));
  elsif exists(select 1 from unnest(protected) k where to_jsonb(new)->k is distinct from to_jsonb(old)->k)
      or (new.role is distinct from old.role and not (old.role='customer' and new.role in ('provider','technician'))) then
    raise exception 'Protected account fields cannot be changed' using errcode='42501';
  end if;
  return new;
end $$;
drop trigger if exists findipro_protect_profile on public.profiles;
create trigger findipro_protect_profile before insert or update on public.profiles
  for each row execute function private.protect_profile();

create or replace function private.protect_provider() returns trigger
language plpgsql set search_path = pg_catalog, public as $$
declare protected text[] := array['id','user_id','firebase_uid','uid','role','is_admin','is_blocked','is_approved',
  'verified','is_verified','verification_status','rating','review_count','plan','premium','is_premium',
  'subscription_status','subscription_expires_at'];
begin
  if coalesce(current_setting('request.jwt.claims', true), '{}')::jsonb ->> 'role' = 'service_role'
      or private.is_admin() then return new; end if;
  if tg_op='INSERT' then
    if not private.participant(to_jsonb(new),array['id','user_id']) then
      raise exception 'Provider ownership mismatch' using errcode='42501'; end if;
    new := jsonb_populate_record(new,jsonb_build_object('verified',false,'is_verified',false,
      'verification_status','unverified','is_admin',false,'is_blocked',false,'plan','basic',
      'premium',false,'is_premium',false,'rating',0,'review_count',0,'subscription_status','inactive'));
  elsif exists(select 1 from unnest(protected) k where to_jsonb(new)->k is distinct from to_jsonb(old)->k) then
    raise exception 'Protected provider fields cannot be changed' using errcode='42501';
  end if;
  return new;
end $$;
drop trigger if exists findipro_protect_provider on public.providers;
create trigger findipro_protect_provider before insert or update on public.providers
  for each row execute function private.protect_provider();

-- Replace policies, rather than adding restrictive-looking rules beside open ones.
do $$ declare t text; p record; owner_expr text; begin
  foreach t in array array['profiles','providers','bookings','hire_requests','jobs','job_assignments',
    'messages','notifications','user_device_tokens','verification_requests','provider_subscriptions','email_otps'] loop
    if to_regclass('public.'||t) is null then continue; end if;
    execute format('alter table public.%I enable row level security',t);
    for p in select policyname from pg_policies where schemaname='public' and tablename=t loop
      execute format('drop policy %I on public.%I',p.policyname,t);
    end loop;
    owner_expr := case t
      when 'profiles' then 'private.is_actor(id::text) or private.is_admin()'
      when 'providers' then 'private.participant(to_jsonb(providers),array[''id'',''user_id''])'
      when 'messages' then 'private.participant(to_jsonb(messages),array[''sender_id'',''receiver_id''])'
      when 'notifications' then 'private.participant(to_jsonb(notifications),array[''user_id''])'
      when 'user_device_tokens' then 'private.participant(to_jsonb(user_device_tokens),array[''user_id''])'
      when 'verification_requests' then 'private.participant(to_jsonb(verification_requests),array[''provider_id'',''user_id''])'
      when 'provider_subscriptions' then 'private.participant(to_jsonb(provider_subscriptions),array[''provider_id''])'
      else format('private.participant(to_jsonb(%I),array[''customer_id'',''client_id'',''provider_id'',''technician_id''])',t)
    end;
    if t='email_otps' then
      -- Retired custom codes must not be readable or writable by application clients.
      execute format('revoke all on public.%I from anon, authenticated',t);
      continue;
    end if;
    execute format('create policy findipro_read on public.%I for select to anon, authenticated using (%s)',t,owner_expr);
    execute format('grant select on public.%I to anon, authenticated',t);
    if t in ('bookings','hire_requests','jobs','job_assignments','provider_subscriptions') then
      execute format('revoke insert, update, delete on public.%I from anon, authenticated',t);
      continue;
    end if;
    if t='profiles' then
      execute 'create policy findipro_insert on public.profiles for insert to anon, authenticated with check (firebase_uid=private.firebase_uid())';
    else
      execute format('create policy findipro_insert on public.%I for insert to anon, authenticated with check (%s)',t,
        case when t='messages' then 'private.is_actor(sender_id::text)'
             when t='notifications' then 'private.is_actor(user_id::text)'
             when t='verification_requests' then '('||owner_expr||') and status=''pending'''
             else owner_expr end);
    end if;
    execute format('create policy findipro_update on public.%I for update to anon, authenticated using (%s) with check (%s)',t,
      case when t='verification_requests' then 'private.is_admin()' else owner_expr end,
      case when t='verification_requests' then 'private.is_admin()' else owner_expr end);
    execute format('grant insert, update on public.%I to anon, authenticated',t);
    execute format('revoke delete on public.%I from anon, authenticated',t);
  end loop;
end $$;

-- Only read state may be modified by recipients; messages cannot be rewritten.
create or replace function private.protect_read_state() returns trigger
language plpgsql set search_path = pg_catalog, public as $$
begin
  if coalesce(current_setting('request.jwt.claims', true), '{}')::jsonb ->> 'role'='service_role' then return new; end if;
  if (to_jsonb(new)-array['read_at','is_read']) is distinct from (to_jsonb(old)-array['read_at','is_read']) then
    raise exception 'Only read state may be changed' using errcode='42501'; end if;
  if tg_table_name='messages' and not private.is_actor(to_jsonb(old)->>'receiver_id') then
    raise exception 'Only the recipient may mark a message read' using errcode='42501'; end if;
  return new;
end $$;
do $$ declare t text; begin foreach t in array array['messages','notifications'] loop
  if to_regclass('public.'||t) is not null then
    execute format('create trigger findipro_read_state before update on public.%I for each row execute function private.protect_read_state()',t);
  end if;
end loop; end $$;

-- Distributed counters: transactionally shared across function instances.
create table if not exists private.rate_limits (
  scope text not null, subject text not null, window_start bigint not null, hits integer not null,
  primary key(scope,subject,window_start)
);
create or replace function public.consume_function_limit(p_scope text,p_subject text,p_limit integer,p_seconds integer)
returns boolean language plpgsql security definer set search_path=pg_catalog,public as $$
declare n integer; w bigint;
begin
  if p_limit<1 or p_limit>1000 or p_seconds<1 or p_seconds>86400 then raise exception 'Invalid limit'; end if;
  w:=floor(extract(epoch from now())/p_seconds)::bigint;
  insert into private.rate_limits values(p_scope,p_subject,w,1)
  on conflict(scope,subject,window_start) do update set hits=private.rate_limits.hits+1 returning hits into n;
  delete from private.rate_limits where window_start < w-2 and scope=p_scope;
  return n<=p_limit;
end $$;
revoke all on function public.consume_function_limit(text,text,integer,integer) from public,anon,authenticated;
grant execute on function public.consume_function_limit(text,text,integer,integer) to service_role;

-- Close sensitive buckets and remove broad bucket policies before owner rules.
do $$ declare p record; begin
  if to_regclass('storage.buckets') is null then return; end if;
  update storage.buckets set public=false where id in ('documents','chat_attachments','quotations');
  for p in select policyname from pg_policies where schemaname='storage' and tablename='objects'
      and policyname in ('Public Storage Read Access','Allow Uploads to Storage','Allow Updates to Storage',
      'Allow Deletes from Storage','Documents Owner/Admin Select','Documents Owner Insert',
      'Documents Owner/Admin Update','Documents Owner/Admin Delete') loop
    execute format('drop policy %I on storage.objects',p.policyname);
  end loop;
end $$;

-- A restrictive guard also neutralizes unknown permissive legacy policies for
-- these buckets. Public avatars/portfolio remain outside this private-file guard.
do $$ begin if to_regclass('storage.objects') is null then return; end if;
  execute $p$create policy findipro_private_guard on storage.objects as restrictive for all to anon,authenticated
    using (bucket_id not in ('documents','chat_attachments','quotations') or
      private.is_actor(split_part(name,'/',1)) or private.is_admin())
    with check (bucket_id not in ('documents','chat_attachments','quotations') or
      private.is_actor(split_part(name,'/',1)) or private.is_admin())$p$;
  execute $p$create policy findipro_private_owner on storage.objects for all to anon,authenticated
    using (bucket_id in ('documents','chat_attachments','quotations') and
      (private.is_actor(split_part(name,'/',1)) or private.is_admin()))
    with check (bucket_id in ('documents','chat_attachments','quotations') and
      (private.is_actor(split_part(name,'/',1)) or private.is_admin()))$p$;
end $$;
revoke all on all functions in schema private from public;
grant execute on all functions in schema private to anon,authenticated,service_role;
commit;
